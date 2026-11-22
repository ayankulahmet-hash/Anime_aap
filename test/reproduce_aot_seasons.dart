import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:arigato/data/anime_repository.dart';
import 'package:arigato/data/video_repository.dart';

void main() {
  test('Step 1 Reproduction: Open 3 different Attack on Titan seasons', () async {
    final seasonsToTest = [
      {'id': '16498', 'label': 'Attack on Titan Season 1'},
      {'id': '20958', 'label': 'Attack on Titan Season 2'},
      {'id': '99147', 'label': 'Attack on Titan Season 3'},
    ];

    for (final s in seasonsToTest) {
      final anilistId = s['id']!;
      final label = s['label']!;

      debugPrint('\n===============================================================');
      debugPrint('>>> USER OPENS: $label (AniList ID: $anilistId)');
      debugPrint('===============================================================');

      // 1. Fetch initial card model from AniList (as would exist on Home / Search card)
      final initialAnime = await AnimeRepository.fetchAnimeById(anilistId);
      if (initialAnime == null) {
        debugPrint('Failed to fetch AniList data for $anilistId');
        continue;
      }

      // Point 1: When card is tapped
      debugPrint(
        '[MATCH] [TAP] AniList id=${initialAnime.id}, title.romaji="${initialAnime.romajiTitle}", '
        'title.english="${initialAnime.englishTitle}", format=${initialAnime.format}, seasonYear=${initialAnime.year}',
      );

      // Point 2: What is passed to AnimeDetailScreen
      debugPrint(
        '[MATCH] [AnimeDetailScreen Received] id="${initialAnime.id}", title="${initialAnime.title}", '
        'anime.id="${initialAnime.id}", anime.title="${initialAnime.title}", anime.romaji="${initialAnime.romajiTitle}"',
      );

      // Detail screen initialization (loads full anime + season chain)
      final fullAnime = await AnimeRepository.fetchAnimeById(initialAnime.id);
      final chain = await AnimeRepository.fetchSeasonChain(fullAnime ?? initialAnime);
      debugPrint('[MATCH] [DetailScreen State] Loaded season chain (${chain.length} seasons):');
      for (final it in chain) {
        debugPrint('  -> Season ${it.seasonNumber}: id=${it.id}, title="${it.title}"');
      }

      // Point 3: User taps Watch/Play episode 1 -> Detail passes to Player
      debugPrint(
        '[MATCH] [Detail->Player Passed] anime.id="${initialAnime.id}", anime.title="${initialAnime.title}", '
        'originalTitle="${initialAnime.originalTitle}", russianTitle="${initialAnime.targetRussianTitle}", ep=1',
      );

      // Point 4: What AnimePlayerScreen receives and loads
      debugPrint(
        '[MATCH] [PlayerScreen Received] anilistId="${initialAnime.id}", format=${initialAnime.format}, '
        'year=${initialAnime.year}, episodes=${initialAnime.computedEpisodes}, ep=1 | '
        'primaryTitle="${initialAnime.title}", english="${initialAnime.englishTitle}", '
        'romaji="${initialAnime.romajiTitle}", russianTitle="${initialAnime.targetRussianTitle}"',
      );

      // Point 5: Video source resolution
      final streamResult = await VideoRepository.fetchStreamFromSource(
        sourceType: AudioSourceType.anilibriaRussian,
        animeId: initialAnime.id,
        episode: 1,
        primaryTitle: initialAnime.title,
        englishTitle: initialAnime.englishTitle,
        romajiTitle: initialAnime.romajiTitle,
        synonyms: initialAnime.synonyms,
        russianTitle: initialAnime.targetRussianTitle,
      );

      debugPrint(
        '[MATCH] [Playback Result] $label -> stream active: ${streamResult.hasStream}, '
        'qualities: ${streamResult.qualities.keys.toList()}',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}

