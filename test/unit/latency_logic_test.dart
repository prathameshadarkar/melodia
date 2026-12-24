import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/features/settings/latency_logic.dart';

void main() {
  // Eight measured clicks at 90 BPM, as the calibration screen schedules them.
  final clicks = calibrationClickTimes().sublist(kCalibrationCountIn);

  List<int> tapsAt(List<int> offsetsMs) => [
    for (final (i, ms) in offsetsMs.indexed) clicks[i] + ms * 1000,
  ];

  group('calibrationClickTimes', () {
    test('is four count-in clicks then eight measured, one beat apart', () {
      final times = calibrationClickTimes();
      expect(times, hasLength(12));
      expect(times.first, 300000);
      for (var i = 1; i < times.length; i++) {
        expect(times[i] - times[i - 1], closeTo(666667, 1));
      }
      expect(clicks, hasLength(kCalibrationMeasured));
    });
  });

  group('estimateLatencyMs', () {
    test('taps a steady 80 ms late measure 80 ms', () {
      expect(estimateLatencyMs(clicks, tapsAt([80, 80, 80, 80, 80, 80, 80, 80])), 80);
    });

    test('uses the median, so one wild tap does not move the result', () {
      expect(estimateLatencyMs(clicks, tapsAt([60, 70, 80, 90, 290])), 80);
    });

    test('averages the middle two for an even number of taps', () {
      expect(estimateLatencyMs(clicks, tapsAt([40, 60, 100, 120, 70, 90])), 80);
    });

    test('needs five matched clicks', () {
      expect(estimateLatencyMs(clicks, tapsAt([80, 80, 80, 80])), isNull);
      expect(estimateLatencyMs(clicks, tapsAt([80, 80, 80, 80, 80])), 80);
      expect(estimateLatencyMs(clicks, const []), isNull);
      expect(estimateLatencyMs(const [], const [1000, 2000]), isNull);
    });

    test('ignores taps more than 300 ms from every click', () {
      // Five taps, but two of them fall in the gaps between clicks.
      final taps = [
        clicks[0] + 80000,
        clicks[1] + 80000,
        clicks[2] + 80000,
        clicks[3] + 320000,
        clicks[5] - 330000,
      ];
      expect(estimateLatencyMs(clicks, taps), isNull);

      // The same with enough good taps: the stray ones change nothing.
      expect(estimateLatencyMs(clicks, [...taps, clicks[6] + 80000, clicks[7] + 80000]), 80);
    });

    test('exactly 300 ms still counts', () {
      expect(estimateLatencyMs(clicks, tapsAt([300, 300, 300, 300, 300])), 300);
    });

    test('taps made during the count-in are not matched', () {
      final countIn = calibrationClickTimes().sublist(0, kCalibrationCountIn);
      expect(estimateLatencyMs(clicks, [for (final c in countIn) c + 80000]), isNull);
    });

    test('several taps on one click count once, keeping the closest', () {
      final taps = [
        clicks[0] + 80000, clicks[0] + 200000, //
        clicks[1] + 80000, clicks[1] + 250000,
        clicks[2] + 80000,
      ];
      expect(estimateLatencyMs(clicks, taps), isNull, reason: 'only three clicks were matched');

      final enough = [...taps, clicks[3] + 80000, clicks[4] + 80000];
      expect(estimateLatencyMs(clicks, enough), 80);
    });

    test('early taps clamp to zero', () {
      expect(estimateLatencyMs(clicks, tapsAt([-40, -30, -50, -20, -45])), 0);
    });

    test('always reports a value settings can store', () {
      for (final ms in [0, 150, 299, 300]) {
        final result = estimateLatencyMs(clicks, tapsAt(List.filled(8, ms)))!;
        expect(result, inInclusiveRange(0, kLatencyMaxMs));
      }
    });

    test('tap order does not matter', () {
      final taps = tapsAt([70, 90, 80, 100, 60]).reversed.toList();
      expect(estimateLatencyMs(clicks, taps), 80);
    });
  });
}
