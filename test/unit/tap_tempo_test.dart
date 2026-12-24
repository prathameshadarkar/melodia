import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/tempo.dart';
import 'package:melodia/features/metronome/tap_tempo.dart';
import 'package:melodia/features/metronome/time_signature.dart';

void main() {
  group('TapTempo', () {
    var now = Duration.zero;
    late TapTempo taps;

    /// Advances the clock by [ms] and taps.
    int? tapAfter(int ms) {
      now += Duration(milliseconds: ms);
      return taps.tap();
    }

    setUp(() {
      now = Duration.zero;
      taps = TapTempo(clock: () => now);
    });

    test('one tap is not a tempo yet', () {
      expect(taps.bpm, isNull);
      expect(taps.tap(), isNull);
      expect(taps.tapCount, 1);
    });

    test('two taps half a second apart are 120 bpm', () {
      taps.tap();
      expect(tapAfter(500), 120);
    });

    test('averages the gaps between taps', () {
      taps.tap();
      tapAfter(400);
      tapAfter(600);
      // Gaps of 400, 600 and 500 ms average 500 ms.
      expect(tapAfter(500), 120);
    });

    test('only the last six gaps count', () {
      taps.tap();
      // Two slow gaps that should be pushed out of the window…
      tapAfter(1500);
      tapAfter(1500);
      // …by six quick ones.
      int? bpm;
      for (var i = 0; i < 6; i++) {
        bpm = tapAfter(300);
      }
      expect(bpm, 200);
      expect(taps.tapCount, 7, reason: 'seven taps bound six gaps');
    });

    test('a gap of exactly two seconds still counts', () {
      taps.tap();
      expect(tapAfter(2000), 30);
      expect(taps.tapCount, 2);
    });

    test('a gap longer than two seconds starts over', () {
      taps.tap();
      tapAfter(500);
      expect(tapAfter(2001), isNull, reason: 'the late tap is the first of a new count');
      expect(taps.tapCount, 1);
      expect(tapAfter(1000), 60, reason: 'the old 120 bpm taps are forgotten');
    });

    test('the result stays inside the metronome range', () {
      taps.tap();
      expect(tapAfter(50), kMaxBpm, reason: '1200 bpm is capped');
    });

    test('two taps at the same instant do not divide by zero', () {
      taps.tap();
      expect(tapAfter(0), kMaxBpm);
    });

    test('a tap can be registered at the moment the finger landed', () {
      // The screen reads the clock on pointer-down and registers the tap a
      // little later, once the gesture is known to be a tap.
      final first = taps.now;
      now += const Duration(milliseconds: 600);
      final second = taps.now;
      now += const Duration(milliseconds: 90);
      taps.tapAt(first);
      expect(taps.tapAt(second), 100);
    });

    test('the default clock is monotonic and needs no setup', () {
      final real = TapTempo();
      real.tap();
      expect(real.tap(), inInclusiveRange(kMinBpm, kMaxBpm));
    });
  });

  group('TimeSignature', () {
    test('quarter-note signatures click at the tempo', () {
      expect(const TimeSignature(4, 4).clickBpm(120), 120);
      expect(const TimeSignature(3, 4).clickBpm(90), 90);
    });

    test('eighth-note signatures click every eighth, twice as fast', () {
      expect(const TimeSignature(6, 8).clickBpm(120), 240);
      expect(const TimeSignature(12, 8).clickBpm(75), 150);
    });

    test('other bottom numbers scale the same way', () {
      expect(const TimeSignature(2, 2).clickBpm(120), 60);
      expect(const TimeSignature(3, 16).clickBpm(60), 240);
    });

    test('the picker offers the eight standard signatures', () {
      expect(TimeSignature.presets.map((s) => s.label), [
        '2/4',
        '3/4',
        '4/4',
        '5/4',
        '6/8',
        '7/8',
        '9/8',
        '12/8',
      ]);
    });

    test('there is one preset tempo for each marking', () {
      expect(kTempoPresets.map(tempoMarking).toSet().length, kTempoPresets.length);
      expect(kTempoPresets.every((bpm) => bpm >= kMinBpm && bpm <= kMaxBpm), isTrue);
    });

    test('equality is by value', () {
      expect(const TimeSignature(6, 8), const TimeSignature(6, 8));
      expect(const TimeSignature(6, 8), isNot(const TimeSignature(6, 4)));
      expect(TimeSignature.presets.contains(const TimeSignature(7, 8)), isTrue);
    });
  });
}
