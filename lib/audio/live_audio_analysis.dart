/// Rolling sample storage for the live voice indicators (SPEC §9.1, §16.4).
///
/// Both the FFT spectrum and the scrolling waveform read the same captured
/// samples from one [AudioSampleRingBuffer]. This is view-only state: it keeps
/// normalized mono floats for a bounded time window and never owns the audio
/// device. No Flutter dependency, so it is unit-testable without a widget tree.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// One captured mono frame delivered to the live indicators.
///
/// [samples] are normalized to `-1..1` and ordered oldest to newest. The array
/// is owned by the producer and must not be mutated by listeners.
final class CaptureAudioFrame {
  /// Creates a capture frame.
  const CaptureAudioFrame({
    required this.samples,
    required this.sampleRate,
    required this.sampleOffset,
  });

  /// Mono samples in `-1..1`.
  final Float32List samples;

  /// Samples per second of [samples].
  final int sampleRate;

  /// Index of the first sample on the capture timeline.
  final int sampleOffset;

  /// Number of samples in the frame.
  int get sampleCount => samples.length;

  /// Wall-clock duration of the frame.
  Duration get duration => Duration(
    microseconds: samples.length * 1000000 ~/ math.max(1, sampleRate),
  );
}

/// One vertical segment of the waveform: its negative and positive peaks.
final class WaveformColumn {
  /// Creates a column in `-1..1`.
  const WaveformColumn({required this.min, required this.max});

  /// Most negative sample in the bucket.
  final double min;

  /// Most positive sample in the bucket.
  final double max;

  /// Whether the bucket contains any non-zero signal.
  bool get isSilent => min == 0 && max == 0;

  @override
  bool operator ==(Object other) =>
      other is WaveformColumn && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min, max);
}

/// Fixed-window rolling buffer of normalized mono samples.
///
/// The capacity follows [window] and the sample rate of the first frame, so a
/// rate change starts a fresh buffer instead of mixing timelines. A hard
/// [maxCapacity] bounds memory even for an unexpectedly high rate.
final class AudioSampleRingBuffer {
  /// Creates an empty buffer.
  ///
  /// [window] is the retained time span and [maxCapacity] the hard sample
  /// bound. [capacity] overrides both (used by tests).
  AudioSampleRingBuffer({
    this.window = const Duration(seconds: 5),
    this.maxCapacity = 48000 * 10,
    int? capacity,
  }) : assert(!window.isNegative, 'the window must not be negative'),
       assert(maxCapacity > 0, 'the capacity must be positive'),
       assert(
         capacity == null || capacity > 0,
         'the capacity must be positive',
       ),
       _fixedCapacity = capacity;

  /// Retained time span behind the newest sample.
  final Duration window;

  /// Hard sample bound independent of [window].
  final int maxCapacity;

  final int? _fixedCapacity;

  Float32List _data = Float32List(0);
  int _start = 0;
  int _length = 0;
  int _sampleRate = 0;

  /// Sample rate of the retained frames, or zero while empty.
  int get sampleRate => _sampleRate;

  /// Number of retained samples.
  int get length => _length;

  /// Capacity in samples of the current buffer.
  int get capacity => _data.length;

  /// Whether the buffer holds no samples.
  bool get isEmpty => _length == 0;

  /// Appends [samples] captured at [sampleRate].
  ///
  /// Older samples beyond the capacity are dropped one by one, so the retained
  /// data is always the newest contiguous tail.
  void add(Float32List samples, {required int sampleRate}) {
    if (samples.isEmpty || sampleRate <= 0) return;
    if (_sampleRate != sampleRate || _data.isEmpty) {
      _sampleRate = sampleRate;
      _data = Float32List(_capacityFor(sampleRate));
      _start = 0;
      _length = 0;
    }
    final capacity = _data.length;
    for (var index = 0; index < samples.length; index++) {
      final sample = samples[index];
      final value = sample.isFinite ? sample.clamp(-1.0, 1.0) : 0.0;
      if (_length < capacity) {
        _data[(_start + _length) % capacity] = value;
        _length++;
      } else {
        _data[_start] = value;
        _start = (_start + 1) % capacity;
      }
    }
  }

  int _capacityFor(int sampleRate) {
    final fixed = _fixedCapacity;
    if (fixed != null) return fixed;
    final wanted = sampleRate * window.inMicroseconds ~/ 1000000;
    return math.min(maxCapacity, math.max(1, wanted));
  }

  /// Copies the newest [count] samples, oldest first.
  ///
  /// Fewer are returned when the buffer holds less data.
  Float32List latest(int count) {
    if (count <= 0 || _length == 0) return Float32List(0);
    final wanted = math.min(count, _length);
    final result = Float32List(wanted);
    final capacity = _data.length;
    final from = (_start + _length - wanted) % capacity;
    for (var index = 0; index < wanted; index++) {
      result[index] = _data[(from + index) % capacity];
    }
    return result;
  }

  /// Copies every retained sample, oldest first.
  Float32List all() => latest(_length);

