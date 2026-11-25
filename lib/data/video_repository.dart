import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../models/anime.dart';
import 'anime_dictionary.dart';
import 'api_service.dart';

/// 0. CONFIG: Consumet API конфигурациясы
/// Android эмуляторы үшін әдепкі мекенжай: http://10.0.2.2:3000
/// Өзіңіздің self-hosted инстансыңызбен ауыстыра аласыз.
const String consumetBaseUrl = 'http://10.0.2.2:3000';

/// Резервтік Consumet базалық URL тізімі
const List<String> consumetFallbackBaseUrls = <String>[
  consumetBaseUrl,
];

/// Әр сыртқы дереккөз сұранысы үшін қатаң максималды күту уақыты (4 секунд)
const Duration externalSourceTimeout = Duration(seconds: 4);

/// Әр желілік сұраныс үшін максималды күту уақыты (5 секунд)
const Duration sourceRequestTimeout = Duration(seconds: 5);

/// Бүкіл бір эпизодтың видеосын іздеу процесінің жалпы уақыт шегі (18 секунд)
const Duration totalVideoFindTimeout = Duration(seconds: 18);

/// Әр Consumet сұранысы үшін максималды күту уақыты (6 секунд)
const Duration consumetRequestTimeout = externalSourceTimeout;

class VideoSearchCancelledException implements Exception {
  const VideoSearchCancelledException();
  @override
  String toString() => 'VideoSearchCancelledException: Search was cancelled';
}

/// Іздеуді тоқтату (cancel) және жалпы 30 секундтық лимитті бақылау токені
class VideoSearchToken {
  final int tokenId;
  final DateTime deadline;
  bool _isCancelled = false;
  bool _isTimedOut = false;
  final List<http.Client> _activeClients = [];

  VideoSearchToken({
    this.tokenId = 0,
    Duration totalTimeout = totalVideoFindTimeout,
  }) : deadline = DateTime.now().add(totalTimeout);

  bool get isCancelled => _isCancelled;
  bool get isTimedOut => _isTimedOut;

  Duration get remainingTime {
    final rem = deadline.difference(DateTime.now());
    return rem.isNegative ? Duration.zero : rem;
  }

  bool get isExpired => _isCancelled || remainingTime == Duration.zero;

  void cancel({bool timedOut = false}) {
    if (timedOut) {
      _isTimedOut = true;
    }
    if (_isCancelled) return;
    _isCancelled = true;
    final clients = List<http.Client>.from(_activeClients);
    _activeClients.clear();
    for (final c in clients) {
      try {
        c.close();
      } catch (_) {}
    }
  }

  /// Әр сұранысқа максимум 10 секунд (немесе жалпы 30с лимиттен қалған уақыт) береді
  Future<http.Response> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration requestTimeout = sourceRequestTimeout,
  }) async {
    if (_isCancelled) {
      throw const VideoSearchCancelledException();
    }
    final rem = remainingTime;
    if (rem <= Duration.zero) {
      cancel(timedOut: true);
      throw TimeoutException('Total search timeout (30s) reached');
    }
    final Duration effectiveTimeout =
        rem < requestTimeout ? rem : requestTimeout;

    final client = http.Client();
    _activeClients.add(client);
    try {
      final response =
          await client.get(uri, headers: headers).timeout(effectiveTimeout);
      if (_isCancelled) {
        throw const VideoSearchCancelledException();
      }
      return response;
    } finally {
      _activeClients.remove(client);
      try {
        client.close();
      } catch (_) {}
    }
  }
}

/// Аудио дереккөз түрі (dub, sub, original)
enum AudioSourceKind {
  dub,
  sub,
  original,
}

/// Аудио / Дереккөз түрлері
enum AudioSourceType {
  anilibriaRussian('AniLibria (RU, studio dub)', 'anilibria_ru'),
  animevostRussian('AnimeVost (RU dub)', 'animevost_ru'),
  dreamcastRussian('Dream Cast (RU dub)', 'dreamcast_ru'),
  kodikRussian('DreamCast / Kodik (RU alternative dub)', 'kodik_ru'),
  consumetSub('Subtitles (original audio + subtitles)', 'consumet_sub'),
  consumetDub('English Dub', 'consumet_dub'),
  japaneseOriginal('Japanese Original', 'japanese_original');

  final String label;
  final String sourceId;
  const AudioSourceType(this.label, this.sourceId);

  static AudioSourceType? fromId(String id) {
    final lower = id.toLowerCase().trim();
    if (lower == 'anilibria_ru' || lower == 'anilibria') {
      return anilibriaRussian;
    }
    if (lower == 'animevost_ru' || lower == 'animevost') {
      return animevostRussian;
    }
    if (lower == 'dreamcast_ru' ||
        lower == 'dreamcast' ||
        lower == 'sovetromantica_ru' ||
        lower == 'sovetromantica') {
      return dreamcastRussian;
    }
    if (lower == 'original_sub' ||
        lower == 'japanese_original' ||
        lower == 'consumet_sub' ||
        lower == 'ru_sub' ||
        lower == 'sub' ||
        lower == 'subtitles' ||
        lower == 'jp_sub' ||
        lower == 'original') {
      return japaneseOriginal;
    }
    if (lower == 'english_dub' ||
        lower == 'consumet_dub' ||
        lower == 'en_dub' ||
        lower == 'dub') {
      return consumetDub;
    }
    return null;
  }
}

/// Сапа опциясы (label + .m3u8 url)
class VideoQualityOption {
  final String label;
  final String url;

  const VideoQualityOption({
    required this.label,
    required this.url,
  });
}

/// Субтитр жолы (language + .vtt url)
class SubtitleTrackInfo {
  final String label;
  final String url;

  const SubtitleTrackInfo({
    required this.label,
    required this.url,
  });
}

/// Бэкендтен немесе агрегатордан келетін нақты озвучка (Dub) опциясы
class DubTrackOption {
  final String id;
  final String name;
  final String language;
  final String kind;
  final String flagEmoji;
  final String videoUrl;
  final Map<String, String> qualities;
  final List<SubtitleTrackInfo> subtitles;
  final Map<String, String> headers;
  final int? opStart;
  final int? opEnd;
  final int? edStart;
  final bool isCustom;
  final bool isDirectSource;

  const DubTrackOption({
    required this.id,
    required this.name,
    this.language = 'ru',
    this.kind = 'dub',
    this.flagEmoji = '🎙️',
    required this.videoUrl,
    this.qualities = const {},
    this.subtitles = const [],
    this.headers = const {},
    this.opStart,
    this.opEnd,
    this.edStart,
    this.isCustom = false,
    this.isDirectSource = true,
  });

  bool get hasStream => videoUrl.isNotEmpty || qualities.isNotEmpty;

  factory DubTrackOption.fromJson(Map<String, dynamic> map) {
    final rawQualities = <String, String>{};
    if (map['qualities'] is Map) {
      for (final entry in (map['qualities'] as Map).entries) {
        final v = entry.value?.toString().trim() ?? '';
        if (v.isNotEmpty) rawQualities[entry.key.toString()] = v;
      }
    }
    final url = (map['videoUrl'] ?? map['url'] ?? '').toString().trim();
    if (rawQualities.isEmpty && url.isNotEmpty) {
      rawQualities['HD'] = url;
    }

    final rawSubs = <SubtitleTrackInfo>[];
    if (map['subtitles'] is List) {
      for (final s in (map['subtitles'] as List)) {
        if (s is Map) {
          final sUrl = (s['url'] ?? '').toString().trim();
          final sLbl = (s['label'] ?? 'Sub').toString().trim();
          if (sUrl.isNotEmpty) {
            rawSubs.add(SubtitleTrackInfo(label: sLbl, url: sUrl));
          }
        }
      }
    }

    final rawHeaders = <String, String>{};
    if (map['headers'] is Map) {
      for (final entry in (map['headers'] as Map).entries) {
        rawHeaders[entry.key.toString()] = entry.value.toString();
      }
    }

    return DubTrackOption(
      id: (map['id'] ?? '').toString().trim(),
      name: (map['name'] ?? map['dubName'] ?? 'Voiceover').toString().trim(),
      language: (map['language'] ?? 'ru').toString().trim().toLowerCase(),
      kind: (map['kind'] ?? 'dub').toString().trim().toLowerCase(),
      flagEmoji: (map['flag'] ?? '🎙️').toString(),
      videoUrl: url.isNotEmpty
          ? url
          : (rawQualities.values.isNotEmpty ? rawQualities.values.first : ''),
      qualities: rawQualities,
      subtitles: rawSubs,
      headers: rawHeaders,
      opStart: map['opStart'] is num ? (map['opStart'] as num).toInt() : null,
      opEnd: map['opEnd'] is num ? (map['opEnd'] as num).toInt() : null,
      edStart: map['edStart'] is num ? (map['edStart'] as num).toInt() : null,
      isCustom: map['isCustom'] == true,
      isDirectSource: map['isDirectSource'] != false,
    );
  }

  StreamResult toStreamResult() {
    final resolvedType =
        AudioSourceType.fromId(id) ?? AudioSourceType.anilibriaRussian;
    return StreamResult(
      sourceId: id,
      sourceType: resolvedType,
      url: videoUrl,
      qualities: qualities,
      audioSources: [name],
      subtitles: subtitles,
      headers: headers,
      opStart: opStart,
      opEnd: opEnd,
      edStart: edStart,
      isAnimeFound: true,
      isFallbackStream: false,
    );
  }
}

/// Эпизодтың нақты ағындық деректері (сапалар, субтитрлер, HTTP заголовкалар, таймкодтар)
class StreamResult {
  final String sourceId;
  final AudioSourceType sourceType;

  /// Нақты тікелей ағын сілтемесі (m3u8 немесе mp4)
  final String? url;

  /// Қолжетімді сапалар тізімі (label -> .m3u8 URL)
  final Map<String, String> qualities;

  /// Қолжетімді дыбыстама тізімі (тек нақты дерек қайтарған көздер)
  final List<String> audioSources;

  /// Субтитрлер (тек нақты .vtt жолдары бар болса ғана)
  final List<SubtitleTrackInfo> subtitles;

  /// Видео ойнатушыға қажетті HTTP заголовкалар (Referer, User-Agent)
  final Map<String, String> headers;

  /// Опенинг басталу секунды (timecode start)
  final int? opStart;

  /// Опенинг аяқталу секунды (timecode stop)
  final int? opEnd;

  /// Эндинг басталу секунды (timecode start)
  final int? edStart;

  /// AniLibria/дереккөз тарапынан аймақтық немесе авторлық құқықпен блокталған ба
  final bool isBlockedByRegion;

  /// Тек hard-coded субтитрлері бар ма (онда Subtitles бөлімі жасырылады)
  final bool hasHardcodedSubtitles;

  /// Аниме дереккөзден табылды ма (релиз сәйкес келді ме)
  final bool isAnimeFound;

  /// Аниме табылды, бірақ сұралған эпизод дереккөзде әзірге жоқ па
  final bool isEpisodeMissing;

  /// Серверге қосылу сәтсіз аяқталды ма (connection refused, network error, 5xx)
  final bool isServerUnreachable;

  /// Негізгі дереккөз табылмай/бұғатталып, резервтік (AniLibria HLS) ағын берілді ме
  final bool isFallbackStream;

  const StreamResult({
    this.sourceId = 'anilibria_ru',
    this.sourceType = AudioSourceType.anilibriaRussian,
    this.url,
    this.qualities = const {},
    this.audioSources = const ['Russian (AniLibria)'],
    this.subtitles = const [],
    this.headers = const {},
    this.opStart,
    this.opEnd,
    this.edStart,
    this.isBlockedByRegion = false,
    this.hasHardcodedSubtitles = false,
    this.isAnimeFound = false,
    this.isEpisodeMissing = false,
    this.isServerUnreachable = false,
    this.isFallbackStream = false,
  });

  bool get hasStream => (url != null && url!.isNotEmpty) || qualities.isNotEmpty;

  /// Тек нақты .vtt немесе бэкенд проксиленген субтитр жолдары
  List<SubtitleTrackInfo> get validVttSubtitles {
    if (hasHardcodedSubtitles) return const [];
    return subtitles.where((s) {
      final lowerUrl = s.url.toLowerCase();
      final lowerLabel = s.label.toLowerCase();
      return (lowerUrl.contains('.vtt') ||
              lowerUrl.contains('/api/proxy/subtitle')) &&
          !lowerLabel.contains('thumbnail') &&
          lowerLabel != 'off';
    }).toList();
  }

  String? get preferredQuality {
    if (qualities.containsKey('1080p')) return '1080p';
    if (qualities.containsKey('720p')) return '720p';
    if (qualities.containsKey('480p')) return '480p';
    if (qualities.containsKey('360p')) return '360p';
    if (qualities.containsKey('default')) return 'default';
    return qualities.keys.isNotEmpty ? qualities.keys.first : null;
  }

  String? get preferredUrl {
    if (url != null && url!.isNotEmpty) return url;
    final key = preferredQuality;
    return key != null ? qualities[key] : null;
  }

  /// Алдыңғы таңдалған сапаға ең жақын сапаны табу
  String? pickClosestQuality(String? targetQuality) {
    if (qualities.isEmpty) return null;
    if (targetQuality != null && qualities.containsKey(targetQuality)) {
      return targetQuality;
    }

    int? parseRes(String q) {
      final match = RegExp(r'(\d{3,4})').firstMatch(q);
      return match != null ? int.tryParse(match.group(1)!) : null;
    }

    final int? targetRes =
        targetQuality != null ? parseRes(targetQuality) : null;
    if (targetRes != null) {
      String? bestKey;
      int bestDiff = 999999;
      for (final key in qualities.keys) {
        final int? res = parseRes(key);
        if (res != null) {
          final int diff = (res - targetRes).abs();
          if (diff < bestDiff) {
            bestDiff = diff;
            bestKey = key;
          }
        }
      }
      if (bestKey != null) return bestKey;
    }

    return preferredQuality;
  }

  StreamResult copyWith({
    String? sourceId,
    AudioSourceType? sourceType,
    String? url,
    Map<String, String>? qualities,
    List<String>? audioSources,
    List<SubtitleTrackInfo>? subtitles,
    Map<String, String>? headers,
    int? opStart,
    int? opEnd,
    int? edStart,
    bool? isBlockedByRegion,
    bool? hasHardcodedSubtitles,
    bool? isAnimeFound,
    bool? isEpisodeMissing,
    bool? isServerUnreachable,
    bool? isFallbackStream,
  }) {
    return StreamResult(
      sourceId: sourceId ?? this.sourceId,
      sourceType: sourceType ?? this.sourceType,
      url: url ?? this.url,
      qualities: qualities ?? this.qualities,
      audioSources: audioSources ?? this.audioSources,
      subtitles: subtitles ?? this.subtitles,
      headers: headers ?? this.headers,
      opStart: opStart ?? this.opStart,
      opEnd: opEnd ?? this.opEnd,
      edStart: edStart ?? this.edStart,
      isBlockedByRegion: isBlockedByRegion ?? this.isBlockedByRegion,
      hasHardcodedSubtitles:
          hasHardcodedSubtitles ?? this.hasHardcodedSubtitles,
      isAnimeFound: isAnimeFound ?? this.isAnimeFound,
      isEpisodeMissing: isEpisodeMissing ?? this.isEpisodeMissing,
      isServerUnreachable: isServerUnreachable ?? this.isServerUnreachable,
      isFallbackStream: isFallbackStream ?? this.isFallbackStream,
    );
  }
}

