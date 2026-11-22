import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:arigato/core/localization/app_localizations.dart';
import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/data/bookmark_state.dart';
import 'package:arigato/screens/home_screen.dart';
import 'package:arigato/screens/main_shell.dart';
import 'package:arigato/screens/notifications_screen.dart';
import 'package:arigato/screens/profile_screen.dart';
import 'package:arigato/screens/saved_screen.dart';
import 'package:arigato/widgets/ui_state_widgets.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await localeNotifier.setLanguage('kk');
    BookmarkManager.clearAll();
    MainShell.switchToTab(0);
  });

  tearDown(() {
    BookmarkManager.clearAll();
    MainShell.switchToTab(0);
  });

  const fakeAnimeList = [
    AnimeModel(
      id: '101',
      title: 'Shingeki no Kyojin',
      status: 'RELEASING',
      format: 'TV',
      computedEpisodes: 25,
    ),
  ];

  Future<void> pumpTest(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  group('Expanding Pill Navigation Bar Tests (4 Tabs)', () {
    testWidgets('1. MainShell renders exactly 4 tabs in bottom navigation bar', (tester) async {
      tester.view.physicalSize = const Size(390, 844); // iPhone mobile resolution
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => MaterialApp(
            home: MainShell(
              initialTopAnimeFuture: Future.value(fakeAnimeList),
            ),
          ),
        ),
      );
      await pumpTest(tester);

      // Check active tab label is displayed in bottom bar
      expect(find.text('Басты бет'), findsAtLeastNWidgets(1));

      // Verify Notifications is NOT in the bottom bar
      expect(find.text('Хабарламалар'), findsNothing);

      // Check the 4 tab icons
      expect(find.byIcon(Icons.home_rounded), findsOneWidget);
      expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
      expect(find.byIcon(Icons.search_rounded), findsOneWidget);
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    });

    testWidgets('2. Floating capsule bottom nav bar container matches design specification', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => MaterialApp(
            home: MainShell(
              initialTopAnimeFuture: Future.value(fakeAnimeList),
            ),
          ),
        ),
      );
      await pumpTest(tester);

      // Verify the elevated #121212 capsule container with 1px border white at 7%, margin 16dp, height 64dp, radius 32
      final containers = tester.widgetList<Container>(find.byType(Container));
      final capsuleContainer = containers.firstWhere((c) {
        final dec = c.decoration;
        return dec is BoxDecoration &&
            dec.color == const Color(0xFF121212) &&
            c.margin == const EdgeInsets.fromLTRB(16, 0, 16, 16);
      });

      expect(capsuleContainer, isNotNull);
      final boxDec = capsuleContainer.decoration as BoxDecoration;
      expect(boxDec.borderRadius, equals(BorderRadius.circular(32)));
      expect(boxDec.border?.top.color, equals(const Color.fromRGBO(255, 255, 255, 0.07)));
      expect(boxDec.border?.top.width, equals(1.0));
      expect(capsuleContainer.constraints?.maxHeight, equals(64.0));
    });

    testWidgets('3. nav_B_pill active tab expands into #910029 pill with icon & text side-by-side, inactive shows #8E8E93', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => MaterialApp(
            home: MainShell(
              initialTopAnimeFuture: Future.value(fakeAnimeList),
            ),
          ),
        ),
      );
      await pumpTest(tester);

      // 1. Active Tab 0 icon color is white, inactive is #8E8E93
      final homeIcon = tester.widget<Icon>(find.byIcon(Icons.home_rounded));
      expect(homeIcon.color, equals(const Color(0xFFFFFFFF)));

      final bookmarkIcon = tester.widget<Icon>(find.byIcon(Icons.bookmark_rounded));
      expect(bookmarkIcon.color, equals(const Color(0xFF8E8E93)));

      // Active pill container in bottom bar has burgundy #910029 background
      final navAnimatedContainers = tester.widgetList<AnimatedContainer>(
        find.descendant(of: find.byType(SafeArea), matching: find.byType(AnimatedContainer)),
      );
      final activePill = navAnimatedContainers.firstWhere((ac) {
        final dec = ac.decoration;
        return dec is BoxDecoration && dec.color == const Color(0xFF910029);
      });
      expect(activePill, isNotNull);
      final pillDec = activePill.decoration as BoxDecoration;
      expect(pillDec.borderRadius, equals(BorderRadius.circular(24)));

      // 2. Switch to tab 1 (Saved) by tapping bookmark icon
      await tester.tap(find.byIcon(Icons.bookmark_rounded));
      await pumpTest(tester);
      expect(MainShell.activeTabNotifier.value, equals(1));
      final bookmarkIconActive = tester.widget<Icon>(find.byIcon(Icons.bookmark_rounded));
      expect(bookmarkIconActive.color, equals(const Color(0xFFFFFFFF)));
      final homeIconInactive = tester.widget<Icon>(find.byIcon(Icons.home_rounded));
      expect(homeIconInactive.color, equals(const Color(0xFF8E8E93)));
      expect(
        find.descendant(
          of: find.widgetWithIcon(AnimatedContainer, Icons.bookmark_rounded),
          matching: find.text('Сақталғандар'),
        ),
        findsOneWidget,
      );

      // 3. Switch to tab 2 (Search) by tapping search icon in nav bar
      final searchNavFinder = find.descendant(
        of: find.byType(SafeArea),
        matching: find.byIcon(Icons.search_rounded),
      );
      await tester.tap(searchNavFinder);
      await pumpTest(tester);
      expect(MainShell.activeTabNotifier.value, equals(2));
      final searchIconActive = tester.widget<Icon>(searchNavFinder);
      expect(searchIconActive.color, equals(const Color(0xFFFFFFFF)));

      // 4. Switch to tab 3 (Profile) by tapping person icon in nav bar
      final profileNavFinder = find.descendant(
        of: find.byType(SafeArea),
        matching: find.byIcon(Icons.person_rounded),
      );
      await tester.tap(profileNavFinder);
      await pumpTest(tester);
      expect(MainShell.activeTabNotifier.value, equals(3));
      final profileIconActive = tester.widget<Icon>(profileNavFinder);
      expect(profileIconActive.color, equals(const Color(0xFFFFFFFF)));
    });

    testWidgets('4. Tablet NavigationRail displays exactly 4 destinations (0..3)', (tester) async {
      tester.view.physicalSize = const Size(1024, 768); // Tablet resolution
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => MaterialApp(
            home: MainShell(
              initialTopAnimeFuture: Future.value(fakeAnimeList),
            ),
          ),
        ),
      );
      await pumpTest(tester);

      final railFinder = find.byType(NavigationRail);
      expect(railFinder, findsOneWidget);
      final rail = tester.widget<NavigationRail>(railFinder);
      expect(rail.destinations.length, equals(4));
    });
  });

  group('Top AppBar Notifications & Profile Downloads Tests', () {
    testWidgets('5. HomeScreen AppBar has no Cast/Downloads icons, only Notification bell with Badge', (tester) async {
      const fakeAnime = AnimeModel(
        id: '101',
        title: 'Shingeki no Kyojin',
        status: 'RELEASING',
        format: 'TV',
        computedEpisodes: 25,
      );

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => MaterialApp(
            home: Scaffold(
              body: HomeScreen(
                initialTopAnimeFuture: Future.value([fakeAnime]),
              ),
            ),
          ),
        ),
      );
      await pumpTest(tester);

      // Cast and old Downloads icons must be removed from HomeScreen
      expect(find.byIcon(Icons.cast_rounded), findsNothing);
      expect(find.byIcon(Icons.download_for_offline_outlined), findsNothing);

      // Notification bell must be present
      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
      expect(find.byType(Badge), findsOneWidget);
    });

    testWidgets('6. NotificationsScreen displays AppEmptyState when no ongoing anime is saved', (tester) async {
      BookmarkManager.clearAll();

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => const MaterialApp(
            home: NotificationsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Check empty state
      expect(find.byType(AppEmptyState), findsOneWidget);
      expect(find.text('Әзірге хабарландыру жоқ'), findsOneWidget);
      expect(find.text('Сақталған онгоинг анимелердің жаңа сериялары туралы хабарламалар осында шығады'), findsOneWidget);
    });

    testWidgets('7. ProfileScreen contains Downloads menu item with Coming Soon badge', (tester) async {
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => const MaterialApp(
            home: ProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.download_done_rounded), findsOneWidget);
      expect(find.text('Жүктелгендер'), findsOneWidget);
      expect(find.text('Жақында'), findsOneWidget);
    });

    testWidgets('8. EmptyState CTA in SavedScreen routes to Tab 0 (Home Catalog)', (tester) async {
      BookmarkManager.clearAll();
      MainShell.switchToTab(1); // Set to Saved tab

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => const MaterialApp(
            home: Scaffold(
              body: SavedScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ctaFinder = find.widgetWithText(ElevatedButton, AppLocalizations.t('saved_empty_cta_home'));
      expect(ctaFinder, findsOneWidget);
      await tester.tap(ctaFinder);
      await tester.pumpAndSettle();

      expect(MainShell.activeTabNotifier.value, equals(0));
    });
  });
}
