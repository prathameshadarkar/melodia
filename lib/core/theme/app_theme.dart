import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Melodia's look, in one place.
//
// The idea is "programme and instrument". Everything you read is set like a
// concert programme: titles in a serif (DM Serif Display), as a printed score
// sets the name of a piece, with tempo markings in its italic; supporting
// text in Inter; lists as quiet rows rather than stacks of boxes. Everything
// you play looks like the instrument: ivory keys, ebony sharps, and a strip
// of red felt where the keys meet the case. The night-blue, violet and coral
// of the original app stay.

/// Which palette the app uses. Dark is the original Melodia look.
enum AppThemeMode {
  light('Light', 'Bright and clear'),
  dark('Dark', 'Dusky indigo, easy on the eyes'),
  midnight('Midnight', 'True black, kind to OLED screens');

  const AppThemeMode(this.label, this.description);

  final String label;
  final String description;

  /// What the app opens in until the user picks a theme. A choice is only
  /// stored once it is made, so this is also what an install that has never
  /// been to Settings shows. The launch screens are this theme's page
  /// colour (colors.xml on Android, LaunchScreen.storyboard on iOS).
  static const AppThemeMode standard = AppThemeMode.light;

  static AppThemeMode byName(String? name) =>
      values.firstWhere((m) => m.name == name, orElse: () => standard);
}

/// The serif used for titles.
const String kSerif = 'DMSerifDisplay';

/// Melodia's colours. Every pairing used for text is checked against WCAG AA
/// in test/unit/theme_contrast_test.dart.
@immutable
class MelodiaColors extends ThemeExtension<MelodiaColors> {
  const MelodiaColors({
    required this.brightness,
    required this.bg,
    required this.card,
    required this.elevated,
    required this.inset,
    required this.outline,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.onPrimary,
    required this.primaryText,
    required this.primaryMark,
    required this.accent,
    required this.onAccent,
    required this.accentText,
    required this.danger,
    required this.success,
    required this.warning,
  });

  final Brightness brightness;

  /// Page background, grouped-content surface, and raised surface (chips,
  /// menus, inputs).
  final Color bg, card, elevated;

  /// A recessed well: the melody roll and the note editor sit in it.
  final Color inset;

  /// Hairlines and unselected borders.
  final Color outline;

  /// Body text, secondary text, and the faintest text that still passes AA.
  final Color text, textSecondary, textMuted;

  /// Brand violet as a fill, and the text/icon colour that goes on it.
  final Color primary, onPrimary;

  /// Brand violet tuned to be readable as text or icons on [bg] and [card].
  final Color primaryText;

  /// Brand violet for a mark that carries meaning with no label on it: the
  /// played part of a seek bar, a bar in a chart, the edge of a done-day
  /// disc. Stands 3:1 off [bg], [card] and [elevated].
  final Color primaryMark;

  /// Coral accent as a fill, what goes on it, and its readable-text variant.
  final Color accent, onAccent, accentText;

  final Color danger, success, warning;

  bool get isDark => brightness == Brightness.dark;

  /// Piano key colours. The same in every theme: they belong to the
  /// instrument, not the interface.
  static const ivory = Color(0xFFF4EFE5);
  static const ivoryShade = Color(0xFFD9D2C4);
  static const ebony = Color(0xFF17171C);
  static const keyInk = Color(0xFF45413A);

  /// The red felt strip along the back of the keys.
  static const felt = Color(0xFFB8324F);

  /// Ink for labels on the coral and error fills of the dark themes. It was
  /// the original page colour; the page is lighter now, the ink is not.
  static const _ink = Color(0xFF1A1A2E);

  /// A dusky indigo. Its surfaces are as light as they can be with the
  /// brand violet still standing 3:1 off the page, and the softer text
  /// colours are lifted to match, so they stay readable on the raised
  /// surface too.
  static const dark = MelodiaColors(
    brightness: Brightness.dark,
    bg: Color(0xFF292A47),
    card: Color(0xFF34355A),
    elevated: Color(0xFF42446F),
    inset: Color(0xFF1F2038),
    outline: Color(0x29FFFFFF),
    text: Color(0xFFF6F4FF),
    textSecondary: Color(0xFFCFD3DF),
    textMuted: Color(0xFFB3B9CA),
    primary: Color(0xFF675EFA),
    onPrimary: Color(0xFFFFFFFF),
    primaryText: Color(0xFFBDB9FF),
    primaryMark: Color(0xFF958DFF),
    accent: Color(0xFFFF6584),
    onAccent: _ink,
    accentText: Color(0xFFFF9DB0),
    danger: Color(0xFFFFA0A0),
    success: Color(0xFF5FD6BE),
    warning: Color(0xFFFFD166),
  );

