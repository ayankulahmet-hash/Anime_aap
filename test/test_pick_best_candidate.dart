import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';

class CandidateRelease {
  final dynamic raw;
  final int id;
  final String mainTitle;
  final String englishTitle;
  final String alternativeTitle;
  final String? type;
  final int? year;
  final int? episodesTotal;

  CandidateRelease({
    required this.raw,
    required this.id,
    required this.mainTitle,
    this.englishTitle = '',
    this.alternativeTitle = '',
    this.type,
    this.year,
    this.episodesTotal,
  });

  List<String> get allTitles => [
        mainTitle,
        englishTitle,
        alternativeTitle,
      ].where((t) => t.trim().isNotEmpty).toList();
}

class VideoMatchingHelper {
  static const Set<String> _stopwords = {
    'the', 'a', 'an', 'and', 'or', 'of', 'in', 'on', 'at', 'to', 'for', 'with',
    'by', 'from', 'no', 'wa', 'ga', 'wo', 'ni', 'de', 'na', 'season', 'part',
    'tv', 'movie', 'film', 'ova', 'ona', 'special', 'act', 'second', 'first',
    'third', 'final', '2nd', '3rd', '4th', '1st', 'в', 'на', 'и', 'с', 'по',
    'из', 'к', 'о', 'от', 'для', 'не', 'сезон', 'часть', 'тв', 'фильм', 'спешл',
  };

  static String normalizeTitle(String title) {
    return title
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s\u0400-\u04FF\u3040-\u30FF\u4E00-\u9FFF]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static Set<String> extractDistinctiveTokens(String normalizedTitle) {
    final words = normalizedTitle.split(' ');
    final tokens = <String>{};
    for (final w in words) {
      final trimmed = w.trim();
      if (trimmed.length >= 2 && !_stopwords.contains(trimmed)) {
        tokens.add(trimmed);
      }
    }
    return tokens;
  }

  static int? extractSeasonNumber(String title) {
    final lower = title.toLowerCase();
    
    // "Season 2", "Сезон 2", "Маусым 2"
    final sMatch = RegExp(r'(?:season|сезон|маусым)\s*(\d+)', caseSensitive: false).firstMatch(lower);
    if (sMatch != null) return int.tryParse(sMatch.group(1)!);

    // "2nd Season", "2 сезон"
    final numSeasonMatch = RegExp(r'\b(\d+)(?:st|nd|rd|th)?\s+(?:season|сезон)\b', caseSensitive: false).firstMatch(lower);
    if (numSeasonMatch != null) return int.tryParse(numSeasonMatch.group(1)!);

    // "Part 2", "Часть 2"
    final pMatch = RegExp(r'(?:part|часть|бөлім)\s*(\d+)', caseSensitive: false).firstMatch(lower);
    if (pMatch != null) return int.tryParse(pMatch.group(1)!);

    // "Final Season", "Финал"
    if (RegExp(r'\b(?:final\s+season|последний\s+сезон|финал)\b', caseSensitive: false).hasMatch(lower)) {
      return 4;
    }

    // Explicit suffixes: II, III, IV, ТВ-2, ТВ-3
    if (RegExp(r'\b(?:ii|тв-2|2nd\s+attack)\b', caseSensitive: false).hasMatch(lower)) return 2;
    if (RegExp(r'\b(?:iii|тв-3|3rd\s+attack)\b', caseSensitive: false).hasMatch(lower)) return 3;
    if (RegExp(r'\b(?:iv|тв-4)\b', caseSensitive: false).hasMatch(lower)) return 4;

    // Trailing digit: e.g. "Название 2"
    final trailingMatch = RegExp(r'\b([2-9])(?:\s*:|$)', caseSensitive: false).firstMatch(lower);
    if (trailingMatch != null) return int.tryParse(trailingMatch.group(1)!);

    return 1;
  }

  static bool isFormatCompatible(String? anilistFormat, String? candidateType) {
    if (anilistFormat == null || candidateType == null) return true;
    final aFmt = anilistFormat.toUpperCase().trim();
    final cFmt = candidateType.toUpperCase().trim();

    final bool isAnilistMovie = aFmt == 'MOVIE';
    final bool isCandidateMovie = cFmt == 'MOVIE' || cFmt.contains('FILM');

    if (isAnilistMovie != isCandidateMovie) {
      return false;
    }
    return true;
  }

