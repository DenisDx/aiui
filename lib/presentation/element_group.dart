/// A wrap-like layout that gives every child the same width.
///
/// `ElementGroup` flows its children horizontally and wraps them into new runs
/// exactly like [Wrap], but first measures each child at its natural size
/// (capped by the available width) and then forces every child to the width of
/// the **widest** child. A button whose label changes later (for example
/// "Sign in to server" → "Working…") therefore keeps its cell, and its siblings
/// stay in place.
///
/// Only width is equalized — the common case for button groups. Heights stay
/// per child and each run is as tall as its tallest child, as in [Wrap].
///
/// Laying out the group costs two child layouts (natural size, then at the
/// equalized width), so it is meant for small groups of actions, not for long
/// lists.
///
/// Implementation note: the final size must depend on the measured children,
/// which a [MultiChildLayoutDelegate] cannot express — its `getSize` runs before
/// the children are laid out and every child may be laid out only once. The
/// group therefore keeps the delegate algorithm in a dedicated [RenderBox]
/// that measures and places children inside a single `performLayout`.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lays [children] out like [Wrap] at a uniform width equal to the widest
/// child.
class ElementGroup extends StatelessWidget {
  /// Creates an element group.
  const ElementGroup({
    super.key,
    this.children = const <Widget>[],
    this.spacing = 0,
    this.runSpacing = 0,
    this.alignment = WrapAlignment.start,
    this.crossAxisAlignment = WrapCrossAlignment.start,
    this.textDirection,
    this.clipBehavior = Clip.none,
  });

  /// Children distributed over runs and equalized in width.
  final List<Widget> children;

  /// Gap between children of the same run.
  final double spacing;

  /// Gap between runs.
  final double runSpacing;

  /// Places the children of a run on the main axis.
  final WrapAlignment alignment;

  /// Places a child inside the height of its run.
  final WrapCrossAlignment crossAxisAlignment;

  /// Direction used to order children and resolve start/end alignment; falls
  /// back to the ambient [Directionality], then to left-to-right.
  final TextDirection? textDirection;

  /// How to clip children that overflow the group.
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    return _ElementGroupLayout(
      spacing: spacing,
      runSpacing: runSpacing,
      alignment: alignment,
      crossAxisAlignment: crossAxisAlignment,
      textDirection:
          textDirection ?? Directionality.maybeOf(context) ?? TextDirection.ltr,
      clipBehavior: clipBehavior,
      children: children,
    );
  }
}

/// Parent data carrying the child's position inside the group.
final class _ElementGroupParentData extends ContainerBoxParentData<RenderBox> {}

/// One run of children with its measured main- and cross-axis extents.
final class _ElementGroupRun {
  final List<RenderBox> children = <RenderBox>[];
  double width = 0;
  double height = 0;

  /// Appends [child], adding the inter-child [spacing] before it.
  void add(RenderBox child, double spacing) {
    if (children.isNotEmpty) width += spacing;
    children.add(child);
    width += child.size.width;
    height = math.max(height, child.size.height);
  }
}

/// Render object of [ElementGroup]; measures children, equalizes their width
/// and places them in a wrapping flow.
final class _ElementGroupRenderBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ElementGroupParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ElementGroupParentData> {
  _ElementGroupRenderBox({
    required this.spacing,
    required this.runSpacing,
    required this.alignment,
    required this.crossAxisAlignment,
    required this.textDirection,
    required this.clipBehavior,
  });

