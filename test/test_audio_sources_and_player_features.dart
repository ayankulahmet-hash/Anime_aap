import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:arigato/core/localization/app_localizations.dart';
import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/data/video_repository.dart';
import 'package:arigato/models/anime.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() async {
    await localeNotifier.setLanguage('kk');
  });

  group('1. Audio Sources & StreamResult Verification', () {
    test('StreamResult holds url, headers, and timecodes correctly', () {
      const res = StreamResult(
        sourceId: 'anilibria_ru',
        sourceType: AudioSourceType.anilibriaRussian,
        url: 'https://example.com/stream.m3u8',
        opStart: 60,
        opEnd: 150,
        edStart: 1300,
        headers: {'Referer': 'https://example.com'},
      );

      expect(res.url, equals('https://example.com/stream.m3u8'));
      expect(res.opStart, equals(60));
      expect(res.opEnd, equals(150));
      expect(res.edStart, equals(1300));
      expect(res.hasStream, isTrue);
      expect(res.preferredUrl, equals('https://example.com/stream.m3u8'));
      expect(res.headers['Referer'], equals('https://example.com'));
    });

    test('All 6 audio sources are registered and marked as implemented', () {
      final sources = AudioSourceRegistry.sources;
      expect(sources.length, equals(6));

      for (final s in sources) {
        expect(s.isImplemented, isTrue, reason: '${s.id} must be implemented');
      }

      // Check support for both full IDs and user aliases
      expect(AudioSourceRegistry.getById('anilibria_ru'), isNotNull);
      expect(AudioSourceRegistry.getById('anilibria'), isNotNull);
      expect(AudioSourceRegistry.getById('animevost_ru'), isNotNull);
      expect(AudioSourceRegistry.getById('animevost'), isNotNull);
      expect(AudioSourceRegistry.getById('kodik_ru'), isNotNull);
      expect(AudioSourceRegistry.getById('dreamcast'), isNotNull);
      expect(AudioSourceRegistry.getById('consumet_sub'), isNotNull);
      expect(AudioSourceRegistry.getById('ru_sub'), isNotNull);
      expect(AudioSourceRegistry.getById('consumet_dub'), isNotNull);
      expect(AudioSourceRegistry.getById('en_dub'), isNotNull);
      expect(AudioSourceRegistry.getById('japanese_original'), isNotNull);
      expect(AudioSourceRegistry.getById('jp_sub'), isNotNull);
    });

    test('AllAnimeApi XOR 56 decoder works correctly on sample hex strings', () {
      // 'A' (65) ^ 56 = 121 (0x79)
      // hex "79" decodes to 'A'
      final decoded = AllAnimeApi.decodeXor56('--79');
      expect(decoded, equals('A'));

      // Test decoding without '--' prefix
      final decodedNoPrefix = AllAnimeApi.decodeXor56('79');
      expect(decodedNoPrefix, equals('A'));
    });

    test('KodikApi token handling and graceful fallback without token', () async {
      KodikApi.token = '';
      expect(KodikApi.hasToken, isFalse);

      const dummyAnime = Anime(
        id: '12345',
        title: 'Test Anime',
        englishTitle: 'Test Anime',
      );

      final result = await KodikApi.fetchStream(
        dummyAnime,
        1,
        sourceId: 'kodik_ru',
        sourceType: AudioSourceType.kodikRussian,
      );

      expect(result, isNotNull);
      expect(result!.isAnimeFound, isFalse);
      expect(result.hasStream, isFalse);
      expect(result.isServerUnreachable, isFalse);
    });

    test('VideoRepository.probeAllSourcesParallel executes concurrently without throwing', () async {
      const testAnime = Anime(
        id: '999999',
        title: 'Non Existent Anime Title XYZ',
        englishTitle: 'Non Existent Anime Title XYZ',
      );

      final token = VideoSearchToken(totalTimeout: const Duration(seconds: 2));
      final Map<String, StreamResult> found = await VideoRepository.probeAllSourcesParallel(
        anime: testAnime,
        episodeNumber: 1,
        cancelToken: token,
      );

      // Should complete gracefully without crashing or throwing
      expect(found, isA<Map<String, StreamResult>>());
    });
  });

  group('2. AnimePlayerScreen Skip Opening and Next Episode UI & Logic', () {
    test('Skip Opening button text is localized across kk, ru, en', () async {
      await localeNotifier.setLanguage('kk');
      expect(AppLocalizations.t('player_skip_opening'), equals('Опенингті өткізу ⏭'));

      await localeNotifier.setLanguage('ru');
      expect(AppLocalizations.t('player_skip_opening'), equals('Пропустить опенинг ⏭'));

      await localeNotifier.setLanguage('en');
      expect(AppLocalizations.t('player_skip_opening'), equals('Skip Opening ⏭'));
    });

    test('Next Episode button text with episode interpolation is localized', () async {
      await localeNotifier.setLanguage('kk');
      expect(
        AppLocalizations.tp('player_next_episode_btn', {'num': '2'}),
        equals('Келесі серия (2-бөлім) ⏭'),
      );

      await localeNotifier.setLanguage('ru');
      expect(
        AppLocalizations.tp('player_next_episode_btn', {'num': '2'}),
        equals('Следующая серия (2 эп.) ⏭'),
      );

      await localeNotifier.setLanguage('en');
      expect(
        AppLocalizations.tp('player_next_episode_btn', {'num': '2'}),
        equals('Next Episode (Ep 2) ⏭'),
      );
    });
  });
}
