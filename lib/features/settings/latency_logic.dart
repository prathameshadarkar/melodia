/// Tempo of the calibration clicks.
const int kCalibrationBpm = 90;

/// Clicks to listen to before tapping starts.
const int kCalibrationCountIn = 4;

/// Clicks to tap along with.
const int kCalibrationMeasured = 8;

/// Taps further than this from every click are ignored.
const int kLatencyWindowMicros = 300000;

/// Clicks that need a matching tap before a result is trusted.
const int kLatencyMinTaps = 5;

/// The largest latency Melodia corrects for, in milliseconds.
const int kLatencyMaxMs = 400;

/// When each calibration click plays, in microseconds after Start: first the
/// count-in clicks, then the measured ones, one beat apart.
///
/// [leadInMicros] keeps the first click far enough ahead for the audio
/// engine to schedule it.
List<int> calibrationClickTimes({
  int bpm = kCalibrationBpm,
  int countIn = kCalibrationCountIn,
  int measured = kCalibrationMeasured,
  int leadInMicros = 300000,
}) {
  final beatMicros = 60000000 / bpm;
  return [for (var i = 0; i < countIn + measured; i++) leadInMicros + (i * beatMicros).round()];
}

/// Works out how late taps land after the clicks they were aimed at.
///
/// [clickMicros] are the times the measured clicks were scheduled and
/// [tapMicros] the times the taps were registered, on the same clock. Each
/// tap is matched to its nearest click; a tap more than 300 ms away from
/// every click is ignored, and when several taps match one click only the
/// closest counts. Returns the median offset in milliseconds, clamped to
/// 0..400, or null when fewer than five clicks got a matching tap.
int? estimateLatencyMs(List<int> clickMicros, List<int> tapMicros) {
  if (clickMicros.isEmpty) return null;
  final offsetByClick = <int, int>{};
  for (final tap in tapMicros) {
    var nearest = 0;
    for (var i = 1; i < clickMicros.length; i++) {
      if ((tap - clickMicros[i]).abs() < (tap - clickMicros[nearest]).abs()) {
        nearest = i;
      }
    }
    final offset = tap - clickMicros[nearest];
    if (offset.abs() > kLatencyWindowMicros) continue;
    final existing = offsetByClick[nearest];
    if (existing == null || offset.abs() < existing.abs()) {
      offsetByClick[nearest] = offset;
    }
  }
  if (offsetByClick.length < kLatencyMinTaps) return null;

  final offsets = offsetByClick.values.toList()..sort();
  final mid = offsets.length ~/ 2;
  final median = offsets.length.isOdd
      ? offsets[mid].toDouble()
      : (offsets[mid - 1] + offsets[mid]) / 2;
  return (median / 1000).round().clamp(0, kLatencyMaxMs);
}
