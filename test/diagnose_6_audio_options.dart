import 'package:flutter_test/flutter_test.dart';
import 'package:arigato/data/video_repository.dart';

void main() {
  test('AudioSourceRegistry has all 6 audio options in exact order', () {
    final sources = AudioSourceRegistry.sources;
    expect(sources.length, 6);

    // 1. AniLibria (RU, studio dub)
    expect(sources[0].id, 'anilibria_ru');
    expect(sources[0].flagEmoji, '🇷🇺');
    expect(sources[0].isImplemented, true);

    // 2. AnimeVost (RU dub)
    expect(sources[1].id, 'animevost_ru');
    expect(sources[1].flagEmoji, '🇷🇺');
    expect(sources[1].isImplemented, false);

    // 3. DreamCast/Kodik (RU alternative dub)
    expect(sources[2].id, 'kodik_ru');
    expect(sources[2].flagEmoji, '🇷🇺');
    expect(sources[2].isImplemented, false);

    // 4. Subtitles (original audio + subtitles)
    expect(sources[3].id, 'consumet_sub');
    expect(sources[3].flagEmoji, '🇯🇵');
    expect(sources[3].isImplemented, true);

    // 5. English Dub
    expect(sources[4].id, 'consumet_dub');
    expect(sources[4].flagEmoji, '🇺🇸');
    expect(sources[4].isImplemented, true);

    // 6. Japanese Original
    expect(sources[5].id, 'japanese_original');
    expect(sources[5].flagEmoji, '🇯🇵');
    expect(sources[5].isImplemented, true);
  });

  test('AudioSourceType maps all 6 sources by id', () {
    expect(
      AudioSourceType.fromId('anilibria_ru'),
      AudioSourceType.anilibriaRussian,
    );
    expect(
      AudioSourceType.fromId('animevost_ru'),
      AudioSourceType.animevostRussian,
    );
    expect(
      AudioSourceType.fromId('kodik_ru'),
      AudioSourceType.kodikRussian,
    );
    expect(
      AudioSourceType.fromId('consumet_sub'),
      AudioSourceType.consumetSub,
    );
    expect(
      AudioSourceType.fromId('consumet_dub'),
      AudioSourceType.consumetDub,
    );
    expect(
      AudioSourceType.fromId('japanese_original'),
      AudioSourceType.japaneseOriginal,
    );
  });
}