/// Бұрынғы код және тесттермен толық үйлесімділік үшін EpisodeStreamResult
class EpisodeStreamResult extends StreamResult {
  const EpisodeStreamResult({
    super.sourceId = 'anilibria_ru',
    super.sourceType = AudioSourceType.anilibriaRussian,
    super.url,
    super.qualities = const {},
    super.audioSources = const ['Russian (AniLibria)'],
    super.subtitles = const [],
    super.headers = const {},
    super.opStart,
    super.opEnd,
    super.edStart,
    super.isBlockedByRegion = false,
    super.hasHardcodedSubtitles = false,
    super.isAnimeFound = false,
    super.isEpisodeMissing = false,
    super.isServerUnreachable = false,
    super.isFallbackStream = false,
  });

  @override
  EpisodeStreamResult copyWith({
    String? sourceId,
    AudioSourceType? sourceType,
    String? url,
    Map<String, String>? qualities,
    List<String>? audioSources,
    List<SubtitleTrackInfo>? subtitles,
    Map<String, String>? headers,
    int? opStart,
    int? opEnd,
    int? edStart,
    bool? isBlockedByRegion,
    bool? hasHardcodedSubtitles,
    bool? isAnimeFound,
    bool? isEpisodeMissing,
    bool? isServerUnreachable,
    bool? isFallbackStream,
  }) {
    return EpisodeStreamResult(
      sourceId: sourceId ?? this.sourceId,
      sourceType: sourceType ?? this.sourceType,
      url: url ?? this.url,
      qualities: qualities ?? this.qualities,
      audioSources: audioSources ?? this.audioSources,
      subtitles: subtitles ?? this.subtitles,
      headers: headers ?? this.headers,
      opStart: opStart ?? this.opStart,
      opEnd: opEnd ?? this.opEnd,
      edStart: edStart ?? this.edStart,
      isBlockedByRegion: isBlockedByRegion ?? this.isBlockedByRegion,
      hasHardcodedSubtitles:
          hasHardcodedSubtitles ?? this.hasHardcodedSubtitles,
      isAnimeFound: isAnimeFound ?? this.isAnimeFound,
      isEpisodeMissing: isEpisodeMissing ?? this.isEpisodeMissing,
      isServerUnreachable: isServerUnreachable ?? this.isServerUnreachable,
      isFallbackStream: isFallbackStream ?? this.isFallbackStream,
    );
  }
}

/// AniLibria және басқа дереккөздерден келетін кандидат релиз моделі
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

  factory CandidateRelease.fromV1(Map<dynamic, dynamic> map) {
    final idVal = (map['id'] is num)
        ? (map['id'] as num).toInt()
        : int.tryParse(map['id']?.toString() ?? '') ?? 0;
    final nameObj = map['name'];
    final mainTitle = (nameObj is Map ? (nameObj['main']?.toString() ?? '') : '').trim();
    final englishTitle = (nameObj is Map ? (nameObj['english']?.toString() ?? '') : '').trim();
    final altTitle = (nameObj is Map ? (nameObj['alternative']?.toString() ?? '') : '').trim();

    final typeObj = map['type'];
    final typeVal = (typeObj is Map ? typeObj['value']?.toString() : typeObj?.toString())
        ?.toUpperCase()
        .trim();
    final yearVal = (map['year'] is num)
        ? (map['year'] as num).toInt()
        : int.tryParse(map['year']?.toString() ?? '');
    final epTotal = (map['episodes_total'] is num)
        ? (map['episodes_total'] as num).toInt()
        : int.tryParse(map['episodes_total']?.toString() ?? '');

    return CandidateRelease(
      raw: map,
      id: idVal,
      mainTitle: mainTitle,
      englishTitle: englishTitle,
      alternativeTitle: altTitle,
      type: typeVal,
      year: yearVal,
      episodesTotal: epTotal,
    );
  }

  factory CandidateRelease.fromV3(Map<dynamic, dynamic> map) {
    final idVal = (map['id'] is num)
        ? (map['id'] as num).toInt()
        : int.tryParse(map['id']?.toString() ?? '') ?? 0;
    final namesObj = map['names'];
    final ruTitle = (namesObj is Map ? (namesObj['ru']?.toString() ?? '') : '').trim();
    final enTitle = (namesObj is Map ? (namesObj['en']?.toString() ?? '') : '').trim();
    final altTitle = (namesObj is Map ? (namesObj['alternative']?.toString() ?? '') : '').trim();

    final typeObj = map['type'];
    final typeVal = (typeObj is Map ? typeObj['value']?.toString() : typeObj?.toString())
        ?.toUpperCase()
        .trim();
    final seasonObj = map['season'];
    final yearVal = seasonObj is Map
        ? (seasonObj['year'] is num
            ? (seasonObj['year'] as num).toInt()
            : int.tryParse(seasonObj['year']?.toString() ?? ''))
        : null;
    final epTotal = typeObj is Map && typeObj['episodes'] is num
        ? (typeObj['episodes'] as num).toInt()
        : null;

    return CandidateRelease(
      raw: map,
      id: idVal,
      mainTitle: ruTitle,
      englishTitle: enTitle,
      alternativeTitle: altTitle,
      type: typeVal,
      year: yearVal,
      episodesTotal: epTotal,
    );
  }

  List<String> get allTitles => [
        mainTitle,
        englishTitle,
        alternativeTitle,
      ].where((t) => t.trim().isNotEmpty).toList();
}

/// Аниме мен дереккөз арасындағы қатаң сәйкестендіру логикасы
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
        .replaceAll(
          RegExp(r'[^\w\s\u0400-\u04FF\u3040-\u30FF\u4E00-\u9FFF]', unicode: true),
          ' ',
        )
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
    final sMatch = RegExp(r'(?:season|сезон|маусым)\s*(\d+)', caseSensitive: false)
        .firstMatch(lower);
    if (sMatch != null) return int.tryParse(sMatch.group(1)!);

    // "2nd Season", "2 сезон"
    final numSeasonMatch = RegExp(
      r'\b(\d+)(?:st|nd|rd|th)?\s+(?:season|сезон)\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (numSeasonMatch != null) return int.tryParse(numSeasonMatch.group(1)!);

    // "Part 2", "Часть 2"
    final pMatch =
        RegExp(r'(?:part|часть|бөлім)\s*(\d+)', caseSensitive: false).firstMatch(lower);
    if (pMatch != null) return int.tryParse(pMatch.group(1)!);

    // "Final Season", "Финал"
    if (RegExp(r'\b(?:final\s+season|последний\s+сезон|финал)\b', caseSensitive: false)
        .hasMatch(lower)) {
      return 4;
    }

    // Explicit suffixes: II, III, IV, ТВ-2, ТВ-3
    if (RegExp(r'\b(?:ii|тв-2|2nd\s+attack)\b', caseSensitive: false).hasMatch(lower)) {
      return 2;
    }
    if (RegExp(r'\b(?:iii|тв-3|3rd\s+attack)\b', caseSensitive: false).hasMatch(lower)) {
      return 3;
    }
    if (RegExp(r'\b(?:iv|тв-4)\b', caseSensitive: false).hasMatch(lower)) {
      return 4;
    }

    // Trailing digit: e.g. "Название 2"
    final trailingMatch =
        RegExp(r'\b([2-9])(?:\s*:|$)', caseSensitive: false).firstMatch(lower);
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
        continue;
      }

      // 2. Year check (tolerance +-1)
      if (year != null && cand.year != null) {
        final diff = (year - cand.year!).abs();
        if (diff > 1) {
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

          // Season agreement
          final candSeason = extractSeasonNumber(cTitle);
          if (targetSeason != candSeason) {
            continue;
          }

          // Exact normalized match
          if (normTarget == normCand) {
            double s = 1.0;
            if (year != null && cand.year == year) s += 0.2;
            if (candBestScore < s) {
              candBestScore = s;
              candReason = 'Exact match ("$normTarget")';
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
            if (totalEpisodes != null &&
                cand.episodesTotal != null &&
                (totalEpisodes - cand.episodesTotal!).abs() <= 1) {
              s += 0.1;
            }
            if (candBestScore < s) {
              candBestScore = s;
              candReason =
                  'Token overlap ratio=${ratio.toStringAsFixed(2)} ($overlap / $targetTokens)';
            }
          }
        }
      }

      if (candBestScore >= 0.65) {
        if (candBestScore > bestScore) {
          bestScore = candBestScore;
          bestCandidate = cand;
          bestReason = candReason;
        }
      }
    }

    if (bestCandidate != null) {
      debugPrint(
        '[DIAG][Matching] Chosen candidate id=${bestCandidate.id} "${bestCandidate.mainTitle}" (score=${bestScore.toStringAsFixed(2)}, reason=$bestReason)',
      );
    }

    return bestCandidate;
  }
}

/// 1. SOURCE ABSTRACTION: Бірыңғай видео дереккөз интерфейсі
abstract class VideoSource {
  Future<EpisodeStreamResult> fetchStreamLegacy({
    required String animeId,
    required int episodeNumber,
    required AudioSourceType audio,
    String primaryTitle = '',
    String? englishTitle,
    String? romajiTitle,
    List<String> synonyms = const [],
    String? russianTitle,
    String? format,
    int? year,
    int? totalEpisodes,
    String? status,
    VideoSearchToken? cancelToken,
  });
}

/// 1. ABSTRACT AUDIO SOURCE: Бірыңғай аудио/дыбыстама интерфейсі
abstract class AudioSource {
  const AudioSource();

  /// Бірегей ID (мысалы: 'anilibria_ru', 'consumet_sub', 'consumet_dub')
  String get id;

  /// Оқшауланған көрсетілетін атау (localized display name)
  String displayName([String? langCode]);

  /// Тіл коды (мысалы: 'ru', 'ja', 'en')
  String get language;

  /// Дыбыс түрі (dub, sub, original)
  AudioSourceKind get kind;

  /// Ел жалауы немесе белгіше (мысалы: '🇷🇺', '🇯🇵', '🇺🇸')
  String get flagEmoji;

  /// Бұл провайдер іске асырылған ба (жақында қосылатындар үшін false)
  bool get isImplemented => true;

  /// Берілген аниме мен эпизод үшін видео ағынын іздеу
  Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  });

  /// Берілген анимедегі қолжетімді эпизод нөмірлерін алу
  Future<List<int>> fetchEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  });
}

/// AniLibria орысша дыбыстама дереккөзі
class AniLibriaSource extends AudioSource implements VideoSource {
  const AniLibriaSource();

  @override
  String get id => 'anilibria_ru';

  @override
  String displayName([String? langCode]) {
    return AppLocalizations.t('audio_opt_anilibria');
  }

  @override
  String get language => 'ru';

  @override
  AudioSourceKind get kind => AudioSourceKind.dub;

  @override
  String get flagEmoji => '🇷🇺';

  @override
  bool get isImplemented => true;

