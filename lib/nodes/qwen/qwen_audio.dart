/// PCM helpers shared by the Qwen node and adapters.
///
/// The node resamples incoming mono PCM16LE to the model-required 16 kHz with
/// the universal converters from `lib/audio/` (step 7, SPEC §4.2). This library
/// only keeps the framing helper: [QwenPcmFrameAccumulator] turns arbitrary
/// byte chunks into fixed-size PCM frames.
library;

/// Accumulates PCM16LE bytes into fixed-size frames.
final class QwenPcmFrameAccumulator {
  /// Creates an accumulator for frames of [frameBytes] bytes.
  ///
  /// Throws [ArgumentError] when [frameBytes] is not positive.
  QwenPcmFrameAccumulator({required this.frameBytes}) : _buffer = <int>[] {
    if (frameBytes <= 0 || frameBytes.isOdd) {
      throw ArgumentError.value(
        frameBytes,
        'frameBytes',
        'a PCM16LE frame must be a positive even byte count',
      );
    }
  }

  /// Frame size in bytes.
  final int frameBytes;
  final List<int> _buffer;

  /// Appends [bytes] and returns every complete frame.
  List<List<int>> add(List<int> bytes) {
    if (bytes.isEmpty) return const <List<int>>[];
    _buffer.addAll(bytes);
    final frames = <List<int>>[];
    while (_buffer.length >= frameBytes) {
      frames.add(_buffer.sublist(0, frameBytes));
      _buffer.removeRange(0, frameBytes);
    }
    return frames;
  }

  /// Returns the buffered remainder and clears it.
  List<int> takeRemainder() {
    final remainder = List<int>.of(_buffer);
    _buffer.clear();
    return remainder;
  }

  /// Clears the buffer.
  void reset() => _buffer.clear();
}
