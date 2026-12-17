import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';
import 'app_dimens.dart';
import '../../utils/arigato_motion.dart';

/// Arigato Play — Material 3 OLED Pitch Black Theme.
abstract final class AppTheme {
  static ThemeData get dark => _buildOledDarkTheme();
  static ThemeData get darkTheme => _buildOledDarkTheme();
  static ThemeData get light => _buildLightTheme();
  static ThemeData get lightTheme => _buildLightTheme();

  static final List<String> _cyrillicFallback = <String>[
    GoogleFonts.lato().fontFamily ?? 'Lato',
    'Lato',
    GoogleFonts.montserrat().fontFamily ?? 'Montserrat',
    'Montserrat',
    'sans-serif',
  ];

  /// Үлкен Hero-баннер, бөлім тақырыптары мен AppBar атаулары үшін
  /// Crunchyroll стиліндегі Montserrat стилі (w800, letterSpacing: -0.3).
  static TextStyle heading({
    Color? color,
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double letterSpacing = -0.3,
    List<FontFeature>? fontFeatures,
  }) {
    return GoogleFonts.montserrat(
      color: color,
      fontSize: fontSize,
      fontWeight: fontWeight ?? FontWeight.w800,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: fontFeatures,
    ).copyWith(fontFamilyFallback: _cyrillicFallback);
  }

  /// Негізгі интерфейс, сипаттамалар мен мәтіндер үшін Crunchyroll Lato стилі.
  static TextStyle body({
    Color? color,
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    FontStyle? fontStyle,
    List<FontFeature>? fontFeatures,
  }) {
    return GoogleFonts.lato(
      color: color,
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: height,
      letterSpacing: letterSpacing,
      fontStyle: fontStyle,
      fontFeatures: fontFeatures,
    ).copyWith(fontFamilyFallback: _cyrillicFallback);
  }

  /// Карточка атаулары (Lato Bold, 14px, height 1.25, #FFFFFF).
  static TextStyle cardTitle({
    Color? color,
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    List<FontFeature>? fontFeatures,
  }) {
    return GoogleFonts.lato(
      color: color ?? const Color(0xFFFFFFFF),
      fontSize: fontSize ?? 14,
      fontWeight: fontWeight ?? FontWeight.w700,
      height: height ?? 1.25,
      letterSpacing: letterSpacing,
      fontFeatures: fontFeatures,
    ).copyWith(fontFamilyFallback: _cyrillicFallback);
  }

  /// Қосымша мета-ақпарат (серия саны, жанр, уақыт: Lato w500, 12px, #A0A0A0).
  static TextStyle meta({
    Color? color,
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    List<FontFeature>? fontFeatures,
  }) {
    return GoogleFonts.lato(
      color: color ?? const Color(0xFFA0A0A0),
      fontSize: fontSize ?? 12,
      fontWeight: fontWeight ?? FontWeight.w500,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: fontFeatures,
    ).copyWith(fontFamilyFallback: _cyrillicFallback);
  }

  /// Батырма және навигация жазулары (Lato Bold, letterSpacing: 0.2).
  static TextStyle button({
    Color? color,
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    List<FontFeature>? fontFeatures,
  }) {
    return GoogleFonts.lato(
      color: color ?? const Color(0xFFFFFFFF),
      fontSize: fontSize ?? 14,
      fontWeight: fontWeight ?? FontWeight.w700,
      height: height,
      letterSpacing: letterSpacing ?? 0.2,
      fontFeatures: fontFeatures,
    ).copyWith(fontFamilyFallback: _cyrillicFallback);
  }

  static ThemeData _buildOledDarkTheme() {
    final latoBase = GoogleFonts.latoTextTheme(ThemeData.dark().textTheme);
    final montserratBase =
        GoogleFonts.montserratTextTheme(ThemeData.dark().textTheme);

    TextStyle? withMontserratHeading(TextStyle? style) => style?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
          fontFamilyFallback: _cyrillicFallback,
        );