  double spacing;
  double runSpacing;
  WrapAlignment alignment;
  WrapCrossAlignment crossAxisAlignment;
  TextDirection textDirection;
  Clip clipBehavior;
  bool _hasVisualOverflow = false;
  final LayerHandle<ClipRectLayer> _clipRectLayer =
      LayerHandle<ClipRectLayer>();

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ElementGroupParentData) {
      child.parentData = _ElementGroupParentData();
    }
  }

  @override
  void performLayout() {
    final BoxConstraints constraints = this.constraints;
    final RenderBox? first = firstChild;
    if (first == null) {
      size = constraints.smallest;
      _hasVisualOverflow = false;
      return;
    }

    // Pass 1: natural size of every child, wrapped at the available width.
    final double mainAxisLimit = constraints.maxWidth;
    final BoxConstraints measureConstraints = BoxConstraints(
      maxWidth: mainAxisLimit,
    );
    final List<RenderBox> boxes = <RenderBox>[];
    double widest = 0;
    for (RenderBox? child = first; child != null; child = childAfter(child)) {
      child.layout(measureConstraints, parentUsesSize: true);
      boxes.add(child);
      widest = math.max(widest, child.size.width);
    }
    widest = math.min(widest, mainAxisLimit);

    // Pass 2: equalized width; height follows from the final width.
    for (final child in boxes) {
      child.layout(
        BoxConstraints.tightFor(width: widest),
        parentUsesSize: true,
      );
    }

    final List<_ElementGroupRun> runs = <_ElementGroupRun>[];
    _ElementGroupRun? current;
    for (final child in boxes) {
      if (current == null ||
          (mainAxisLimit.isFinite &&
              current.width + spacing + child.size.width > mainAxisLimit)) {
        current = _ElementGroupRun();
        runs.add(current);
      }
      current.add(child, spacing);
    }

    double contentWidth = 0;
    double contentHeight = 0;
    for (final run in runs) {
      contentWidth = math.max(contentWidth, run.width);
      contentHeight += run.height;
    }
    contentHeight += runSpacing * (runs.length - 1);
    size = constraints.constrain(Size(contentWidth, contentHeight));
    _hasVisualOverflow =
        contentWidth > size.width + precisionErrorTolerance ||
        contentHeight > size.height + precisionErrorTolerance;

    _position(runs);
  }

  void _position(List<_ElementGroupRun> runs) {
    final bool rtl = textDirection == TextDirection.rtl;
    double y = 0;
    for (final run in runs) {
      final double free = math.max(0.0, size.width - run.width);
      final (double leading, double between) = _distributeSpace(
        alignment,
        free,
        spacing,
        run.children.length,
      );
      double fromStart = leading;
      final Iterable<RenderBox> ordered = rtl
          ? run.children.reversed
          : run.children;
      for (final child in ordered) {
        final double x = rtl
            ? size.width - fromStart - child.size.width
            : fromStart;
        final double crossOffset = _crossAxisOffset(
          crossAxisAlignment,
          run.height - child.size.height,
        );
        (child.parentData! as _ElementGroupParentData).offset = Offset(
          x,
          y + crossOffset,
        );
        fromStart += child.size.width + between;
      }
      y += run.height + runSpacing;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_hasVisualOverflow && clipBehavior != Clip.none) {
      _clipRectLayer.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & size,
        defaultPaint,
        clipBehavior: clipBehavior,
        oldLayer: _clipRectLayer.layer,
      );
    } else {
      _clipRectLayer.layer = null;
      defaultPaint(context, offset);
    }
  }

  @override
  void dispose() {
    _clipRectLayer.layer = null;
    super.dispose();
  }
}

/// Where a run's children start and how much space separates them.
(double, double) _distributeSpace(
  WrapAlignment alignment,
  double freeSpace,
  double itemSpacing,
  int itemCount,
) {
  assert(itemCount > 0);
  return switch (alignment) {
    WrapAlignment.start => (0, itemSpacing),
    WrapAlignment.end => (freeSpace, itemSpacing),
    WrapAlignment.spaceBetween when itemCount < 2 => (0, itemSpacing),
    WrapAlignment.center => (freeSpace / 2, itemSpacing),
    WrapAlignment.spaceBetween => (
      0,
      freeSpace / (itemCount - 1) + itemSpacing,
    ),
    WrapAlignment.spaceAround => (
      freeSpace / itemCount / 2,
      freeSpace / itemCount + itemSpacing,
    ),
    WrapAlignment.spaceEvenly => (
      freeSpace / (itemCount + 1),
      freeSpace / (itemCount + 1) + itemSpacing,
    ),
  };
}

/// Offset of a child of height `free` taller/shorter than its run.
double _crossAxisOffset(WrapCrossAlignment alignment, double free) =>
    switch (alignment) {
      WrapCrossAlignment.start => 0,
      WrapCrossAlignment.end => free,
      WrapCrossAlignment.center => free / 2,
    };

/// Widget that owns [_ElementGroupRenderBox].
final class _ElementGroupLayout extends MultiChildRenderObjectWidget {
  const _ElementGroupLayout({
    required this.spacing,
    required this.runSpacing,
    required this.alignment,
    required this.crossAxisAlignment,
    required this.textDirection,
    required this.clipBehavior,
    required super.children,
  });

  final double spacing;
  final double runSpacing;
  final WrapAlignment alignment;
  final WrapCrossAlignment crossAxisAlignment;
  final TextDirection textDirection;
  final Clip clipBehavior;

  @override
  _ElementGroupRenderBox createRenderObject(BuildContext context) =>
      _ElementGroupRenderBox(
        spacing: spacing,
        runSpacing: runSpacing,
        alignment: alignment,
        crossAxisAlignment: crossAxisAlignment,
        textDirection: textDirection,
        clipBehavior: clipBehavior,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _ElementGroupRenderBox renderObject,
  ) {
    final layoutChanged =
        renderObject.spacing != spacing ||
        renderObject.runSpacing != runSpacing ||
        renderObject.alignment != alignment ||
        renderObject.crossAxisAlignment != crossAxisAlignment ||
        renderObject.textDirection != textDirection;
    renderObject
      ..spacing = spacing
      ..runSpacing = runSpacing
      ..alignment = alignment
      ..crossAxisAlignment = crossAxisAlignment
      ..textDirection = textDirection;
    if (layoutChanged) renderObject.markNeedsLayout();
    if (renderObject.clipBehavior != clipBehavior) {
      renderObject
        ..clipBehavior = clipBehavior
        ..markNeedsPaint();
    }
  }
}
