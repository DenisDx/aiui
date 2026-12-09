/// Live microphone indicators for the voice panel (SPEC §9.1, §16.4).
///
/// One widget owns both visuals so the FFT spectrum and the scrolling waveform
/// read the same captured samples from a single [AudioSampleRingBuffer]. The
/// widget is pure view state: capture is owned by `sound_device`, and neither
/// the transform nor painting ever touches the audio callback.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../audio/fft.dart';
import '../audio/live_audio_analysis.dart';
import 'l10n/l10n.dart';

/// Number of displayed spectrum bands.
const int liveSpectrumBands = 24;

/// Number of waveform bucket columns painted across the available width.
const int liveWaveformColumns = 96;

/// Compact spectrum and waveform driven by captured mono PCM frames.
class LiveAudioIndicators extends StatefulWidget {
  /// Creates the indicators.
  ///
  /// [frames] is the broadcast sample stream from `sound_device`; [recording]
  /// clears the history when capture stops. [height] bounds both visuals.
  /// [vertical] stacks the spectrum above the waveform instead of placing them
  /// side by side, for compact widths (SPEC §16.1).
  const LiveAudioIndicators({
    super.key,
    required this.frames,
    this.recording = false,
    this.height = 26,
    this.color,
    this.vertical = false,
  });

  /// Captured normalized mono frames, oldest first.
  final Stream<CaptureAudioFrame> frames;

  /// Whether microphone capture is currently active.
  final bool recording;

  /// Height of both visuals.
  final double height;

  /// Overrides the signal colour (defaults to the theme primary).
  final Color? color;

  /// Whether the spectrum and waveform are stacked vertically.
  final bool vertical;

  @override
  State<LiveAudioIndicators> createState() => _LiveAudioIndicatorsState();
}

class _LiveAudioIndicatorsState extends State<LiveAudioIndicators> {
  final AudioSampleRingBuffer _buffer = AudioSampleRingBuffer();
  final RealFft _fft = RealFft();
  StreamSubscription<CaptureAudioFrame>? _subscription;

  List<double> _bands = List<double>.filled(liveSpectrumBands, 0);
  List<WaveformColumn> _columns = List<WaveformColumn>.generate(
    liveWaveformColumns,
    (_) => const WaveformColumn(min: 0, max: 0),
  );

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    _subscription = widget.frames.listen(_onFrame);
  }

  @override
  void didUpdateWidget(LiveAudioIndicators oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.frames, widget.frames)) {
      unawaited(_subscription?.cancel());
      _reset();
      _subscribe();
    }
    if (oldWidget.recording && !widget.recording) _reset();
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  void _reset() {
    _buffer.clear();
    _bands = List<double>.filled(liveSpectrumBands, 0);
    _columns = List<WaveformColumn>.generate(
      liveWaveformColumns,
      (_) => const WaveformColumn(min: 0, max: 0),
    );
    if (mounted) setState(() {});
  }

  void _onFrame(CaptureAudioFrame frame) {
    _buffer.add(frame.samples, sampleRate: frame.sampleRate);
    // Both indicators share the retained samples: the FFT reads the newest
    // window, the waveform reads the whole rolling history.
    _fft.analyze(_buffer.latest(_fft.size));
    final bands = spectrumBands(
      _fft.magnitudes,
      bins: liveSpectrumBands,
      // The 16 kHz capture band (SPEC / spec_panel_view.md §5.1).
      sampleRate: frame.sampleRate.toDouble(),
    );
    final columns = _buffer.envelope(liveWaveformColumns);
    if (!mounted) return;
    setState(() {
      _bands = bands;
      _columns = columns;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    final baseline = Theme.of(context).colorScheme.outline
        .withValues(alpha: 0.5);
    final spectrum = Tooltip(
      message: l10n.a11yAudioSpectrum,
      child: Semantics(
        label: l10n.a11yAudioSpectrum,
        child: SizedBox(
          width: widget.vertical ? null : 96,
          height: widget.height,
          child: CustomPaint(
            key: const Key('recording-spectrum'),
            painter: SpectrumPainter(bands: _bands, color: color),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    final waveform = Tooltip(
      message: l10n.a11yAudioWaveform,
      child: Semantics(
        label: l10n.a11yAudioWaveform,
        child: SizedBox(
          height: widget.height,
          child: CustomPaint(
            key: const Key('recording-waveform'),
            painter: WaveformPainter(
              columns: _columns,
              color: color,
              baselineColor: baseline,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    if (widget.vertical) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[spectrum, const SizedBox(height: 6), waveform],
      );
    }
    return Row(
      children: <Widget>[
        spectrum,
        const SizedBox(width: 6),
        Expanded(child: waveform),
      ],
    );
  }
}

/// Paints the normalized frequency bands as small bars.
class SpectrumPainter extends CustomPainter {
  /// Creates a painter over [bands] in `0..1`.
  const SpectrumPainter({required this.bands, required this.color});

  /// Normalized magnitudes, lowest frequency first.
  final List<double> bands;

  /// Bar colour.
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (bands.isEmpty || size.width <= 0 || size.height <= 0) return;
    final baseline = Paint()
      ..color = color.withValues(alpha: 0.3)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      baseline,
    );
    final paint = Paint()..color = color;
    final slot = size.width / bands.length;
    final barWidth = (slot * 0.7).clamp(1.0, slot);
    for (var index = 0; index < bands.length; index++) {
      final level = bands[index].clamp(0.0, 1.0);
      if (level <= 0) continue;
      final height = (level * (size.height - 1)).clamp(1.0, size.height - 1);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            index * slot + (slot - barWidth) / 2,
            size.height - 1 - height,
            barWidth,
            height,
          ),
          const Radius.circular(1),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(SpectrumPainter oldDelegate) =>
      oldDelegate.color != color || !listEquals(oldDelegate.bands, bands);
}

/// Paints a center-line waveform from the min/max envelope of the samples.
class WaveformPainter extends CustomPainter {
  /// Creates a painter over [columns] ordered oldest to newest.
  const WaveformPainter({
    required this.columns,
    required this.color,
    required this.baselineColor,
  });

  /// Peak envelope buckets in `-1..1`.
  final List<WaveformColumn> columns;

  /// Signal colour.
  final Color color;

  /// Center-line colour.
  final Color baselineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final center = size.height / 2;
    final half = center - 1;
    canvas.drawLine(
      Offset(0, center),
      Offset(size.width, center),
      Paint()
        ..color = baselineColor
        ..strokeWidth = 1,
    );
    if (columns.isEmpty || half <= 0) return;
    final step = size.width / columns.length;
    final path = Path();
    final firstX = step / 2;
    // Top edge (positive peaks), left to right.
    path.moveTo(firstX, center - columns.first.max.clamp(-1.0, 1.0) * half);
    for (var index = 1; index < columns.length; index++) {
      path.lineTo(
        index * step + step / 2,
        center - columns[index].max.clamp(-1.0, 1.0) * half,
      );
    }
    // Bottom edge (negative peaks), right to left, closed back at the start.
    for (var index = columns.length - 1; index >= 0; index--) {
      path.lineTo(
        index * step + step / 2,
        center - columns[index].min.clamp(-1.0, 1.0) * half,
      );
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.85)
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(WaveformPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.baselineColor != baselineColor ||
      !listEquals(oldDelegate.columns, columns);
}