  @override
  Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) async {
    final String cleanId = anime.id.trim();
    if (!ApiService.isValidAnilistId(cleanId)) {
      return StreamResult(
        sourceId: id,
        sourceType: AudioSourceType.anilibriaRussian,
        isAnimeFound: false,
      );
    }

    final String primaryTitle = anime.englishTitle.isNotEmpty
        ? anime.englishTitle
        : (anime.romajiTitle.isNotEmpty ? anime.romajiTitle : anime.title);
    final aggregated = await ApiService.fetchAggregatedEpisodeDubs(
      animeId: cleanId,
      episodeNumber: episode,
      title: primaryTitle,
      englishTitle: anime.englishTitle,
      romajiTitle: anime.romajiTitle,
      year: int.tryParse(anime.year),
      format: anime.format,
      totalEpisodes: anime.computedEpisodes > 0 ? anime.computedEpisodes : null,
    );

    if (aggregated == null ||
        aggregated['status'] == 'none' ||
        aggregated['dubs'] is! List) {
      return StreamResult(
        sourceId: id,
        sourceType: AudioSourceType.anilibriaRussian,
        isAnimeFound: false,
      );
    }

    for (final raw in (aggregated['dubs'] as List).whereType<Map>()) {
      final dub = DubTrackOption.fromJson(Map<String, dynamic>.from(raw));
      if (dub.id == 'anilibria_ru' && dub.hasStream) {
        return dub.toStreamResult();
      }
    }

    return StreamResult(
      sourceId: id,
      sourceType: AudioSourceType.anilibriaRussian,
      isAnimeFound: false,
    );
  }

  @override
  Future<List<int>> fetchEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) {
    return VideoRepository.fetchAniLibriaEpisodeNumbers(
      anime,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<EpisodeStreamResult> fetchStreamLegacy({
    required String animeId,
    required int episodeNumber,
    required AudioSourceType audio,
    String primaryTitle = '',
    String? englishTitle,
    String? romajiTitle,
    List<String> synonyms = const [],
    String? russianTitle,
    String? format,
    int? year,
    int? totalEpisodes,
    String? status,
    VideoSearchToken? cancelToken,
  }) {
    return VideoRepository.fetchAniLibriaStream(
      primaryTitle: primaryTitle,
      englishTitle: englishTitle,
      romajiTitle: romajiTitle,
      synonyms: synonyms,
      russianTitle: russianTitle,
      format: format,
      year: year,
      totalEpisodes: totalEpisodes,
      status: status,
      episode: episodeNumber,
      cancelToken: cancelToken,
    );
  }
}

/// -------------------------------------------------------------
/// 1. AnimeVost API көмекші сервисі (api.animevost.org / api.vost.pw)
/// -------------------------------------------------------------
class AnimeVostApi {
  static const String baseUrl = 'https://api.animevost.org/v1';
  static const String fallbackUrl = 'https://api.vost.pw/v1';

  /// Shikimori немесе жергілікті сөздік арқылы анименің таза орысша атауын алу
  static Future<String?> getRussianTitle(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) async {
    if (anime.titleRu != null && anime.titleRu!.trim().isNotEmpty) {
      return anime.titleRu!.trim();
    }
    final dict1 = AnimeDictionary.getRussianTitleById(anime.id);
    if (dict1 != null && dict1.isNotEmpty) return dict1;

    final primary = anime.title.isNotEmpty ? anime.title : anime.englishTitle;
    final dict2 = AnimeDictionary.getRussianTitle(primary);
    if (dict2 != null && dict2.isNotEmpty) return dict2;

    if (anime.englishTitle.isNotEmpty) {
      final dict3 = AnimeDictionary.getRussianTitle(anime.englishTitle);
      if (dict3 != null && dict3.isNotEmpty) return dict3;
    }

    if (anime.romajiTitle.isNotEmpty) {
      final dict4 = AnimeDictionary.getRussianTitle(anime.romajiTitle);
      if (dict4 != null && dict4.isNotEmpty) return dict4;
    }

    // Shikimori API арқылы ресми орысша атауын іздеу (қатаң 6 секунд шектеу)
    try {
      final searchKey = primary.isNotEmpty ? primary : anime.englishTitle;
      if (searchKey.trim().isEmpty) return null;
      final uri = Uri.parse(
        'https://shikimori.one/api/animes?search=${Uri.encodeComponent(searchKey)}&limit=5',
      );
      final http.Response res = cancelToken != null
          ? await cancelToken.get(
              uri,
              headers: const {'User-Agent': 'Mozilla/5.0'},
              requestTimeout: externalSourceTimeout,
            )
          : await http
              .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
              .timeout(const Duration(seconds: 6));

      if (res.statusCode == 200) {
        final decoded = json.decode(utf8.decode(res.bodyBytes));
        if (decoded is List && decoded.isNotEmpty) {
          for (final item in decoded) {
            if (item is Map &&
                item['russian'] != null &&
                item['russian'].toString().trim().isNotEmpty) {
              return item['russian'].toString().trim();
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// AnimeVost іздеу және плейлисттен сәйкес серияның .mp4 сілтемесін алу
  static Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    required String sourceId,
    required AudioSourceType sourceType,
    VideoSearchToken? cancelToken,
  }) async {
    final List<String> candidateQueries = [];
    void addCandidate(String? t) {
      if (t == null) return;
      final clean = t.trim();
      if (clean.isEmpty) return;
      if (!candidateQueries.contains(clean)) {
        candidateQueries.add(clean);
      }
      final stripped = clean
          .replaceAll(RegExp(r'[\(\[\{].*?[\)\]\}]'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (stripped.isNotEmpty && !candidateQueries.contains(stripped)) {
        candidateQueries.add(stripped);
      }
      if (clean.contains(':')) {
        final prefix = clean.split(':').first.trim();
        if (prefix.isNotEmpty && !candidateQueries.contains(prefix)) {
          candidateQueries.add(prefix);
        }
      }
      if (clean.contains(' - ')) {
        final prefix = clean.split(' - ').first.trim();
        if (prefix.isNotEmpty && !candidateQueries.contains(prefix)) {
          candidateQueries.add(prefix);
        }
      }
    }

    final ruTitle = await getRussianTitle(anime, cancelToken: cancelToken);
    addCandidate(ruTitle);
    addCandidate(anime.titleRu);
    addCandidate(anime.title);
    addCandidate(anime.englishTitle);
    addCandidate(anime.romajiTitle);
    for (final syn in anime.synonyms) {
      addCandidate(syn);
    }

    final int maxQueries =
        candidateQueries.length < 2 ? candidateQueries.length : 2;
    final client = http.Client();
    try {
      int? matchedAnimeId;
      for (int i = 0; i < maxQueries; i++) {
        final query = candidateQueries[i];
        if (cancelToken != null && cancelToken.isExpired) break;
        try {
          final uri = Uri.parse('$baseUrl/search');
          final res = await client
              .post(
                uri,
                body: {'name': query},
                headers: const {
                  'Content-Type': 'application/x-www-form-urlencoded',
                  'User-Agent': 'Mozilla/5.0',
                },
              )
              .timeout(const Duration(seconds: 6));

          if (res.statusCode == 200) {
            final d = json.decode(utf8.decode(res.bodyBytes));
            if (d is Map && d['data'] is List && (d['data'] as List).isNotEmpty) {
              final list = d['data'] as List;
              matchedAnimeId = int.tryParse(list[0]['id'].toString());
              if (matchedAnimeId != null) break;
            }
          }
        } on TimeoutException catch (e) {
          debugPrint('[AnimeVostApi] Search timeout ($query): $e');
          break;
        } catch (e) {
          debugPrint('[AnimeVostApi] Search network error ($query): $e');
          break;
        }
      }

      if (matchedAnimeId == null) {
        return StreamResult(
          sourceId: sourceId,
          sourceType: sourceType,
          isAnimeFound: false,
          isEpisodeMissing: false,
        );
      }

      // Playlist сұрату (POST, id: animeId, қатаң 6 секунд шектеу)
      if (cancelToken == null || !cancelToken.isExpired) {
        try {
          final uri = Uri.parse('$baseUrl/playlist');
          final res = await client
              .post(
                uri,
                body: {'id': matchedAnimeId.toString()},
                headers: const {
                  'Content-Type': 'application/x-www-form-urlencoded',
                  'User-Agent': 'Mozilla/5.0',
                },
              )
              .timeout(const Duration(seconds: 6));

          if (res.statusCode == 200) {
            final pl = json.decode(utf8.decode(res.bodyBytes));
            if (pl is List && pl.isNotEmpty) {
              Map? matchedEpItem;
              for (final item in pl) {
                if (item is Map) {
                  final nameStr = item['name']?.toString() ?? '';
                  final numMatch = RegExp(r'(\d+)').firstMatch(nameStr);
                  final int? epNum =
                      numMatch != null ? int.tryParse(numMatch.group(1)!) : null;
                  if (epNum == episode) {
                    matchedEpItem = item;
                    break;
                  }
                }
              }

              matchedEpItem ??= (episode > 0 && episode <= pl.length)
                  ? pl[episode - 1] as Map?
                  : pl.first as Map?;

              if (matchedEpItem != null) {
                String? hd = matchedEpItem['hd']
                    ?.toString()
                    .replaceAll(r'\/', '/')
                    .trim();
                String? std = matchedEpItem['std']
                    ?.toString()
                    .replaceAll(r'\/', '/')
                    .trim();
                if (hd != null && hd.startsWith('//')) hd = 'https:$hd';
                if (std != null && std.startsWith('//')) std = 'https:$std';
                final Map<String, String> qualities = {};
                if (hd != null && hd.isNotEmpty) qualities['720p'] = hd;
                if (std != null && std.isNotEmpty) qualities['480p'] = std;

                final String? chosenUrl =
                    (hd != null && hd.isNotEmpty) ? hd : std;
                if (chosenUrl != null && chosenUrl.isNotEmpty) {
                  return StreamResult(
                    sourceId: sourceId,
                    sourceType: sourceType,
                    url: chosenUrl,
                    qualities: qualities,
                    audioSources: [sourceType.label],
                    isAnimeFound: true,
                    isEpisodeMissing: false,
                  );
                }
              }

              return StreamResult(
                sourceId: sourceId,
                sourceType: sourceType,
                isAnimeFound: true,
                isEpisodeMissing: true,
              );
            }
          }
        } on TimeoutException catch (e) {
          debugPrint('[AnimeVostApi] Playlist timeout: $e');
          return StreamResult(
            sourceId: sourceId,
            sourceType: sourceType,
            isServerUnreachable: true,
          );
        } catch (e) {
          debugPrint('[AnimeVostApi] Playlist error: $e');
          return StreamResult(
            sourceId: sourceId,
            sourceType: sourceType,
            isServerUnreachable: true,
          );
        }
      }
    } finally {
      client.close();
    }
    return StreamResult(
      sourceId: sourceId,
      sourceType: sourceType,
      isAnimeFound: false,
      isEpisodeMissing: false,
    );
  }
}

/// -------------------------------------------------------------
/// 2. AllAnime GraphQL API + XOR 56 Decoder көмекші сервисі
/// -------------------------------------------------------------
class AllAnimeApi {
  static const String graphqlEndpoint = 'https://api.allanime.day/api';

  /// XOR 56 Декодері: -- белгісінен басталса, оны алып тастап, әр 2 hex символды hex ^ 56 арқылы декодтау
  static String decodeXor56(String raw) {
    String hex = raw.trim();
    if (hex.startsWith('--')) {
      hex = hex.substring(2);
    }
    final buffer = StringBuffer();
    for (int i = 0; i + 1 < hex.length; i += 2) {
      try {
        final byte = int.parse(hex.substring(i, i + 2), radix: 16);
        buffer.writeCharCode(byte ^ 56);
      } catch (_) {
        break;
      }
    }
    return buffer.toString();
  }

  /// AllAnime GraphQL API арқылы видео ағынын табу
  static Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    required String translationType, // "dub" немесе "sub"
    required String sourceId,
    required AudioSourceType sourceType,
    VideoSearchToken? cancelToken,
  }) async {
    final client = http.Client();
    try {
      final List<String> searchCandidates = [];
      if (anime.title.isNotEmpty) searchCandidates.add(anime.title);
      if (anime.englishTitle.isNotEmpty && !searchCandidates.contains(anime.englishTitle)) {
        searchCandidates.add(anime.englishTitle);
      }
      if (anime.romajiTitle.isNotEmpty && !searchCandidates.contains(anime.romajiTitle)) {
        searchCandidates.add(anime.romajiTitle);
      }

      String? showId;
      for (final query in searchCandidates) {
        if (cancelToken != null && cancelToken.isExpired) break;
        final searchBody = json.encode({
          'query': r'''
query ($search: SearchInput, $limit: Int, $page: Int, $translationType: VaildTranslationTypeEnumType, $countryOrigin: VaildCountryOriginEnumType) {
  shows(search: $search, limit: $limit, page: $page, translationType: $translationType, countryOrigin: $countryOrigin) {
    edges {
      _id
      name
      englishName
      availableEpisodesDetail
    }
  }
}
''',
          'variables': {
            'search': {'query': query},
            'limit': 5,
            'page': 1,
            'translationType': translationType,
          },
        });

        try {
          final res = await client
              .post(
                Uri.parse(graphqlEndpoint),
                headers: const {
                  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
                  'Referer': 'https://allanime.to',
                  'Content-Type': 'application/json',
                },
                body: searchBody,
              )
              .timeout(const Duration(seconds: 6));

          if (res.statusCode == 200) {
            final data = json.decode(utf8.decode(res.bodyBytes));
            final edges = data?['data']?['shows']?['edges'];
            if (edges is List && edges.isNotEmpty) {
              showId = edges[0]?['_id']?.toString();
              if (showId != null && showId.isNotEmpty) break;
            }
          }
        } on TimeoutException catch (e) {
          debugPrint('[AllAnimeApi] Search timeout ($query): $e');
          break;
        } catch (e) {
          debugPrint('[AllAnimeApi] Search error ($query): $e');
          break;
        }
      }

      if (showId != null &&
          showId.isNotEmpty &&
          (cancelToken == null || !cancelToken.isExpired)) {
        final epBody = json.encode({
          'query': r'''
query ($showId: String!, $translationType: VaildTranslationTypeEnumType!, $episodeString: String!) {
  episode(showId: $showId, translationType: $translationType, episodeString: $episodeString) {
    sourceUrls
  }
}
''',
          'variables': {
            'showId': showId,
            'translationType': translationType,
            'episodeString': '$episode',
          },
        });

        final epRes = await client
            .post(
              Uri.parse(graphqlEndpoint),
              headers: const {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
                'Referer': 'https://allanime.to',
                'Content-Type': 'application/json',
              },
              body: epBody,
            )
            .timeout(const Duration(seconds: 6));

        if (epRes.statusCode == 200) {
          final epData = json.decode(utf8.decode(epRes.bodyBytes));
          final sourceUrls = epData?['data']?['episode']?['sourceUrls'];
          if (sourceUrls is List && sourceUrls.isNotEmpty) {
            for (final s in sourceUrls) {
              if (cancelToken != null && cancelToken.isExpired) break;
              if (s is Map && s['sourceUrl'] != null) {
                final rawUrl = s['sourceUrl'].toString();
                final decoded = decodeXor56(rawUrl);
                if (decoded.contains('/apivtwo/clock')) {
                  String clockUrl =
                      decoded.replaceAll('/apivtwo/clock', '/apivtwo/clock.json');
                  if (clockUrl.startsWith('/')) {
                    clockUrl = 'https://allanime.day$clockUrl';
                  }
                  final clockRes = await client
                      .get(
                        Uri.parse(clockUrl),
                        headers: const {
                          'User-Agent':
                              'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
                          'Referer': 'https://allanime.to',
                        },
                      )
                      .timeout(const Duration(seconds: 6));

                  if (clockRes.statusCode == 200) {
                    final cJson = json.decode(utf8.decode(clockRes.bodyBytes));
                    final Map<String, String> qualities = {};
                    final List<SubtitleTrackInfo> subs = [];
                    final rawSubs = cJson?['subtitles'];
                    if (rawSubs is List) {
                      for (final sub in rawSubs) {
                        if (sub is Map) {
                          final subUrl = (sub['src'] ?? sub['url'] ?? '')
                              .toString()
                              .trim();
                          final lang =
                              (sub['lang'] ?? sub['label'] ?? 'English')
                                  .toString()
                                  .trim();
                          if (subUrl.startsWith('http') &&
                              subUrl.toLowerCase().contains('.vtt')) {
                            subs.add(
                              SubtitleTrackInfo(label: lang, url: subUrl),
                            );
                          }
                        }
                      }
                    }

                    final links = cJson?['links'];
                    if (links is List && links.isNotEmpty) {
                      String? preferredLink;
                      for (final linkObj in links) {
                        if (linkObj is Map) {
                          final linkUrl =
                              (linkObj['link'] ?? '').toString().trim();
                          if (linkUrl.startsWith('http')) {
                            final qLabel = (linkObj['resolutionStr'] ??
                                    linkObj['quality'] ??
                                    'Auto')
                                .toString()
                                .trim();
                            qualities.putIfAbsent(
                              qLabel.isEmpty ? 'Auto' : qLabel,
                              () => linkUrl,
                            );
                            if (preferredLink == null &&
                                (linkUrl.contains('.m3u8') ||
                                    linkUrl.contains('.mp4'))) {
                              preferredLink = linkUrl;
                            }
                          }
                        }
                      }
                      preferredLink ??=
                          qualities.isNotEmpty ? qualities.values.first : null;
                      if (preferredLink != null && preferredLink.isNotEmpty) {
                        return StreamResult(
                          sourceId: sourceId,
                          sourceType: sourceType,
                          url: preferredLink,
                          qualities: qualities,
                          subtitles: subs,
                          headers: const {'Referer': 'https://allanime.to'},
                          audioSources: [sourceType.label],
                          isAnimeFound: true,
                          isEpisodeMissing: false,
                        );
                      }
                    }
                  }
                } else if (decoded.startsWith('http')) {
                  return StreamResult(
                    sourceId: sourceId,
                    sourceType: sourceType,
                    url: decoded,
                    qualities: {'default': decoded},
                    headers: const {'Referer': 'https://allanime.to'},
                    audioSources: [sourceType.label],
                    isAnimeFound: true,
                    isEpisodeMissing: false,
                  );
                }
              }
            }
          }
        }
      }
    } catch (_) {} finally {
      client.close();
    }
    return null;
  }
}

/// -------------------------------------------------------------
/// 3. Kodik API көмекші сервисі (kodik-api.com / kodikapi.com)
/// -------------------------------------------------------------
class KodikApi {
  static const String baseUrl = 'https://kodik-api.com';
  static const String fallbackUrl = 'https://kodikapi.com';

  /// Kodik API токені. Егер бос болса немесе жарамсыз болса,
  /// қауіпсіз түрде өткізіп жібереді (graceful fallback).
  static String token = '';

  static bool get hasToken => token.trim().isNotEmpty;

  static Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    required String sourceId,
    required AudioSourceType sourceType,
    VideoSearchToken? cancelToken,
  }) async {
    // Токен тексеру: егер токен бос болса, қауіпсіз түрде (graceful fallback) бос нәтиже қайтарамыз
    if (!hasToken) {
      debugPrint('[KodikApi] No API token configured. Gracefully skipping Kodik search.');
      return StreamResult(
        sourceId: sourceId,
        sourceType: sourceType,
        isAnimeFound: false,
        isEpisodeMissing: false,
        isServerUnreachable: false,
      );
    }

    final client = http.Client();
    try {
      final List<String> candidateQueries = [];
      final ruTitle = await AnimeVostApi.getRussianTitle(anime, cancelToken: cancelToken);
      if (ruTitle != null && ruTitle.isNotEmpty) {
        candidateQueries.add(ruTitle);
      }
      if (anime.titleRu != null && anime.titleRu!.trim().isNotEmpty && !candidateQueries.contains(anime.titleRu!.trim())) {
        candidateQueries.add(anime.titleRu!.trim());
      }
      if (anime.title.isNotEmpty && !candidateQueries.contains(anime.title)) {
        candidateQueries.add(anime.title);
      }
      if (anime.englishTitle.isNotEmpty && !candidateQueries.contains(anime.englishTitle)) {
        candidateQueries.add(anime.englishTitle);
      }
      if (anime.romajiTitle.isNotEmpty && !candidateQueries.contains(anime.romajiTitle)) {
        candidateQueries.add(anime.romajiTitle);
      }

      for (final endpoint in [baseUrl, fallbackUrl]) {
        for (final query in candidateQueries) {
          if (cancelToken != null && cancelToken.isExpired) break;
          try {
            final uri = Uri.parse(
              '$endpoint/search?token=${Uri.encodeComponent(token.trim())}&title=${Uri.encodeComponent(query)}&with_episodes=true&limit=10',
            );
            final res = await client.get(
              uri,
              headers: const {'User-Agent': 'Mozilla/5.0'},
            ).timeout(const Duration(seconds: 6));

            if (res.statusCode == 200) {
              final data = json.decode(utf8.decode(res.bodyBytes));
              if (data is Map && data['results'] is List && (data['results'] as List).isNotEmpty) {
                final results = data['results'] as List;

                // Орысша озвучкаларды («Студийная Банда», «AniDUB», «DreamCast») сүзу
                Map? bestResult;
                for (final r in results) {
                  if (r is Map) {
                    final transTitle = (r['translation'] is Map
                            ? (r['translation']['title'] ?? '')
                            : '')
                        .toString()
                        .toLowerCase();
                    if (transTitle.contains('студийн') ||
                        transTitle.contains('studioband') ||
                        transTitle.contains('anidub') ||
                        transTitle.contains('dreamcast')) {
                      bestResult = r;
                      break;
                    }
                  }
                }
                bestResult ??= results.first as Map;

                // Эпизод сілтемесін алу (seasons -> episodes немесе direct link)
                String? episodeUrl;
                if (bestResult['seasons'] is Map) {
                  final seasons = bestResult['seasons'] as Map;
                  for (final sKey in seasons.keys) {
                    final sVal = seasons[sKey];
                    if (sVal is Map && sVal['episodes'] is Map) {
                      final epMap = sVal['episodes'] as Map;
                      if (epMap.containsKey('$episode')) {
                        episodeUrl = epMap['$episode']?.toString();
                        break;
                      }
                    }
                  }
                }
                episodeUrl ??= bestResult['link']?.toString();

                if (episodeUrl != null && episodeUrl.isNotEmpty) {
                  if (episodeUrl.startsWith('//')) {
                    episodeUrl = 'https:$episodeUrl';
                  }
                  final String transName = (bestResult['translation'] is Map
                          ? (bestResult['translation']['title'] ?? sourceType.label)
                          : sourceType.label)
                      .toString();

                  return StreamResult(
                    sourceId: sourceId,
                    sourceType: sourceType,
                    url: episodeUrl,
                    qualities: {'default': episodeUrl},
                    audioSources: [transName],
                    isAnimeFound: true,
                    isEpisodeMissing: false,
                  );
                } else {
                  return StreamResult(
                    sourceId: sourceId,
                    sourceType: sourceType,
                    isAnimeFound: true,
                    isEpisodeMissing: true,
                  );
                }
              }
            } else if (res.statusCode == 401 || res.statusCode == 403) {
              debugPrint('[KodikApi] Token unauthorized. Gracefully skipping.');
              return StreamResult(
                sourceId: sourceId,
                sourceType: sourceType,
                isAnimeFound: false,
                isEpisodeMissing: false,
                isServerUnreachable: false,
              );
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[KodikApi] Search error: $e');
    } finally {
      client.close();
    }

    return StreamResult(
      sourceId: sourceId,
      sourceType: sourceType,
      isAnimeFound: false,
      isEpisodeMissing: false,
    );
  }
}

/// AnimeVost (RU dub — жарнамасыз HD .mp4, бэкенд проксиі арқылы)
class AnimeVostSource extends AudioSource {
  const AnimeVostSource();

  @override
  String get id => 'animevost_ru';

  @override
  String displayName([String? langCode]) => 'AnimeVost';

  @override
  String get language => 'ru';

  @override
  AudioSourceKind get kind => AudioSourceKind.dub;

  @override
  String get flagEmoji => '🇷🇺';

  @override
  bool get isImplemented => true;

  @override
  Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) async {
    final StreamResult viaBackend =
        await VideoRepository.fetchExternalStreamResult(
      anime: anime,
      episode: episode,
      type: 'animevost',
      sourceId: id,
      sourceType: AudioSourceType.animevostRussian,
      sourceLabel: 'AnimeVost',
      cancelToken: cancelToken,
    );
    if (viaBackend.hasStream) {
      return viaBackend;
    }
    final StreamResult? direct = await AnimeVostApi.fetchStream(
      anime,
      episode,
      sourceId: id,
      sourceType: AudioSourceType.animevostRussian,
      cancelToken: cancelToken,
    ).timeout(externalSourceTimeout, onTimeout: () => null);
    if (direct != null && direct.hasStream && !direct.isBlockedByRegion) {
      return direct;
    }
    return StreamResult(
      sourceId: id,
      sourceType: AudioSourceType.animevostRussian,
      isAnimeFound: false,
    );
  }

  @override
  Future<List<int>> fetchEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) {
    return VideoRepository.fetchAniLibriaEpisodeNumbers(
      anime,
      cancelToken: cancelToken,
    );
  }
}

/// Dream Cast (RU dub — жарнамасыз 1080p/720p HLS, бэкенд проксиі арқылы)
class DreamCastSource extends AudioSource {
  const DreamCastSource();

  @override
  String get id => 'dreamcast_ru';

  @override
  String displayName([String? langCode]) => 'Dream Cast';

  @override
  String get language => 'ru';

  @override
  AudioSourceKind get kind => AudioSourceKind.dub;

  @override
  String get flagEmoji => '🇷🇺';

  @override
  bool get isImplemented => true;

  @override
  Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) {
    return VideoRepository.fetchExternalStreamResult(
      anime: anime,
      episode: episode,
      type: 'dreamcast',
      sourceId: id,
      sourceType: AudioSourceType.dreamcastRussian,
      sourceLabel: 'Dream Cast',
      cancelToken: cancelToken,
    );
  }

  @override
  Future<List<int>> fetchEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) async {
    return const [];
  }
}

/// DreamCast / Kodik (RU alternative dub)
class KodikSource extends AudioSource {
  const KodikSource();

  @override
  String get id => 'kodik_ru';

  @override
  String displayName([String? langCode]) {
    return AppLocalizations.t('audio_opt_kodik');
  }

  @override
  String get language => 'ru';

  @override
  AudioSourceKind get kind => AudioSourceKind.dub;

  @override
  String get flagEmoji => '🇷🇺';

  @override
  bool get isImplemented => true;

  @override
  Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) async {
    final StreamResult? kodikRes = await KodikApi.fetchStream(
      anime,
      episode,
      sourceId: id,
      sourceType: AudioSourceType.kodikRussian,
      cancelToken: cancelToken,
    ).timeout(externalSourceTimeout, onTimeout: () => null);
    if (kodikRes != null &&
        kodikRes.hasStream &&
        !kodikRes.isBlockedByRegion) {
      return kodikRes;
    }

    final StreamResult? vostBackup = await AnimeVostApi.fetchStream(
      anime,
      episode,
      sourceId: id,
      sourceType: AudioSourceType.kodikRussian,
      cancelToken: cancelToken,
    ).timeout(externalSourceTimeout, onTimeout: () => null);
    if (vostBackup != null &&
        vostBackup.hasStream &&
        !vostBackup.isBlockedByRegion) {
      return vostBackup;
    }

    return VideoRepository.fetchFallbackAniLibriaForSource(
      anime: anime,
      episode: episode,
      sourceId: id,
      sourceType: AudioSourceType.kodikRussian,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<List<int>> fetchEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) {
    return VideoRepository.fetchAniLibriaEpisodeNumbers(
      anime,
      cancelToken: cancelToken,
    );
  }
}

/// Subtitles (original audio + subtitles)
class ConsumetSubSource extends AudioSource {
  final List<String> baseUrls;
  final Duration timeout;

  const ConsumetSubSource({
    this.baseUrls = consumetFallbackBaseUrls,
    this.timeout = consumetRequestTimeout,
  });

  @override
  String get id => 'consumet_sub';

  @override
  String displayName([String? langCode]) {
    return AppLocalizations.t('audio_opt_subtitles');
  }

  @override
  String get language => 'ja';

  @override
  AudioSourceKind get kind => AudioSourceKind.sub;

  @override
  String get flagEmoji => '🇯🇵';

  @override
  bool get isImplemented => true;

  @override
  Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) async {
    final res = await VideoRepository.consumetSource
        .fetchStream(
          animeId: anime.id,
          episodeNumber: episode,
          audio: AudioSourceType.consumetSub,
          primaryTitle: anime.title,
          englishTitle: anime.englishTitle,
          romajiTitle: anime.romajiTitle,
          synonyms: anime.synonyms,
          russianTitle: anime.titleRu,
          format: anime.format,
          year: int.tryParse(anime.year),
          totalEpisodes:
              anime.computedEpisodes > 0 ? anime.computedEpisodes : null,
          status: anime.status,
          cancelToken: cancelToken,
        )
        .timeout(externalSourceTimeout, onTimeout: () => const EpisodeStreamResult(
              sourceId: 'consumet_sub',
              sourceType: AudioSourceType.consumetSub,
            ));
    if (res.hasStream) {
      return res;
    }
    // Fallback -> AllAnimeApi sub (қатаң 6 секунд)
    final allAnime = await AllAnimeApi.fetchStream(
      anime,
      episode,
      translationType: 'sub',
      sourceId: id,
      sourceType: AudioSourceType.consumetSub,
      cancelToken: cancelToken,
    ).timeout(externalSourceTimeout, onTimeout: () => null);
    if (allAnime != null && allAnime.hasStream) {
      return allAnime;
    }
    final fallback = await VideoRepository.fetchFallbackAniLibriaForSource(
      anime: anime,
      episode: episode,
      sourceId: id,
      sourceType: AudioSourceType.consumetSub,
      cancelToken: cancelToken,
    );
    return fallback ?? res;
  }

  @override
  Future<List<int>> fetchEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) {
    return VideoRepository.consumetSource.fetchEpisodeNumbers(
      animeId: anime.id,
      isDub: false,
      cancelToken: cancelToken,
    );
  }
}

/// English Dub (ағылшынша дубляж — бэкендтің 100% CORS-сыз проксиі арқылы)
class ConsumetDubSource extends AudioSource {
  final List<String> baseUrls;
  final Duration timeout;

  const ConsumetDubSource({
    this.baseUrls = consumetFallbackBaseUrls,
    this.timeout = consumetRequestTimeout,
  });

  @override
  String get id => 'english_dub';

  @override
  String displayName([String? langCode]) => 'English Dub';

  @override
  String get language => 'en';

  @override
  AudioSourceKind get kind => AudioSourceKind.dub;

  @override
  String get flagEmoji => '🇺🇸';

  @override
  bool get isImplemented => true;

  @override
  Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) {
    return VideoRepository.fetchExternalStreamResult(
      anime: anime,
      episode: episode,
      type: 'dub',
      sourceId: id,
      sourceType: AudioSourceType.consumetDub,
      sourceLabel: 'English Dub',
      cancelToken: cancelToken,
    );
  }

  @override
  Future<List<int>> fetchEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) async {
    return const [];
  }
}

