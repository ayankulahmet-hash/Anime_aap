import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:arigato/core/localization/app_localizations.dart';
import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/data/video_repository.dart';
import 'package:arigato/models/anime.dart';
import 'package:arigato/screens/anime_player_screen.dart';

class _MockCustomAudioSource extends AudioSource {
  const _MockCustomAudioSource();

  @override
  String get id => 'custom_kz_dub';

  @override
  String displayName([String? langCode]) => 'Qazaqsha (Arigato)';

  @override
  String get language => 'kk';

  @override
  AudioSourceKind get kind => AudioSourceKind.dub;

  @override
  String get flagEmoji => '🇰🇿';

  @override
  Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) async {
    return const StreamResult(
      sourceId: 'custom_kz_dub',
      qualities: {'1080p': 'https://example.com/kz_1080.m3u8'},
    );
  }

  @override
  Future<List<int>> fetchEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) async {
    return [1, 2, 3];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    AudioSourceRegistry.resetToDefault();
    await localeNotifier.setLanguage('en');
  });

  setUp(() async {
    AudioSourceRegistry.resetToDefault();
    await localeNotifier.setLanguage('en');
  });

  tearDown(() async {
    AudioSourceRegistry.resetToDefault();
    await localeNotifier.setLanguage('en');
  });

  group('Multi-Source Audio Architecture & Registry Tests', () {
    test('AudioSourceRegistry contains all 6 audio options in priority order', () {
      final sources = AudioSourceRegistry.sources;
      expect(sources.length, 6);
      expect(sources[0].id, 'anilibria_ru');
      expect(sources[0].language, 'ru');
      expect(sources[0].kind, AudioSourceKind.dub);
      expect(sources[0].flagEmoji, '🇷🇺');
      expect(sources[0].isImplemented, isTrue);

      expect(sources[1].id, 'animevost_ru');
      expect(sources[1].language, 'ru');
      expect(sources[1].kind, AudioSourceKind.dub);
      expect(sources[1].flagEmoji, '🇷🇺');
      expect(sources[1].isImplemented, isTrue);

      expect(sources[2].id, 'kodik_ru');
      expect(sources[2].language, 'ru');
      expect(sources[2].kind, AudioSourceKind.dub);
      expect(sources[2].flagEmoji, '🇷🇺');
      expect(sources[2].isImplemented, isTrue);

      expect(sources[3].id, 'consumet_sub');
      expect(sources[3].language, 'ja');
      expect(sources[3].kind, AudioSourceKind.sub);
      expect(sources[3].flagEmoji, '🇯🇵');
      expect(sources[3].isImplemented, isTrue);

      expect(sources[4].id, 'consumet_dub');
      expect(sources[4].language, 'en');
      expect(sources[4].kind, AudioSourceKind.dub);
      expect(sources[4].flagEmoji, '🇺🇸');
      expect(sources[4].isImplemented, isTrue);

      expect(sources[5].id, 'japanese_original');
      expect(sources[5].language, 'ja');
      expect(sources[5].kind, AudioSourceKind.original);
      expect(sources[5].flagEmoji, '🇯🇵');
      expect(sources[5].isImplemented, isTrue);
    });

    test('Adding a future provider requires only a new class and one line in AudioSourceRegistry', () {
      const mockSource = _MockCustomAudioSource();
      AudioSourceRegistry.register(mockSource);

      expect(AudioSourceRegistry.sources.any((s) => s.id == 'custom_kz_dub'), isTrue);
      final found = AudioSourceRegistry.getById('custom_kz_dub');
      expect(found, isNotNull);
      expect(found!.displayName(), 'Qazaqsha (Arigato)');
      expect(found.flagEmoji, '🇰🇿');
    });

    test('PreferredAudioStorage correctly persists per-anime and global audio preferences', () async {
      await PreferredAudioStorage.setPreferredAudioForAnime('16498', 'consumet_sub');
      final perAnime = await PreferredAudioStorage.getPreferredAudioForAnime('16498');
      expect(perAnime, 'consumet_sub');

      await PreferredAudioStorage.setGlobalPreferredAudio('anilibria_ru');
      final global = await PreferredAudioStorage.getGlobalPreferredAudio();
      expect(global, 'anilibria_ru');
    });

    test('StreamResult and EpisodeStreamResult retain full backward compatibility and strict subtitles', () {
      const streamRes = EpisodeStreamResult(
        sourceId: 'consumet_sub',
        sourceType: AudioSourceType.consumetSub,
        qualities: {
          '1080p': 'https://example.com/1080.m3u8',
          '720p': 'https://example.com/720.m3u8',
        },
        subtitles: [
          SubtitleTrackInfo(label: 'English', url: 'https://example.com/sub_en.vtt'),
          SubtitleTrackInfo(label: 'Thumbnails', url: 'https://example.com/thumb.vtt'),
          SubtitleTrackInfo(label: 'Off', url: 'https://example.com/off.vtt'),
        ],
      );

      expect(streamRes.hasStream, isTrue);
      expect(streamRes.preferredQuality, '1080p');
      expect(streamRes.pickClosestQuality('720p'), '720p');
      // validVttSubtitles excludes thumbnails and off
      final validSubs = streamRes.validVttSubtitles;
      expect(validSubs.length, 1);
      expect(validSubs.first.label, 'English');
      // No fake Kazakh subtitles
      expect(validSubs.any((s) => s.label.toLowerCase().contains('kazakh')), isFalse);
    });
  });

  group('Player Settings Sheet & Fallback UI Tests', () {
    testWidgets('Settings sheet lists implemented audio sources and does not display unverified providers', (tester) async {
      const anime = AnimeModel(
        id: '16498',
        title: 'Attack on Titan',
        englishTitle: 'Attack on Titan',
        romajiTitle: 'Shingeki no Kyojin',
        computedEpisodes: 25,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AnimePlayerScreen(
              anime: anime,
              animeTitle: 'Attack on Titan',
              episodeTitle: 'Episode 1',
              episodeNumber: 1,
              thumbnailUrl: '',
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));

      // Open settings bottom sheet by finding settings icon
      final settingsBtn = find.byIcon(Icons.settings_rounded);
      expect(settingsBtn, findsOneWidget);
      await tester.tap(settingsBtn);
      await tester.pump(const Duration(milliseconds: 500));

      // Verify that all 6 audio options are displayed in settings sheet
      expect(find.text(AppLocalizations.t('player_audio_lang_label')), findsOneWidget);

      expect(find.text('AniLibria (RU, studio dub)'), findsOneWidget);
      expect(find.text('AnimeVost (RU dub)'), findsOneWidget);
      expect(find.text('DreamCast / Kodik (RU alt dub)'), findsOneWidget);
      expect(find.text('Subtitles (Original + subs)'), findsOneWidget);
      expect(find.text('English Dub'), findsOneWidget);
      expect(find.text('Japanese Original'), findsOneWidget);

      // Verify unrequested scrapers are NEVER shown
      expect(find.textContaining('AniStar'), findsNothing);
      expect(find.textContaining('AllAnime'), findsNothing);
    });

    test('Fallback banner string interpolation formats preferred and current audio correctly', () async {
      await localeNotifier.setLanguage('en');
      final bannerEn = AppLocalizations.tp('player_fallback_banner', {
        'preferred': 'Russian (AniLibria)',
        'current': 'Japanese • Sub',
      });
      expect(bannerEn, 'Russian (AniLibria) was unavailable. Playing: Japanese • Sub');

      await localeNotifier.setLanguage('ru');
      final bannerRu = AppLocalizations.tp('player_fallback_banner', {
        'preferred': 'Русский (AniLibria)',
        'current': 'Японский • Субтитры',
      });
      expect(bannerRu, 'Озвучка Русский (AniLibria) недоступна. Включена: Японский • Субтитры');

      await localeNotifier.setLanguage('kk');
      final bannerKk = AppLocalizations.tp('player_fallback_banner', {
        'preferred': 'Орысша (AniLibria)',
        'current': 'Жапонша • Субтитр',
      });
      expect(bannerKk, 'Таңдалған Орысша (AniLibria) қолжетімсіз. Қазір қосылды: Жапонша • Субтитр');
    });
  });
}
