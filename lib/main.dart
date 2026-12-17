import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/localization/app_localizations.dart';
import 'core/localization/locale_provider.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'data/bookmark_state.dart';
import 'data/downloads_state.dart';
import 'data/watch_history_state.dart';
import 'screens/anime_detail_screen.dart';
import 'screens/main_shell.dart';
import 'screens/subscription_screen.dart';
import 'widgets/floating_ai_chat.dart';
import 'services/auth_service.dart';
import 'theme/theme_controller.dart';
import 'utils/platform_layout.dart';
import 'utils/web_url_sync.dart';
import 'widgets/profile_drawer_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Оптималды ImageCache лимиті (жад пен CPU жүктемесін бақылау)
  PaintingBinding.instance.imageCache.maximumSize = 250;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 120 * 1024 * 1024;
  if (PlatformLayout.isMobilePlatform) {
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
  }
  await localeNotifier.loadSavedLanguage();
  await themeController.init();
  await ProfileDrawerOverlay.ensureKodikPrefLoaded();
  await AuthService.instance.init();
  await BookmarkManager.init();
  await watchHistoryState.init();
  await downloadsState.init();
  final initialDeepLink = parseInitialBrowserDeepLink();
  if (initialDeepLink.tabIndex != null) {
    MainShell.activeTabNotifier.value = initialDeepLink.tabIndex!;
  }
  runApp(ArigatoApp(initialDeepLink: initialDeepLink));
}

class ArigatoApp extends StatelessWidget {
  const ArigatoApp({super.key, this.initialDeepLink});

  final ParsedDeepLink? initialDeepLink;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        localeNotifier,
        themeController,
      ]),
      builder: (context, _) {
        return MaterialApp(
          title: 'あrigato Play',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const ArigatoScrollBehavior(),
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeController.themeMode,
          locale: localeNotifier.locale,
          supportedLocales: const [
            Locale('kk'),
            Locale('ru'),
            Locale('en'),
          ],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: _DeepLinkBootstrapHost(initialDeepLink: initialDeepLink),
        );
      },
    );
  }
}

/// Веб-нұсқада F5 басқанда немесе тікелей `/anime/:id?ep=N`, `/ai`, `/subscriptions`
/// сілтемесімен ашқанда дәл сол бетке өткізетін бастапқы қабат.
class _DeepLinkBootstrapHost extends StatefulWidget {
  const _DeepLinkBootstrapHost({this.initialDeepLink});

  final ParsedDeepLink? initialDeepLink;

  @override
  State<_DeepLinkBootstrapHost> createState() => _DeepLinkBootstrapHostState();
}

class _DeepLinkBootstrapHostState extends State<_DeepLinkBootstrapHost> {
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyInitialLink());
  }

  void _applyInitialLink() {
    if (_handled || !mounted) return;
    _handled = true;
    final link = widget.initialDeepLink;
    if (link == null) return;
    if (link.animeId != null && link.animeId!.isNotEmpty) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AnimeDetailScreen(
            id: link.animeId!,
            initialEpisode: link.episode,
          ),
        ),
      );
      return;
    }
    if (link.openSubscriptions) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const SubscriptionScreen()),
      );
      return;
    }
    if (link.openAiAssistant) {
      ArigatoAiOverlayController.requestOpen();
    }
  }

  @override
  Widget build(BuildContext context) {
    return const MainShell();
  }
}

/// Барлық платформаларда (ПК тінтуірі, тачпад, сенсорлық экран)
/// горизонталь және вертикаль тізімдерді еркін жылжытуға арналған ScrollBehavior.
class ArigatoScrollBehavior extends MaterialScrollBehavior {
  const ArigatoScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };
}