/// Оригинал (Жапонша) (жапонша түпнұсқа дыбыс + субтитр — бэкендтің 100% CORS-сыз проксиі арқылы)
class JapaneseOriginalSource extends AudioSource {
  final List<String> baseUrls;
  final Duration timeout;

  const JapaneseOriginalSource({
    this.baseUrls = consumetFallbackBaseUrls,
    this.timeout = consumetRequestTimeout,
  });

  @override
  String get id => 'original_sub';

  @override
  String displayName([String? langCode]) => 'Оригинал (Жапонша)';

  @override
  String get language => 'ja';

  @override
  AudioSourceKind get kind => AudioSourceKind.sub;

  @override
  String get flagEmoji => '🇯🇵';

  @override
  bool get isImplemented => true;

  @override
  Future<StreamResult?> fetchStream(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) {
    return VideoRepository.fetchExternalStreamResult(
      anime: anime,
      episode: episode,
      type: 'sub',
      sourceId: id,
      sourceType: AudioSourceType.japaneseOriginal,
      sourceLabel: 'Оригинал (Жапонша)',
      cancelToken: cancelToken,
    );
  }

  @override
  Future<List<int>> fetchEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) async {
    return const [];
  }
}

/// Барлық қолжетімді аудио дереккөздерінің орталық реестрі.
/// Қатаң 3 негізгі жарнамасыз орысша озвучка + Оригинал (Жапонша):
/// 1. AniLibria (RU, әдепкі / default)
/// 2. AnimeVost (RU, жарнамасыз HD .mp4)
/// 3. Dream Cast (RU, жарнамасыз 1080p/720p HLS)
/// 4. Оригинал (Жапонша) (JA + Sub)
class AudioSourceRegistry {
  static final List<AudioSource> _sources = [
    const AniLibriaSource(),
    const AnimeVostSource(),
    const DreamCastSource(),
    const JapaneseOriginalSource(),
  ];

