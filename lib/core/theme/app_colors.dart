import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../localization/locale_provider.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// ARIGATO PLAY — OLED PITCH BLACK & CLEAN LIGHT PALETTE (SINGLE SOURCE OF TRUTH)
/// ═══════════════════════════════════════════════════════════════════════════

/// Updates system status bar & navigation bar brightness to match active theme.
void updateSystemOverlayStyle(bool isDark) {
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor:
          isDark ? AppColors.background : AppColors.lightBackground,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    ),
  );
}

/// Global reactive theme controller backed by [SharedPreferences].
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController([super.initialMode = ThemeMode.dark]);

  static const String _prefsKey = 'arigato_is_dark_mode';

  ThemeMode get themeMode => value;
  bool get isDarkMode => value == ThemeMode.dark;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedIsDark = prefs.getBool(_prefsKey);
      _applyMode(savedIsDark ?? isDarkMode, persist: false);
    } catch (_) {
      _applyMode(isDarkMode, persist: false);
    }
  }

  void setDarkMode(bool isDark) {
    _applyMode(isDark, persist: true);
  }

  void toggleTheme() {
    setDarkMode(!isDarkMode);
  }

  void _applyMode(bool isDark, {required bool persist}) {
    final nextMode = isDark ? ThemeMode.dark : ThemeMode.light;
    if (value != nextMode) {
      value = nextMode;
    }
    if (isDarkModeNotifier.value != isDark) {
      isDarkModeNotifier.value = isDark;
    }
    if (themeNotifier.value != nextMode) {
      themeNotifier.value = nextMode;
    }
    updateSystemOverlayStyle(isDark);
    if (persist) {
      _savePreference(isDark);
    }
  }

  Future<void> _savePreference(bool isDark) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, isDark);
    } catch (_) {
      // Ignore persistence failures on constrained platforms.
    }
  }
}

/// Canonical app theme controller instance.
final ThemeController themeController = ThemeController();

/// Legacy global theme state notifiers kept synchronized with [themeController].
final ValueNotifier<bool> isDarkModeNotifier = ValueNotifier<bool>(true);
final ValueNotifier<ThemeMode> themeNotifier =
    ValueNotifier<ThemeMode>(ThemeMode.dark);

void toggleThemeMode() => themeController.toggleTheme();

void setDarkMode(bool isDark) => themeController.setDarkMode(isDark);

/// Canonical OLED Pitch Black & Clean Light color tokens.
/// Each core palette value is defined ONCE here; all screens, widgets, and
/// themes reference these constants.
abstract final class AppColors {
  // ── Core OLED Pitch Black Palette (defined once) ─────────────────────────
  /// Background (scaffold): 0xFF000000
  static const Color background = Color(0xFF000000);
  static const Color darkBg = background;

  /// Surface / cards: 0xFF141418
  static const Color surface = Color(0xFF141418);
  static const Color darkCard = surface;

  /// Elevated surfaces (search field, filter chips, bottom sheets, dialogs): 0xFF1A1A1F
  static const Color elevatedSurface = Color(0xFF1A1A1F);
  static const Color elevated = elevatedSurface;

  /// Canonical UI state accent Burgundy: 0xFF910029 (replaces former #E50914)
  static const Color accentRed = Color(0xFF910029);

  /// Navigation capsule selected red pill: 0xFF910029
  static const Color navPillRed = Color(0xFF910029);

  /// Additional shades for buttons, borders, and gradients:
  /// Light shade (Glow / Border): 0xFFB80036
  static const Color accentLight = Color(0xFFB80036);
  static const Color accentGlow = Color(0xFFB80036);

  /// Dark gradient shade: 0xFF5E001A
  static const Color accentDark = Color(0xFF5E001A);

  /// Subtle gradient mid shade: 0xFF6B001E
  static const Color accentMidDark = Color(0xFF6B001E);

  /// Navigation bar / rail / app bar inner-edge 1px divider: subtle 6% white
  static const Color navDivider = Color(0x0FFFFFFF);

  /// Shimmer / skeleton highlight & track surface: 0xFF23232B
  static const Color shimmerHighlight = Color(0xFF23232B);

  /// Subtle 1px border (white at 6% opacity)
  static const Color border = Color(0x0FFFFFFF);

  /// Subtle white splash overlay (8% opacity)
  static const Color splashOverlay = Color.fromRGBO(255, 255, 255, 0.08);

  /// Subtle white highlight overlay (10% opacity)
  static const Color highlightOverlay = Color.fromRGBO(255, 255, 255, 0.10);

  /// Text primary: 0xFFFFFFFF
  static const Color textPrimary = Color(0xFFFFFFFF);

  /// Text secondary: 0xFF8E8E93
  static const Color textSecondary = Color(0xFF8E8E93);

