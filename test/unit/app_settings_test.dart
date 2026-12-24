import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/music/instrument.dart';
import 'package:melodia/core/settings/app_settings.dart';
import 'package:melodia/core/theme/app_theme.dart';

void main() {
  group('the theme an install opens in', () {
    test('Light when nothing is stored', () {
      expect(const AppSettings().themeMode, AppThemeMode.light);
      expect(AppSettings.fromMap(const {}).themeMode, AppThemeMode.light);
    });

    test('Light for a phone that finished onboarding but never chose a theme', () {
      // Only the rows that were changed are ever written, so this is all
      // such a phone has.
      final s = AppSettings.fromMap(const {
        'legacy_prefs_migrated': 'imported:1',
        'defaultInstrument': 'piano',
        'onboarded': 'true',
        'favouriteGenres': 'Jazz',
      });
      expect(s.themeMode, AppThemeMode.light);
      expect(s.onboarded, isTrue);
      expect(s.favouriteGenres, ['Jazz']);
    });

    test('a stored choice is kept', () {
      expect(AppSettings.fromMap(const {'themeMode': 'dark'}).themeMode, AppThemeMode.dark);
      expect(AppSettings.fromMap(const {'themeMode': 'midnight'}).themeMode, AppThemeMode.midnight);
      expect(AppSettings.fromMap(const {'themeMode': 'light'}).themeMode, AppThemeMode.light);
    });

    test('a name this version does not know falls back to Light', () {
      expect(AppSettings.fromMap(const {'themeMode': 'sepia'}).themeMode, AppThemeMode.light);
    });
  });

  test('settings survive being written and read back', () {
    const s = AppSettings(
      themeMode: AppThemeMode.midnight,
      reduceMotion: true,
      latencyMs: 85,
      defaultBpm: 96,
      defaultInstrument: Instrument.epiano,
      volume: 0.5,
      reverb: true,
      onboarded: true,
      favouriteGenres: ['Jazz', 'Pop'],
      displayName: 'Ada',
      reminderEnabled: true,
      reminderHour: 7,
      reminderMinute: 30,
      countIn: false,
      keyWidth: 64,
      bestNoteStreak: 12,
    );
    expect(AppSettings.fromMap(s.toMap()).toMap(), s.toMap());
  });

  test('unreadable values keep their defaults instead of breaking startup', () {
    final s = AppSettings.fromMap(const {
      'defaultBpm': 'fast',
      'volume': '',
      'latencyMs': '9000',
      'keyWidth': '-3',
    });
    expect(s.defaultBpm, 120);
    expect(s.volume, 0.8);
    expect(s.latencyMs, 400, reason: 'clamped');
    expect(s.keyWidth, 36, reason: 'clamped');
  });
}