    final baseText = latoBase.copyWith(
      displayLarge: withMontserratHeading(montserratBase.displayLarge),
      displayMedium: withMontserratHeading(montserratBase.displayMedium),
      displaySmall: withMontserratHeading(montserratBase.displaySmall),
      headlineLarge: withMontserratHeading(montserratBase.headlineLarge),
      headlineMedium: withMontserratHeading(montserratBase.headlineMedium),
      headlineSmall: withMontserratHeading(montserratBase.headlineSmall),
      titleLarge: latoBase.titleLarge?.copyWith(
        fontFamilyFallback: _cyrillicFallback,
      ),
      titleMedium: latoBase.titleMedium?.copyWith(
        fontFamilyFallback: _cyrillicFallback,
      ),
      titleSmall: latoBase.titleSmall?.copyWith(
        fontFamilyFallback: _cyrillicFallback,
      ),
      labelLarge: latoBase.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        fontFamilyFallback: _cyrillicFallback,
      ),
    );

    const colorScheme = ColorScheme.dark(
      brightness: Brightness.dark,
      primary: AppColors.accent,
      onPrimary: AppColors.textPrimary,
      secondary: AppColors.accent,
      onSecondary: AppColors.textPrimary,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      onSurfaceVariant: AppColors.textSecondary,
      surfaceDim: AppColors.background,
      surfaceBright: AppColors.shimmerHighlight,
      surfaceContainerLowest: AppColors.background,
      surfaceContainerLow: AppColors.surface,
      surfaceContainer: AppColors.surface,
      surfaceContainerHigh: AppColors.elevatedSurface,
      surfaceContainerHighest: AppColors.elevatedSurface,
      outline: AppColors.border,
      outlineVariant: AppColors.navDivider,
      surfaceTint: Colors.transparent,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ArigatoPageTransitionsBuilder(),
          TargetPlatform.iOS: ArigatoPageTransitionsBuilder(),
          TargetPlatform.windows: ArigatoPageTransitionsBuilder(),
          TargetPlatform.macOS: ArigatoPageTransitionsBuilder(),
          TargetPlatform.linux: ArigatoPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: AppColors.darkBg,
      canvasColor: AppColors.darkBg,
      cardColor: AppColors.darkCard,
      dividerColor: AppColors.border,
      splashColor: AppColors.splashOverlay,
      highlightColor: AppColors.highlightOverlay,
      hoverColor: AppColors.splashOverlay,
      colorScheme: colorScheme,
      textTheme: baseText.apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.appBar,
        foregroundColor: AppColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTheme.heading(
          color: AppColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        iconTheme: const IconThemeData(color: AppColors.textPrimary),
      ),
      cardTheme: const CardThemeData(
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppDimens.cardRadius,
          side: BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: AppColors.navBar,
        elevation: 0,
        selectedItemColor: AppColors.accent,
        unselectedItemColor: AppColors.textSecondary,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle: GoogleFonts.lato(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
        unselectedLabelStyle: GoogleFonts.lato(
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.navBar,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        indicatorColor: AppColors.accent.withValues(alpha: 0.16),
        elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: AppColors.accent);
          }
          return const IconThemeData(color: AppColors.textSecondary);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return GoogleFonts.lato(
              color: AppColors.accent,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            );
          }
          return GoogleFonts.lato(
            color: AppColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.navBar,
        indicatorColor: AppColors.accent.withValues(alpha: 0.16),
        elevation: 0,
        selectedIconTheme: const IconThemeData(color: AppColors.accent),
        unselectedIconTheme: const IconThemeData(color: AppColors.textSecondary),
        selectedLabelTextStyle: GoogleFonts.lato(
          color: AppColors.accent,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
        unselectedLabelTextStyle: GoogleFonts.lato(
          color: AppColors.textSecondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.elevatedSurface,
        hintStyle: GoogleFonts.lato(
          color: AppColors.textSecondary,
          fontSize: 14,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: const OutlineInputBorder(
          borderRadius: AppDimens.buttonRadius,
          borderSide: BorderSide(color: AppColors.border, width: 1),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: AppDimens.buttonRadius,
          borderSide: BorderSide(color: AppColors.border, width: 1),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: AppDimens.buttonRadius,
          borderSide: BorderSide(color: AppColors.accent, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.elevatedSurface,
        selectedColor: AppColors.accent,
        disabledColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        pressElevation: 0,
        side: const BorderSide(color: AppColors.border, width: 1),
        shape: const RoundedRectangleBorder(
          borderRadius: AppDimens.chipRadius,
        ),
        labelStyle: GoogleFonts.lato(
          color: AppColors.textPrimary,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: GoogleFonts.lato(
          color: AppColors.textPrimary,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.elevatedSurface,
        modalBackgroundColor: AppColors.elevatedSurface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          side: BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.elevatedSurface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.border, width: 1),
        ),
        titleTextStyle: AppTheme.heading(
          color: AppColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        contentTextStyle: GoogleFonts.lato(
          color: AppColors.textSecondary,
          fontSize: 14,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.navDivider,
        thickness: 1,
        space: 1,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.elevatedSurface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.border, width: 1),
        ),
        textStyle: GoogleFonts.lato(
          color: AppColors.textPrimary,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.elevatedSurface,
        contentTextStyle: GoogleFonts.lato(
          color: AppColors.textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.border, width: 1),
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: AppColors.elevatedSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border, width: 1),
        ),
        textStyle: GoogleFonts.lato(
          color: AppColors.textPrimary,
          fontSize: 12,
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.accent,
        linearTrackColor: AppColors.shimmerHighlight,
        circularTrackColor: AppColors.shimmerHighlight,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: AppColors.accent,
        inactiveTrackColor: AppColors.shimmerHighlight,
        thumbColor: AppColors.accent,
        overlayColor: AppColors.accent.withValues(alpha: 0.2),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.textPrimary;
          }
          return AppColors.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.accent;
          }
          return AppColors.shimmerHighlight;
        }),
      ),
    );
  }

  static ThemeData _buildLightTheme() {
    final latoBase = GoogleFonts.latoTextTheme(ThemeData.light().textTheme);
    final montserratBase =
        GoogleFonts.montserratTextTheme(ThemeData.light().textTheme);

    TextStyle? withMontserratHeading(TextStyle? style) => style?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
          fontFamilyFallback: _cyrillicFallback,
        );

    final baseText = latoBase.copyWith(
      displayLarge: withMontserratHeading(montserratBase.displayLarge),
      displayMedium: withMontserratHeading(montserratBase.displayMedium),
      displaySmall: withMontserratHeading(montserratBase.displaySmall),
      headlineLarge: withMontserratHeading(montserratBase.headlineLarge),
      headlineMedium: withMontserratHeading(montserratBase.headlineMedium),
      headlineSmall: withMontserratHeading(montserratBase.headlineSmall),
      titleLarge: latoBase.titleLarge?.copyWith(
        fontFamilyFallback: _cyrillicFallback,
      ),
      titleMedium: latoBase.titleMedium?.copyWith(
        fontFamilyFallback: _cyrillicFallback,
      ),
      titleSmall: latoBase.titleSmall?.copyWith(
        fontFamilyFallback: _cyrillicFallback,
      ),
      labelLarge: latoBase.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        fontFamilyFallback: _cyrillicFallback,
      ),
    );

    const colorScheme = ColorScheme.light(
      brightness: Brightness.light,
      primary: AppColors.accent,
      onPrimary: Colors.white,
      secondary: AppColors.accent,
      onSecondary: Colors.white,
      surface: AppColors.lightSurface,
      onSurface: AppColors.lightTextPrimary,
      onSurfaceVariant: AppColors.lightTextSecondary,
      surfaceDim: AppColors.lightElevatedSurface,
      surfaceBright: AppColors.lightBackground,
      surfaceContainerLowest: AppColors.lightBackground,
      surfaceContainerLow: AppColors.lightSurface,
      surfaceContainer: AppColors.lightSurface,
      surfaceContainerHigh: AppColors.lightElevatedSurface,
      surfaceContainerHighest: AppColors.lightElevatedSurface,
      outline: AppColors.lightBorder,
      outlineVariant: AppColors.lightBorder,
      error: AppColors.error,
      onError: Colors.white,
      surfaceTint: Colors.transparent,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ArigatoPageTransitionsBuilder(),
          TargetPlatform.iOS: ArigatoPageTransitionsBuilder(),
          TargetPlatform.windows: ArigatoPageTransitionsBuilder(),
          TargetPlatform.macOS: ArigatoPageTransitionsBuilder(),
          TargetPlatform.linux: ArigatoPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: AppColors.lightBg,
      canvasColor: AppColors.lightBg,
      cardColor: AppColors.lightCard,
      dividerColor: AppColors.lightBorder,
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: AppColors.lightCard,
        selectedItemColor: AppColors.accent,
        unselectedItemColor: AppColors.lightTextSecondary,
        elevation: 8,
        type: BottomNavigationBarType.fixed,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.lightCard,
        indicatorColor: AppColors.accent.withValues(alpha: 0.12),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: AppColors.accent);
          }
          return const IconThemeData(color: AppColors.lightTextSecondary);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return baseText.labelSmall?.copyWith(
            color: states.contains(WidgetState.selected)
                ? AppColors.accent
                : AppColors.lightTextSecondary,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          );
        }),
      ),
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: AppColors.lightBg,
        selectedIconTheme: IconThemeData(color: AppColors.accent),
        unselectedIconTheme: IconThemeData(color: AppColors.lightTextSecondary),
        selectedLabelTextStyle: TextStyle(
          color: AppColors.lightTextPrimary,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: AppColors.lightTextSecondary,
          fontWeight: FontWeight.w500,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.lightCard,
        surfaceTintColor: Colors.transparent,
        textStyle: baseText.bodyMedium?.copyWith(
          color: AppColors.lightTextPrimary,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.lightBorder, width: 1),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: AppColors.lightTextPrimary,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: baseText.labelSmall?.copyWith(
          color: Colors.white,
        ),
      ),
      colorScheme: colorScheme,
      textTheme: baseText.apply(
        bodyColor: AppColors.lightTextPrimary,
        displayColor: AppColors.lightTextPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.lightBackground,
        foregroundColor: AppColors.lightTextPrimary,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTheme.heading(
          color: AppColors.lightTextPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        iconTheme: const IconThemeData(color: AppColors.lightTextPrimary),
      ),
      cardTheme: const CardThemeData(
        color: AppColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppDimens.cardRadius,
          side: BorderSide(color: AppColors.lightBorder, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.lightSurface,
        hintStyle: GoogleFonts.lato(
          color: AppColors.lightTextSecondary,
          fontSize: 14,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: const OutlineInputBorder(
          borderRadius: AppDimens.buttonRadius,
          borderSide: BorderSide(color: AppColors.lightBorder, width: 1),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: AppDimens.buttonRadius,
          borderSide: BorderSide(color: AppColors.lightBorder, width: 1),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: AppDimens.buttonRadius,
          borderSide: BorderSide(color: AppColors.accent, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.lightElevatedSurface,
        selectedColor: AppColors.accent,
        disabledColor: AppColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        pressElevation: 0,
        side: const BorderSide(color: AppColors.lightBorder, width: 1),
        shape: const RoundedRectangleBorder(
          borderRadius: AppDimens.chipRadius,
        ),
        labelStyle: GoogleFonts.lato(
          color: AppColors.lightTextPrimary,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: GoogleFonts.lato(
          color: Colors.white,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.lightBackground,
        modalBackgroundColor: AppColors.lightBackground,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          side: BorderSide(color: AppColors.lightBorder, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.lightBackground,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.lightBorder, width: 1),
        ),
        titleTextStyle: AppTheme.heading(
          color: AppColors.lightTextPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        contentTextStyle: GoogleFonts.lato(
          color: AppColors.lightTextSecondary,
          fontSize: 14,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.lightBorder,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.lightSurface,
        contentTextStyle: GoogleFonts.lato(
          color: AppColors.lightTextPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.lightBorder, width: 1),
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.accent,
        linearTrackColor: AppColors.lightShimmerHighlight,
        circularTrackColor: AppColors.lightShimmerHighlight,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return AppColors.lightTextSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.accent;
          }
          return AppColors.lightElevatedSurface;
        }),
      ),
    );
  }
}
