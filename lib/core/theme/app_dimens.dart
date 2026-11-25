import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../utils/platform_layout.dart';

/// Экран өлшемдері мен адаптивті (Responsive) брейкпоинттар.
/// Барлық брейкпоинттар тек осы файлда сақталады:
/// - Сотка (mobile): Android/iOS немесе width < 768
/// - Планшет (tablet): Web/ПК && 768 <= width < 1100
/// - Ноутбук / ПК (desktop): Web/ПК && width >= 1100
abstract final class Responsive {
  static const double mobileBreakpoint = 768.0;
  static const double desktopBreakpoint = 1100.0;
  static const double contentMaxWidth = 1440.0;

  static bool isMobile(BuildContext context) {
    if (PlatformLayout.isMobilePlatform ||
        !PlatformLayout.isWebOrDesktopPlatform) {
      return true;
    }
    return MediaQuery.sizeOf(context).width < mobileBreakpoint;
  }

  static bool isTablet(BuildContext context) {
    if (PlatformLayout.isMobilePlatform ||
        !PlatformLayout.isWebOrDesktopPlatform) {
      return false;
    }
    final double width = MediaQuery.sizeOf(context).width;
    return width >= mobileBreakpoint && width < desktopBreakpoint;
  }

  static bool isDesktop(BuildContext context) {
    if (PlatformLayout.isMobilePlatform ||
        !PlatformLayout.isWebOrDesktopPlatform) {
      return false;
    }
    return MediaQuery.sizeOf(context).width >= desktopBreakpoint;
  }

  /// Кең экрандарда (Планшет / ПК) екі шетінен берілетін бос орын (32-48px)
  static double horizontalPagePadding(BuildContext context) {
    if (isMobile(context)) return 20.0;
    if (isTablet(context)) return 32.0;
    return 40.0;
  }

  /// Постер торларына (GridView) арналған maxCrossAxisExtent:
  /// - Телефон (< 768): 2–3 баған
  /// - Планшет / Ноутбук / ПК (>= 768): 210.0 (автоматты 3–4, 5, 6–7 баған)
  static double gridMaxExtent(BuildContext context) {
    if (isMobile(context)) {
      return 210.0;
    }
    return 210.0;
  }

  /// Көлденең тізімдегі (Home) постер карточкасының ені:
  /// Телефонда 148 (өзгеріссіз), планшет/десктопта 190.
  static double horizontalPosterWidth(BuildContext context) =>
      isMobile(context) ? 148.0 : 190.0;

  /// Көлденең тізімдегі (Home) постер биіктігі (2:3 пропорциясы):
  /// Телефонда 214 (өзгеріссіз), планшет/десктопта 274.
  static double horizontalPosterHeight(BuildContext context) =>
      isMobile(context) ? 214.0 : 274.0;

  /// Көлденең тізім контейнерінің жалпы биіктігі:
  /// Телефонда 274 (өзгеріссіз), планшет/десктопта 340.
  static double horizontalSectionHeight(BuildContext context) =>
      isMobile(context) ? 274.0 : 340.0;

  /// "Көруді жалғастыру" карточкасының ені (16:9 формат):
  /// Телефонда 268, планшет/десктопта 310.
  static double continueWatchingWidth(BuildContext context) =>
      isMobile(context) ? 268.0 : 310.0;

  /// Hero баннер биіктігі:
  /// Телефонда өзгеріссіз (535 + topPadding * 0.2),
  /// Планшет/ПК-да кинематографиялық биіктік (520–600px).
  static double heroBannerHeight(BuildContext context, double topPadding) {
    if (isMobile(context)) {
      return 535.0 + topPadding * 0.2;
    }
    final double width = MediaQuery.sizeOf(context).width;
    final double screenHeight = MediaQuery.sizeOf(context).height;
    if (width >= desktopBreakpoint) {
      return math.min(600.0, math.max(540.0, screenHeight * 0.64));
    }
    return math.min(560.0, math.max(520.0, screenHeight * 0.60));
  }
}

/// Өлшемдер, радиустар және шегіністер.
abstract final class AppDimens {
  static const double screenPadding = 16;
  static const double contentMaxWidth = Responsive.contentMaxWidth;

  static const double radiusCard = 16;
  static const double radiusButton = 12;
  static const double radiusChip = 999;
  static const double radiusLogo = 8;

  static const BorderRadius cardRadius =
      BorderRadius.all(Radius.circular(radiusCard));
  static const BorderRadius buttonRadius =
      BorderRadius.all(Radius.circular(radiusButton));
  static const BorderRadius chipRadius =
      BorderRadius.all(Radius.circular(radiusChip));

  static const EdgeInsets horizontal =
      EdgeInsets.symmetric(horizontal: screenPadding);

  static bool isMobile(BuildContext context) => Responsive.isMobile(context);
  static bool isTablet(BuildContext context) => Responsive.isTablet(context);
  static bool isDesktop(BuildContext context) => Responsive.isDesktop(context);
  static double gridMaxExtent(BuildContext context) =>
      Responsive.gridMaxExtent(context);
}