  /// Басымдық ретімен жүйеленген аудио дереккөздері
  static List<AudioSource> get sources => List.unmodifiable(_sources);

  static AudioSource? getById(String id) {
    for (final s in _sources) {
      if (s.id == id) return s;
    }
    final lower = id.toLowerCase().trim();
    if (lower == 'anilibria' || lower == 'anilibria_ru') {
      return getById('anilibria_ru');
    }
    if (lower == 'animevost' ||
        lower == 'animevost_ru' ||
        lower.contains('animevost')) {
      return getById('animevost_ru');
    }
    if (lower == 'dreamcast' ||
        lower == 'dreamcast_ru' ||
        lower == 'sovetromantica' ||
        lower == 'sovetromantica_ru' ||
        lower.contains('dream') ||
        lower.contains('sovetromantica')) {
      return getById('dreamcast_ru');
    }
    if (lower == 'original_sub' ||
        lower == 'japanese_original' ||
        lower == 'consumet_sub' ||
        lower == 'ru_sub' ||
        lower == 'jp_sub' ||
        lower == 'sub' ||
        lower == 'subtitles' ||
        lower == 'original' ||
        lower.contains('оригинал') ||
        lower.contains('жапон')) {
      return getById('original_sub');
    }
    return null;
  }

  /// Жаңа провайдер тіркеу
  static void register(AudioSource source) {
    final existingIndex = _sources.indexWhere((s) => s.id == source.id);
    if (existingIndex >= 0) {
      _sources[existingIndex] = source;
    } else {
      _sources.add(source);
    }
  }

  static List<AudioSource> getSourcesForLanguage(String langCode) {
    return _sources.where((s) => s.language == langCode).toList();
  }

  /// Реестрді бастапқы 4 дыбыстамаға қайтару
  static void resetToDefault() {
    _sources
      ..clear()
      ..addAll([
        const AniLibriaSource(),
        const AnimeVostSource(),
        const DreamCastSource(),
        const JapaneseOriginalSource(),
      ]);
  }
}

/// Пайдаланушының таңдаулы дыбыстамасын сақтау класы
class PreferredAudioStorage {
  static const String _globalPrefKey = 'global_preferred_audio_source';
  static const String _animePrefPrefix = 'preferred_audio_source_';

  static Future<String?> getGlobalPreferredAudio() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_globalPrefKey);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setGlobalPreferredAudio(String sourceId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_globalPrefKey, sourceId);
    } catch (_) {}
  }

  static Future<String?> getPreferredAudioForAnime(String animeId) async {
    if (animeId.trim().isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('$_animePrefPrefix${animeId.trim()}');
    } catch (_) {
      return null;
    }
  }

  static Future<void> setPreferredAudioForAnime(
    String animeId,
    String sourceId,
  ) async {
    if (animeId.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_animePrefPrefix${animeId.trim()}', sourceId);
    } catch (_) {}
  }
}

/// 2. CONSUMET LOGIC: Self-hosted Consumet API дереккөзі (/meta/anilist/info/{id} және /meta/anilist/watch/{episodeId})
class ConsumetSource implements VideoSource {
  final List<String> baseUrls;
  final Duration timeout;

  const ConsumetSource({
    this.baseUrls = consumetFallbackBaseUrls,
    this.timeout = consumetRequestTimeout,
  });

  @override
  Future<EpisodeStreamResult> fetchStreamLegacy({
    required String animeId,
    required int episodeNumber,
    required AudioSourceType audio,
    String primaryTitle = '',
    String? englishTitle,
    String? romajiTitle,
    List<String> synonyms = const [],
    String? russianTitle,
    String? format,
    int? year,
    int? totalEpisodes,
    String? status,
    VideoSearchToken? cancelToken,
  }) {
    return fetchStream(
      animeId: animeId,
      episodeNumber: episodeNumber,
      audio: audio,
      primaryTitle: primaryTitle,
      englishTitle: englishTitle,
      romajiTitle: romajiTitle,
      synonyms: synonyms,
      russianTitle: russianTitle,
      format: format,
      year: year,
      totalEpisodes: totalEpisodes,
      status: status,
      cancelToken: cancelToken,
    );
  }

  Future<EpisodeStreamResult> fetchStream({
    required String animeId,
    required int episodeNumber,
    required AudioSourceType audio,
    String primaryTitle = '',
    String? englishTitle,
    String? romajiTitle,
    List<String> synonyms = const [],
    String? russianTitle,
    String? format,
    int? year,
    int? totalEpisodes,
    String? status,
    VideoSearchToken? cancelToken,
  }) async {
    final String cleanId = animeId.trim();
    if (cleanId.isEmpty) {
      return EpisodeStreamResult(
        sourceType: audio,
        audioSources: [audio.label],
      );
    }

    final VideoSearchToken token = cancelToken ?? VideoSearchToken();
    if (token.isExpired) {
      return EpisodeStreamResult(
        sourceType: audio,
        audioSources: [audio.label],
      );
    }

    final bool isDub = audio == AudioSourceType.consumetDub;
    final String base = (baseUrls.isNotEmpty ? baseUrls.first : consumetBaseUrl)
        .trim()
        .replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) {
      return EpisodeStreamResult(
        sourceType: audio,
        audioSources: [audio.label],
      );
    }

    // 1 рет қана тексеру (циклсіз, ішкі retry-сыз, 10 секундтық таймаутпен)
    return _fetchFromBaseUrl(
      baseUrl: base,
      anilistId: cleanId,
      episodeNumber: episodeNumber,
      isDub: isDub,
      audioType: audio,
      token: token,
    );
  }

  Future<EpisodeStreamResult> _fetchFromBaseUrl({
    required String baseUrl,
    required String anilistId,
    required int episodeNumber,
    required bool isDub,
    required AudioSourceType audioType,
    required VideoSearchToken token,
  }) async {
    try {
      // 1-ҚАДАМ: /meta/anilist/info/{anilistId}?dub={true|false} (10с таймаут)
      final Uri infoUri = Uri.parse(
        '$baseUrl/meta/anilist/info/${Uri.encodeComponent(anilistId)}?dub=$isDub',
      );
      final http.Response infoRes = await token.get(
        infoUri,
        requestTimeout: timeout,
      );
      debugPrint(
        '[DIAG][${audioType.label}] info HTTP status=${infoRes.statusCode} ($infoUri)',
      );
      if (infoRes.statusCode >= 500) {
        return EpisodeStreamResult(
          sourceType: audioType,
          isServerUnreachable: true,
          isAnimeFound: false,
        );
      }
      if (infoRes.statusCode != 200) {
        return EpisodeStreamResult(
          sourceType: audioType,
          isServerUnreachable: false,
          isAnimeFound: false,
        );
      }

      final dynamic infoJson = jsonDecode(utf8.decode(infoRes.bodyBytes));
      if (infoJson is! Map) {
        return EpisodeStreamResult(
          sourceType: audioType,
          isServerUnreachable: false,
          isAnimeFound: false,
        );
      }

      // Егер Dub сұралса, бірақ анимеде Dub мүлдем жоқ екені көрсетілсе, бос қайтару
      if (isDub) {
        final String subOrDub =
            (infoJson['subOrDub'] ?? '').toString().toLowerCase().trim();
        final dynamic hasDubField = infoJson['hasDub'];
        if (hasDubField == false || subOrDub == 'sub') {
          debugPrint(
            '[DIAG][${audioType.label}] Dub unavailable: hasDub=$hasDubField, subOrDub=$subOrDub',
          );
          return EpisodeStreamResult(
            sourceType: audioType,
            isServerUnreachable: false,
            isAnimeFound: true,
            isEpisodeMissing: true,
          );
        }
      }

      final dynamic episodesRaw = infoJson['episodes'];
      if (episodesRaw is! List || episodesRaw.isEmpty) {
        debugPrint(
          '[DIAG][${audioType.label}] Empty episodes list in info response',
        );
        return EpisodeStreamResult(
          sourceType: audioType,
          isServerUnreachable: false,
          isAnimeFound: true,
          isEpisodeMissing: true,
        );
      }

      // Эпизодты индекспен емес, нақты episode NUMBER бойынша сәйкестендіру
      String? matchedEpisodeId;
      for (final item in episodesRaw) {
        if (item is Map) {
          final dynamic numField = item['number'] ?? item['episode'];
          final int? epNum = (numField is num)
              ? numField.toInt()
              : int.tryParse((numField ?? '').toString());
          if (epNum == episodeNumber) {
            final String idCandidate = (item['id'] ?? '').toString().trim();
            if (idCandidate.isNotEmpty) {
              matchedEpisodeId = idCandidate;
              break;
            }
          }
        }
      }

      if (matchedEpisodeId == null || matchedEpisodeId.isEmpty) {
        debugPrint(
          '[DIAG][${audioType.label}] Episode $episodeNumber not found in episodes (${episodesRaw.length} total)',
        );
        return EpisodeStreamResult(
          sourceType: audioType,
          isServerUnreachable: false,
          isAnimeFound: true,
          isEpisodeMissing: true,
        );
      }

      // 2-ҚАДАМ (1 талпыныс): /meta/anilist/watch/{episodeId}?dub={true|false} (10с таймаут)
      final Uri watchUri = Uri.parse(
        '$baseUrl/meta/anilist/watch/${Uri.encodeComponent(matchedEpisodeId)}?dub=$isDub',
      );
      debugPrint(
        '[DIAG][${audioType.label}] GET watch: $watchUri (episodeId=$matchedEpisodeId)',
      );
      final http.Response watchRes = await token.get(
        watchUri,
        requestTimeout: timeout,
      );
      debugPrint(
        '[DIAG][${audioType.label}] watch HTTP status=${watchRes.statusCode} ($watchUri)',
      );
      if (watchRes.statusCode >= 500) {
        return EpisodeStreamResult(
          sourceType: audioType,
          isServerUnreachable: true,
          isAnimeFound: true,
        );
      }
      if (watchRes.statusCode != 200) {
        return EpisodeStreamResult(
          sourceType: audioType,
          isServerUnreachable: false,
          isAnimeFound: true,
          isEpisodeMissing: true,
        );
      }

      final dynamic watchJson = jsonDecode(utf8.decode(watchRes.bodyBytes));
      if (watchJson is! Map) {
        return EpisodeStreamResult(
          sourceType: audioType,
          isServerUnreachable: false,
          isAnimeFound: true,
        );
      }

      // Заголовкаларды оқу (Referer, User-Agent)
      final Map<String, String> headers = {};
      if (watchJson['headers'] is Map) {
        final Map rawHeaders = watchJson['headers'] as Map;
        rawHeaders.forEach((key, value) {
          final String k = key.toString().trim();
          final String v = (value ?? '').toString().trim();
          if (k.isNotEmpty && v.isNotEmpty) {
            headers[k] = v;
          }
        });
      }

      // Sources тізімін оқу (quality + .m3u8 url)
      final Map<String, String> qualities = {};
      final dynamic sourcesRaw = watchJson['sources'];
      if (sourcesRaw is List) {
        for (final src in sourcesRaw) {
          if (src is Map) {
            final String url = (src['url'] ?? '').toString().trim();
            if (url.isEmpty) continue;
            String qualityLabel = (src['quality'] ?? 'Auto').toString().trim();
            if (qualityLabel.isEmpty ||
                qualityLabel.toLowerCase() == 'default') {
              qualityLabel = 'Auto';
            }
            qualities.putIfAbsent(qualityLabel, () => url);
          }
        }
      }

      debugPrint(
        '[DIAG][${audioType.label}] watch parsed qualities=$qualities, headers=$headers',
      );

      if (qualities.isEmpty) {
        return EpisodeStreamResult(
          sourceType: audioType,
          isAnimeFound: true,
        );
      }

      // Subtitles тізімін оқу (lang + .vtt url)
      final List<SubtitleTrackInfo> subtitles = [];
      final dynamic subsRaw = watchJson['subtitles'];
      if (subsRaw is List) {
        for (final sub in subsRaw) {
          if (sub is Map) {
            final String url = (sub['url'] ?? '').toString().trim();
            final String lang =
                (sub['lang'] ?? sub['language'] ?? sub['label'] ?? '')
                    .toString()
                    .trim();
            if (url.isEmpty || lang.isEmpty) continue;
            if (lang.toLowerCase().contains('thumbnail') ||
                lang.toLowerCase() == 'off') {
              continue;
            }
            if (url.toLowerCase().contains('.vtt')) {
              subtitles.add(SubtitleTrackInfo(label: lang, url: url));
            }
          }
        }
      }

      final bool hardcodedSubs = !isDub && subtitles.isEmpty;

      return EpisodeStreamResult(
        sourceType: audioType,
        qualities: qualities,
        audioSources: [audioType.label],
        subtitles: subtitles,
        headers: headers,
        isBlockedByRegion: false,
        hasHardcodedSubtitles: hardcodedSubs,
        isAnimeFound: true,
        isEpisodeMissing: false,
        isServerUnreachable: false,
      );
    } on VideoSearchCancelledException {
      return EpisodeStreamResult(sourceType: audioType);
    } catch (e) {
      debugPrint(
        '[DIAG][${audioType.label}] Request error for base=$baseUrl, anilistId=$anilistId, ep=$episodeNumber: $e',
      );
      return EpisodeStreamResult(
        sourceType: audioType,
        isServerUnreachable: true,
        isAnimeFound: false,
      );
    }
  }

  Future<List<int>> fetchEpisodeNumbers({
    required String animeId,
    required bool isDub,
    VideoSearchToken? cancelToken,
  }) async {
    final String cleanId = animeId.trim();
    if (cleanId.isEmpty) return const [];
    final token = cancelToken ?? VideoSearchToken();
    if (token.isExpired) return const [];

    final String base = (baseUrls.isNotEmpty ? baseUrls.first : consumetBaseUrl)
        .trim()
        .replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return const [];

    try {
      final Uri infoUri = Uri.parse(
        '$base/meta/anilist/info/${Uri.encodeComponent(cleanId)}?dub=$isDub',
      );
      final http.Response infoRes = await token.get(
        infoUri,
        requestTimeout: timeout,
      );
      if (infoRes.statusCode != 200) return const [];
      final dynamic infoJson = jsonDecode(utf8.decode(infoRes.bodyBytes));
      if (infoJson is! Map) return const [];

      if (isDub) {
        final String subOrDub =
            (infoJson['subOrDub'] ?? '').toString().toLowerCase().trim();
        final dynamic hasDubField = infoJson['hasDub'];
        if (hasDubField == false || subOrDub == 'sub') {
          return const [];
        }
      }

      final dynamic episodesRaw = infoJson['episodes'];
      if (episodesRaw is! List || episodesRaw.isEmpty) return const [];

      final List<int> numbers = [];
      for (final item in episodesRaw) {
        if (item is Map) {
          final dynamic numField = item['number'] ?? item['episode'];
          final int? epNum = (numField is num)
              ? numField.toInt()
              : int.tryParse((numField ?? '').toString());
          if (epNum != null && epNum > 0 && !numbers.contains(epNum)) {
            numbers.add(epNum);
          }
        }
      }
      numbers.sort();
      return numbers;
    } catch (_) {
      return const [];
    }
  }
}

