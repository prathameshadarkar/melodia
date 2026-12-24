import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/core/theme/app_theme.dart';

double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// WCAG 2.x contrast ratio.
double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  for (final mode in AppThemeMode.values) {
    final c = MelodiaColors.of(mode);

    group('${mode.label} theme meets WCAG AA', () {
      // 4.5:1 for normal text.
      final textPairs = <String, (Color, Color)>{
        'text on bg': (c.text, c.bg),
        'text on card': (c.text, c.card),
        'text on elevated': (c.text, c.elevated),
        'secondary text on bg': (c.textSecondary, c.bg),
        'secondary text on card': (c.textSecondary, c.card),
        'secondary text on elevated': (c.textSecondary, c.elevated),
        'muted text on bg': (c.textMuted, c.bg),
        'muted text on card': (c.textMuted, c.card),
        'muted text on elevated': (c.textMuted, c.elevated),
        'violet text on bg': (c.primaryText, c.bg),
        'violet text on card': (c.primaryText, c.card),
        'violet text on elevated': (c.primaryText, c.elevated),
        'coral text on bg': (c.accentText, c.bg),
        'coral text on card': (c.accentText, c.card),
        'coral text on elevated': (c.accentText, c.elevated),
        'label on violet button': (c.onPrimary, c.primary),
        'label on coral button': (c.onAccent, c.accent),
        'danger text on card': (c.danger, c.card),
        'success text on card': (c.success, c.card),
        'warning text on card': (c.warning, c.card),
        'danger text on elevated': (c.danger, c.elevated),
        'success text on elevated': (c.success, c.elevated),
        'warning text on elevated': (c.warning, c.elevated),
        'text in the recessed well': (c.text, c.inset),
        'muted text in the recessed well': (c.textMuted, c.inset),
      };
      textPairs.forEach((name, pair) {
        test('$name ≥ 4.5:1', () {
          expect(contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
        });
      });

      // 3:1 for meaningful graphics such as icons and focus rings.
      test('violet fill against the page ≥ 3:1', () {
        expect(contrast(c.primary, c.bg), greaterThanOrEqualTo(3));
      });

      // A mark with no label on it has to show on whatever it sits on.
      for (final (name, surface) in [
        ('the page', c.bg),
        ('a card', c.card),
        ('a raised surface', c.elevated),
        ('the recessed well', c.inset),
      ]) {
        test('violet mark against $name ≥ 3:1', () {
          expect(contrast(c.primaryMark, surface), greaterThanOrEqualTo(3));
        });
      }
    });
  }

  group('note colours show on the surfaces notes are drawn on', () {
    for (final mode in AppThemeMode.values) {
      final c = MelodiaColors.of(mode);
      test('${mode.label}: every pitch ≥ 3:1 against the well and a card', () {
        for (var pitch = 60; pitch < 72; pitch++) {
          expect(contrast(c.note(pitch), c.inset), greaterThanOrEqualTo(3), reason: 'pitch $pitch');
          expect(contrast(c.note(pitch), c.card), greaterThanOrEqualTo(3), reason: 'pitch $pitch');
        }
      });
    }

    test('a pitch keeps its colour in every octave', () {
      final c = MelodiaColors.light;
      expect(c.note(48), c.note(60));
      expect(c.note(61), isNot(c.note(60)));
      expect(MelodiaColors.noteColorsLight, hasLength(MelodiaColors.noteColors.length));
    });
  });

  group('status and navigation bars', () {
    for (final mode in AppThemeMode.values) {
      final c = MelodiaColors.of(mode);
      test('${mode.label}: the page colour behind them, icons that show on it', () {
        final bars = systemBars(c);
        expect(bars.statusBarColor, c.bg);
        expect(bars.systemNavigationBarColor, c.bg);
        final icons = c.isDark ? Brightness.light : Brightness.dark;
        expect(bars.statusBarIconBrightness, icons);
        expect(bars.systemNavigationBarIconBrightness, icons);
        // iOS is told the bar's brightness, not the icons'.
        expect(bars.statusBarBrightness, c.brightness);
      });
    }
  });

  test('the app opens in Light until a theme is chosen', () {
    expect(AppThemeMode.standard, AppThemeMode.light);
    expect(AppThemeMode.byName(null), AppThemeMode.light);
    expect(AppThemeMode.byName('no-such-theme'), AppThemeMode.light);
    expect(AppThemeMode.byName('dark'), AppThemeMode.dark);
    expect(AppThemeMode.byName('midnight'), AppThemeMode.midnight);
  });

  test('piano key labels are readable', () {
    expect(contrast(const Color(0xFF3A3F4B), const Color(0xFFF5F5F5)), greaterThanOrEqualTo(4.5));
    // White label on a pressed (violet) key.
    expect(contrast(Colors.white, MelodiaColors.dark.primary), greaterThanOrEqualTo(4.5));
  });
}
