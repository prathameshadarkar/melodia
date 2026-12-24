import 'package:flutter/foundation.dart';

import '../music/instrument.dart';
import '../music/quantize.dart';
import '../theme/app_theme.dart';

enum SkillLevel {
  beginner('Beginner', 'New to the keyboard'),
  intermediate('Intermediate', 'I can play simple tunes'),
  advanced('Advanced', 'Comfortable with both hands');

  const SkillLevel(this.label, this.description);

  final String label;
  final String description;

  static SkillLevel byName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => SkillLevel.beginner);
}

/// Everything the user can configure, plus small bits of app state
/// (onboarding done, best streaks). Stored as key/value rows in the database.
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = AppThemeMode.dark,
    this.reduceMotion = false,
    this.latencyMs = 0,
    this.defaultBpm = 120,
    this.defaultInstrument = Instrument.piano,
    this.volume = 0.8,
    this.reverb = false,
    this.onboarded = false,
    this.skillLevel = SkillLevel.beginner,
    this.favouriteGenres = const [],
    this.displayName = 'You',
    this.handle = '@me',
    this.bio = '',
    this.avatarEmoji = '🎹',
    this.avatarColor = 0xFF6C63FF,
    this.reminderEnabled = false,
    this.reminderHour = 18,
    this.reminderMinute = 0,
    this.recordQuantize = QuantizeGrid.off,
    this.countIn = true,
    this.recordMetronome = true,
    this.keyWidth = 52,
    this.bestIntervalStreak = 0,
    this.bestNoteStreak = 0,
  });

  final AppThemeMode themeMode;
  final bool reduceMotion;

  /// Milliseconds taken off recorded and scored key presses, to cancel out
  /// the phone's audio output and touch delay. Set by latency calibration.
  final int latencyMs;
  final int defaultBpm;
  final Instrument defaultInstrument;
  final double volume;
  final bool reverb;
  final bool onboarded;
  final SkillLevel skillLevel;
  final List<String> favouriteGenres;
  final String displayName;
  final String handle;
  final String bio;
  final String avatarEmoji;
  final int avatarColor;
  final bool reminderEnabled;
  final int reminderHour;
  final int reminderMinute;
  final QuantizeGrid recordQuantize;
  final bool countIn;
  final bool recordMetronome;

  /// Width of a white key in logical pixels.
  final double keyWidth;
  final int bestIntervalStreak;
  final int bestNoteStreak;

  AppSettings copyWith({
    AppThemeMode? themeMode,
    bool? reduceMotion,
    int? latencyMs,
    int? defaultBpm,
    Instrument? defaultInstrument,
    double? volume,
    bool? reverb,
    bool? onboarded,
    SkillLevel? skillLevel,
    List<String>? favouriteGenres,
    String? displayName,
    String? handle,
    String? bio,
    String? avatarEmoji,
    int? avatarColor,
    bool? reminderEnabled,
    int? reminderHour,
    int? reminderMinute,
    QuantizeGrid? recordQuantize,
    bool? countIn,
    bool? recordMetronome,
    double? keyWidth,
    int? bestIntervalStreak,
    int? bestNoteStreak,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    latencyMs: latencyMs ?? this.latencyMs,
    defaultBpm: defaultBpm ?? this.defaultBpm,
    defaultInstrument: defaultInstrument ?? this.defaultInstrument,
    volume: volume ?? this.volume,
    reverb: reverb ?? this.reverb,
    onboarded: onboarded ?? this.onboarded,
    skillLevel: skillLevel ?? this.skillLevel,
    favouriteGenres: favouriteGenres ?? this.favouriteGenres,
    displayName: displayName ?? this.displayName,
    handle: handle ?? this.handle,
    bio: bio ?? this.bio,
    avatarEmoji: avatarEmoji ?? this.avatarEmoji,
    avatarColor: avatarColor ?? this.avatarColor,
    reminderEnabled: reminderEnabled ?? this.reminderEnabled,
    reminderHour: reminderHour ?? this.reminderHour,
    reminderMinute: reminderMinute ?? this.reminderMinute,
    recordQuantize: recordQuantize ?? this.recordQuantize,
    countIn: countIn ?? this.countIn,
    recordMetronome: recordMetronome ?? this.recordMetronome,
    keyWidth: keyWidth ?? this.keyWidth,
    bestIntervalStreak: bestIntervalStreak ?? this.bestIntervalStreak,
    bestNoteStreak: bestNoteStreak ?? this.bestNoteStreak,
  );

  /// The rows written to the settings table.
  Map<String, String> toMap() => {
    'themeMode': themeMode.name,
    'reduceMotion': '$reduceMotion',
    'latencyMs': '$latencyMs',
    'defaultBpm': '$defaultBpm',
    'defaultInstrument': defaultInstrument.id,
    'volume': volume.toStringAsFixed(3),
    'reverb': '$reverb',
    'onboarded': '$onboarded',
    'skillLevel': skillLevel.name,
    'favouriteGenres': favouriteGenres.join('|'),
    'displayName': displayName,
    'handle': handle,
    'bio': bio,
    'avatarEmoji': avatarEmoji,
    'avatarColor': '$avatarColor',
    'reminderEnabled': '$reminderEnabled',
    'reminderHour': '$reminderHour',
    'reminderMinute': '$reminderMinute',
    'recordQuantize': recordQuantize.name,
    'countIn': '$countIn',
    'recordMetronome': '$recordMetronome',
    'keyWidth': keyWidth.toStringAsFixed(1),
    'bestIntervalStreak': '$bestIntervalStreak',
    'bestNoteStreak': '$bestNoteStreak',
  };

  /// Builds settings from stored rows; anything missing or unreadable keeps
  /// its default.
  factory AppSettings.fromMap(Map<String, String> m) {
    const d = AppSettings();
    bool flag(String key, bool fallback) =>
        m[key] == null ? fallback : m[key] == 'true';
    int number(String key, int fallback, int min, int max) =>
        (int.tryParse(m[key] ?? '') ?? fallback).clamp(min, max);
    double real(String key, double fallback, double min, double max) =>
        (double.tryParse(m[key] ?? '') ?? fallback).clamp(min, max);
    final genres = m['favouriteGenres'];
    return AppSettings(
      themeMode: AppThemeMode.byName(m['themeMode']),
      reduceMotion: flag('reduceMotion', d.reduceMotion),
      latencyMs: number('latencyMs', d.latencyMs, 0, 400),
      defaultBpm: number('defaultBpm', d.defaultBpm, 30, 300),
      defaultInstrument: Instrument.byId(m['defaultInstrument']),
      volume: real('volume', d.volume, 0, 1),
      reverb: flag('reverb', d.reverb),
      onboarded: flag('onboarded', d.onboarded),
      skillLevel: SkillLevel.byName(m['skillLevel']),
      favouriteGenres: genres == null || genres.isEmpty ? const [] : genres.split('|'),
      displayName: m['displayName'] ?? d.displayName,
      handle: m['handle'] ?? d.handle,
      bio: m['bio'] ?? d.bio,
      avatarEmoji: m['avatarEmoji'] ?? d.avatarEmoji,
      avatarColor: int.tryParse(m['avatarColor'] ?? '') ?? d.avatarColor,
      reminderEnabled: flag('reminderEnabled', d.reminderEnabled),
      reminderHour: number('reminderHour', d.reminderHour, 0, 23),
      reminderMinute: number('reminderMinute', d.reminderMinute, 0, 59),
      recordQuantize: QuantizeGrid.byName(m['recordQuantize']),
      countIn: flag('countIn', d.countIn),
      recordMetronome: flag('recordMetronome', d.recordMetronome),
      keyWidth: real('keyWidth', d.keyWidth, 36, 96),
      bestIntervalStreak: number('bestIntervalStreak', 0, 0, 1 << 30),
      bestNoteStreak: number('bestNoteStreak', 0, 0, 1 << 30),
    );
  }
}