/// Anilibria және Consumet көздерін біріктіретін репозиторий.
class VideoRepository {
  static const AniLibriaSource anilibriaSource = AniLibriaSource();
  static const AnimeVostSource animevostSource = AnimeVostSource();
  static const KodikSource kodikSource = KodikSource();
  static const ConsumetSubSource consumetSubSource = ConsumetSubSource();
  static const ConsumetDubSource consumetDubSource = ConsumetDubSource();
  static const JapaneseOriginalSource japaneseOriginalSource =
      JapaneseOriginalSource();
  static const ConsumetSource consumetSource = ConsumetSource();

  static Future<StreamResult> fetchExternalStreamResult({
    required Anime anime,
    required int episode,
    required String type,
    required String sourceId,
    required AudioSourceType sourceType,
    required String sourceLabel,
    VideoSearchToken? cancelToken,
  }) async {
    if (cancelToken != null && cancelToken.isCancelled) {
      return StreamResult(
        sourceId: sourceId,
        sourceType: sourceType,
        isAnimeFound: false,
      );
    }

    final String cleanId = anime.id.trim();
    if (!ApiService.isValidAnilistId(cleanId)) {
      return StreamResult(
        sourceId: sourceId,
        sourceType: sourceType,
        isAnimeFound: false,
      );
    }

    final String primaryTitle = anime.englishTitle.isNotEmpty
        ? anime.englishTitle
        : (anime.romajiTitle.isNotEmpty ? anime.romajiTitle : anime.title);
    final data = await ApiService.fetchExternalStream(
      animeId: cleanId,
      title: primaryTitle,
      englishTitle: anime.englishTitle.isNotEmpty ? anime.englishTitle : anime.title,
      romajiTitle: anime.romajiTitle,
      year: int.tryParse(anime.year),
      format: anime.format,
      totalEpisodes: anime.computedEpisodes > 0 ? anime.computedEpisodes : null,
      episode: episode,
      type: type,
    );

    if (data == null) {
      return StreamResult(
        sourceId: sourceId,
        sourceType: sourceType,
        isAnimeFound: false,
      );
    }

    final String videoUrl = (data['videoUrl'] ?? '').toString().trim();
    if (videoUrl.isEmpty) {
      return StreamResult(
        sourceId: sourceId,
        sourceType: sourceType,
        isAnimeFound: false,
      );
    }

    final Map<String, String> qualities = {};
    if (data['qualities'] is Map) {
      for (final entry in (data['qualities'] as Map).entries) {
        final v = (entry.value ?? '').toString().trim();
        if (v.isNotEmpty) qualities[entry.key.toString()] = v;
      }
    }
    if (qualities.isEmpty) {
      qualities['Auto'] = videoUrl;
    }

    final List<SubtitleTrackInfo> subtitles = [];
    if (data['subtitles'] is List) {
      for (final s in (data['subtitles'] as List)) {
        if (s is Map) {
          final sUrl = (s['url'] ?? '').toString().trim();
          final sLbl = (s['label'] ?? s['language'] ?? 'Subtitles').toString().trim();
          if (sUrl.isNotEmpty) {
            subtitles.add(SubtitleTrackInfo(label: sLbl, url: sUrl));
          }
        }
      }
    }

    return StreamResult(
      sourceId: sourceId,
      sourceType: sourceType,
      url: videoUrl,
      qualities: qualities,
      audioSources: [sourceLabel],
      subtitles: subtitles,
      headers: const {},
      isAnimeFound: true,
      isEpisodeMissing: false,
    );
  }

  /// ЕҢ ЖЫЛДАМ ЖӘНЕ ҚАТАҢ ТЕКСЕРІЛГЕН АҒЫНДЫ АЛУ:
  /// Тек `anilistId` арқылы бэкендтегі `anime_mapping.json` (`verified` / `auto` / `none`)
  /// ережесімен тексерілген 3 дыбыстаманы ғана қайтарады (`none` болса ешқашан бөтен аниме ашпайды!).
  static Future<DubTrackOption?> fetchFirstPlayableDubFast(
    Anime anime,
    int episode, {
    String? preferredSourceId,
    VideoSearchToken? cancelToken,
    void Function(List<DubTrackOption> allDubs)? onAllDubsReady,
  }) async {
    final String cleanId = anime.id.trim();
    if (!ApiService.isValidAnilistId(cleanId)) {
      return null;
    }

    final String canonicalPref =
        AudioSourceRegistry.getById(preferredSourceId ?? '')?.id ?? 'anilibria_ru';

    final aggregated = await ApiService.fetchAggregatedEpisodeDubs(
      animeId: cleanId,
      episodeNumber: episode,
      title: anime.englishTitle.isNotEmpty ? anime.englishTitle : anime.title,
      englishTitle: anime.englishTitle,
      romajiTitle: anime.romajiTitle,
      year: int.tryParse(anime.year),
      format: anime.format,
      totalEpisodes: anime.computedEpisodes > 0 ? anime.computedEpisodes : null,
    );

    if (cancelToken != null && cancelToken.isCancelled) {
      return null;
    }

    if (aggregated == null ||
        aggregated['status'] == 'none' ||
        aggregated['unavailable'] == true ||
        aggregated['dubs'] is! List) {
      return null;
    }

    DubTrackOption? libriaDub;
    DubTrackOption? vostDub;
    DubTrackOption? dcDub;
    DubTrackOption? subDub;

    for (final raw in (aggregated['dubs'] as List).whereType<Map>()) {
      final d = DubTrackOption.fromJson(Map<String, dynamic>.from(raw));
      if (!d.hasStream) continue;
      final normId = AudioSourceRegistry.getById(d.id)?.id;
      if (normId == 'anilibria_ru' && (libriaDub == null || d.isCustom)) {
        libriaDub = DubTrackOption(
          id: 'anilibria_ru',
          name: 'AniLibria',
          language: 'ru',
          kind: 'dub',
          flagEmoji: '🇷🇺',
          videoUrl: d.videoUrl,
          qualities: d.qualities,
          subtitles: d.subtitles,
          headers: d.headers,
          opStart: d.opStart,
          opEnd: d.opEnd,
          isCustom: d.isCustom,
          isDirectSource: true,
        );
      } else if (normId == 'animevost_ru' && (vostDub == null || d.isCustom)) {
        vostDub = DubTrackOption(
          id: 'animevost_ru',
          name: 'AnimeVost',
          language: 'ru',
          kind: 'dub',
          flagEmoji: '🇷🇺',
          videoUrl: d.videoUrl,
          qualities: d.qualities,
          subtitles: d.subtitles,
          headers: const {},
          opStart: d.opStart ?? libriaDub?.opStart,
          opEnd: d.opEnd ?? libriaDub?.opEnd,
          isCustom: d.isCustom,
          isDirectSource: true,
        );
      } else if (normId == 'dreamcast_ru' && (dcDub == null || d.isCustom)) {
        dcDub = DubTrackOption(
          id: 'dreamcast_ru',
          name: 'Dream Cast',
          language: 'ru',
          kind: 'dub',
          flagEmoji: '🇷🇺',
          videoUrl: d.videoUrl,
          qualities: d.qualities,
          subtitles: d.subtitles,
          headers: const {},
          opStart: d.opStart ?? libriaDub?.opStart,
          opEnd: d.opEnd ?? libriaDub?.opEnd,
          isCustom: d.isCustom,
          isDirectSource: true,
        );
      } else if (normId == 'original_sub') {
        subDub = DubTrackOption(
          id: 'original_sub',
          name: 'Оригинал (Жапонша)',
          language: 'ja',
          kind: 'sub',
          flagEmoji: '🇯🇵',
          videoUrl: d.videoUrl,
          qualities: d.qualities,
          subtitles: d.subtitles,
          headers: const {},
          opStart: d.opStart ?? libriaDub?.opStart,
          opEnd: d.opEnd ?? libriaDub?.opEnd,
          isCustom: d.isCustom,
          isDirectSource: true,
        );
      }
    }

    final List<DubTrackOption> canonicalFour = [
      DubTrackOption(
        id: 'anilibria_ru',
        name: 'AniLibria',
        language: 'ru',
        kind: 'dub',
        flagEmoji: '🇷🇺',
        videoUrl: libriaDub?.videoUrl ?? '',
        qualities: libriaDub?.qualities ?? const {},
        headers: libriaDub?.headers ?? const {},
        opStart: libriaDub?.opStart,
        opEnd: libriaDub?.opEnd,
        isCustom: libriaDub?.isCustom ?? false,
        isDirectSource: libriaDub?.hasStream ?? false,
      ),
      DubTrackOption(
        id: 'animevost_ru',
        name: 'AnimeVost',
        language: 'ru',
        kind: 'dub',
        flagEmoji: '🇷🇺',
        videoUrl: vostDub?.videoUrl ?? '',
        qualities: vostDub?.qualities ?? const {},
        headers: const {},
        opStart: vostDub?.opStart ?? libriaDub?.opStart,
        opEnd: vostDub?.opEnd ?? libriaDub?.opEnd,
        isCustom: vostDub?.isCustom ?? false,
        isDirectSource: vostDub?.hasStream ?? false,
      ),
      DubTrackOption(
        id: 'dreamcast_ru',
        name: 'Dream Cast',
        language: 'ru',
        kind: 'dub',
        flagEmoji: '🇷🇺',
        videoUrl: dcDub?.videoUrl ?? '',
        qualities: dcDub?.qualities ?? const {},
        headers: const {},
        opStart: dcDub?.opStart ?? libriaDub?.opStart,
        opEnd: dcDub?.opEnd ?? libriaDub?.opEnd,
        isCustom: dcDub?.isCustom ?? false,
        isDirectSource: dcDub?.hasStream ?? false,
      ),
      DubTrackOption(
        id: 'original_sub',
        name: 'Оригинал (Жапонша)',
        language: 'ja',
        kind: 'sub',
        flagEmoji: '🇯🇵',
        videoUrl: subDub?.videoUrl ?? '',
        qualities: subDub?.qualities ?? const {},
        subtitles: subDub?.subtitles ?? const [],
        headers: const {},
        opStart: subDub?.opStart ?? libriaDub?.opStart,
        opEnd: subDub?.opEnd ?? libriaDub?.opEnd,
        isCustom: subDub?.isCustom ?? false,
        isDirectSource: subDub?.hasStream ?? false,
      ),
    ];

    if (onAllDubsReady != null) {
      onAllDubsReady(canonicalFour);
    }

    final preferredReady = canonicalFour
        .where((d) => d.id == canonicalPref && d.hasStream)
        .firstOrNull;
    final nextRussianReady = canonicalFour
        .where((d) => d.language == 'ru' && d.hasStream)
        .firstOrNull;
    final anyReady = canonicalFour.where((d) => d.hasStream).firstOrNull;
    return preferredReady ?? nextRussianReady ?? anyReady;
  }

  /// Барлық 3 негізгі орысша озвучканы (`AniLibria`, `AnimeVost`, `Dream Cast`) + `Оригинал (Жапонша)` тек `anilistId` арқылы жинау.
  static Future<List<DubTrackOption>> fetchAvailableDubs(
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) async {
    final String cleanId = anime.id.trim();
    if (!ApiService.isValidAnilistId(cleanId)) {
      return const [];
    }

    final aggregated = await ApiService.fetchAggregatedEpisodeDubs(
      animeId: cleanId,
      episodeNumber: episode,
      title: anime.englishTitle.isNotEmpty ? anime.englishTitle : anime.title,
      englishTitle: anime.englishTitle,
      romajiTitle: anime.romajiTitle,
      year: int.tryParse(anime.year),
      format: anime.format,
      totalEpisodes: anime.computedEpisodes > 0 ? anime.computedEpisodes : null,
    );

    DubTrackOption? aggLibria;
    DubTrackOption? aggVost;
    DubTrackOption? aggDc;
    DubTrackOption? aggSub;

    if (aggregated != null &&
        aggregated['status'] != 'none' &&
        aggregated['dubs'] is List) {
      for (final item in (aggregated['dubs'] as List).whereType<Map>()) {
        final d = DubTrackOption.fromJson(Map<String, dynamic>.from(item));
        if (!d.hasStream) continue;
        final canonicalId = AudioSourceRegistry.getById(d.id)?.id;
        if (canonicalId == 'anilibria_ru' && (aggLibria == null || d.isCustom)) {
          aggLibria = d;
        } else if (canonicalId == 'animevost_ru' && (aggVost == null || d.isCustom)) {
          aggVost = d;
        } else if (canonicalId == 'dreamcast_ru' && (aggDc == null || d.isCustom)) {
          aggDc = d;
        } else if (canonicalId == 'original_sub' && (aggSub == null || d.isCustom)) {
          aggSub = d;
        }
      }
    }

    final String aniUrl = aggLibria?.videoUrl ?? '';

    return [
      DubTrackOption(
        id: 'anilibria_ru',
        name: 'AniLibria',
        language: 'ru',
        kind: 'dub',
        flagEmoji: '🇷🇺',
        videoUrl: aniUrl,
        qualities: aggLibria?.qualities ?? const {},
        headers: aggLibria?.headers ?? const {},
        opStart: aggLibria?.opStart,
        opEnd: aggLibria?.opEnd,
        isDirectSource: aniUrl.isNotEmpty,
        isCustom: aggLibria?.isCustom ?? false,
      ),
      DubTrackOption(
        id: 'animevost_ru',
        name: 'AnimeVost',
        language: 'ru',
        kind: 'dub',
        flagEmoji: '🇷🇺',
        videoUrl: aggVost?.videoUrl ?? '',
        qualities: aggVost?.qualities ?? const {},
        headers: const {},
        opStart: aggVost?.opStart ?? aggLibria?.opStart,
        opEnd: aggVost?.opEnd ?? aggLibria?.opEnd,
        isDirectSource: aggVost != null && aggVost.hasStream,
        isCustom: aggVost?.isCustom ?? false,
      ),
      DubTrackOption(
        id: 'dreamcast_ru',
        name: 'Dream Cast',
        language: 'ru',
        kind: 'dub',
        flagEmoji: '🇷🇺',
        videoUrl: aggDc?.videoUrl ?? '',
        qualities: aggDc?.qualities ?? const {},
        headers: const {},
        opStart: aggDc?.opStart ?? aggLibria?.opStart,
        opEnd: aggDc?.opEnd ?? aggLibria?.opEnd,
        isDirectSource: aggDc != null && aggDc.hasStream,
        isCustom: aggDc?.isCustom ?? false,
      ),
      DubTrackOption(
        id: 'original_sub',
        name: 'Оригинал (Жапонша)',
        language: 'ja',
        kind: 'sub',
        flagEmoji: '🇯🇵',
        videoUrl: aggSub?.videoUrl ?? '',
        qualities: aggSub?.qualities ?? const {},
        subtitles: aggSub?.subtitles ?? const [],
        headers: const {},
        opStart: aggSub?.opStart ?? aggLibria?.opStart,
        opEnd: aggSub?.opEnd ?? aggLibria?.opEnd,
        isDirectSource: aggSub != null && aggSub.hasStream,
        isCustom: aggSub?.isCustom ?? false,
      ),
    ];
  }

