import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// Which palette the app uses. Dark is the original Melodia look.
enum AppThemeMode {
  dark('Dark', 'The original deep navy'),
  midnight('Midnight', 'True black, kind to OLED screens'),
  light('Light', 'For bright rooms');

  const AppThemeMode(this.label, this.description);

  final String label;
  final String description;

  static AppThemeMode byName(String? name) =>
      values.firstWhere((m) => m.name == name, orElse: () => AppThemeMode.dark);
}

/// Melodia's colours. Every pairing used for text is checked against WCAG AA
/// in test/unit/theme_contrast_test.dart.
@immutable
class MelodiaColors extends ThemeExtension<MelodiaColors> {
  const MelodiaColors({
    required this.brightness,
    required this.bg,
    required this.card,
    required this.elevated,
    required this.outline,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.onPrimary,
    required this.primaryText,
    required this.accent,
    required this.onAccent,
    required this.accentText,
    required this.danger,
    required this.success,
    required this.warning,
  });

  final Brightness brightness;

  /// Page background, card surface and raised surface (chips, inputs).
  final Color bg, card, elevated;

  /// Hairlines and unselected borders.
  final Color outline;

  /// Body text, secondary text, and the faintest text that still passes AA.
  final Color text, textSecondary, textMuted;

  /// Brand violet as a fill, and the text/icon colour that goes on it.
  final Color primary, onPrimary;

  /// Brand violet tuned to be readable as text or icons on [bg] and [card].
  final Color primaryText;

  /// Coral accent as a fill, what goes on it, and its readable-text variant.
  final Color accent, onAccent, accentText;

  final Color danger, success, warning;

  bool get isDark => brightness == Brightness.dark;

  static const dark = MelodiaColors(
    brightness: Brightness.dark,
    bg: Color(0xFF1A1A2E),
    card: Color(0xFF16213E),
    elevated: Color(0xFF0F3460),
    outline: Color(0x29FFFFFF),
    text: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFC3C9D4),
    textMuted: Color(0xFFA3ABBA),
    primary: Color(0xFF675EFA),
    onPrimary: Color(0xFFFFFFFF),
    primaryText: Color(0xFFB4AFFF),
    accent: Color(0xFFFF6584),
    onAccent: Color(0xFF1A1A2E),
    accentText: Color(0xFFFF8FA5),
    danger: Color(0xFFFF8A8A),
    success: Color(0xFF5FD6BE),
    warning: Color(0xFFFFD93D),
  );

  static const midnight = MelodiaColors(
    brightness: Brightness.dark,
    bg: Color(0xFF000000),
    card: Color(0xFF0F0F18),
    elevated: Color(0xFF1C1C2C),
    outline: Color(0x2EFFFFFF),
    text: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFC3C9D4),
    textMuted: Color(0xFFA3ABBA),
    primary: Color(0xFF675EFA),
    onPrimary: Color(0xFFFFFFFF),
    primaryText: Color(0xFFB4AFFF),
    accent: Color(0xFFFF6584),
    onAccent: Color(0xFF000000),
    accentText: Color(0xFFFF8FA5),
    danger: Color(0xFFFF8A8A),
    success: Color(0xFF5FD6BE),
    warning: Color(0xFFFFD93D),
  );

  static const light = MelodiaColors(
    brightness: Brightness.light,
    bg: Color(0xFFF6F6FB),
    card: Color(0xFFFFFFFF),
    elevated: Color(0xFFE9E8FA),
    outline: Color(0x2915152A),
    text: Color(0xFF15152A),
    textSecondary: Color(0xFF434859),
    textMuted: Color(0xFF596072),
    primary: Color(0xFF5B52E8),
    onPrimary: Color(0xFFFFFFFF),
    primaryText: Color(0xFF4238C9),
    accent: Color(0xFFC92A5E),
    onAccent: Color(0xFFFFFFFF),
    accentText: Color(0xFFB3204F),
    danger: Color(0xFFB42323),
    success: Color(0xFF0A6B59),
    warning: Color(0xFF7A5600),
  );

  static MelodiaColors of(AppThemeMode mode) => switch (mode) {
    AppThemeMode.dark => dark,
    AppThemeMode.midnight => midnight,
    AppThemeMode.light => light,
  };

  /// One colour per pitch class, for the melody roll.
  static const List<Color> noteColors = [
    Color(0xFF8E87FF), // C
    Color(0xFFFF6584), // C#
    Color(0xFF43C6AC), // D
    Color(0xFFFFD93D), // D#
    Color(0xFFFF6B6B), // E
    Color(0xFF4ECDC4), // F
    Color(0xFFA29BFE), // F#
    Color(0xFFFF7675), // G
    Color(0xFFFDCB6E), // G#
    Color(0xFF00B894), // A
    Color(0xFFE17055), // A#
    Color(0xFF74B9FF), // B
  ];

  static Color noteColor(int pitch) => noteColors[pitch % 12];

  @override
  MelodiaColors copyWith() => this;

  @override
  MelodiaColors lerp(ThemeExtension<MelodiaColors>? other, double t) {
    if (other is! MelodiaColors) return this;
    return t < 0.5 ? this : other;
  }
}

extension MelodiaTheme on BuildContext {
  MelodiaColors get colors => Theme.of(this).extension<MelodiaColors>()!;

  TextTheme get text => Theme.of(this).textTheme;

  /// True when the system "remove animations" setting is on, or the user
  /// turned on Reduce motion in Melodia's settings (which sets the same flag
  /// through a MediaQuery override in app.dart).
  bool get reduceMotion => MediaQuery.disableAnimationsOf(this);
}

