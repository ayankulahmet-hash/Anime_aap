import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Платформа мен экран өлшемі (`shortestSide`) бойынша Телефон және Планшет/Ноутбук/ПК дизайнын нақты ажырату.
/// - Телефон (`isPhone`): `MediaQuery.sizeOf(context).shortestSide < 600` (тік тұрса да, көлденең бұрылса да мобильді нұсқада қалады).
/// - Планшет / Ноутбук / ПК / 4K (`isWideWeb`): `MediaQuery.sizeOf(context).shortestSide >= 600` (ортақ веб-интерфейс).
abstract final class PlatformLayout {
  static const double desktopLayoutBreakpoint = 600.0;
  static const double desktopCinemaBreakpoint = 1100.0;

  /// Тек нативті Android / iOS қосымшаларында ғана `true` (Web немесе Windows/macOS/Linux емес).
  static bool get isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Тек Web немесе Десктоп ОЖ (Windows / macOS / Linux) болғанда ғана `true`.
  static bool get isWebOrDesktopPlatform =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  /// Телефон (`shortestSide < 600`): көлденең бұрғанда да (мысалы `956 × 440`) мобильді нұсқада қалады.
  static bool isPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide < desktopLayoutBreakpoint;

  /// Планшет, Ноутбук және Үлкен экрандар (`shortestSide >= 600`): ортақ веб-интерфейс.
  static bool isWideWeb(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide >= desktopLayoutBreakpoint;

  /// Ортақ Веб / Планшет / Десктоп дизайны (`shortestSide >= 600`).
  static bool isDesktopLayout(BuildContext context, {double? width}) {
    if (!isWideWeb(context)) return false;
    if (width != null && width < desktopLayoutBreakpoint) return false;
    return true;
  }

  /// Телефон (`shortestSide < 600`) кезінде `true` (төменгі капсула панелі мен мобильді беттер сақталады).
  static bool isMobileLayout(BuildContext context, {double? width}) =>
      !isDesktopLayout(context, width: width);

  /// Кинотеатрлық 70/30 бүйір панелі ТЕК кең экрандарда (`shortestSide >= 600` және `width >= 1100`) ғана.
  static bool isDesktopCinemaLayout(BuildContext context, {double? width}) {
    if (!isWideWeb(context) || isMobilePlatform || !isWebOrDesktopPlatform) {
      return false;
    }
    final double effectiveWidth = width ?? MediaQuery.sizeOf(context).width;
    return effectiveWidth >= desktopCinemaBreakpoint;
  }
}