  /// Сыртқы дереккөз жауап бермесе немесе табылмаса, жұмыс істеп тұрған AniLibria HLS ағынына резервтік ауысу
  static Future<StreamResult?> fetchFallbackAniLibriaForSource({
    required Anime anime,
    required int episode,
    required String sourceId,
    required AudioSourceType sourceType,
    VideoSearchToken? cancelToken,
  }) async {
    if (cancelToken != null && cancelToken.isCancelled) return null;
    try {
      final anilibria = await anilibriaSource.fetchStream(
        anime,
        episode,
        cancelToken: cancelToken,
      );
      if (anilibria != null &&
          anilibria.hasStream &&
          !anilibria.isBlockedByRegion) {
        return EpisodeStreamResult(
          sourceId: sourceId,
          sourceType: sourceType,
          url: anilibria.preferredUrl ?? anilibria.url,
          qualities: anilibria.qualities,
          audioSources: anilibria.audioSources,
          subtitles: anilibria.subtitles,
          headers: anilibria.headers,
          opStart: anilibria.opStart,
          opEnd: anilibria.opEnd,
          edStart: anilibria.edStart,
          isBlockedByRegion: false,
          hasHardcodedSubtitles: anilibria.hasHardcodedSubtitles,
          isAnimeFound: true,
          isEpisodeMissing: false,
          isServerUnreachable: false,
          isFallbackStream: true,
        );
      }
    } catch (_) {}
    return null;
  }

  /// Белгілі бір AudioSource арқылы ағынды алу
  static Future<StreamResult?> fetchStreamFromAudioSource(
    AudioSource source,
    Anime anime,
    int episode, {
    VideoSearchToken? cancelToken,
  }) {
    return source.fetchStream(anime, episode, cancelToken: cancelToken);
  }

  /// Белгілі бір дереккөз (AudioSourceType) бойынша ағынды сұрау
  static Future<EpisodeStreamResult> fetchStreamFromSource({
    required AudioSourceType sourceType,
    required String animeId,
    required int episode,
    required String primaryTitle,
    String? englishTitle,
    String? romajiTitle,
    List<String> synonyms = const [],
    String? russianTitle,
    String? format,
    int? year,
    int? totalEpisodes,
    String? status,
    VideoSearchToken? cancelToken,
  }) async {
    switch (sourceType) {
      case AudioSourceType.anilibriaRussian:
        return fetchAniLibriaStream(
          primaryTitle: primaryTitle,
          englishTitle: englishTitle,
          romajiTitle: romajiTitle,
          synonyms: synonyms,
          russianTitle: russianTitle,
          format: format,
          year: year,
          totalEpisodes: totalEpisodes,
          status: status,
          episode: episode,
          cancelToken: cancelToken,
        );
      case AudioSourceType.consumetSub:
      case AudioSourceType.japaneseOriginal:
        final dummySub = Anime(
          id: animeId,
          title: primaryTitle,
          englishTitle: englishTitle ?? '',
          romajiTitle: romajiTitle ?? '',
          titleRu: russianTitle,
          synonyms: synonyms,
          year: year?.toString() ?? '',
          episodesCount: totalEpisodes,
          format: format,
          status: status,
        );
        final resSub = await japaneseOriginalSource.fetchStream(
          dummySub,
          episode,
          cancelToken: cancelToken,
        );
        if (resSub != null) {
          return EpisodeStreamResult(
            sourceId: resSub.sourceId,
            sourceType: resSub.sourceType,
            url: resSub.preferredUrl ?? resSub.url,
            qualities: resSub.qualities,
            audioSources: resSub.audioSources,
            subtitles: resSub.subtitles,
            headers: resSub.headers,
            isAnimeFound: resSub.isAnimeFound,
          );
        }
        return EpisodeStreamResult(
          sourceId: 'original_sub',
          sourceType: sourceType,
          isAnimeFound: false,
        );
      case AudioSourceType.consumetDub:
        final dummyDub = Anime(
          id: animeId,
          title: primaryTitle,
          englishTitle: englishTitle ?? '',
          romajiTitle: romajiTitle ?? '',
          titleRu: russianTitle,
          synonyms: synonyms,
          year: year?.toString() ?? '',
          episodesCount: totalEpisodes,
          format: format,
          status: status,
        );
        final resDub = await consumetDubSource.fetchStream(
          dummyDub,
          episode,
          cancelToken: cancelToken,
        );
        if (resDub != null) {
          return EpisodeStreamResult(
            sourceId: resDub.sourceId,
            sourceType: resDub.sourceType,
            url: resDub.preferredUrl ?? resDub.url,
            qualities: resDub.qualities,
            audioSources: resDub.audioSources,
            subtitles: resDub.subtitles,
            headers: resDub.headers,
            isAnimeFound: resDub.isAnimeFound,
          );
        }
        return EpisodeStreamResult(
          sourceId: 'english_dub',
          sourceType: sourceType,
          isAnimeFound: false,
        );
      case AudioSourceType.animevostRussian:
      case AudioSourceType.dreamcastRussian:
      case AudioSourceType.kodikRussian:
        final dummyRu = Anime(
          id: animeId,
          title: primaryTitle,
          englishTitle: englishTitle ?? '',
          romajiTitle: romajiTitle ?? '',
          titleRu: russianTitle,
          synonyms: synonyms,
          year: year?.toString() ?? '',
          episodesCount: totalEpisodes,
          format: format,
          status: status,
        );
        final resRu = sourceType == AudioSourceType.dreamcastRussian
            ? await const DreamCastSource().fetchStream(
                dummyRu,
                episode,
                cancelToken: cancelToken,
              )
            : await const AnimeVostSource().fetchStream(
                dummyRu,
                episode,
                cancelToken: cancelToken,
              );
        if (resRu != null && resRu.hasStream) {
          return EpisodeStreamResult(
            sourceId: resRu.sourceId,
            sourceType: resRu.sourceType,
            url: resRu.preferredUrl ?? resRu.url,
            qualities: resRu.qualities,
            audioSources: resRu.audioSources,
            subtitles: resRu.subtitles,
            headers: resRu.headers,
            isAnimeFound: resRu.isAnimeFound,
          );
        }
        return fetchAniLibriaStream(
          primaryTitle: primaryTitle,
          englishTitle: englishTitle,
          romajiTitle: romajiTitle,
          synonyms: synonyms,
          russianTitle: russianTitle,
          format: format,
          year: year,
          totalEpisodes: totalEpisodes,
          status: status,
          episode: episode,
          cancelToken: cancelToken,
        );
    }
  }

  /// Барлық аудио дереккөздерді (AniLibria, AnimeVost, Kodik, Consumet Sub, Consumet Dub, Japanese Original)
  /// Future.wait арқылы параллель тексеру
  static Future<Map<String, StreamResult>> probeAllSourcesParallel({
    required Anime anime,
    required int episodeNumber,
    VideoSearchToken? cancelToken,
    void Function(String sourceId, StreamResult result)? onSourceFound,
  }) async {
    final Map<String, StreamResult> results = {};
    final token = cancelToken ?? VideoSearchToken(totalTimeout: sourceRequestTimeout);

    final futures = AudioSourceRegistry.sources.map((source) async {
      if (!source.isImplemented) return;
      try {
        final res = await source.fetchStream(
          anime,
          episodeNumber,
          cancelToken: token,
        );
        if (res != null) {
          results[source.id] = res;
          if (res.hasStream && !res.isBlockedByRegion) {
            onSourceFound?.call(source.id, res);
          }
        }
      } catch (e) {
        debugPrint('[VideoRepository] probe source ${source.id} failed: $e');
      }
    });

    await Future.wait(futures);
    return results;
  }

  /// 5. FALLBACK LOGIC (Жалпы 30 секундтық уақыт шегімен):
  /// 1) AniLibria ("Russian (AniLibria)")
  /// 2) Егер AniLibria табылмаса немесе блокталса -> Consumet Sub ("Japanese • Sub")
  /// 3) Егер Consumet Sub табылмаса -> Consumet Dub ("English • Dub")
  static Future<EpisodeStreamResult> fetchEpisodeStreamWithFallback({
    required String animeId,
    required String primaryTitle,
    String? englishTitle,
    String? romajiTitle,
    List<String> synonyms = const [],
    String? russianTitle,
    String? format,
    int? year,
    int? totalEpisodes,
    String? status,
    int episode = 1,
    VideoSearchToken? cancelToken,
  }) async {
    final VideoSearchToken token = cancelToken ??
        VideoSearchToken(totalTimeout: totalVideoFindTimeout);

    // 1. AniLibria
    final EpisodeStreamResult anilibriaRes = await fetchAniLibriaStream(
      primaryTitle: primaryTitle,
      englishTitle: englishTitle,
      romajiTitle: romajiTitle,
      synonyms: synonyms,
      russianTitle: russianTitle,
      format: format,
      year: year,
      totalEpisodes: totalEpisodes,
      status: status,
      episode: episode,
      cancelToken: token,
    );
    if (anilibriaRes.hasStream && !anilibriaRes.isBlockedByRegion) {
      return anilibriaRes;
    }
    if (token.isExpired) {
      return anilibriaRes;
    }

    // 2. Consumet Sub ("Japanese • Sub")
    if (animeId.trim().isNotEmpty) {
      final EpisodeStreamResult subRes = await consumetSource.fetchStream(
        animeId: animeId,
        episodeNumber: episode,
        audio: AudioSourceType.consumetSub,
        primaryTitle: primaryTitle,
        englishTitle: englishTitle,
        romajiTitle: romajiTitle,
        synonyms: synonyms,
        russianTitle: russianTitle,
        format: format,
        year: year,
        totalEpisodes: totalEpisodes,
        status: status,
        cancelToken: token,
      );
      if (subRes.hasStream) {
        return subRes;
      }
      if (token.isExpired) {
        return subRes.isEpisodeMissing ? subRes : anilibriaRes;
      }

      // 3. Consumet Dub ("English • Dub")
      final EpisodeStreamResult dubRes = await consumetSource.fetchStream(
        animeId: animeId,
        episodeNumber: episode,
        audio: AudioSourceType.consumetDub,
        primaryTitle: primaryTitle,
        englishTitle: englishTitle,
        romajiTitle: romajiTitle,
        synonyms: synonyms,
        russianTitle: russianTitle,
        format: format,
        year: year,
        totalEpisodes: totalEpisodes,
        status: status,
        cancelToken: token,
      );
      if (dubRes.hasStream) {
        return dubRes;
      }
      if (subRes.isEpisodeMissing || dubRes.isEpisodeMissing) {
        return subRes.isEpisodeMissing ? subRes : dubRes;
      }
    }

    return anilibriaRes;
  }

  /// Аниме үшін AniLibria-дан эпизодтың толық ағынын алу.
  /// Іздеу тәртібі: максимум 4 іздеу талпынысы, ағын үшін 1 талпыныс (ішкі циклсіз).
  static Future<EpisodeStreamResult> fetchEpisodeStream({
    required String primaryTitle,
    String? englishTitle,
    String? romajiTitle,
    List<String> synonyms = const [],
    String? russianTitle,
    String? format,
    int? year,
    int? totalEpisodes,
    String? status,
    int episode = 1,
    VideoSearchToken? cancelToken,
  }) {
    return fetchAniLibriaStream(
      primaryTitle: primaryTitle,
      englishTitle: englishTitle,
      romajiTitle: romajiTitle,
      synonyms: synonyms,
      russianTitle: russianTitle,
      format: format,
      year: year,
      totalEpisodes: totalEpisodes,
      status: status,
      episode: episode,
      cancelToken: cancelToken,
    );
  }

