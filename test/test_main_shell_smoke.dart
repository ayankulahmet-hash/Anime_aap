import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:arigato/core/localization/app_localizations.dart';
import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/core/theme/app_theme.dart';
import 'package:arigato/data/anime_repository.dart';
import 'package:arigato/data/api_service.dart';
import 'package:arigato/data/bookmark_state.dart';
import 'package:arigato/data/watch_history_state.dart';
import 'package:arigato/services/auth_service.dart';
import 'package:arigato/screens/anime_detail_screen.dart';
import 'package:arigato/screens/genre_detail_screen.dart';
import 'package:arigato/screens/login_screen.dart';
import 'package:arigato/screens/main_shell.dart';
import 'package:arigato/screens/notifications_screen.dart';
import 'package:arigato/screens/onboarding_emotion_screen.dart';
import 'package:arigato/screens/onboarding_register_screen.dart';
import 'package:arigato/screens/welcome_screen.dart';
import 'package:arigato/widgets/inline_anime_player.dart';
import 'package:arigato/widgets/mascot_empty_state.dart';
import 'package:arigato/widgets/ui_state_widgets.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await localeNotifier.setLanguage('kk');
    savedAnimeNotifier.value = const [];
    favoriteAnimeIdsNotifier.value = const <String>{};
    MainShell.activeTabNotifier.value = 0;
  });

  final sampleAnime = <AnimeModel>[
    const AnimeModel(
      id: '21',
      title: 'One Piece',
      englishTitle: 'One Piece',
      rating: 8.8,
      year: '1999',
      episodes: '1100',
      genres: ['Action', 'Adventure'],
      synopsis: 'Test synopsis for smoke verification.',
    ),
  ];

  testWidgets(
      'MainShell renders all 4 tabs cleanly on Desktop (1440x900) without errors',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: MainShell(
          initialTopAnimeFuture: Future<List<AnimeModel>>.value(sampleAnime),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    // Switch to Saved (1), Popular (2), Profile (3), NewReleases (4), back to Home (0)
    for (final tab in [1, 2, 3, 4, 0]) {
      MainShell.switchToTab(tab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.takeException(),
        isNull,
        reason: 'Failed on desktop tab $tab',
      );
    }

    // Tap Bell icon to open 380px Popover
    final bellIcon = find.byIcon(Icons.notifications_none_rounded);
    expect(bellIcon, findsOneWidget);
    await tester.tap(bellIcon);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(MascotEmptyState), findsWidgets);
    expect(tester.takeException(), isNull);

    // Tap Profile avatar to open 360px right-side Liquid Glass ProfileDrawerOverlay
    final avatar = find.byTooltip('Профиль мәзірі');
    expect(avatar, findsOneWidget);
    await tester.tap(avatar);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Кіру немесе Тіркелу'), findsOneWidget);
    expect(find.text('Профиль'), findsNothing);
    expect(find.text('Түнгі тақырып'), findsOneWidget);
    expect(find.text('Қосымша студиялар (Kodik)'), findsOneWidget);
    expect(find.text('ҚАЗ'), findsOneWidget);
    expect(find.text('Көру тарихы'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'MainShell & NotificationsScreen render cleanly on Mobile (390x844)',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: MainShell(
          initialTopAnimeFuture: Future<List<AnimeModel>>.value(sampleAnime),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    for (final tab in [1, 2, 3, 0]) {
      MainShell.switchToTab(tab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.takeException(),
        isNull,
        reason: 'Failed on mobile tab $tab',
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: const NotificationsScreen(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(MascotEmptyState), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Wide (1440x900) skips WelcomeScreen to Arigato SSO Login/Register/Genres without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: const WelcomeScreen(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Кіру'), findsOneWidget);
    expect(find.text('КІРУ'), findsOneWidget);
    expect(find.text('Google арқылы кіру'), findsOneWidget);
    expect(find.text('Apple арқылы кіру'), findsOneWidget);
    expect(find.text('АККАУНТ ЖАСАУ'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap "АККАУНТ ЖАСАУ" -> Register screen
    await tester.tap(find.text('АККАУНТ ЖАСАУ'));
    await tester.pumpAndSettle();
    expect(find.text('Тіркелу'), findsOneWidget);
    expect(find.text('ТІРКЕЛУ / ЖАЛҒАСТЫРУ'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Wide Genre selection screen
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('genre_selection_test'),
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: const OnboardingEmotionScreen(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('ТІРКЕЛУДІ АЯҚТАУ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Mobile 360px & 430px render Home, Saved (3 tabs + 16:9 rows), Search (# A-Z), and Detail without overflow',
      (WidgetTester tester) async {
    final manyAnimes = List<AnimeModel>.generate(
      12,
      (i) => AnimeModel(
        id: '${100 + i}',
        title: 'Anime Title Very Long Name Number $i',
        englishTitle: 'Anime Title $i',
        rating: 8.5,
        year: '2024',
        episodes: '24',
        computedEpisodes: 24,
        genres: const ['Action', 'Fantasy'],
        synopsis:
            'A very long synopsis text to ensure ellipsis and zero overflow across 360px and 430px phones.',
      ),
    );

    savedAnimeNotifier.value = [manyAnimes.first, manyAnimes[1]];
    favoriteAnimeIdsNotifier.value = {manyAnimes.first.id};

    for (final size in const [Size(360, 780), Size(430, 932)]) {
      MainShell.activeTabNotifier.value = 0;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('mobile_test_${size.width}'),
          theme: AppTheme.darkTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: MainShell(
            initialTopAnimeFuture: Future<List<AnimeModel>>.value(manyAnimes),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: 'Home failed at $size');
      expect(find.text('ARIGATO'), findsOneWidget);

      // Saved tab + switch all 3 subtabs
      MainShell.switchToTab(1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull, reason: 'Saved failed at $size');
      expect(find.text('Таңдаулылар'), findsOneWidget);
      expect(find.text('Көру тарихы'), findsOneWidget);

      await tester.tap(find.text('Таңдаулылар'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Көру тарихы'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      // Search / Catalog tab
      MainShell.switchToTab(2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull, reason: 'Search failed at $size');
      expect(find.text('A'), findsWidgets);

      // Anime Detail screen
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('mobile_detail_${size.width}'),
          theme: AppTheme.darkTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: AnimeDetailScreen(anime: manyAnimes.first),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull, reason: 'Detail failed at $size');
    }

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'HomeScreen shows ONLY ONE MascotEmptyState on error (Desktop 1440x900 & Mobile 360x780) across kk/ru/en',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in const [Size(1440, 900), Size(360, 780)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final Future<List<AnimeModel>> failingFuture =
          Future<List<AnimeModel>>.error(
        Exception('SocketException: Failed host lookup'),
      );
      failingFuture.ignore();

      await localeNotifier.setLanguage('kk');
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('home_error_${size.width}'),
          theme: AppTheme.darkTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: MainShell(initialTopAnimeFuture: failingFuture),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull,
          reason: 'Error state overflow at $size');
      expect(
        find.byType(MascotEmptyState),
        findsOneWidget,
        reason:
            'Must render strictly ONE MascotEmptyState on HomeScreen at $size',
      );
      expect(find.text('Қайта көру'), findsOneWidget);
      expect(
        find.text('Интернет байланысын тексеріңіз'),
        findsOneWidget,
      );

      // Switch to Russian -> updates instantly without reload
      await localeNotifier.setLanguage('ru');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(MascotEmptyState), findsOneWidget);
      expect(find.text('Повторить'), findsOneWidget);
      expect(
        find.text('Проверьте подключение к интернету'),
        findsOneWidget,
      );

      // Switch to English -> updates instantly without reload
      await localeNotifier.setLanguage('en');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(MascotEmptyState), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(
        find.text('Please check your internet connection'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      '3-language (kk/ru/en) live switching works without overflow or raw keys on Desktop & Mobile',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // Relative time helper verification across kk / ru / en
    final int twentyFourHoursAgo =
        (DateTime.now().millisecondsSinceEpoch ~/ 1000) - (24 * 3600);
    expect(
      AppLocalizations.formatRelativeTime(twentyFourHoursAgo, 'kk'),
      '24 сағат бұрын',
    );
    expect(
      AppLocalizations.formatRelativeTime(twentyFourHoursAgo, 'ru'),
      '24 часа назад',
    );
    expect(
      AppLocalizations.formatRelativeTime(twentyFourHoursAgo, 'en'),
      '24 hours ago',
    );

    final manyAnimes = List<AnimeModel>.generate(
      4,
      (i) => AnimeModel(
        id: '${300 + i}',
        title: 'Solo Leveling $i',
        englishTitle: 'Solo Leveling $i',
        rating: 8.9,
        year: '2025',
        episodes: '12',
        computedEpisodes: 12,
        genres: const ['Action', 'Fantasy'],
        synopsis: 'Test synopsis across languages.',
      ),
    );
    savedAnimeNotifier.value = [manyAnimes.first];

    // 1. Desktop live switching via ProfileDrawerOverlay (ҚАЗ | РУС | ENG)
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: MainShell(
          initialTopAnimeFuture: Future<List<AnimeModel>>.value(manyAnimes),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Open ProfileDrawerOverlay & tap РУС -> ENG -> ҚАЗ
    await tester.tap(find.byTooltip('Профиль мәзірі'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Кіру немесе Тіркелу'), findsOneWidget);

    await tester.tap(find.text('РУС'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Войти или Регистрация'), findsOneWidget);
    expect(find.text('Главная'), findsOneWidget);
    expect(find.text('Популярное'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('ENG'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Sign In or Register'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Popular'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. Mobile (360px & 430px) in ru and en across all tabs + Detail
    for (final lang in const ['ru', 'en']) {
      await localeNotifier.setLanguage(lang);
      for (final size in const [Size(360, 780), Size(430, 932)]) {
        MainShell.activeTabNotifier.value = 0;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('i18n_${lang}_${size.width}'),
            theme: AppTheme.darkTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: MainShell(
              initialTopAnimeFuture: Future<List<AnimeModel>>.value(manyAnimes),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull,
            reason: 'Home failed for $lang @ $size');

        for (final tab in const [1, 2, 3]) {
          MainShell.switchToTab(tab);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull,
              reason: 'Tab $tab failed for $lang @ $size');
          expect(find.text('filter_all'), findsNothing);
          expect(find.text('action_reset'), findsNothing);
          expect(find.text('episode_number'), findsNothing);
        }

        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('i18n_detail_${lang}_${size.width}'),
            theme: AppTheme.darkTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: AnimeDetailScreen(anime: manyAnimes.first),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull,
            reason: 'Detail failed for $lang @ $size');
        expect(
          find.text(lang == 'ru' ? 'Серии' : 'Episodes'),
          findsWidgets,
        );
        expect(
          find.text(lang == 'ru' ? 'Похожие' : 'Similar'),
          findsWidgets,
        );
      }
    }
  });

  testWidgets(
      'Kazakh top navbar (Басты бет / Жаңа / Танымал / Категориялар) & Desktop AnimeDetailScreen inline player render with 0 overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const testAnime = AnimeModel(
      id: '20464',
      title: 'Haikyu!!',
      englishTitle: 'Haikyu!!',
      rating: 8.3,
      year: '2014',
      episodes: '25',
      computedEpisodes: 25,
      genres: ['Sports', 'Comedy'],
      synopsis: 'Test synopsis.',
    );

    // 1. Kazakh top navbar has 0 Russian words
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: MainShell(
          initialTopAnimeFuture: Future<List<AnimeModel>>.value([testAnime]),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Басты бет'), findsOneWidget);
    expect(find.text('Жаңа'), findsOneWidget);
    expect(find.text('Танымал'), findsOneWidget);
    expect(find.text('Категориялар'), findsOneWidget);
    expect(find.text('Новый'), findsNothing);
    expect(find.text('Популярный'), findsNothing);
    expect(find.text('Категории'), findsNothing);
    expect(tester.takeException(), isNull);

    // 2. Desktop AnimeDetailScreen: no back button left of logo, localized Рейтинг, inline player opens on tap
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('desktop_detail_inline_test'),
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: const AnimeDetailScreen(anime: testAnime),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(find.text('Рейтинг'), findsOneWidget);
    expect(find.text('Rating'), findsNothing);
    expect(find.byType(InlineAnimePlayer), findsNothing);
    expect(tester.takeException(), isNull);

    // Tap «Көру» -> inline player opens inside AnimeDetailScreen
    await tester.tap(find.text('Көру'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(InlineAnimePlayer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Mobile 360x800 & 412x915 render compact Hero capsules, full Басты label, and exact Home section order with 0 overflow',
      (WidgetTester tester) async {
    final manyAnimes = List<AnimeModel>.generate(
      24,
      (i) => AnimeModel(
        id: '${500 + i}',
        title: i == 0 ? 'Bungo Stray Dogs' : 'HAIKYU!! Season $i',
        englishTitle: i == 0 ? 'Bungo Stray Dogs' : 'HAIKYU!! $i',
        rating: 8.6,
        year: '2024',
        episodes: '24',
        computedEpisodes: 24,
        genres: const ['Action', 'Romance', 'Fantasy'],
        synopsis:
            'Compact mobile Hero synopsis verification text across narrow and tall phone viewports.',
      ),
    );

    await watchHistoryState.saveProgress(
      animeId: manyAnimes.first.id,
      title: manyAnimes.first.title,
      anime: manyAnimes.first,
      episodeNumber: 3,
      positionSeconds: 420,
      durationSeconds: 1440,
    );
    addTearDown(() async {
      await watchHistoryState.clearHistory();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in const [Size(360, 800), Size(412, 915)]) {
      MainShell.activeTabNotifier.value = 0;
      savedAnimeNotifier.value = const [];
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('mobile_polish_${size.width}x${size.height}'),
          theme: AppTheme.darkTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: MainShell(
            initialTopAnimeFuture: Future<List<AnimeModel>>.value(manyAnimes),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull, reason: 'Overflow at $size');

      // 1. Floating bottom capsule shows full 'Басты' without truncation
      final homeTabFinder = find.text('Басты');
      expect(homeTabFinder, findsOneWidget, reason: 'Missing Басты at $size');
      final Text homeTabText = tester.widget<Text>(homeTabFinder);
      expect(homeTabText.data, equals('Басты'));
      final Size renderedSize = tester.getSize(homeTabFinder);
      expect(
        renderedSize.width,
        greaterThan(30.0),
        reason: 'Басты label was squeezed too narrow at $size',
      );

      // 2. Mobile Hero has 'Көру' capsule + 48x48 icon-only bookmark button (no '+ Тізімге' text)
      expect(find.text('Көру'), findsWidgets);
      expect(find.text('Тізімге'), findsNothing);
      expect(find.text('+ Тізімге'), findsNothing);
      final bookmarkIcon = find.byIcon(Icons.bookmark_border_rounded).first;
      expect(bookmarkIcon, findsOneWidget);

      // Toggle bookmark ON -> switches to filled Icons.bookmark_rounded
      await tester.tap(bookmarkIcon);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final savedHeroBookmark = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byIcon(Icons.bookmark_rounded),
      );
      expect(savedHeroBookmark, findsOneWidget);
      expect(tester.takeException(), isNull);

      // Toggle bookmark OFF -> switches back to Icons.bookmark_border_rounded
      await tester.tap(savedHeroBookmark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byIcon(Icons.bookmark_rounded),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      // 3. Exact mobile HomeScreen section order:
      // Танымал анимелер -> Көруді жалғастыру -> Аптаның ТОП-10 рейтингі
      final popularFinder = find.text('Танымал анимелер');
      expect(popularFinder, findsOneWidget);
      final double popularY = tester.getTopLeft(popularFinder).dy;

      // Scroll down to reveal Көруді жалғастыру and Аптаның ТОП-10 рейтингі
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -360));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);

      final continueFinder = find.text('Көруді жалғастыру');
      expect(continueFinder, findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -320));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);

      final top10Finder = find.text('Аптаның ТОП-10 рейтингі');
      expect(top10Finder, findsOneWidget);

      // Verify Popular peeks right below compact Hero
      expect(popularY, lessThan(size.height),
          reason: 'First row should peek right below compact Hero at $size');
    }
  });

  testWidgets(
      'Genre mapper canonicalizes kk/ru/en, GenreDetailScreen has 0 back button next to logo, and Retry CTA is 180-260px on Desktop',
      (WidgetTester tester) async {
    // 1. Canonical Genre Mapper verification across kk/ru/en
    const expectedMap = <String, String>{
      'Экшен': 'Action',
      'Экшн': 'Action',
      'Action': 'Action',
      'Шытырман оқиға': 'Adventure',
      'Приключения': 'Adventure',
      'Комедия': 'Comedy',
      'Драма': 'Drama',
      'Фэнтези': 'Fantasy',
      'Романтика': 'Romance',
      'Ғылыми фантастика': 'Sci-Fi',
      'Фантастика': 'Sci-Fi',
      'Күнделікті өмір': 'Slice of Life',
      'Повседневность': 'Slice of Life',
      'Спорт': 'Sports',
      'Мистика': 'Supernatural',
      'Сверхъестественное': 'Supernatural',
      'Триллер': 'Thriller',
      'Қорқынышты': 'Horror',
      'Ужасы': 'Horror',
      'Детектив': 'Mystery',
      'Тайна': 'Mystery',
      'Психологиялық': 'Psychological',
      'Психология': 'Psychological',
      'Меха': 'Mecha',
      'Музыка': 'Music',
    };
    expectedMap.forEach((raw, canonical) {
      expect(
        AnimeRepository.normalizeGenreToCanonical(raw),
        equals(canonical),
        reason: 'Genre "$raw" should map to "$canonical"',
      );
    });

    // 2. Desktop (1440x900) GenreDetailScreen has NO circular back button next to ARIGATO logo
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: const GenreDetailScreen(
          genre: 'Action',
          title: 'Экшен',
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('ARIGATO'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(tester.takeException(), isNull);

    // 3. MascotEmptyState & AppEmptyState Retry CTA buttons stay compact (180..260px) on Desktop (1440px)
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('empty_cta_width_test'),
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: MascotEmptyState(
                  assetPath: '',
                  title: 'Бос күй',
                  actionLabel: 'Қайта көру',
                  onAction: () {},
                ),
              ),
              Expanded(
                child: AppEmptyState(
                  icon: Icons.movie_filter_outlined,
                  title: 'Бұл жанрда аниме табылмады',
                  description: 'Қазірше бұл бөлім бос',
                  ctaLabel: 'Каталогқа өту',
                  onCta: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    final mascotBtnWidth = tester
        .getSize(
          find
              .ancestor(
                of: find.text('Қайта көру'),
                matching: find.byType(ConstrainedBox),
              )
              .first,
        )
        .width;
    expect(mascotBtnWidth, greaterThanOrEqualTo(180.0));
    expect(mascotBtnWidth, lessThanOrEqualTo(260.0));

    final appEmptyBtnWidth = tester
        .getSize(
          find
              .ancestor(
                of: find.text('Каталогқа өту'),
                matching: find.byType(ConstrainedBox),
              )
              .first,
        )
        .width;
    expect(appEmptyBtnWidth, greaterThanOrEqualTo(180.0));
    expect(appEmptyBtnWidth, lessThanOrEqualTo(260.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Mobile (360x800, 430x932) uses portrait poster + compact Hero + animated capsule tab switches & Desktop (1280x800, 1920x1080) uses wide backdrop with 0 overflow',
      (WidgetTester tester) async {
    const dualArtworkAnime = <AnimeModel>[
      AnimeModel(
        id: '16498',
        title: 'Attack on Titan',
        englishTitle: 'Attack on Titan',
        posterUrl:
            'https://s4.anilist.co/file/anilistcdn/media/anime/cover/large/bx16498-portrait.jpg',
        coverUrl:
            'https://image.tmdb.org/t/p/original/desktop-landscape-backdrop.jpg',
        rating: 8.7,
        year: '2013',
        episodes: '25',
        computedEpisodes: 25,
        genres: ['Action', 'Drama'],
        synopsis:
            'Portrait mobile hero vs landscape desktop hero verification.',
      ),
    ];

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // 1. Mobile 360x800 & 430x932: portrait poster + Alignment(0, -0.25) + mid-animation 0 overflow across all 4 capsule tabs
    for (final size in const [Size(360, 800), Size(430, 932)]) {
      MainShell.activeTabNotifier.value = 0;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('mobile_hero_anim_${size.width}'),
          theme: AppTheme.darkTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: MainShell(
            initialTopAnimeFuture:
                Future<List<AnimeModel>>.value(dualArtworkAnime),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull, reason: 'Failed on mobile $size');

      final heroImages = tester
          .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .where((img) => img.alignment == const Alignment(0.0, -0.25))
          .toList();
      expect(heroImages, isNotEmpty,
          reason: 'Mobile hero should align portrait at (0, -0.25)');
      expect(
        heroImages.first.imageUrl,
        contains('portrait.jpg'),
        reason:
            'Mobile hero must use portrait posterUrl, not desktop backdropUrl',
      );

      // Tap through all 4 capsule tabs and pump mid-animation frames (80ms, 140ms, 300ms) -> 0 overflow!
      for (final icon in const [
        Icons.bookmark_rounded,
        Icons.search_rounded,
        Icons.person_rounded,
        Icons.home_rounded,
      ]) {
        final target = find
            .descendant(
              of: find.byType(SafeArea),
              matching: find.byIcon(icon),
            )
            .last;
        await tester.tap(target);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull,
            reason: 'Mid-animation overflow at 80ms ($size)');
        await tester.pump(const Duration(milliseconds: 140));
        expect(tester.takeException(), isNull,
            reason: 'Mid-animation overflow at 220ms ($size)');
        await tester.pump(const Duration(milliseconds: 220));
        expect(tester.takeException(), isNull,
            reason: 'Post-animation overflow ($size)');
      }
    }

    // 2. Desktop 1280x800 & 1920x1080: wide landscape backdrop + 0 overflow
    for (final size in const [Size(1280, 800), Size(1920, 1080)]) {
      MainShell.activeTabNotifier.value = 0;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('desktop_hero_${size.width}'),
          theme: AppTheme.darkTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: MainShell(
            initialTopAnimeFuture:
                Future<List<AnimeModel>>.value(dualArtworkAnime),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull, reason: 'Failed on desktop $size');

      final desktopBackdrops = tester
          .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .where(
              (img) => img.imageUrl.contains('desktop-landscape-backdrop.jpg'))
          .toList();
      expect(
        desktopBackdrops,
        isNotEmpty,
        reason: 'Desktop ($size) must keep horizontal 16:9 backdropUrl',
      );
    }
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets(
      'HomeScreen places Spotlight Promo #1 & #2 before Top Rated with unique animes and 0 overflow on Mobile (360-430px) & Desktop (1280-1920px)',
      (WidgetTester tester) async {
    final manyAnimes = List<AnimeModel>.generate(
      24,
      (i) => AnimeModel(
        id: '${800 + i}',
        title: 'Spotlight Series $i',
        englishTitle: 'Spotlight Series $i',
        posterUrl:
            'https://s4.anilist.co/file/anilistcdn/media/anime/cover/large/bx${800 + i}.jpg',
        coverUrl: 'https://image.tmdb.org/t/p/original/backdrop_${800 + i}.jpg',
        rating: 8.7,
        year: '2024',
        episodes: '24',
        computedEpisodes: 24,
        genres: const ['Action', 'Adventure', 'Fantasy'],
        synopsis:
            'A rich spotlight description verifying 2-column cinema card on wide screens and vertical 16:9 card on mobile with 48px capsule buttons.',
      ),
    );

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in const [
      Size(360, 800),
      Size(430, 932),
      Size(1280, 800),
      Size(1920, 1080),
    ]) {
      MainShell.activeTabNotifier.value = 0;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('spotlight_layout_${size.width}x${size.height}'),
          theme: AppTheme.darkTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: MainShell(
            initialTopAnimeFuture: Future<List<AnimeModel>>.value(manyAnimes),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull,
          reason: 'Initial render failed at $size');

      final scrollFinder = find.byType(CustomScrollView);
      final top10Finder = find.byKey(const ValueKey<String>('home_top_10_row'));
      final spotlight1Finder =
          find.byKey(const ValueKey<String>('home_spotlight_1'));
      final moviesBentoFinder =
          find.byKey(const ValueKey<String>('home_movies_bento'));
      final genreExplorerFinder =
          find.byKey(const ValueKey<String>('home_genre_explorer'));

      // Scroll through lazy SliverList to reveal Top 10, Spotlight #1, Movies Bento, Genre Explorer
      await tester.scrollUntilVisible(
        top10Finder,
        350,
        scrollable: find.descendant(
          of: scrollFinder,
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull, reason: 'Top 10 overflow at $size');
      expect(top10Finder, findsOneWidget, reason: 'Missing Top 10 at $size');

      await tester.scrollUntilVisible(
        spotlight1Finder,
        350,
        scrollable: find.descendant(
          of: scrollFinder,
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull,
          reason: 'Spotlight #1 overflow at $size');
      expect(spotlight1Finder, findsOneWidget,
          reason: 'Missing Spotlight #1 at $size');

      // Ensure Spotlight #1 never duplicates Hero #0
      final s1Texts = tester
          .widgetList<Text>(find.descendant(
              of: spotlight1Finder, matching: find.byType(Text)))
          .map((t) => t.data ?? '')
          .toList();
      expect(s1Texts.contains('Spotlight Series 0'), isFalse,
          reason: 'Spotlight #1 must not duplicate Hero #0');

      await tester.scrollUntilVisible(
        moviesBentoFinder,
        400,
        scrollable: find.descendant(
          of: scrollFinder,
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull,
          reason: 'Movies Bento overflow at $size');
      expect(moviesBentoFinder, findsOneWidget,
          reason: 'Missing Movies Bento at $size');

      await tester.scrollUntilVisible(
        genreExplorerFinder,
        400,
        scrollable: find.descendant(
          of: scrollFinder,
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull,
          reason: 'Genre Explorer overflow at $size');
      expect(genreExplorerFinder, findsOneWidget,
          reason: 'Missing Genre Explorer at $size');
    }
    await tester.pump(const Duration(milliseconds: 500));
  });

  test('Persistent AuthService session survives cold restart and clears only on explicit logout', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ApiService.disableNetworkSync = true;
    addTearDown(() async {
      await AuthService.instance.logout();
      ApiService.disableNetworkSync = false;
    });

    // 1. Sign in with full backend user payload (including snake_case fields from PostgreSQL)
    await AuthService.instance.signInWithSession(
      username: 'Ayan',
      email: 'ayan@arigato.kz',
      serverUser: const <String, dynamic>{
        'id': 'usr_42',
        'name': 'Ayan',
        'email': 'ayan@arigato.kz',
        'avatar_url': 'https://example.com/avatar.png',
        'language': 'kk',
        'favorite_genres': ['Action', 'Romance', 'Fantasy'],
        'kodik_enabled': true,
        'role': 'user',
      },
    );

    expect(AuthService.instance.isLoggedIn, isTrue);
    expect(ApiService.activeUserEmail, equals('ayan@arigato.kz'));

    final prefsBefore = await SharedPreferences.getInstance();
    expect(prefsBefore.getString(LocalAuthService.savedUserSessionKey), isNotNull);
    expect(prefsBefore.getBool(LocalAuthService.isLoggedInKey), isTrue);

    // 2. Simulate full browser F5 / cold restart by resetting SharedPreferences & creating fresh AuthService
    SharedPreferences.resetInstanceForTesting();
    final freshService = LocalAuthService();
    await freshService.init();

    expect(freshService.isLoggedIn, isTrue);
    expect(freshService.currentUser.value?.id, equals('usr_42'));
    expect(freshService.currentUser.value?.name, equals('Ayan'));
    expect(freshService.currentUser.value?.email, equals('ayan@arigato.kz'));
    expect(freshService.currentUser.value?.avatarUrl, equals('https://example.com/avatar.png'));
    expect(freshService.currentUser.value?.favoriteGenres, equals(['Action', 'Romance', 'Fantasy']));
    expect(freshService.currentUser.value?.kodikEnabled, isTrue);
    expect(ApiService.activeUserEmail, equals('ayan@arigato.kz'));

    // 3. Explicit logout clears saved_user_session & sets is_logged_in = false
    await freshService.logout();
    expect(freshService.isLoggedIn, isFalse);
    expect(freshService.currentUser.value, isNull);
    expect(ApiService.activeUserEmail, isEmpty);

    SharedPreferences.resetInstanceForTesting();
    final afterLogoutService = LocalAuthService();
    await afterLogoutService.init();
    expect(afterLogoutService.isLoggedIn, isFalse);
    expect(afterLogoutService.currentUser.value, isNull);
  });

  testWidgets(
      'Google & Apple buttons show unavailable SnackBar without creating accounts and login/register stay strictly separated',
      (WidgetTester tester) async {
    ApiService.disableNetworkSync = true;
    addTearDown(() async {
      await AuthService.instance.logout();
      ApiService.disableNetworkSync = false;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // 1. Direct API checks: Google always 503, register rejects empty/email-as-name
    final googleRes = await ApiService.loginWithGoogle(
      email: 'test@gmail.com',
      name: 'Test User',
    );
    expect(googleRes.success, isFalse);
    expect(googleRes.statusCode, equals(503));
    expect(googleRes.message, equals('Бұл функция қазір жұмыс істемейді'));

    final badNameRes = await ApiService.registerWithEmail(
      name: 'bad@gmail.com',
      email: 'bad@gmail.com',
      password: 'secret123',
    );
    expect(badNameRes.success, isFalse);
    expect(badNameRes.statusCode, equals(400));

    // 2. LoginScreen (Desktop 1440x900): Google & Apple show SnackBar and never log in
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: const LoginScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Google арқылы кіру'));
    await tester.pump();
    expect(find.text('Бұл функция қазір жұмыс істемейді'), findsOneWidget);
    expect(AuthService.instance.isLoggedIn, isFalse);

    await tester.tap(find.text('Apple арқылы кіру'));
    await tester.pump();
    expect(find.text('Бұл функция қазір жұмыс істемейді'), findsOneWidget);
    expect(AuthService.instance.isLoggedIn, isFalse);

    // Submitting Login without credentials shows invalid credentials msg and never logs in
    await tester.tap(find.text('КІРУ'));
    await tester.pump();
    expect(
      find.text('Мұндай аккаунт табылмады немесе құпиясөз қате'),
      findsOneWidget,
    );
    expect(AuthService.instance.isLoggedIn, isFalse);

    // 3. OnboardingRegisterScreen: Google & Apple show SnackBar and never log in
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('register_social_disabled_test'),
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: const OnboardingRegisterScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Google арқылы кіру'));
    await tester.pump();
    expect(find.text('Бұл функция қазір жұмыс істемейді'), findsOneWidget);
    expect(AuthService.instance.isLoggedIn, isFalse);

    await tester.tap(find.text('Apple арқылы кіру'));
    await tester.pump();
    expect(find.text('Бұл функция қазір жұмыс істемейді'), findsOneWidget);
    expect(AuthService.instance.isLoggedIn, isFalse);
  });

  testWidgets(
      'InlineAnimePlayer places player on left (~65%) + Episodes & Dubs panel on right (~35%), shows Sequels row, and expands in-place',
      (WidgetTester tester) async {
    ApiService.disableNetworkSync = true;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      ApiService.disableNetworkSync = false;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // Verify zero raw translation keys across kk/ru/en
    for (final lang in ['kk', 'ru', 'en']) {
      for (final key in [
        'nav_new',
        'nav_popular',
        'nav_categories',
        'episode_number',
        'player_next_episode_short',
        'similar_anime_title',
        'sequels_title',
      ]) {
        expect(
          AppLocalizations.t(key, lang),
          isNot(equals(key)),
          reason: 'Raw key "$key" leaked for lang=$lang',
        );
      }
    }

    const animeWithSequel = AnimeModel(
      id: '21',
      title: 'One Piece',
      englishTitle: 'One Piece',
      rating: 8.8,
      year: '1999',
      episodes: '12',
      computedEpisodes: 12,
      genres: ['Action', 'Adventure'],
      synopsis: 'Test synopsis.',
      franchiseItems: [
        FranchiseItem(
          anilistId: 21,
          type: 'SEASON',
          format: 'TV',
          seasonNumber: 1,
          label: '1-маусым',
          badge: '1-маусым',
          title: 'One Piece',
          episodesCount: 12,
        ),
        FranchiseItem(
          anilistId: 141902,
          type: 'MOVIE',
          format: 'MOVIE',
          seasonNumber: 0,
          label: 'Фильм',
          badge: 'Фильм',
          title: 'One Piece Film: Red',
          year: '2022',
          episodesCount: 1,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: const AnimeDetailScreen(anime: animeWithSequel),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Sequels horizontal row is rendered
    expect(find.text('Жалғасы және байланысты бөлімдер'), findsOneWidget);
    expect(find.text('One Piece Film: Red'), findsOneWidget);

    // Tap Play ("Көру") to open InlineAnimePlayer
    await tester.tap(find.text('Көру').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final playerFinder = find.byType(InlineAnimePlayer);
    expect(playerFinder, findsOneWidget);
    // Preview-before-play: centered "▶ Көру" Play button is shown instead of auto-playing
    expect(
      find.byKey(const ValueKey('inline_player_preview_play_btn')),
      findsOneWidget,
    );
    // Left player (~65%) + Right "Бөлімдер мен дыбыстама" panel (~35%)
    final panelHeaderFinder = find.text('Бөлімдер мен дыбыстама');
    expect(panelHeaderFinder, findsOneWidget);
    expect(tester.getRect(playerFinder).left, lessThan(200));
    expect(tester.getRect(panelHeaderFinder).left, greaterThan(750));

    // Verify Settings, Cast, ±10s, Fullscreen, and Report ("Қате видео?") controls are present
    expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
    expect(find.byIcon(Icons.cast_rounded), findsOneWidget);
    expect(find.byIcon(Icons.replay_10_rounded), findsOneWidget);
    expect(find.byIcon(Icons.forward_10_rounded), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    expect(find.byIcon(Icons.flag_outlined), findsOneWidget);
    expect(find.text('Қате видео?'), findsOneWidget);

    // Record exact State instance before fullscreen -> MUST stay identical (zero reload / zero new controller!)
    final State playerStateBefore = tester.state(find.byType(InlineAnimePlayer));

    // Scroll InlineAnimePlayer into viewport before tapping Fullscreen
    await tester.ensureVisible(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Tap Fullscreen -> stays on AnimeDetailScreen with full-viewport OverlayEntry & IDENTICAL State instance
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(InlineAnimePlayer), findsOneWidget);
    expect(
      identical(playerStateBefore, tester.state(find.byType(InlineAnimePlayer))),
      isTrue,
      reason: 'Fullscreen enter must NEVER dispose/recreate InlineAnimePlayer State',
    );
    final fsRootFinder = find.byKey(const ValueKey('inline_player_fullscreen_root'));
    expect(fsRootFinder, findsOneWidget);
    final fsExitBtn = find.descendant(
      of: fsRootFinder,
      matching: find.byIcon(Icons.fullscreen_exit_rounded),
    );
    expect(fsExitBtn, findsOneWidget);
    final fsRect = tester.getRect(fsRootFinder);
    expect(fsRect.width, equals(1440));
    expect(fsRect.height, equals(900));

    // Tap Exit Fullscreen -> returns cleanly to inline view with IDENTICAL State instance
    await tester.tap(fsExitBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      identical(playerStateBefore, tester.state(find.byType(InlineAnimePlayer))),
      isTrue,
      reason: 'Fullscreen exit must NEVER dispose/recreate InlineAnimePlayer State',
    );
    expect(find.byKey(const ValueKey('inline_player_fullscreen_root')), findsNothing);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
  });

  test('Per-user isolation scopes SharedPreferences by email and clears memory on logout/account switch', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ApiService.disableNetworkSync = true;
    addTearDown(() async {
      await AuthService.instance.logout();
      ApiService.disableNetworkSync = false;
    });

    // User A signs in and saves bookmark + history
    await AuthService.instance.signInWithSession(
      username: 'User A',
      email: 'user_a@arigato.kz',
    );
    BookmarkManager.save(sampleAnime.first);
    await watchHistoryState.saveProgress(
      animeId: '21',
      title: 'One Piece',
      episodeNumber: 5,
      positionSeconds: 180,
      durationSeconds: 1440,
    );
    expect(savedAnimeNotifier.value.length, equals(1));
    expect(watchHistoryState.items.length, equals(1));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('lib_user_a@arigato.kz_bookmarks'), isNotNull);
    expect(prefs.getString('lib_user_a@arigato.kz_history'), isNotNull);

    // Logout immediately clears in-memory lists
    await AuthService.instance.logout();
    expect(savedAnimeNotifier.value, isEmpty);
    expect(watchHistoryState.items, isEmpty);

    // User B signs in -> sees ZERO items from User A
    await AuthService.instance.signInWithSession(
      username: 'User B',
      email: 'user_b@arigato.kz',
    );
    await BookmarkManager.loadBookmarks();
    await watchHistoryState.loadHistory();
    expect(savedAnimeNotifier.value, isEmpty);
    expect(watchHistoryState.items, isEmpty);
  });
}