  /// Text subtitle / secondary metadata (Crunchyroll): 0xFFA0A0A0
  static const Color textSubtitle = Color(0xFFA0A0A0);

  /// Brand accent color (burgundy/red — kept unchanged): 0xFF910029
  static const Color accent = Color(0xFF910029);

  // ── Semantic / Status Accents (non-blue) ─────────────────────────────────
  static const Color softAccent = Color(0xFFFF4D79);
  static const Color ratingStar = Color(0xFFFFB800);
  static const Color success = Color(0xFF00C853);
  static const Color danger = Color(0xFFFF4D6D);
  static const Color error = Color(0xFFFF3B30);
  static const Color warning = Color(0xFFFFB300);
  static const Color scrim = Color(0x8C000000);

  // ── Semantic Aliases (referencing core constants above) ──────────────────
  static const Color navBar = background;
  static const Color appBar = background;
  static const Color surfaceVariant = elevatedSurface;
  static const Color shimmerBase = elevatedSurface;
  static const Color secondaryBtn = elevatedSurface;
  static const Color buttonBorder = border;
  static const Color divider = border;
  static const Color burgundy = accent;
  static const Color primary = accent;
  static const Color primaryLight = accentLight;
  static const Color primaryDark = accentDark;
  static const Color accentBtn = accent;
  static const Color text = textPrimary;
  static const Color aliceBlue = textPrimary;
  static const Color buttonText = textPrimary;
  static const Color textMuted = textSecondary;

  // ── Core Light Mode Palette ──────────────────────────────────────────────
  static const Color lightBackground = Color(0xFFF8F9FA);
  static const Color lightBg = lightBackground;
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightCard = lightSurface;
  static const Color lightElevatedSurface = Color(0xFFECEEF2);
  static const Color lightBorder = Color(0xFFE2E2E8);
  static const Color lightTextPrimary = Color(0xFF111115);
  static const Color lightTextSecondary = Color(0xFF6E6E73);
  static const Color lightShimmerHighlight = Color(0xFFE2E4E9);

  // ── Dynamic Palette Getters ──────────────────────────────────────────────
  static Color get bg =>
      themeController.isDarkMode ? background : lightBackground;
  static Color get card =>
      themeController.isDarkMode ? surface : lightSurface;
  static Color get secondarySurface =>
      themeController.isDarkMode ? elevatedSurface : lightElevatedSurface;
  static Color get primaryText =>
      themeController.isDarkMode ? textPrimary : lightTextPrimary;
  static Color get secondaryText =>
      themeController.isDarkMode ? textSecondary : lightTextSecondary;
  static Color get softAccentText =>
      themeController.isDarkMode ? softAccent : accent;

  static AppPalette get current => AppPalette(themeController.isDarkMode);
  static AppPalette of([BuildContext? context]) {
    if (context != null) {
      return AppPalette(Theme.of(context).brightness == Brightness.dark);
    }
    return AppPalette(themeController.isDarkMode);
  }
}

/// Palette helper derived from [Theme.of(context)] or [themeController].
/// Maps all surfaces and text colors to either OLED Dark or Clean Light constants.
class AppPalette {
  const AppPalette(this.isDark);

  final bool isDark;

  Color get bg => isDark ? AppColors.background : AppColors.lightBackground;
  Color get card => isDark ? AppColors.surface : AppColors.lightSurface;
  Color get appBar => isDark ? AppColors.appBar : AppColors.lightSurface;
  Color get surface =>
      isDark ? AppColors.elevatedSurface : AppColors.lightElevatedSurface;
  Color get elevatedSurface =>
      isDark ? AppColors.elevatedSurface : AppColors.lightElevatedSurface;
  Color get secondarySurface =>
      isDark ? AppColors.elevatedSurface : AppColors.lightElevatedSurface;
  Color get primaryText =>
      isDark ? AppColors.textPrimary : AppColors.lightTextPrimary;
  Color get secondaryText =>
      isDark ? AppColors.textSecondary : AppColors.lightTextSecondary;
  Color get subtitleText =>
      isDark ? AppColors.textSubtitle : AppColors.lightTextSecondary;
  Color get border => isDark ? AppColors.border : AppColors.lightBorder;
  Color get navDivider =>
      isDark ? AppColors.navDivider : AppColors.lightBorder;
  Color get shimmerBase =>
      isDark ? AppColors.shimmerBase : AppColors.lightElevatedSurface;
  Color get shimmerHighlight =>
      isDark ? AppColors.shimmerHighlight : AppColors.lightShimmerHighlight;
  Color get accent => AppColors.accent;
  Color get softAccentText =>
      isDark ? AppColors.softAccent : AppColors.accent;

  Color get headerOverlay => bg.withValues(alpha: 0.92);
}