  static Future<EpisodeStreamResult> fetchAniLibriaStream({
    required String primaryTitle,
    String? englishTitle,
    String? romajiTitle,
    List<String> synonyms = const [],
    String? russianTitle,
    String? format,
    int? year,
    int? totalEpisodes,
    String? status,
    int episode = 1,
    VideoSearchToken? cancelToken,
  }) async {
    final VideoSearchToken token = cancelToken ?? VideoSearchToken();
    if (token.isExpired) {
      return const EpisodeStreamResult(
        sourceType: AudioSourceType.anilibriaRussian,
      );
    }

    final List<String> candidates = [];
    final Set<String> seenLower = {};

    void addCandidate(String? raw) {
      if (raw == null) return;
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      final lower = trimmed.toLowerCase();
      if (seenLower.add(lower)) {
        candidates.add(trimmed);
      }
    }

    // Алдымен орысша сөздік атауы мен негізгі атаулар (максимум 4 бірегей сұраныс)
    final String? dictRu = AnimeDictionary.getRussianTitle(primaryTitle) ??
        (englishTitle != null
            ? AnimeDictionary.getRussianTitle(englishTitle)
            : null) ??
        (romajiTitle != null
            ? AnimeDictionary.getRussianTitle(romajiTitle)
            : null);
    addCandidate(primaryTitle);
    addCandidate(russianTitle);
    if (dictRu != null) addCandidate(dictRu);
    addCandidate(englishTitle);
    addCandidate(romajiTitle);
    for (final syn in synonyms) {
      addCandidate(syn);
    }

    final int maxAttempts = candidates.length < 4 ? candidates.length : 4;
    CandidateRelease? matchedCandidate;

    // 1-ҚАДАМ: Максимум 4 іздеу талпынысы (әрқайсысы 10с таймаутпен, ішкі retry-сыз)
    for (int i = 0; i < maxAttempts; i++) {
      if (token.isExpired) {
        return const EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
        );
      }

      final String query = candidates[i];
      try {
        final Uri searchUri = Uri.parse(
          'https://anilibria.top/api/v1/app/search/releases?query=${Uri.encodeComponent(query)}',
        );
        final http.Response searchRes = await token.get(
          searchUri,
          requestTimeout: sourceRequestTimeout,
        );
        debugPrint(
          '[DIAG][Russian (AniLibria)][V1] search ($i/${maxAttempts - 1}) HTTP status=${searchRes.statusCode} ($searchUri)',
        );

        if (searchRes.statusCode != 200) {
          continue;
        }

        final dynamic searchData =
            json.decode(utf8.decode(searchRes.bodyBytes));
        final List<dynamic>? items = searchData is List
            ? searchData
            : (searchData is Map && searchData['value'] is List
                ? searchData['value'] as List<dynamic>
                : null);

        if (items == null || items.isEmpty) {
          continue;
        }

        final List<CandidateRelease> candidateList = [];
        for (final it in items) {
          if (it is Map) {
            try {
              candidateList.add(CandidateRelease.fromV1(it));
            } catch (_) {}
          }
        }

        final CandidateRelease? chosen = VideoMatchingHelper.pickBestCandidate(
          candidates: candidateList,
          primaryTitle: primaryTitle,
          englishTitle: englishTitle,
          romajiTitle: romajiTitle,
          synonyms: synonyms,
          russianTitle: russianTitle ?? dictRu,
          format: format,
          year: year,
          totalEpisodes: totalEpisodes,
          status: status,
        );

        if (chosen != null) {
          matchedCandidate = chosen;
          break;
        }
      } on VideoSearchCancelledException {
        return const EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
        );
      } on TimeoutException catch (e) {
        // Таймаут болған жағдайда бұл дереккөзді бірден сәтсіз деп есептеп, келесі көзге өту
        debugPrint(
          '[DIAG][Russian (AniLibria)][V1] Search timeout on query="$query": $e -> aborting AniLibria source',
        );
        return const EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
        );
      } catch (e) {
        // Желі өшіп тұрса немесе қосылу мүлдем болмаса, бірден келесі көзге өту
        debugPrint(
          '[DIAG][Russian (AniLibria)][V1] Search error on query="$query": $e -> aborting AniLibria source',
        );
        return const EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
        );
      }
    }

    if (matchedCandidate == null || token.isExpired) {
      return const EpisodeStreamResult(
        sourceType: AudioSourceType.anilibriaRussian,
        isAnimeFound: false,
      );
    }

    if (_isReleaseBlocked(matchedCandidate.raw)) {
      debugPrint(
        '[DIAG][Russian (AniLibria)][V1] Release id=${matchedCandidate.id} is blocked by geo/copyrights',
      );
      return const EpisodeStreamResult(
        sourceType: AudioSourceType.anilibriaRussian,
        isBlockedByRegion: true,
        isAnimeFound: true,
      );
    }

    // 2-ҚАДАМ: Эпизодтар тізімі мен ағынды алу үшін 1 ғана талпыныс (10с таймаут)
    return _fetchStreamForMatchedRelease(
      matchedCandidate,
      episode: episode,
      token: token,
    );
  }

  static Future<EpisodeStreamResult> _fetchStreamForMatchedRelease(
    CandidateRelease chosen, {
    required int episode,
    required VideoSearchToken token,
  }) async {
    final int releaseId = chosen.id;
    try {
      final Uri releaseUri = Uri.parse(
        'https://anilibria.top/api/v1/anime/releases/$releaseId',
      );
      debugPrint(
        '[DIAG][Russian (AniLibria)][V1] GET release: $releaseUri (matchedName=${chosen.mainTitle})',
      );
      final http.Response releaseRes = await token.get(
        releaseUri,
        requestTimeout: sourceRequestTimeout,
      );
      debugPrint(
        '[DIAG][Russian (AniLibria)][V1] release HTTP status=${releaseRes.statusCode} ($releaseUri)',
      );

      if (releaseRes.statusCode != 200) {
        return const EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
          isAnimeFound: true,
        );
      }

      final dynamic releaseData =
          json.decode(utf8.decode(releaseRes.bodyBytes));
      if (releaseData is! Map) {
        return const EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
          isAnimeFound: true,
        );
      }

      if (_isReleaseBlocked(releaseData)) {
        debugPrint(
          '[DIAG][Russian (AniLibria)][V1] Release $releaseId blocked in release detail',
        );
        return const EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
          isBlockedByRegion: true,
          isAnimeFound: true,
        );
      }

      final episodes = releaseData['episodes'];
      if (episodes is! List || episodes.isEmpty) {
        debugPrint(
          '[DIAG][Russian (AniLibria)][V1] Release $releaseId has 0 episodes',
        );
        return const EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
          isAnimeFound: true,
          isEpisodeMissing: true,
        );
      }

      Map? matchedEp;
      for (final e in episodes) {
        if (e is Map) {
          final dynamic ord = e['ordinal'] ?? e['sort_order'];
          final int? ordNum = (ord is num)
              ? ord.toInt()
              : int.tryParse(ord?.toString() ?? '');
          if (ordNum == episode) {
            matchedEp = e;
            break;
          }
        }
      }

      if (matchedEp == null) {
        debugPrint(
          '[DIAG][Russian (AniLibria)][V1] Episode $episode not found in release $releaseId (${episodes.length} episodes)',
        );
        return const EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
          isAnimeFound: true,
          isEpisodeMissing: true,
        );
      }

      final Map<String, String> qualities = {};
      final String? hls1080 = matchedEp['hls_1080']?.toString().trim();
      final String? hls720 = matchedEp['hls_720']?.toString().trim();
      final String? hls480 = matchedEp['hls_480']?.toString().trim();

      if (hls1080 != null && hls1080.isNotEmpty) {
        qualities['1080p'] = hls1080;
      }
      if (hls720 != null && hls720.isNotEmpty) {
        qualities['720p'] = hls720;
      }
      if (hls480 != null && hls480.isNotEmpty) {
        qualities['480p'] = hls480;
      }

      final List<SubtitleTrackInfo> subtitles = _parseSubtitles(matchedEp);

      int? opStart;
      int? opEnd;
      if (matchedEp['opening'] is Map) {
        final op = matchedEp['opening'] as Map;
        final dynamic s = op['start'];
        final dynamic e = op['stop'];
        if (s is num) opStart = s.toInt();
        if (e is num) opEnd = e.toInt();
      }
      int? edStart;
      if (matchedEp['ending'] is Map) {
        final ed = matchedEp['ending'] as Map;
        final dynamic s = ed['start'];
        if (s is num) edStart = s.toInt();
      }

      debugPrint(
        '[DIAG][Russian (AniLibria)][V1] Release $releaseId ep=$episode qualities=$qualities, opStart=$opStart, opEnd=$opEnd, edStart=$edStart',
      );

      final String? directUrl =
          qualities['1080p'] ?? qualities['720p'] ?? qualities['480p'] ?? (qualities.isNotEmpty ? qualities.values.first : null);

      if (qualities.isNotEmpty) {
        return EpisodeStreamResult(
          sourceType: AudioSourceType.anilibriaRussian,
          url: directUrl,
          qualities: qualities,
          audioSources: const ['Russian (AniLibria)'],
          subtitles: subtitles,
          opStart: opStart,
          opEnd: opEnd,
          edStart: edStart,
          isBlockedByRegion: false,
          isAnimeFound: true,
          isEpisodeMissing: false,
        );
      }

      return const EpisodeStreamResult(
        sourceType: AudioSourceType.anilibriaRussian,
        isAnimeFound: true,
        isEpisodeMissing: true,
      );
    } catch (e) {
      debugPrint(
        '[DIAG][Russian (AniLibria)][V1] Exception fetching release $releaseId: $e',
      );
      return const EpisodeStreamResult(
        sourceType: AudioSourceType.anilibriaRussian,
        isAnimeFound: true,
      );
    }
  }

  static bool _isReleaseBlocked(Map<dynamic, dynamic> map) {
    if (map['is_blocked_by_geo'] == true ||
        map['is_blocked_by_copyrights'] == true) {
      return true;
    }
    final blockedObj = map['blocked'];
    if (blockedObj is Map) {
      if (blockedObj['blocked'] == true ||
          blockedObj['bakanim'] == true ||
          blockedObj['is_blocked_by_geo'] == true ||
          blockedObj['is_blocked_by_copyrights'] == true) {
        return true;
      }
    }
    return false;
  }

  static List<SubtitleTrackInfo> _parseSubtitles(Map<dynamic, dynamic> epMap) {
    final List<SubtitleTrackInfo> tracks = [];
    final dynamic rawSubs = epMap['subtitles'] ?? epMap['subtitle_tracks'];
    if (rawSubs is List) {
      for (final item in rawSubs) {
        if (item is Map) {
          final String url = (item['url'] ?? item['src'] ?? item['file'] ?? '')
              .toString()
              .trim();
          final String label =
              (item['label'] ?? item['language'] ?? item['title'] ?? 'Subtitle')
                  .toString()
                  .trim();
          if (url.isNotEmpty && url.toLowerCase().contains('.vtt')) {
            tracks.add(SubtitleTrackInfo(label: label, url: url));
          }
        }
      }
    } else if (rawSubs is Map) {
      rawSubs.forEach((key, value) {
        final String url = (value ?? '').toString().trim();
        if (url.isNotEmpty &&
            url.startsWith('http') &&
            url.toLowerCase().contains('.vtt')) {
          tracks.add(SubtitleTrackInfo(label: key.toString(), url: url));
        }
      });
    }
    return tracks;
  }

  /// AniLibria-дан анимедегі нақты қолжетімді эпизодтар тізімін алу
  static Future<List<int>> fetchAniLibriaEpisodeNumbers(
    Anime anime, {
    VideoSearchToken? cancelToken,
  }) async {
    final VideoSearchToken token = cancelToken ?? VideoSearchToken();
    if (token.isExpired) return const [];

    final String primaryTitle = anime.englishTitle.isNotEmpty
        ? anime.englishTitle
        : (anime.romajiTitle.isNotEmpty ? anime.romajiTitle : anime.title);
    final String englishTitle = anime.englishTitle.isNotEmpty
        ? anime.englishTitle
        : primaryTitle;
    final String romajiTitle = anime.romajiTitle.isNotEmpty
        ? anime.romajiTitle
        : (anime.titleRomaji ?? '');
    final String? russianTitle = anime.titleRu ??
        AnimeDictionary.getRussianTitleById(anime.id) ??
        AnimeDictionary.getRussianTitle(primaryTitle) ??
        AnimeDictionary.getRussianTitle(englishTitle);

    final List<String> candidates = [];
    final Set<String> seenLower = {};

    void addCandidate(String? raw) {
      if (raw == null) return;
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      final lower = trimmed.toLowerCase();
      if (seenLower.add(lower)) {
        candidates.add(trimmed);
      }
    }

    addCandidate(primaryTitle);
    addCandidate(russianTitle);
    addCandidate(englishTitle);
    addCandidate(romajiTitle);
    for (final syn in anime.synonyms) {
      addCandidate(syn);
    }

    final int maxAttempts = candidates.length < 4 ? candidates.length : 4;
    CandidateRelease? matchedCandidate;

    for (int i = 0; i < maxAttempts; i++) {
      if (token.isExpired) return const [];
      final String query = candidates[i];
      try {
        final Uri searchUri = Uri.parse(
          'https://anilibria.top/api/v1/app/search/releases?query=${Uri.encodeComponent(query)}',
        );
        final http.Response searchRes = await token.get(
          searchUri,
          requestTimeout: sourceRequestTimeout,
        );
        if (searchRes.statusCode != 200) continue;

        final dynamic searchData = json.decode(utf8.decode(searchRes.bodyBytes));
        final List<dynamic>? items = searchData is List
            ? searchData
            : (searchData is Map && searchData['value'] is List
                ? searchData['value'] as List<dynamic>
                : null);

        if (items == null || items.isEmpty) continue;

        final List<CandidateRelease> candidateList = [];
        for (final it in items) {
          if (it is Map) {
            try {
              candidateList.add(CandidateRelease.fromV1(it));
            } catch (_) {}
          }
        }

        final CandidateRelease? chosen = VideoMatchingHelper.pickBestCandidate(
          candidates: candidateList,
          primaryTitle: primaryTitle,
          englishTitle: englishTitle,
          romajiTitle: romajiTitle,
          synonyms: anime.synonyms,
          russianTitle: russianTitle,
          format: anime.format,
          year: int.tryParse(anime.year),
          totalEpisodes: anime.computedEpisodes > 0 ? anime.computedEpisodes : null,
          status: anime.status,
        );

        if (chosen != null) {
          matchedCandidate = chosen;
          break;
        }
      } catch (_) {}
    }

    if (matchedCandidate == null || token.isExpired) return const [];
    if (_isReleaseBlocked(matchedCandidate.raw)) return const [];

    try {
      final Uri releaseUri = Uri.parse(
        'https://anilibria.top/api/v1/anime/releases/${matchedCandidate.id}',
      );
      final http.Response releaseRes = await token.get(
        releaseUri,
        requestTimeout: sourceRequestTimeout,
      );
      if (releaseRes.statusCode != 200) return const [];
      final dynamic releaseData = json.decode(utf8.decode(releaseRes.bodyBytes));
      if (releaseData is! Map) return const [];
      if (_isReleaseBlocked(releaseData)) return const [];

      final dynamic episodesRaw = releaseData['episodes'];
      if (episodesRaw is! List || episodesRaw.isEmpty) return const [];

      final List<int> result = [];
      for (final e in episodesRaw) {
        if (e is Map) {
          final dynamic ord = e['ordinal'] ?? e['sort_order'];
          final int? ordNum = (ord is num)
              ? ord.toInt()
              : int.tryParse(ord?.toString() ?? '');
          if (ordNum != null && ordNum > 0 && !result.contains(ordNum)) {
            result.add(ordNum);
          }
        }
      }
      result.sort();
      return result;
    } catch (_) {
      return const [];
    }
  }

  /// Ескі шақырулармен үйлесімділік үшін: тек бір URL қайтарады
  static Future<String?> getAnilibriaVideoUrl(
    String russianAnimeTitle, {
    int episode = 1,
  }) async {
    final res = await fetchAniLibriaStream(
      primaryTitle: russianAnimeTitle,
      russianTitle: russianAnimeTitle,
      episode: episode,
    );
    return res.preferredUrl;
  }

  /// Ескі шақырулармен үйлесімділік үшін: аниме атауынан URL қайтарады
  static Future<String?> getVideoUrlForAnime({
    required String animeTitle,
    String? originalTitle,
    String? russianTitle,
    int episode = 1,
  }) async {
    final res = await fetchEpisodeStream(
      primaryTitle: animeTitle,
      romajiTitle: originalTitle,
      russianTitle: russianTitle,
      episode: episode,
    );
    return res.preferredUrl;
  }
}
