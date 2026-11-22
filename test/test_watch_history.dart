import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:arigato/core/localization/app_localizations.dart';
import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/core/theme/app_colors.dart';
import 'package:arigato/data/watch_history_state.dart';
import 'package:arigato/models/anime_model.dart';
import 'package:arigato/screens/anime_detail_screen.dart';
import 'package:arigato/screens/anime_player_screen.dart';
import 'package:arigato/screens/home_screen.dart';
import 'package:arigato/widgets/continue_watching_card.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await localeNotifier.setLanguage('kk');
    await watchHistoryState.clearHistory();
  });

  tearDown(() async {
    await watchHistoryState.clearHistory();
  });

  group('1. WatchHistoryState & WatchProgressItem Tests', () {
    test('Saves progress, enforces 85% watched threshold, sorts by updatedAt, and persists', () async {
      const anime1 = AnimeModel(
        id: '101',
        title: 'Jujutsu Kaisen',
        englishTitle: 'Jujutsu Kaisen',
        romajiTitle: 'Jujutsu Kaisen',
        titleKk: 'Сиқырлы шайқас',
        posterUrl: '',
        coverUrl: '',
        computedEpisodes: 24,
      );
      const anime2 = AnimeModel(
        id: '202',
        title: 'Demon Slayer',
        englishTitle: 'Demon Slayer',
        romajiTitle: 'Kimetsu no Yaiba',
        titleKk: 'Жын жоюшы',
        posterUrl: '',
        coverUrl: '',
        computedEpisodes: 26,
      );

      final t1 = DateTime(2026, 11, 11, 10, 0);
      final t2 = DateTime(2026, 11, 11, 12, 0);
      final t3 = DateTime(2026, 11, 11, 13, 0);

      // Watch Ep 1 of anime1 to 85% -> should auto-mark ep 1 as watched
      await watchHistoryState.saveProgress(
        animeId: '101',
        title: anime1.title,
        anime: anime1,
        episodeNumber: 1,
        positionSeconds: 850,
        durationSeconds: 1000,
        selectedVoiceover: 'anilibria_ru',
        selectedLanguage: 'ru',
        updatedAt: t1,
      );

      var p1 = watchHistoryState.getProgress('101')!;
      expect(p1.watchedEpisodes, equals([1]));
      expect(p1.isEpisodeCompleted, isTrue);
      expect(p1.selectedVoiceover, 'anilibria_ru');
      expect(p1.selectedLanguage, 'ru');

      // Watch anime2 more recently -> becomes index 0
      await watchHistoryState.saveProgress(
        animeId: '202',
        title: anime2.title,
        anime: anime2,
        episodeNumber: 3,
        positionSeconds: 255,
        durationSeconds: 1020,
        selectedVoiceover: 'animevost_ru',
        selectedLanguage: 'ru',
        updatedAt: t2,
      );

      expect(watchHistoryState.items.length, 2);
      expect(watchHistoryState.items.first.animeId, '202');

      // Resume anime1 Ep 2 below 85% -> keeps ep 1 in watchedEpisodes, moves anime1 to top
      await watchHistoryState.saveProgress(
        animeId: '101',
        title: anime1.title,
        anime: anime1,
        episodeNumber: 2,
        positionSeconds: 120,
        durationSeconds: 1440,
        updatedAt: t3,
      );

      p1 = watchHistoryState.getProgress('101')!;
      expect(watchHistoryState.items.first.animeId, '101');
      expect(p1.episodeNumber, 2);
      expect(p1.positionSeconds, 120);
      expect(p1.watchedEpisodes, equals([1]));
      expect(p1.selectedVoiceover, 'anilibria_ru');

      // Reload fresh WatchHistoryState instance from SharedPreferences
      final reloaded = WatchHistoryState();
      await reloaded.loadHistory();
      expect(reloaded.items.length, 2);
      final reloadedP1 = reloaded.getProgress('101')!;
      expect(reloadedP1.episodeNumber, 2);
      expect(reloadedP1.watchedEpisodes, equals([1]));
      expect(reloadedP1.resolveAnimeModel().englishTitle, 'Jujutsu Kaisen');

      // Remove single & clear all
      await watchHistoryState.removeFromHistory('202');
      expect(watchHistoryState.items.length, 1);
      expect(watchHistoryState.getProgress('202'), isNull);

      await watchHistoryState.clearHistory();
      expect(watchHistoryState.items, isEmpty);

      final clearedReload = WatchHistoryState();
      await clearedReload.loadHistory();
      expect(clearedReload.items, isEmpty);
    });

    test('Button & badge localization keys work across kk, ru, en', () async {
      await localeNotifier.setLanguage('kk');
      expect(AppLocalizations.t('btn_watch_ep_1'), '1-серияны көру');
      expect(
        AppLocalizations.tp('btn_continue_watching_ep', {'num': '3', 'time': '12:45'}),
        'Жалғастыру: 3-серия (12:45)',
      );
      expect(AppLocalizations.tp('episode_badge_short', {'num': '3'}), '3-серия');

      await localeNotifier.setLanguage('ru');
      expect(AppLocalizations.t('btn_watch_ep_1'), 'Смотреть 1-ю серию');
      expect(
        AppLocalizations.tp('btn_continue_watching_ep', {'num': '3', 'time': '12:45'}),
        'Продолжить: 3 серия (12:45)',
      );
      expect(AppLocalizations.tp('episode_badge_short', {'num': '3'}), '3 серия');

      await localeNotifier.setLanguage('en');
      expect(AppLocalizations.t('btn_watch_ep_1'), 'Watch Episode 1');
      expect(
        AppLocalizations.tp('btn_continue_watching_ep', {'num': '3', 'time': '12:45'}),
        'Continue: Ep 3 (12:45)',
      );
      expect(AppLocalizations.tp('episode_badge_short', {'num': '3'}), 'Ep 3');
    });
  });

  group('2. ContinueWatchingCard Widget Tests', () {
    testWidgets('Renders episode, remaining time, #910029 progress bar, Play & Close buttons cleanly', (tester) async {
      bool tappedCard = false;
      bool tappedRemove = false;

      // 3-серия, duration 1440s (24:00), position 675s (11:15) -> remaining = 765s (12:45)
      final item = WatchProgressItem(
        animeId: '501',
        title: 'Frieren',
        anime: const AnimeModel(
          id: '501',
          title: 'Frieren',
          titleKk: 'Фрирен',
        ),
        episodeNumber: 3,
        positionSeconds: 675,
        durationSeconds: 1440,
        updatedAt: DateTime(2026, 11, 11),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ContinueWatchingCard(
                item: item,
                onTap: () => tappedCard = true,
                onRemove: () => tappedRemove = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Фрирен'), findsOneWidget);
      expect(find.text('3-серия • 12:45'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);

      final progressBar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progressBar.value, closeTo(675 / 1440, 0.001));
      expect(
        (progressBar.valueColor as AlwaysStoppedAnimation<Color>).value,
        const Color(0xFF910029),
      );

      // Tap close button -> should fire onRemove ONLY, NOT onTap
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(tappedRemove, isTrue);
      expect(tappedCard, isFalse);

      // Tap card -> should fire onTap
      await tester.tap(find.text('Фрирен'));
      await tester.pumpAndSettle();
      expect(tappedCard, isTrue);
    });
  });

  group('3. HomeScreen Reactive Continue Watching Section Tests', () {
    testWidgets('Hides Continue Watching when empty and shows/removes reactively on updates', (tester) async {
      const dummyAnime = AnimeModel(
        id: '777',
        title: 'Solo Leveling',
        englishTitle: 'Solo Leveling',
        titleKk: 'Жалғыз деңгей көтеру',
        computedEpisodes: 12,
      );

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('kk'), Locale('ru'), Locale('en')],
            locale: localeNotifier.locale,
            home: HomeScreen(
              initialTopAnimeFuture: Future.value([dummyAnime]),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Empty watch history -> section is hidden
      expect(find.text('Көруді жалғастыру'), findsNothing);

      // Save progress -> section immediately appears
      await watchHistoryState.saveProgress(
        animeId: '777',
        title: dummyAnime.title,
        anime: dummyAnime,
        episodeNumber: 3,
        positionSeconds: 675,
        durationSeconds: 1440,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Көруді жалғастыру'), findsOneWidget);
      expect(find.text('3-серия • 12:45'), findsOneWidget);

      // Remove via × icon -> section disappears again
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(find.text('Көруді жалғастыру'), findsNothing);
    });
  });

  group('4. AnimeDetailScreen Watch Button & Watched Episodes Tests', () {
    testWidgets('Shows 1-серияны көру when new, and Жалғастыру: X-серия (MM:SS) + Check icons when watched', (tester) async {
      const anime = AnimeModel(
        id: '', // Empty id avoids live AniList network fetch in test
        title: 'Attack on Titan',
        englishTitle: 'Attack on Titan',
        computedEpisodes: 4,
      );

      // First test unwatched state
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: [Locale('kk'), Locale('ru'), Locale('en')],
          locale: Locale('kk'),
          home: AnimeDetailScreen(
            key: ValueKey('unwatched_detail'),
            anime: anime,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('1-серияны көру'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // Now populate watch history for anime id '999'
      const trackedAnime = AnimeModel(
        id: '999',
        title: 'Attack on Titan',
        englishTitle: 'Attack on Titan',
        computedEpisodes: 4,
      );

      // Mark ep 1 as watched (>=85%), then pause at ep 2 04:15 (255s / 1440s)
      await watchHistoryState.saveProgress(
        animeId: '999',
        title: trackedAnime.title,
        anime: trackedAnime,
        episodeNumber: 1,
        positionSeconds: 1300,
        durationSeconds: 1440,
      );
      await watchHistoryState.saveProgress(
        animeId: '999',
        title: trackedAnime.title,
        anime: trackedAnime,
        episodeNumber: 2,
        positionSeconds: 255,
        durationSeconds: 1440,
      );

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: [Locale('kk'), Locale('ru'), Locale('en')],
          locale: Locale('kk'),
          home: AnimeDetailScreen(
            key: ValueKey('watched_detail'),
            anime: trackedAnime,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Жалғастыру: 2-серия (04:15)'), findsOneWidget);

      // Scroll down slightly so episodes are built in SliverList
      await tester.scrollUntilVisible(
        find.byIcon(Icons.check_circle_rounded),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();

      final checkIcon = tester.widget<Icon>(
        find.byIcon(Icons.check_circle_rounded),
      );
      expect(checkIcon.color, AppColors.accent);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });
  });

  group('5. AnimePlayerScreen initialPosition parameter test', () {
    test('Accepts initialPosition parameter cleanly', () {
      const player = AnimePlayerScreen(
        animeTitle: 'Test Anime',
        episodeTitle: 'Episode 2',
        episodeNumber: 2,
        initialPosition: 255,
        thumbnailUrl: '',
      );
      expect(player.episodeNumber, 2);
      expect(player.initialPosition, 255);
    });
  });
}
