import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Платформа мен экран ені бойынша Web/Desktop және Мобильді (Android/iOS) дизайнын нақты ажырату.
/// Android және iOS телефондарда экранды көлденең жатқызса да ешқашан веб-сайт дизайнына ауыспайды.
abstract final class PlatformLayout {
  static const double desktopLayoutBreakpoint = 850.0;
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

  /// Веб / Десктоп дизайны ТЕК Web/ПК платформасында ЖӘНЕ ені >= 850px болғанда ғана қосылады.
  /// Android/iOS телефондарда (тіпті landscape күйде де) әрқашан `false`.
  static bool isDesktopLayout(BuildContext context, {double? width}) {
    if (isMobilePlatform || !isWebOrDesktopPlatform) return false;
    final double effectiveWidth = width ?? MediaQuery.sizeOf(context).width;
    return effectiveWidth >= desktopLayoutBreakpoint;
  }

  /// Android/iOS телефондарда әрқашан `true` (Floating Pill мобильді дизайн сақталады).
  static bool isMobileLayout(BuildContext context, {double? width}) =>
      !isDesktopLayout(context, width: width);

  /// Кинотеатрлық 70/30 бүйір панелі ТЕК Web/ПК платформасында ЖӘНЕ ені >= 1100px болғанда ғана.
  static bool isDesktopCinemaLayout(BuildContext context, {double? width}) {
    if (isMobilePlatform || !isWebOrDesktopPlatform) return false;
    final double effectiveWidth = width ?? MediaQuery.sizeOf(context).width;
    return effectiveWidth >= desktopCinemaBreakpoint;
  }
}