  static CandidateRelease? pickBestCandidate({
    required List<CandidateRelease> candidates,
    required String primaryTitle,
    String? englishTitle,
    String? romajiTitle,
    List<String> synonyms = const [],
    String? russianTitle,
    String? format,
    int? year,
    int? totalEpisodes,
    String? status,
  }) {
    if (candidates.isEmpty) return null;

    final targetTitles = [
      primaryTitle,
      englishTitle,
      romajiTitle,
      ...synonyms,
      russianTitle,
    ].where((t) => t != null && t.trim().isNotEmpty).map((t) => t!.trim()).toList();

    CandidateRelease? bestCandidate;
    double bestScore = 0.0;
    String bestReason = '';

    for (final cand in candidates) {
      double candBestScore = 0.0;
      String candReason = '';

      // 1. Format check
      if (!isFormatCompatible(format, cand.type)) {
        debugPrint('[MATCH] Candidate id=${cand.id} "${cand.mainTitle}" REJECTED: format mismatch (AniList=$format vs Cand=${cand.type})');
        continue;
      }

      // 2. Year check
      if (year != null && cand.year != null) {
        final diff = (year - cand.year!).abs();
        if (diff > 1) {
          debugPrint('[MATCH] Candidate id=${cand.id} "${cand.mainTitle}" REJECTED: year mismatch (AniList=$year vs Cand=${cand.year}, diff=$diff)');
          continue;
        }
      }

      // 3. Title & Token Overlap check
      for (final tTitle in targetTitles) {
        final normTarget = normalizeTitle(tTitle);
        final targetTokens = extractDistinctiveTokens(normTarget);
        if (targetTokens.isEmpty) continue;

        final targetSeason = extractSeasonNumber(tTitle);

        for (final cTitle in cand.allTitles) {
          final normCand = normalizeTitle(cTitle);
          final candTokens = extractDistinctiveTokens(normCand);
          if (candTokens.isEmpty) continue;

          // Check season agreement
          final candSeason = extractSeasonNumber(cTitle);
          if (targetSeason != candSeason) {
            continue; // Season mismatch for this title pair
          }

          // Exact match
          if (normTarget == normCand) {
            double s = 1.0;
            if (year != null && cand.year == year) s += 0.2;
            if (candBestScore < s) {
              candBestScore = s;
              candReason = 'Exact normalized match ("$normTarget")';
            }
            continue;
          }

          // Token overlap
          final overlap = targetTokens.intersection(candTokens);
          final ratio = overlap.length / targetTokens.length;

          // Require at least 0.6 overlap of distinctive tokens
          if (ratio >= 0.6) {
            double s = ratio;
            if (year != null && cand.year == year) s += 0.15;
            if (totalEpisodes != null && cand.episodesTotal != null && (totalEpisodes - cand.episodesTotal!).abs() <= 1) {
              s += 0.1;
            }
            if (candBestScore < s) {
              candBestScore = s;
              candReason = 'Token overlap ratio=${ratio.toStringAsFixed(2)} ($overlap / $targetTokens)';
            }
          }
        }
      }

      if (candBestScore >= 0.65) {
        debugPrint('[MATCH] Candidate id=${cand.id} "${cand.mainTitle}" PASSED: score=${candBestScore.toStringAsFixed(2)}, reason=$candReason');
        if (candBestScore > bestScore) {
          bestScore = candBestScore;
          bestCandidate = cand;
          bestReason = candReason;
        }
      } else {
        debugPrint('[MATCH] Candidate id=${cand.id} "${cand.mainTitle}" REJECTED: score=${candBestScore.toStringAsFixed(2)} < 0.65');
      }
    }

    if (bestCandidate != null) {
      debugPrint('[MATCH] CHOSEN candidate id=${bestCandidate.id} "${bestCandidate.mainTitle}" (score=${bestScore.toStringAsFixed(2)}, reason=$bestReason)');
    } else {
      debugPrint('[MATCH] NO CANDIDATE PASSED threshold. Returning null.');
    }

    return bestCandidate;
  }
}