  static const midnight = MelodiaColors(
    brightness: Brightness.dark,
    bg: Color(0xFF000000),
    card: Color(0xFF111119),
    elevated: Color(0xFF1E1E30),
    inset: Color(0xFF09090F),
    outline: Color(0x2EFFFFFF),
    text: Color(0xFFF6F4FF),
    textSecondary: Color(0xFFC6CAD8),
    textMuted: Color(0xFFA6ACBE),
    primary: Color(0xFF675EFA),
    onPrimary: Color(0xFFFFFFFF),
    primaryText: Color(0xFFB7B2FF),
    primaryMark: Color(0xFF675EFA),
    accent: Color(0xFFFF6584),
    onAccent: Color(0xFF000000),
    accentText: Color(0xFFFF8FA5),
    danger: Color(0xFFFF8A8A),
    success: Color(0xFF5FD6BE),
    warning: Color(0xFFFFD166),
  );

  /// What the app opens in. Its page colour is also the launch screens'
  /// (colors.xml on Android, LaunchScreen.storyboard on iOS): change them
  /// together.
  static const light = MelodiaColors(
    brightness: Brightness.light,
    bg: Color(0xFFF7F6FB),
    card: Color(0xFFFFFFFF),
    elevated: Color(0xFFECEAF8),
    inset: Color(0xFFE6E4F3),
    outline: Color(0x2915152A),
    text: Color(0xFF15152A),
    textSecondary: Color(0xFF434859),
    textMuted: Color(0xFF596072),
    primary: Color(0xFF5B52E8),
    onPrimary: Color(0xFFFFFFFF),
    primaryText: Color(0xFF4238C9),
    primaryMark: Color(0xFF5B52E8),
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

  /// One colour per pitch class, for notes in the melody roll and editor.
  /// A single sweep around the wheel from violet (C), so neighbouring
  /// pitches look related and a melody reads as a ribbon, not confetti.
  /// These are the dark themes' set; [noteColorsLight] is the same sweep,
  /// deeper, for a light page. Use [note] to get the right one.
  static const List<Color> noteColors = [
    Color(0xFF8F87FF), // C
    Color(0xFFB07CFF), // C#
    Color(0xFFD877F0), // D
    Color(0xFFF772C4), // D#
    Color(0xFFFF7A98), // E
    Color(0xFFFF9272), // F
    Color(0xFFF7B955), // F#
    Color(0xFFC9D45C), // G
    Color(0xFF7FD98A), // G#
    Color(0xFF52D3C2), // A
    Color(0xFF5BBEF0), // A#
    Color(0xFF739BFF), // B
  ];

  static const List<Color> noteColorsLight = [
    Color(0xFF766CFB), // C
    Color(0xFF9B5CFB), // C#
    Color(0xFFC542E5), // D
    Color(0xFFE2289A), // D#
    Color(0xFFE5325A), // E
    Color(0xFFDD4A1C), // F
    Color(0xFFB0720D), // F#
    Color(0xFF7C8526), // G
    Color(0xFF2E913A), // G#
    Color(0xFF278D80), // A
    Color(0xFF1687BF), // A#
    Color(0xFF4277FA), // B
  ];

  /// The colour of a note of [pitch], for this theme.
  Color note(int pitch) => (isDark ? noteColors : noteColorsLight)[pitch % 12];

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

  /// Serif for the name of a piece or a screen, at any size.
  TextStyle serif(double size, {Color? color}) => TextStyle(
    fontFamily: kSerif,
    fontSize: size,
    height: 1.15,
    letterSpacing: size >= 24 ? -0.2 : 0,
    color: color ?? colors.text,
  );

  /// Italic serif, for tempo markings and similar "written on the score"
  /// details ("Andante").
  TextStyle marking({double size = 15, Color? color}) => TextStyle(
    fontFamily: kSerif,
    fontStyle: FontStyle.italic,
    fontSize: size,
    height: 1.2,
    color: color ?? colors.textSecondary,
  );

  /// Figures that don't jiggle as they change: timers, tempo, counters.
  TextStyle numeral(double size, {FontWeight weight = FontWeight.w600, Color? color}) => TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    fontWeight: weight,
    height: 1.1,
    color: color ?? colors.text,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// Shows the next page at once, for people who asked for reduced motion.
class _InstantTransitions extends PageTransitionsBuilder {
  const _InstantTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// How the status bar and the navigation bar should look over a page in
/// these colours: the page's own colour behind them (where the system lets
/// an app choose), and icons dark on a light page, light on a dark one.
/// Set for the whole app, because the tab pages have no app bar to do it.
SystemUiOverlayStyle systemBars(MelodiaColors c) {
  final icons = c.isDark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: c.bg,
    statusBarIconBrightness: icons,
    // iOS names the bar's own brightness, not its icons'.
    statusBarBrightness: c.brightness,
    systemNavigationBarColor: c.bg,
    systemNavigationBarDividerColor: c.bg,
    systemNavigationBarIconBrightness: icons,
  );
}

ThemeData buildTheme(AppThemeMode mode, {bool reduceMotion = false}) {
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
      onError: c.isDark ? MelodiaColors._ink : Colors.white,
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

  TextStyle sans(double size, FontWeight weight, Color color, {double? height}) => TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: size <= 12.5 ? 0.1 : 0,
  );

  TextStyle serif(double size) => TextStyle(
    fontFamily: kSerif,
    fontSize: size,
    fontWeight: FontWeight.w400,
    color: c.text,
    height: 1.15,
    letterSpacing: size >= 24 ? -0.2 : 0,
  );

  // A 1.2 scale from 12.5 up. Serif from titleLarge upward: screen titles and
  // the names of pieces. Everything smaller is Inter.
  final textTheme = TextTheme(
    displaySmall: serif(36),
    headlineMedium: serif(30),
    headlineSmall: serif(25),
    titleLarge: serif(21),
    titleMedium: sans(16, FontWeight.w600, c.text, height: 1.3),
    titleSmall: sans(14, FontWeight.w600, c.text, height: 1.3),
    bodyLarge: sans(16, FontWeight.w400, c.text, height: 1.5),
    bodyMedium: sans(14.5, FontWeight.w400, c.textSecondary, height: 1.5),
    bodySmall: sans(13, FontWeight.w400, c.textMuted, height: 1.45),
    labelLarge: sans(14.5, FontWeight.w600, c.text),
    labelMedium: sans(13, FontWeight.w600, c.textSecondary),
    labelSmall: sans(12, FontWeight.w500, c.textMuted),
  );

  const minTarget = Size(48, 48);
  const pill = StadiumBorder();

  return base.copyWith(
    textTheme: textTheme,
    // Keep every tappable control at least 48dp, above the 44pt minimum.
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      systemOverlayStyle: systemBars(c),
      backgroundColor: c.bg,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 4,
      titleTextStyle: textTheme.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: c.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dividerTheme: DividerThemeData(color: c.outline, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: c.textSecondary),
    // Primary actions are pills; the only circles are transport buttons.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        disabledBackgroundColor: c.elevated,
        disabledForegroundColor: c.textMuted,
        minimumSize: minTarget,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
        shape: pill,
        textStyle: textTheme.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text,
        minimumSize: minTarget,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        side: BorderSide(color: c.outline, width: 1.2),
        shape: pill,
        textStyle: textTheme.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.primaryText,
        minimumSize: minTarget,
        shape: pill,
        textStyle: textTheme.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: c.textSecondary, minimumSize: minTarget),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.primary,
      foregroundColor: c.onPrimary,
      elevation: 3,
      highlightElevation: 3,
      shape: pill,
      extendedTextStyle: textTheme.labelLarge,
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
      shape: pill,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      hintStyle: textTheme.bodyMedium!.copyWith(color: c.textMuted),
      labelStyle: textTheme.bodyMedium,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c.isDark ? Colors.transparent : c.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c.primaryText, width: 2),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: c.primaryMark,
      inactiveTrackColor: c.elevated,
      thumbColor: c.isDark ? Colors.white : c.primary,
      overlayColor: c.primary.withValues(alpha: 0.2),
      trackHeight: 5,
      // ignore: deprecated_member_use
      year2023: false,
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
      backgroundColor: c.bg,
      indicatorColor: c.primary.withValues(alpha: c.isDark ? 0.3 : 0.16),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => textTheme.labelSmall!.copyWith(
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? c.text : c.textMuted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? c.text : c.textMuted),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.bg,
      indicatorColor: c.primary.withValues(alpha: c.isDark ? 0.3 : 0.16),
      selectedIconTheme: IconThemeData(color: c.text),
      unselectedIconTheme: IconThemeData(color: c.textMuted),
      selectedLabelTextStyle: textTheme.labelSmall!.copyWith(
        color: c.text,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: textTheme.labelSmall,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.text,
      unselectedLabelColor: c.textMuted,
      indicatorColor: c.accent,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: c.outline,
      labelStyle: textTheme.labelLarge,
      unselectedLabelStyle: textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w500),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: textTheme.titleLarge,
      contentTextStyle: textTheme.bodyMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: c.textMuted,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.elevated,
      contentTextStyle: textTheme.bodyMedium!.copyWith(color: c.text),
      actionTextColor: c.primaryText,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.textSecondary,
      textColor: c.text,
      titleTextStyle: textTheme.titleSmall!.copyWith(fontSize: 15.5),
      subtitleTextStyle: textTheme.bodySmall,
      minVerticalPadding: 12,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.elevated,
      surfaceTintColor: Colors.transparent,
      textStyle: textTheme.bodyMedium!.copyWith(color: c.text),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.primaryText,
      linearTrackColor: c.elevated,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.primary : Colors.transparent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.onPrimary : c.text,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: c.outline)),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        textStyle: WidgetStatePropertyAll(textTheme.labelMedium),
      ),
    ),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: reduceMotion
          ? const {
              TargetPlatform.android: _InstantTransitions(),
              TargetPlatform.iOS: _InstantTransitions(),
            }
          : const {
              TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
              TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
            },
    ),
  );
}
