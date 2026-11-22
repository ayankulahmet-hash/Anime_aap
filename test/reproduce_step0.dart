import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:arigato/data/anime_repository.dart';

void main() {
  test('Test fetchSeasonChain for Attack on Titan seasons', () async {
    for (final id in ['16498', '20958', '99147', '110277']) {
      final anime = await AnimeRepository.fetchAnimeById(id);
      if (anime == null) {
        debugPrint('Anime $id is null');
        continue;
      }
      debugPrint('\n--- SeasonChain for id=$id, title="${anime.title}" ---');
      final chain = await AnimeRepository.fetchSeasonChain(anime);
      for (final s in chain) {
        debugPrint('  Season ${s.seasonNumber}: id=${s.id}, title="${s.title}"');
      }
    }
  });
}