  /// Splits the retained samples into [columns] peak-envelope buckets.
  ///
  /// Columns are ordered oldest to newest and pinned to the retention window:
  /// the newest sample is always in the last column, so a partially filled
  /// buffer draws from the right and old history scrolls left. Silent columns
  /// stand in for the not-yet-captured left side.
  List<WaveformColumn> envelope(int columns) {
    if (columns <= 0) return const <WaveformColumn>[];
    final result = List<WaveformColumn>.generate(
      columns,
      (_) => const WaveformColumn(min: 0, max: 0),
      growable: false,
    );
    if (_length == 0) return result;
    final capacity = _data.length;
    final dataStart = capacity - _length;
    for (var column = 0; column < columns; column++) {
      final slotStart = column * capacity ~/ columns;
      final slotEnd = math.min(
        capacity,
        math.max(slotStart + 1, (column + 1) * capacity ~/ columns),
      );
      final from = math.max(slotStart, dataStart) - dataStart;
      final to = math.min(slotEnd, capacity) - dataStart;
      if (from >= _length || to <= from) continue;
      var low = _data[(_start + from) % capacity];
      var high = low;
      for (var index = from + 1; index < to && index < _length; index++) {
        final value = _data[(_start + index) % capacity];
        if (value < low) low = value;
        if (value > high) high = value;
      }
      result[column] = WaveformColumn(min: low, max: high);
    }
    return result;
  }

  /// Drops every retained sample and forgets the sample rate.
  void clear() {
    _data = Float32List(0);
    _start = 0;
    _length = 0;
    _sampleRate = 0;
  }
}

/// Append-only sample storage for one in-progress recording.
///
/// Unlike [AudioSampleRingBuffer], samples are never dropped before
/// [clear] (up to [maxDuration]), and [envelope] maps the recorded time across
/// the full [maxDuration] span from left to right, so the waveform grows with
/// the recording instead of scrolling.
final class AccumulatingAudioBuffer {
  /// Creates an empty buffer bounded by [maxDuration] and [maxCapacity].
  AccumulatingAudioBuffer({
    this.maxDuration = const Duration(seconds: 30),
    this.maxCapacity = 48000 * 30,
  }) : assert(!maxDuration.isNegative, 'maxDuration must not be negative'),
       assert(maxCapacity > 0, 'maxCapacity must be positive');

  /// Maximum recorded span retained before further samples are ignored.
  final Duration maxDuration;

  /// Hard sample bound independent of the sample rate.
  final int maxCapacity;

  Float32List _data = Float32List(0);
  int _length = 0;
  int _sampleRate = 0;
  int _columns = 0;
  List<double> _mins = const <double>[];
  List<double> _maxs = const <double>[];
  int _folded = 0;

  /// Sample rate of the retained samples, or zero while empty.
  int get sampleRate => _sampleRate;

  /// Number of retained samples.
  int get length => _length;

  /// Whether the buffer holds no samples.
  bool get isEmpty => _length == 0;

  /// Buffered recording length at [sampleRate].
  Duration get duration => _sampleRate <= 0
      ? Duration.zero
      : Duration(microseconds: _length * 1000000 ~/ _sampleRate);

  /// Capacity in samples for the active sample rate.
  int get capacity => _data.length;

  /// Appends [samples] captured at [sampleRate].
  ///
  /// Samples beyond the capacity for [maxDuration] are ignored. A sample-rate
  /// change starts a fresh buffer instead of mixing timelines.
  void add(Float32List samples, {required int sampleRate}) {
    if (samples.isEmpty || sampleRate <= 0) return;
    if (_sampleRate != sampleRate) {
      clear();
      _sampleRate = sampleRate;
      final wanted = sampleRate * maxDuration.inMicroseconds ~/ 1000000;
      _data = Float32List(math.min(maxCapacity, math.max(1, wanted)));
    }
    final capacity = _data.length;
    if (_length >= capacity) return;
    final room = capacity - _length;
    final count = math.min(room, samples.length);
    for (var index = 0; index < count; index++) {
      final sample = samples[index];
      _data[_length++] = sample.isFinite ? sample.clamp(-1.0, 1.0) : 0.0;
    }
  }

  /// Copies every retained sample, oldest first.
  Float32List all() => _data.sublist(0, _length);

  /// Splits the recorded samples into [columns] peak-envelope buckets.
  ///
  /// Columns span the full [maxDuration] from left to right: the newest sample
  /// sits at its position on the recording timeline, so the drawn waveform
  /// lengthens as samples accumulate. Buckets without data are silent.
  List<WaveformColumn> envelope(int columns) {
    if (columns <= 0) return const <WaveformColumn>[];
    if (_columns != columns) {
      _columns = columns;
      _mins = List<double>.filled(columns, double.infinity);
      _maxs = List<double>.filled(columns, double.negativeInfinity);
      _folded = 0;
    }
    final capacity = _data.length;
    if (capacity > 0) {
      for (var index = _folded; index < _length; index++) {
        final value = _data[index];
        var column = (index * columns) ~/ capacity;
        if (column >= columns) column = columns - 1;
        if (value < _mins[column]) _mins[column] = value;
        if (value > _maxs[column]) _maxs[column] = value;
      }
    }
    _folded = _length;
    return List<WaveformColumn>.generate(columns, (column) {
      final low = _mins[column];
      final high = _maxs[column];
      if (low == double.infinity || high == double.negativeInfinity) {
        return const WaveformColumn(min: 0, max: 0);
      }
      return WaveformColumn(min: low, max: high);
    }, growable: false);
  }

  /// Drops every retained sample and resets the cache and rate.
  void clear() {
    _data = Float32List(0);
    _length = 0;
    _sampleRate = 0;
    _columns = 0;
    _mins = const <double>[];
    _maxs = const <double>[];
    _folded = 0;
  }
}
