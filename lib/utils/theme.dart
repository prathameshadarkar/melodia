// lib/utils/theme.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class MelodiaTheme {
  // Brand Colors
  static const Color primary = Color(0xFF6C63FF);       // Violet
  static const Color primaryDark = Color(0xFF4A42D6);
  static const Color accent = Color(0xFFFF6584);         // Coral
  static const Color surface = Color(0xFF1A1A2E);        // Deep navy
  static const Color surfaceCard = Color(0xFF16213E);
  static const Color surfaceElevated = Color(0xFF0F3460);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB0B7C3);
  static const Color textMuted = Color(0xFF6B7280);

  // Piano Colors
  static const Color whiteKey = Color(0xFFF5F5F5);
  static const Color blackKey = Color(0xFF1C1C1E);
  static const Color keyPressed = Color(0xFF6C63FF);
  static const Color keyPressedBlack = Color(0xFF4A42D6);

  // Note Colors (for visual melody roll)
  static const List<Color> noteColors = [
    Color(0xFF6C63FF), // C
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

  static ThemeData get darkTheme => ThemeData(
    brightness: Brightness.dark,
    primaryColor: primary,
    scaffoldBackgroundColor: surface,
    colorScheme: const ColorScheme.dark(
      primary: primary,
      secondary: accent,
      surface: surfaceCard,
    ),
    textTheme: GoogleFonts.interTextTheme(ThemeData.dark().textTheme).copyWith(
      displayLarge: GoogleFonts.inter(
        fontSize: 32, fontWeight: FontWeight.bold, color: textPrimary,
      ),
      displayMedium: GoogleFonts.inter(
        fontSize: 24, fontWeight: FontWeight.bold, color: textPrimary,
      ),
      titleLarge: GoogleFonts.inter(
        fontSize: 20, fontWeight: FontWeight.w600, color: textPrimary,
      ),
      titleMedium: GoogleFonts.inter(
        fontSize: 16, fontWeight: FontWeight.w500, color: textPrimary,
      ),
      bodyLarge: GoogleFonts.inter(fontSize: 16, color: textPrimary),
      bodyMedium: GoogleFonts.inter(fontSize: 14, color: textSecondary),
      labelLarge: GoogleFonts.inter(
        fontSize: 14, fontWeight: FontWeight.w600, color: textPrimary,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      elevation: 0,
      centerTitle: true,
      titleTextStyle: GoogleFonts.inter(
        fontSize: 18, fontWeight: FontWeight.w600, color: textPrimary,
      ),
      iconTheme: const IconThemeData(color: textPrimary),
    ),
    cardTheme: CardThemeData(
      color: surfaceCard,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: surfaceCard,
      selectedItemColor: primary,
      unselectedItemColor: textMuted,
      showUnselectedLabels: true,
      type: BottomNavigationBarType.fixed,
      elevation: 0,
    ),
  );
}

class AppConstants {
  static const List<String> noteNames = [
    'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'
  ];

  static const List<bool> isBlackKey = [
    false, true, false, true, false, false, true, false, true, false, true, false
  ];

  static const Map<String, double> noteFrequencies = {
    'C3': 130.81, 'C#3': 138.59, 'D3': 146.83, 'D#3': 155.56,
    'E3': 164.81, 'F3': 174.61, 'F#3': 185.00, 'G3': 196.00,
    'G#3': 207.65, 'A3': 220.00, 'A#3': 233.08, 'B3': 246.94,
    'C4': 261.63, 'C#4': 277.18, 'D4': 293.66, 'D#4': 311.13,
    'E4': 329.63, 'F4': 349.23, 'F#4': 369.99, 'G4': 392.00,
    'G#4': 415.30, 'A4': 440.00, 'A#4': 466.16, 'B4': 493.88,
    'C5': 523.25, 'C#5': 554.37, 'D5': 587.33, 'D#5': 622.25,
    'E5': 659.25, 'F5': 698.46, 'F#5': 739.99, 'G5': 783.99,
    'G#5': 830.61, 'A5': 880.00, 'A#5': 932.33, 'B5': 987.77,
  };

  static const List<String> genres = [
    'Classical', 'Jazz', 'Pop', 'Ambient', 'Electronic', 'Folk', 'Blues', 'Other'
  ];

  static const List<int> bpmPresets = [60, 80, 100, 120, 140, 160, 180];
}
