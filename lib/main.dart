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
import 'screens/main_shell.dart';
import 'services/auth_service.dart';
import 'theme/theme_controller.dart';
import 'utils/platform_layout.dart';
import 'widgets/profile_drawer_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  runApp(const ArigatoApp());
}

class ArigatoApp extends StatelessWidget {
  const ArigatoApp({super.key});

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
          home: const MainShell(),
        );
      },
    );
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