ThemeData buildTheme(AppThemeMode mode) {
  final c = MelodiaColors.of(mode);
  final base = ThemeData(
    useMaterial3: true,
    brightness: c.brightness,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: c.bg,
    colorScheme: ColorScheme(
      brightness: c.brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      secondary: c.accent,
      onSecondary: c.onAccent,
      error: c.danger,
      onError: c.isDark ? const Color(0xFF1A1A2E) : Colors.white,
      surface: c.card,
      onSurface: c.text,
      onSurfaceVariant: c.textSecondary,
      outline: c.outline,
      outlineVariant: c.outline,
      surfaceContainerHighest: c.elevated,
      surfaceContainerHigh: c.elevated,
      surfaceContainer: c.card,
      surfaceContainerLow: c.card,
      surfaceTint: Colors.transparent,
    ),
    extensions: [c],
  );

  TextStyle style(double size, FontWeight weight, Color color, {double? height}) =>
      TextStyle(
        fontFamily: 'Inter',
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: size >= 20 ? -0.3 : 0,
      );

  final textTheme = TextTheme(
    displaySmall: style(32, FontWeight.w700, c.text),
    headlineMedium: style(26, FontWeight.w700, c.text),
    headlineSmall: style(22, FontWeight.w700, c.text),
    titleLarge: style(20, FontWeight.w600, c.text),
    titleMedium: style(16, FontWeight.w600, c.text),
    titleSmall: style(14, FontWeight.w600, c.text),
    bodyLarge: style(16, FontWeight.w400, c.text, height: 1.45),
    bodyMedium: style(14, FontWeight.w400, c.textSecondary, height: 1.45),
    bodySmall: style(12.5, FontWeight.w400, c.textMuted, height: 1.4),
    labelLarge: style(14, FontWeight.w600, c.text),
    labelMedium: style(12.5, FontWeight.w600, c.textSecondary),
    labelSmall: style(11.5, FontWeight.w600, c.textMuted),
  );

  const minTarget = Size(48, 48);
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

  return base.copyWith(
    textTheme: textTheme,
    // Keep every tappable control at least 48dp, above the 44pt minimum.
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: c.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    dividerTheme: DividerThemeData(color: c.outline, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: c.textSecondary),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        disabledBackgroundColor: c.elevated,
        disabledForegroundColor: c.textMuted,
        minimumSize: minTarget,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: buttonShape,
        textStyle: textTheme.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text,
        minimumSize: minTarget,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        side: BorderSide(color: c.outline),
        shape: buttonShape,
        textStyle: textTheme.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.primaryText,
        minimumSize: minTarget,
        textStyle: textTheme.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.textSecondary,
        minimumSize: minTarget,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.primary,
      foregroundColor: c.onPrimary,
      elevation: 2,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.card,
      selectedColor: c.primary,
      disabledColor: c.card,
      side: BorderSide(color: c.outline),
      labelStyle: textTheme.labelMedium!.copyWith(color: c.text),
      secondaryLabelStyle: textTheme.labelMedium!.copyWith(color: c.onPrimary),
      checkmarkColor: c.onPrimary,
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      shape: const StadiumBorder(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      hintStyle: textTheme.bodyMedium!.copyWith(color: c.textMuted),
      labelStyle: textTheme.bodyMedium,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.primaryText, width: 2),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: c.primary,
      inactiveTrackColor: c.elevated,
      thumbColor: c.primary,
      overlayColor: c.primary.withValues(alpha: 0.2),
      trackHeight: 4,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.onPrimary : c.textMuted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.primary : c.elevated,
      ),
      trackOutlineColor: WidgetStateProperty.all(c.outline),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.card,
      indicatorColor: c.primary.withValues(alpha: c.isDark ? 0.28 : 0.16),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => textTheme.labelSmall!.copyWith(
          color: s.contains(WidgetState.selected) ? c.primaryText : c.textMuted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? c.primaryText : c.textMuted,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.card,
      indicatorColor: c.primary.withValues(alpha: c.isDark ? 0.28 : 0.16),
      selectedIconTheme: IconThemeData(color: c.primaryText),
      unselectedIconTheme: IconThemeData(color: c.textMuted),
      selectedLabelTextStyle: textTheme.labelSmall!.copyWith(color: c.primaryText),
      unselectedLabelTextStyle: textTheme.labelSmall,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.primaryText,
      unselectedLabelColor: c.textMuted,
      indicatorColor: c.primaryText,
      dividerColor: c.outline,
      labelStyle: textTheme.labelLarge,
      unselectedLabelStyle: textTheme.labelLarge,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: textTheme.titleLarge,
      contentTextStyle: textTheme.bodyMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: c.textMuted,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.elevated,
      contentTextStyle: textTheme.bodyMedium!.copyWith(color: c.text),
      actionTextColor: c.primaryText,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.textSecondary,
      textColor: c.text,
      titleTextStyle: textTheme.titleSmall!.copyWith(fontSize: 15),
      subtitleTextStyle: textTheme.bodySmall,
      minVerticalPadding: 12,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.elevated,
      surfaceTintColor: Colors.transparent,
      textStyle: textTheme.bodyMedium!.copyWith(color: c.text),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.primaryText,
      linearTrackColor: c.elevated,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.primary : c.card,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.onPrimary : c.text,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: c.outline)),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        textStyle: WidgetStatePropertyAll(textTheme.labelMedium),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
