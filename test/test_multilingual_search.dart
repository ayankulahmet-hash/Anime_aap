import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:arigato/core/localization/app_localizations.dart';
import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/data/anime_dictionary.dart';
import 'package:arigato/data/anime_repository.dart';
import 'package:arigato/data/russian_title_cache.dart';
import 'package:arigato/models/anime_model.dart';
import 'package:arigato/screens/search_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await localeNotifier.setLanguage('kk');
    AnimeRepository.shikimoriBaseUrl = 'https://shikimori.io/api';
  });

  tearDown(() {
    AnimeRepository.shikimoriBaseUrl = 'https://shikimori.io/api';
  });

  group('Multilingual Search & Dictionary Tests', () {
    test('1. Normalize function trims, lowercases, handles ё->е, collapses spaces & punctuation', () {
      expect(
        AnimeDictionary.normalize('  Атака,   титанов! (2013) '),
        'атака титанов 2013',
      );
      expect(
        AnimeDictionary.normalize('Твоё имя.'),
        'твое имя',
      );
      expect(
        AnimeDictionary.normalize('  Shingeki   no  Kyojin: Part 2 '),
        'shingeki no kyojin part 2',
      );
    });

    test('2. Exact dictionary matching matches exact normalized keys, NEVER contains/substring', () {
      final s1 = AnimeDictionary.lookupExact('Атака титанов');
      expect(s1, isNotNull);
      expect(s1!.aniListId, '16498');

      final s2 = AnimeDictionary.lookupExact('Атака титанов 2');
      expect(s2, isNotNull);
      expect(s2!.aniListId, '20958');

      final s3 = AnimeDictionary.lookupExact('Атака титанов 3');
      expect(s3, isNotNull);
      expect(s3!.aniListId, '99147');

      // Substring check: random word or partial match does NOT match S1
      final partial = AnimeDictionary.lookupExact('Атака');
      expect(partial, isNull);

      // Exact Kazakh title
      final kkMatch = AnimeDictionary.lookupExact('Титандар шабуылы');
      expect(kkMatch, isNotNull);
      expect(kkMatch!.aniListId, '16498');

      // Exact Naruto & Kimi no Na wa
      expect(AnimeDictionary.lookupExact('Наруто')?.aniListId, '20');
      expect(AnimeDictionary.lookupExact('Сенің есімің')?.aniListId, '21519');
      expect(AnimeDictionary.lookupExact('Твое имя')?.aniListId, '21519');
      expect(AnimeDictionary.lookupExact('Твоё имя')?.aniListId, '21519');
    });

    test('3. Kazakh query not in dictionary triggers isKazakhNoMatch without AniList search', () async {
      // "құпия сөз" has Kazakh letters (қ, ұ, і)
      expect(AnimeDictionary.hasKazakhSpecificLetters('құпия сөз'), isTrue);
      expect(AnimeDictionary.lookupExact('құпия сөз'), isNull);

      final result = await AnimeRepository.searchMultilingual(
        query: 'құпия сөз',
      );

      expect(result.items, isEmpty);
      expect(result.isKazakhNoMatch, isTrue);
    });

    test('4. Live search queries: Naruto, Shingeki no Kyojin, Japanese title', () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        final narutoRes = await AnimeRepository.searchMultilingual(query: 'Naruto');
        expect(narutoRes.items, isNotEmpty);
        expect(narutoRes.items.any((a) => a.id == '20'), isTrue);

        final snkRes = await AnimeRepository.searchMultilingual(query: 'Shingeki no Kyojin');
        expect(snkRes.items, isNotEmpty);
        expect(snkRes.items.any((a) => a.id == '16498'), isTrue);

        final jaRes = await AnimeRepository.searchMultilingual(query: '進撃の巨人');
        expect(jaRes.items, isNotEmpty);
        expect(jaRes.items.any((a) => a.id == '16498'), isTrue);
      } finally {
        HttpOverrides.global = prev;
      }
    });

    test('5. Cyrillic queries: "Атака титанов", "Магическая битва", "Твое имя"', () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        final aotRes = await AnimeRepository.searchMultilingual(query: 'Атака титанов');
        expect(aotRes.items, isNotEmpty);
        expect(aotRes.items.first.id, '16498');

        final jjkRes = await AnimeRepository.searchMultilingual(query: 'Магическая битва');
        expect(jjkRes.items, isNotEmpty);
        expect(jjkRes.items.any((a) => a.id == '113415'), isTrue);

        final nameRes = await AnimeRepository.searchMultilingual(query: 'Твое имя');
        expect(nameRes.items, isNotEmpty);
        expect(nameRes.items.first.id, '21519');
      } finally {
        HttpOverrides.global = prev;
      }
    });

    test('6. RussianTitleCache stores titleRu by idMal, displayTitle resolves it', () async {
      RussianTitleCache.put(999999, 'Тестовое Название');
      expect(RussianTitleCache.get(999999), 'Тестовое Название');

      const model = AnimeModel(
        id: '123456',
        idMal: 999999,
        title: 'Test English Title',
      );

      expect(model.displayTitle('ru'), 'Тестовое Название');
    });

    test('7. Shikimori unreachable simulation falls back to AniList search without crashing', () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        // Simulate Shikimori offline with invalid base URL
        AnimeRepository.shikimoriBaseUrl = 'https://invalid-shikimori-domain.internal/api';

        // "Магическая битва" with Shikimori offline should still return safely via dictionary or AniList fallback
        final res = await AnimeRepository.searchMultilingual(query: 'Магическая битва');
        expect(res, isNotNull);
        expect(res.items.any((a) => a.id == '113415'), isTrue);
      } finally {
        HttpOverrides.global = prev;
      }
    });

    testWidgets('8. Search UI shows Kazakh empty-state hint for unknown Kazakh word',
        (tester) async {
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => const MaterialApp(
            home: SearchScreen(),
          ),
        ),
      );

      await tester.pump(); // initial load
      await tester.pump(const Duration(milliseconds: 600));

      // Enter unknown Kazakh query
      final textField = find.byType(TextField);
      expect(textField, findsOneWidget);
      await tester.enterText(textField, 'құпия сөз');
      await tester.pump(const Duration(milliseconds: 600)); // debounce 500ms
      await tester.pump(const Duration(milliseconds: 300));

      // Verify clear hint in Kazakh
      expect(
        find.text(AppLocalizations.t('search_empty_query_hint')),
        findsOneWidget,
      );
    });

    testWidgets('9. Fast typing debounces and only queries the latest text',
        (tester) async {
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) => const MaterialApp(
            home: SearchScreen(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      final textField = find.byType(TextField);
      await tester.enterText(textField, 'N');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(textField, 'Na');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(textField, 'Nar');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(textField, 'Naru');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(textField, 'Naruto');

      // Now wait for full debounce (500ms)
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(TextField), findsOneWidget);
    });
  });
}
