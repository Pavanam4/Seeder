import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

enum SeederThemePreset {
  solarGold,
  festiveRuby,
  winterFrost,
  emeraldPine,
}

class AppTheme {
  // Deep Dark + Solar Yellow default palette
  static const Color background = Color(0xFF0A0A0C);
  static const Color surface = Color(0xFF141316);
  static const Color surfaceLight = Color(0xFF1F1D22);
  static const Color border = Color(0x1AFFFFFF);

  static const Color accent = Color(0xFFFBBF24); // Bright Sunlit Gold
  static const Color accentLight = Color(0xFFFDE047); // Warm Sunlit Yellow
  static const Color accentDark = Color(0xFFD97706); // Rich Amber
  static const Color accentAlpha = Color(0x33FBBF24);

  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFA1A1AA);
  static const Color textMuted = Color(0xFF71717A);

  static const Color playerBackground = Color(0xF2111014);

  static final ValueNotifier<SeederThemePreset> activePresetNotifier =
      ValueNotifier<SeederThemePreset>(SeederThemePreset.solarGold);

  static Color liveAccent(BuildContext context) =>
      Theme.of(context).colorScheme.primary;

  static ({
    String name,
    String subtitle,
    Color accent,
    Color accentLight,
    Color background,
  }) presetColors(SeederThemePreset preset) {
    switch (preset) {
      case SeederThemePreset.festiveRuby:
        return (
          name: 'Crimson Velvet',
          subtitle: 'Limited Christmas Edition • Deep Rose & Ruby',
          accent: const Color(0xFFF43F5E),
          accentLight: const Color(0xFFFB7185),
          background: const Color(0xFF0C090B),
        );
      case SeederThemePreset.winterFrost:
        return (
          name: 'Winter Frost',
          subtitle: 'Limited Christmas Edition • Ice Cyan & Dark',
          accent: const Color(0xFF38BDF8),
          accentLight: const Color(0xFF7DD3FC),
          background: const Color(0xFF080B0F),
        );
      case SeederThemePreset.emeraldPine:
        return (
          name: 'Northern Pine',
          subtitle: 'Limited Christmas Edition • Festive Emerald',
          accent: const Color(0xFF10B981),
          accentLight: const Color(0xFF34D399),
          background: const Color(0xFF080D0B),
        );
      case SeederThemePreset.solarGold:
        return (
          name: 'Solar Yellow',
          subtitle: 'Classic Seeder Obsidian & Gold',
          accent: accent,
          accentLight: accentLight,
          background: background,
        );
    }
  }

  static ThemeData get darkTheme => themeFor(activePresetNotifier.value);

  static ThemeData themeFor(SeederThemePreset preset) {
    final p = presetColors(preset);
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: p.background,
      primaryColor: p.accent,
      colorScheme: ColorScheme.dark(
        primary: p.accent,
        secondary: p.accentLight,
        surface: surface,
      ),
      textTheme: GoogleFonts.interTextTheme(
        ThemeData.dark().textTheme,
      ).apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: border, width: 1),
        ),
      ),
    );
  }
}