void main() {
  test('Test pickBestCandidate against Attack on Titan vs Nagatoro and positive controls', () {
    final nagatoroCandidate = CandidateRelease(
      raw: {},
      id: 9329,
      mainTitle: 'Не издевайся, Нагаторо: Вторая атака',
      englishTitle: 'Ijiranaide, Nagatoro-san 2nd Attack',
      alternativeTitle: 'Не издевайся надо мной, Нагаторо [ТВ-2]',
      type: 'TV',
      year: 2023,
      episodesTotal: 12,
    );

    // 1. Attack on Titan Season 1 -> MUST BE REJECTED
    final res1 = VideoMatchingHelper.pickBestCandidate(
      candidates: [nagatoroCandidate],
      primaryTitle: 'Attack on Titan',
      englishTitle: 'Attack on Titan',
      romajiTitle: 'Shingeki no Kyojin',
      year: 2013,
      format: 'TV',
      totalEpisodes: 25,
    );
    expect(res1, isNull, reason: 'Attack on Titan Season 1 must reject Nagatoro');

    // 2. Attack on Titan Season 2 -> MUST BE REJECTED
    final res2 = VideoMatchingHelper.pickBestCandidate(
      candidates: [nagatoroCandidate],
      primaryTitle: 'Attack on Titan Season 2',
      englishTitle: 'Attack on Titan Season 2',
      romajiTitle: 'Shingeki no Kyojin Season 2',
      year: 2017,
      format: 'TV',
      totalEpisodes: 12,
    );
    expect(res2, isNull, reason: 'Attack on Titan Season 2 must reject Nagatoro');

    // 3. Positive control: Nagatoro 2nd Attack -> MUST BE ACCEPTED
    final resPos = VideoMatchingHelper.pickBestCandidate(
      candidates: [nagatoroCandidate],
      primaryTitle: "Don't Toy with Me, Miss Nagatoro 2nd Attack",
      englishTitle: "Don't Toy with Me, Miss Nagatoro 2nd Attack",
      romajiTitle: 'Ijiranaide, Nagatoro-san 2nd Attack',
      year: 2023,
      format: 'TV',
      totalEpisodes: 12,
    );
    expect(resPos, isNotNull, reason: 'Nagatoro 2nd Attack must match its own release');
    expect(resPos?.id, 9329);

    // 4. Movie vs TV control: Jujutsu Kaisen Movie vs TV
    final jjkTv = CandidateRelease(
      raw: {},
      id: 8789,
      mainTitle: 'Магическая битва',
      englishTitle: 'Jujutsu Kaisen',
      type: 'TV',
      year: 2020,
      episodesTotal: 24,
    );
    final jjkMovie = CandidateRelease(
      raw: {},
      id: 9313,
      mainTitle: 'Магическая битва 0 Фильм',
      englishTitle: 'Jujutsu Kaisen 0 Movie',
      type: 'MOVIE',
      year: 2021,
      episodesTotal: 1,
    );

    // When searching for Movie:
    final resMovie = VideoMatchingHelper.pickBestCandidate(
      candidates: [jjkTv, jjkMovie],
      primaryTitle: 'Jujutsu Kaisen 0',
      englishTitle: 'Jujutsu Kaisen 0',
      romajiTitle: 'Jujutsu Kaisen 0',
      format: 'MOVIE',
      year: 2021,
      totalEpisodes: 1,
    );
    expect(resMovie?.id, 9313, reason: 'Must choose Movie, not TV');

    // When searching for TV Series Season 1:
    final resTv = VideoMatchingHelper.pickBestCandidate(
      candidates: [jjkTv, jjkMovie],
      primaryTitle: 'Jujutsu Kaisen',
      englishTitle: 'Jujutsu Kaisen',
      romajiTitle: 'Jujutsu Kaisen',
      format: 'TV',
      year: 2020,
      totalEpisodes: 24,
    );
    expect(resTv?.id, 8789, reason: 'Must choose TV, not Movie');
  });
}

