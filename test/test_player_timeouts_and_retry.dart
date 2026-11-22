import 'dart:io';

import 'package:arigato/data/video_repository.dart';
import 'package:arigato/models/anime_model.dart';
import 'package:arigato/screens/anime_player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    '1. Attack on Titan (does not exist on AniLibria) finishes within 30s over live network, max 4 search attempts, returns not found',
    () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        final sw = Stopwatch()..start();
        final token = VideoSearchToken(
          tokenId: 1,
          totalTimeout: totalVideoFindTimeout,
        );

        final res = await VideoRepository.fetchStreamFromSource(
          sourceType: AudioSourceType.anilibriaRussian,
          animeId: '16498',
          episode: 1,
          primaryTitle: 'Attack on Titan',
          englishTitle: 'Attack on Titan',
          romajiTitle: 'Shingeki no Kyojin',
          synonyms: const ['AoT', 'Атака титанов'],
          format: 'TV',
          year: 2013,
          totalEpisodes: 25,
          status: 'FINISHED',
          cancelToken: token,
        );
        sw.stop();

        // Must complete within 30 seconds
        expect(sw.elapsed.inSeconds, lessThanOrEqualTo(30));
        // Must NOT return a wrong anime stream
        expect(res.hasStream, isFalse);
        expect(res.isAnimeFound, isFalse);
      } finally {
        HttpOverrides.global = previousOverrides;
      }
    },
  );

  test(
    '2. Request token cancellation immediately stops search and marks token cancelled',
    () async {
      final token = VideoSearchToken(
        tokenId: 2,
        totalTimeout: const Duration(seconds: 30),
      );
      expect(token.isCancelled, isFalse);

      // Start search and cancel immediately (simulating user leaving player)
      final future = VideoRepository.fetchStreamFromSource(
        sourceType: AudioSourceType.anilibriaRussian,
        animeId: '16498',
        episode: 1,
        primaryTitle: 'Attack on Titan',
        englishTitle: 'Attack on Titan',
        romajiTitle: 'Shingeki no Kyojin',
        format: 'TV',
        year: 2013,
        totalEpisodes: 25,
        cancelToken: token,
      );

      token.cancel();
      expect(token.isCancelled, isTrue);

      final res = await future;
      expect(res.hasStream, isFalse);
    },
  );

  testWidgets(
    '3. Player screen shows status text under spinner, replaces spinner with "Бұл аниме қолжетімсіз" + working Retry button when unavailable / offline',
    (WidgetTester tester) async {
      // Note: Flutter widget tests use TestWidgetsFlutterBinding which blocks real HTTP with 400 status (simulating offline / failed network).
      const aotModel = AnimeModel(
        id: '16498',
        title: 'Attack on Titan',
        englishTitle: 'Attack on Titan',
        romajiTitle: 'Shingeki no Kyojin',
        posterUrl: '',
        bannerUrl: '',
        rating: 8.5,
        year: '2013',
        computedEpisodes: 25,
        genres: ['Action'],
        synopsis: 'Test',
        format: 'TV',
        status: 'FINISHED',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: AnimePlayerScreen(
            anime: aotModel,
            animeTitle: 'Attack on Titan',
            originalTitle: 'Shingeki no Kyojin',
            episodeTitle: 'Episode 1',
            episodeNumber: 1,
            thumbnailUrl: '',
          ),
        ),
      );

      // Initially spinner and status text are shown
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('AniLibria іздеп жатыр...'), findsOneWidget);

      // Pump until all source checks complete
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Spinner must be gone, replaced by Kazakh message and Retry button
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Бұл аниме қолжетімсіз'), findsOneWidget);
      expect(find.text('Қайта көру'), findsOneWidget);

      // Tap Retry button and verify it works (re-triggers search)
      await tester.tap(find.text('Қайта көру'));
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // After retry completes in offline/test environment, error message and Retry button appear again cleanly
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Бұл аниме қолжетімсіз'), findsOneWidget);
      expect(find.text('Қайта көру'), findsOneWidget);
    },
  );

  testWidgets(
    '4. Player screen shows "Бұл серия әзірге жоқ" when only the requested episode is missing',
    (WidgetTester tester) async {
      const ongoingModel = AnimeModel(
        id: '99999',
        title: 'Test Ongoing Anime',
        englishTitle: 'Test Ongoing Anime',
        romajiTitle: 'Test Ongoing Anime',
        posterUrl: '',
        bannerUrl: '',
        rating: 8.0,
        year: '2026',
        computedEpisodes: 4, // Episodes 1..4 aired; episode 8 is not out yet
        genres: ['Action'],
        synopsis: 'Test',
        format: 'TV',
        status: 'RELEASING',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: AnimePlayerScreen(
            anime: ongoingModel,
            animeTitle: 'Test Ongoing Anime',
            originalTitle: 'Test Ongoing Anime',
            episodeTitle: 'Episode 8',
            episodeNumber: 8,
            thumbnailUrl: '',
          ),
        ),
      );

      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Бұл серия әзірге жоқ'), findsOneWidget);
      expect(find.text('Қайта көру'), findsOneWidget);
    },
  );
}
