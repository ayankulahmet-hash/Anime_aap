import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../data/russian_title_cache.dart';

/// AniList streamingEpisode элементі
class StreamingEpisodeInfo {
  final int? episodeNumber;
  final String title;
  final String thumbnail;

  const StreamingEpisodeInfo({
    this.episodeNumber,
    required this.title,
    required this.thumbnail,
  });

  static final RegExp _epNumRegex = RegExp(
    r'(?:Episode|Ep\.?|Бөлім|#)\s*(\d+)',
    caseSensitive: false,
  );
  static final RegExp _leadingNumRegex = RegExp(r'^\s*(\d+)\b');

  static int? extractEpisodeNumber(String rawTitle) {
    final match = _epNumRegex.firstMatch(rawTitle);
    if (match != null) {
      return int.tryParse(match.group(1)!);
    }
    final fallback = _leadingNumRegex.firstMatch(rawTitle);
    if (fallback != null) {
      return int.tryParse(fallback.group(1)!);
    }
    return null;
  }

  factory StreamingEpisodeInfo.fromJson(Map<String, dynamic> json) {
    final String t = (json['title'] ?? '').toString().trim();
    final String thumb = (json['thumbnail'] ?? '').toString().trim();
    return StreamingEpisodeInfo(
      episodeNumber: extractEpisodeNumber(t),
      title: t,
      thumbnail: thumb,
    );
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'thumbnail': thumbnail,
      };
}

/// AniList relations.edges элементі (PREQUEL / SEQUEL тізбегі үшін)
class SeasonRelationEdge {
  final String relationType;
  final String nodeId;
  final String nodeType;
  final String nodeFormat;
  final int? nodeEpisodes;
  final String nodeTitle;
  final String? titleRomaji;
  final String? titleEn;
  final String? titleNative;

  const SeasonRelationEdge({
    required this.relationType,
    required this.nodeId,
    required this.nodeType,
    required this.nodeFormat,
    this.nodeEpisodes,
    required this.nodeTitle,
    this.titleRomaji,
    this.titleEn,
    this.titleNative,
  });

  String displayTitle([String? langCode]) {
    final String? en =
        (titleEn != null && titleEn!.trim().isNotEmpty) ? titleEn!.trim() : null;
    final String? rom = (titleRomaji != null && titleRomaji!.trim().isNotEmpty)
        ? titleRomaji!.trim()
        : null;
    return en ?? rom ?? nodeTitle;
  }

  factory SeasonRelationEdge.fromJson(Map<String, dynamic> json) {
    final String relType =
        (json['relationType'] ?? '').toString().toUpperCase();
    final Map<String, dynamic> node = (json['node'] is Map<String, dynamic>)
        ? json['node'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final String id = (node['id'] ?? '').toString();
    final String type = (node['type'] ?? '').toString().toUpperCase();
    final String format = (node['format'] ?? '').toString().toUpperCase();
    final int? ep = (node['episodes'] is num)
        ? (node['episodes'] as num).toInt()
        : int.tryParse((node['episodes'] ?? '').toString());
    String resolvedTitle = '';
    String? eng;
    String? rom;
    String? nat;
    if (node['title'] is Map) {
      final tMap = node['title'] as Map;
      eng = tMap['english']?.toString().trim();
      rom = tMap['romaji']?.toString().trim();
      nat = tMap['native']?.toString().trim();
      if (eng != null && eng.isNotEmpty) {
        resolvedTitle = eng;
      } else if (rom != null && rom.isNotEmpty) {
        resolvedTitle = rom;
      }
    }
    return SeasonRelationEdge(
      relationType: relType,
      nodeId: id,
      nodeType: type,
      nodeFormat: format,
      nodeEpisodes: ep,
      nodeTitle: resolvedTitle,
      titleRomaji: (rom != null && rom.isNotEmpty) ? rom : null,
      titleEn: (eng != null && eng.isNotEmpty) ? eng : null,
      titleNative: (nat != null && nat.isNotEmpty) ? nat : null,
    );
  }
}

/// Тізбектелген маусым моделі (TMDB негізгі TV маусымдары немесе AniList TV тізбегі)
class AnimeSeasonItem {
  final String id;
  final String title;
  final int seasonNumber;
  final int? episodeCount;
  final String backdropUrl;
  final String overview;
  final String posterUrl;
  final bool isTmdbSeason;

  const AnimeSeasonItem({
    required this.id,
    required this.title,
    required this.seasonNumber,
    this.episodeCount,
    this.backdropUrl = '',
    this.overview = '',
    this.posterUrl = '',
    this.isTmdbSeason = false,
  });

  /// Таза маусым белгісі: `1-маусым`, `2-маусым` (қайталанусыз)
  String get cleanLabel => '$seasonNumber-маусым';

  /// Нақты маусым атауы бар болса ғана қайтарады (`Season 1` / `1-сезон` сияқты қайталанғандарды өшіреді)
  String cleanSubtitle([String? parentAnimeTitle]) {
    final raw = (isTmdbSeason ? title : displayTitle()).trim();
    if (raw.isEmpty) return '';
    final lower = raw.toLowerCase();
    final parentLower = (parentAnimeTitle ?? '').trim().toLowerCase();
    if (parentLower.isNotEmpty && lower == parentLower) return '';
    final genericRegex = RegExp(
      r'^(?:season\s*\d+|series\s*\d+|сезон\s*\d+|\d+(?:st|nd|rd|th)?\s*season|\d+[\s-]*(?:сезон|маусым))$',
      caseSensitive: false,
    );
    if (genericRegex.hasMatch(raw)) return '';
    return raw;
  }

  String displayTitle([String? langCode]) => title.trim();
}

/// Франшизаның бір бөлімі: Маусым (`SEASON`) немесе Толықметражды Фильм (`MOVIE`).
/// Деректер 100% AniList `relations` графынан алынады (0% сурет).
class FranchiseItem {
  final int anilistId;
  final int? idMal;
  final String type; // 'SEASON' | 'MOVIE'
  final String format; // 'TV' | 'MOVIE'
  final int seasonNumber;
  final String label; // '1-маусым' | 'Фильм'
  final String badge;
  final String title;
  final String? titleKk;
  final String englishTitle;
  final String romajiTitle;
  final String year;
  final int episodesCount;
  final int duration;
  final double? rating;
  final String posterUrl;
  final String bannerImage;

  const FranchiseItem({
    required this.anilistId,
    this.idMal,
    required this.type,
    required this.format,
    required this.seasonNumber,
    required this.label,
    required this.badge,
    required this.title,
    this.titleKk,
    this.englishTitle = '',
    this.romajiTitle = '',
    this.year = '',
    this.episodesCount = 1,
    this.duration = 24,
    this.rating,
    this.posterUrl = '',
    this.bannerImage = '',
  });

  bool get isMovie =>
      type.toUpperCase() == 'MOVIE' || format.toUpperCase() == 'MOVIE';

  bool get isSideStory => type.toUpperCase() == 'SIDE_STORY';

  String displayTitle([String? langCode]) {
    final String lang =
        (langCode ?? localeNotifier.currentLanguage).trim().toLowerCase();
    if (lang == 'kk') {
      final kk = (titleKk ?? '').trim();
      if (kk.isNotEmpty) return kk;
      final cached = RussianTitleCache.getDisplay('kk', 'anime:$anilistId:title');
      if (cached != null && cached.isNotEmpty) return cached;
      final src = englishTitle.trim().isNotEmpty ? englishTitle.trim() : title.trim();
      if (src.isNotEmpty) {
        RussianTitleCache.queueLazyTranslateItem(
          targetLang: 'kk',
          key: 'anime:$anilistId:title',
          text: src,
        );
      }
    }
    return title.trim().isNotEmpty ? title.trim() : englishTitle.trim();
  }

  AnimeModel toAnimeModel({List<String> fallbackGenres = const []}) {
    final String bestTitle = englishTitle.trim().isNotEmpty
        ? englishTitle.trim()
        : (title.trim().isNotEmpty ? title.trim() : romajiTitle.trim());
    return AnimeModel(
      id: '$anilistId',
      title: bestTitle,
      englishTitle: englishTitle.trim().isNotEmpty ? englishTitle.trim() : bestTitle,
      romajiTitle: romajiTitle.trim().isNotEmpty ? romajiTitle.trim() : bestTitle,
      posterUrl: posterUrl,
      coverUrl: bannerImage.isNotEmpty ? bannerImage : posterUrl,
      rating: rating ?? 8.0,
      year: year,
      format: format,
      episodes: '$episodesCount',
      computedEpisodes: episodesCount,
      genres: fallbackGenres,
    );
  }

  static FranchiseItem? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final int? alId = (raw['anilistId'] is num)
        ? (raw['anilistId'] as num).toInt()
        : int.tryParse('${raw['anilistId'] ?? raw['id'] ?? ''}');
    if (alId == null || alId <= 0) return null;
    final String type = (raw['type'] ?? 'SEASON').toString().toUpperCase();
    final String format =
        (raw['format'] ?? (type == 'MOVIE' ? 'MOVIE' : 'TV'))
            .toString()
            .toUpperCase();
    final int sNum = (raw['seasonNumber'] is num)
        ? (raw['seasonNumber'] as num).toInt()
        : (int.tryParse('${raw['seasonNumber'] ?? 0}') ?? 0);
    final String title = (raw['title'] ?? '').toString().trim();
    return FranchiseItem(
      anilistId: alId,
      idMal: (raw['idMal'] is num) ? (raw['idMal'] as num).toInt() : null,
      type: type,
      format: format,
      seasonNumber: sNum,
      label: (raw['label'] ?? (type == 'MOVIE' ? 'Фильм' : '$sNum-маусым'))
          .toString()
          .trim(),
      badge: (raw['badge'] ?? (type == 'MOVIE' ? 'Фильм' : '$sNum-маусым'))
          .toString()
          .trim(),
      title: title.isNotEmpty ? title : 'Anime #$alId',
      titleKk: (raw['titleKk'] ?? '').toString().trim().isNotEmpty
          ? (raw['titleKk'] ?? '').toString().trim()
          : null,
      englishTitle: (raw['englishTitle'] ?? title).toString().trim(),
      romajiTitle: (raw['romajiTitle'] ?? title).toString().trim(),
      year: (raw['year'] ?? '').toString().trim(),
      episodesCount: (raw['episodesCount'] is num)
          ? (raw['episodesCount'] as num).toInt()
          : (type == 'MOVIE' ? 1 : 12),
      duration: (raw['duration'] is num)
          ? (raw['duration'] as num).toInt()
          : (type == 'MOVIE' ? 105 : 24),
      rating: (raw['rating'] is num) ? (raw['rating'] as num).toDouble() : null,
      posterUrl: (raw['posterUrl'] ?? raw['poster_url'] ?? '').toString().trim(),
      bannerImage:
          (raw['bannerImage'] ?? raw['backdropUrl'] ?? '').toString().trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'anilistId': anilistId,
        if (idMal != null) 'idMal': idMal,
        'type': type,
        'format': format,
        'seasonNumber': seasonNumber,
        'label': label,
        'badge': badge,
        'title': title,
        'englishTitle': englishTitle,
        'romajiTitle': romajiTitle,
        'year': year,
        'episodesCount': episodesCount,
        'duration': duration,
        if (rating != null) 'rating': rating,
        if (posterUrl.isNotEmpty) 'posterUrl': posterUrl,
        if (bannerImage.isNotEmpty) 'bannerImage': bannerImage,
      };
}

/// Келесі серияның шығу уақыты (AniList GraphQL, 100% суретсіз).
class NextAiringInfo {
  final int episode;
  final int airingAt;
  final int timeUntilAiring;

  const NextAiringInfo({
    required this.episode,
    required this.airingAt,
    required this.timeUntilAiring,
  });

  static NextAiringInfo? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final int? ep = (raw['episode'] is num)
        ? (raw['episode'] as num).toInt()
        : int.tryParse((raw['episode'] ?? '').toString());
    final int? at = (raw['airingAt'] is num)
        ? (raw['airingAt'] as num).toInt()
        : int.tryParse((raw['airingAt'] ?? '').toString());
    if (ep == null || ep <= 0 || at == null || at <= 0) return null;
    final int until = (raw['timeUntilAiring'] is num)
        ? (raw['timeUntilAiring'] as num).toInt()
        : (at - DateTime.now().millisecondsSinceEpoch ~/ 1000).clamp(0, 1 << 30);
    return NextAiringInfo(
      episode: ep,
      airingAt: at,
      timeUntilAiring: until < 0 ? 0 : until,
    );
  }

  Map<String, dynamic> toJson() => {
        'episode': episode,
        'airingAt': airingAt,
        'timeUntilAiring': timeUntilAiring,
      };

  Duration get remaining {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final diff = airingAt - nowSec;
    return Duration(seconds: diff > 0 ? diff : 0);
  }
}

/// AniList GraphQL құрылымына бейімделген таза деректер моделі.
class AnimeModel {
  static const String defaultVideoUrl = '';

  final String id;
  final int? idMal;
  final String title;
  final String englishTitle;
  final String romajiTitle;
  final String? titleRomaji;
  final String? titleEn;
  final String? titleNative;
  final String? titleRu;
  final String? titleKk;
  final String? descriptionRu;
  final String? descriptionKk;
  final List<String> synonyms;
  final String posterUrl;
  final String coverUrl;
  final double rating;
  final String year;
  final String synopsis;
  final String episodes;
  final List<String> genres;
  final int computedEpisodes;
  final String? status;
  final String? format;
  final int? duration;
  final String studioName;
  final List<StreamingEpisodeInfo> streamingEpisodes;
  final List<SeasonRelationEdge> relationEdges;
  final List<FranchiseItem> franchiseItems;
  final NextAiringInfo? nextAiring;
  final String? broadcastDay;
  final String? broadcastTimeAlmaty;

  const AnimeModel({
    required this.id,
    this.idMal,
    required this.title,
    this.englishTitle = '',
    this.romajiTitle = '',
    this.titleRomaji,
    this.titleEn,
    this.titleNative,
    this.titleRu,
    this.titleKk,
    this.descriptionRu,
    this.descriptionKk,
    this.synonyms = const [],
    String? posterUrl,
    String? coverUrl,
    String? imageUrl,
    String? coverImageUrl,
    String? bannerUrl,
    this.rating = 0.0,
    this.year = '',
    this.synopsis = '',
    this.episodes = '1',
    this.genres = const [],
    int? episodesCount,
    int? computedEpisodes,
    this.status,
    this.format,
    this.duration,
    String? studio,
    this.streamingEpisodes = const [],
    this.relationEdges = const [],
    this.franchiseItems = const [],
    this.nextAiring,
    this.broadcastDay,
    this.broadcastTimeAlmaty,
    String? statusBadge,
  })  : posterUrl = posterUrl ?? imageUrl ?? '',
        coverUrl = coverUrl ?? coverImageUrl ?? bannerUrl ?? '',
        studioName = studio ?? '',
        computedEpisodes = computedEpisodes ?? episodesCount ?? 1;

  static String? _nonEmpty(String? val) {
    if (val == null) return null;
    final trimmed = val.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static final RegExp _cjkRegex = RegExp(r'[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF]');

  static String? _nonCjk(String? val) {
    final clean = _nonEmpty(val);
    if (clean == null) return null;
    return _cjkRegex.hasMatch(clean) ? null : clean;
  }

  /// Тілге сай экранда көрсетілетін атау (ішкі `englishTitle`/`romajiTitle` өзгермейді).
  /// - `kk`: `titleKk` -> RAM кэш -> `titleRu` -> `englishTitle` -> `romajiTitle` -> `title`
  /// - `ru`: `titleRu` -> RAM кэш -> `englishTitle` -> `romajiTitle` -> `title`
  /// - `en`: `englishTitle` -> `romajiTitle` -> `title`
  /// Жапон иероглифтері резерв ретінде шықпауы үшін `englishTitle` / `romajiTitle` басым болады.
  String displayTitle([String? langCode]) {
    final String lang =
        (langCode ?? localeNotifier.currentLanguage).trim().toLowerCase();
    final String? en = _nonCjk(titleEn) ?? _nonCjk(englishTitle);
    final String? romaji = _nonCjk(titleRomaji) ?? _nonCjk(romajiTitle);
    final String fallback =
        en ?? romaji ?? _nonCjk(title) ?? _nonEmpty(title) ?? '';
    final int? numericId = int.tryParse(id);

    if (lang == 'kk') {
      final String? kkDirect = _nonCjk(titleKk) ??
          _nonCjk(RussianTitleCache.getDisplay('kk', 'anime:$id:title'));
      if (kkDirect != null) return kkDirect;

      final String? ruFallback = _nonCjk(titleRu) ??
          _nonCjk(RussianTitleCache.getDisplay('ru', 'anime:$id:title')) ??
          (numericId != null ? _nonCjk(RussianTitleCache.get(numericId)) : null);
      final String sourceForKk = ruFallback ?? fallback;
      if (id.trim().isNotEmpty && sourceForKk.trim().isNotEmpty) {
        RussianTitleCache.queueLazyTranslateItem(
          targetLang: 'kk',
          key: 'anime:$id:title',
          text: sourceForKk,
        );
      }
      return ruFallback ?? fallback;
    }
    if (lang == 'ru') {
      return _nonCjk(titleRu) ??
          _nonCjk(RussianTitleCache.getDisplay('ru', 'anime:$id:title')) ??
          (numericId != null ? _nonCjk(RussianTitleCache.get(numericId)) : null) ??
          fallback;
    }
    return fallback;
  }

  /// Тілге сай экранда көрсетілетін сипаттама (ішкі `synopsis` өзгермейді).
  String displayDescription([String? langCode]) {
    final String lang =
        (langCode ?? localeNotifier.currentLanguage).trim().toLowerCase();
    if (lang == 'kk') {
      final String? kkDesc = _nonEmpty(descriptionKk) ??
          _nonEmpty(RussianTitleCache.getDisplay('kk', 'anime:$id:desc'));
      if (kkDesc != null) return kkDesc;

      final String ruOrEn = _nonEmpty(descriptionRu) ??
          _nonEmpty(RussianTitleCache.getDisplay('ru', 'anime:$id:desc')) ??
          synopsis;
      if (id.trim().isNotEmpty && ruOrEn.trim().length >= 8) {
        RussianTitleCache.queueLazyTranslateItem(
          targetLang: 'kk',
          key: 'anime:$id:desc',
          text: ruOrEn,
        );
      }
      return ruOrEn;
    }
    if (lang == 'ru') {
      return _nonEmpty(descriptionRu) ??
          _nonEmpty(RussianTitleCache.getDisplay('ru', 'anime:$id:desc')) ??
          synopsis;
    }
    return synopsis;
  }

  /// Негізгі аударылған атаудың астында көрсетілетін халықаралық атау (`English` / `Romaji`).
  /// Егер көрсетіліп тұрған атаумен бірдей болса, `null` қайтарады.
  String? internationalSubtitle([String? langCode]) {
    final String shown = displayTitle(langCode).trim().toLowerCase();
    final String? intl =
        _nonEmpty(titleEn) ?? _nonEmpty(englishTitle) ?? _nonEmpty(romajiTitle);
    if (intl == null) return null;
    if (intl.trim().toLowerCase() == shown) return null;
    return intl;
  }

  String get localizedTitle => displayTitle();

  static String _stripHtml(String? text) {
    if (text == null || text.isEmpty) return '';
    return text
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&#39;', "'")
        .replaceAll('&nbsp;', ' ')
        .trim();
  }

  /// Episode count есептеу логикасы:
  /// - episodes != null && episodes > 0 болса, соны қолдану
  /// - әйтпесе nextAiringEpisode.episode - 1 (кемінде 1)
  /// - екеуі де жоқ болса 1
  static int computeEpisodeCount(Map<String, dynamic> json) {
    final int? rawEpInt = (json['episodes'] is num)
        ? (json['episodes'] as num).toInt()
        : int.tryParse((json['episodes'] ?? '').toString());
    if (rawEpInt != null && rawEpInt > 0) {
      return rawEpInt;
    }

    final dynamic nextAiring = json['nextAiringEpisode'];
    if (nextAiring is Map && nextAiring['episode'] != null) {
      final int? nextEp = (nextAiring['episode'] is num)
          ? (nextAiring['episode'] as num).toInt()
          : int.tryParse(nextAiring['episode'].toString());
      if (nextEp != null) {
        final int aired = nextEp - 1;
        return aired < 1 ? 1 : aired;
      }
    }

    return 1;
  }

  factory AnimeModel.fromJson(Map<String, dynamic> json) {
    final String id = (json['id'] ?? '').toString();
    final int? idMal = (json['idMal'] is num)
        ? (json['idMal'] as num).toInt()
        : int.tryParse((json['idMal'] ?? '').toString());

    // 1. title = title.english ?? title.romaji
    String title = '';
    String englishTitle = (json['englishTitle'] ?? '').toString().trim();
    String romajiTitle = (json['romajiTitle'] ?? '').toString().trim();
    String? nativeTitle;
    if (json['title'] is Map) {
      final titleMap = json['title'] as Map;
      final english = titleMap['english']?.toString().trim();
      final romaji = titleMap['romaji']?.toString().trim();
      final native = titleMap['native']?.toString().trim();
      if (english != null && english.isNotEmpty) {
        englishTitle = english;
      }
      if (romaji != null && romaji.isNotEmpty) {
        romajiTitle = romaji;
      }
      if (native != null && native.isNotEmpty) {
        nativeTitle = native;
      }
      if (englishTitle.isNotEmpty) {
        title = englishTitle;
      } else if (romajiTitle.isNotEmpty) {
        title = romajiTitle;
      }
    }
    if (title.isEmpty) {
      title = (json['title'] ?? json['name'] ?? '').toString();
    }

    final String? titleRomaji =
        _nonEmpty(json['titleRomaji']?.toString()) ?? _nonEmpty(romajiTitle);
    final String? titleEn =
        _nonEmpty(json['titleEn']?.toString()) ?? _nonEmpty(englishTitle);
    final String? titleNative =
        _nonEmpty(json['titleNative']?.toString()) ?? _nonEmpty(nativeTitle);
    final String? titleRu = _nonEmpty(json['titleRu']?.toString());
    final String? titleKk = _nonEmpty(json['titleKk']?.toString());

    final List<String> synonyms = (json['synonyms'] is List)
        ? (json['synonyms'] as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];

    // 2. posterUrl = coverImage.extraLarge
    String extraLargeCover = '';
    if (json['coverImage'] is Map) {
      extraLargeCover =
          (json['coverImage']['extraLarge'] ?? '').toString().trim();
    }
    final String posterUrl = extraLargeCover.isNotEmpty
        ? extraLargeCover
        : (json['posterUrl'] ?? json['imageUrl'] ?? '').toString();

    // 3. coverUrl = bannerImage ?? coverUrl ?? coverImage.extraLarge
    final String rawBanner = (json['bannerImage'] ?? '').toString().trim();
    final String storedCover = (json['coverUrl'] ?? '').toString().trim();
    final String coverUrl = rawBanner.isNotEmpty
        ? rawBanner
        : (storedCover.isNotEmpty ? storedCover : posterUrl);

    // 4. rating = averageScore / 10 (averageScore null болса 0)
    double rating = 0.0;
    if (json['averageScore'] != null) {
      final num? scoreNum = num.tryParse(json['averageScore'].toString());
      if (scoreNum != null) {
        rating = double.parse((scoreNum / 10.0).toStringAsFixed(1));
      }
    } else if (json['rating'] != null) {
      rating = (json['rating'] is num)
          ? (json['rating'] as num).toDouble()
          : double.tryParse(json['rating'].toString()) ?? 0.0;
    }

    // 5. year = seasonYear ?? startDate.year
    String year = '';
    if (json['seasonYear'] != null) {
      year = json['seasonYear'].toString();
    } else if (json['startDate'] is Map && json['startDate']['year'] != null) {
      year = json['startDate']['year'].toString();
    } else if (json['year'] != null) {
      year = json['year'].toString();
    }

    // 6. synopsis = description-дағы HTML тегтер тазаланған мәтін
    final String synopsis = _stripHtml(
      json['description']?.toString() ?? json['synopsis']?.toString(),
    );
    final String? descriptionRu = _nonEmpty(
      _stripHtml(json['descriptionRu']?.toString()),
    );
    final String? descriptionKk = _nonEmpty(
      _stripHtml(json['descriptionKk']?.toString()),
    );

    // 7. Episode count logic
    final int computedEp = computeEpisodeCount(json);
    final String episodes = computedEp.toString();

    // 8. genres: null болса бос тізім []
    final List<String> genres = (json['genres'] is List)
        ? (json['genres'] as List).map((e) => e.toString()).toList()
        : const <String>[];

    // 9. status, format, duration
    final String? status = json['status']?.toString().trim();
    final String? format = json['format']?.toString().trim();
    final int? duration = (json['duration'] is num)
        ? (json['duration'] as num).toInt()
        : int.tryParse((json['duration'] ?? '').toString());

    // 10. Studio: isAnimationStudio == true болатын бірінші студия атауы (болмаса бос)
    String resolvedStudio = '';
    if (json['studios'] is Map && json['studios']['nodes'] is List) {
      final List nodes = json['studios']['nodes'] as List;
      for (final node in nodes) {
        if (node is Map && node['isAnimationStudio'] == true) {
          final String sName = (node['name'] ?? '').toString().trim();
          if (sName.isNotEmpty) {
            resolvedStudio = sName;
            break;
          }
        }
      }
    } else if (json['studio'] is String) {
      resolvedStudio = json['studio'] as String;
    }

    // 11. streamingEpisodes
    final List<StreamingEpisodeInfo> streamingList = [];
    if (json['streamingEpisodes'] is List) {
      for (final item in json['streamingEpisodes'] as List) {
        if (item is Map<String, dynamic>) {
          streamingList.add(StreamingEpisodeInfo.fromJson(item));
        }
      }
    }

    // 12. relations.edges
    final List<SeasonRelationEdge> relEdges = [];
    if (json['relations'] is Map && json['relations']['edges'] is List) {
      for (final edge in json['relations']['edges'] as List) {
        if (edge is Map<String, dynamic>) {
          relEdges.add(SeasonRelationEdge.fromJson(edge));
        }
      }
    }

    final List<FranchiseItem> parsedFranchise = [];
    if (json['franchiseItems'] is List) {
      for (final rawItem in json['franchiseItems'] as List) {
        final f = FranchiseItem.fromJson(rawItem);
        if (f != null) parsedFranchise.add(f);
      }
    }

    final NextAiringInfo? nextAiring =
        NextAiringInfo.fromJson(json['nextAiring'] ?? json['nextAiringEpisode']);
    final String? broadcastDay = _nonEmpty(json['broadcastDay']?.toString());
    final String? broadcastTimeAlmaty = _nonEmpty(
      (json['broadcastTimeAlmaty'] ?? json['broadcastTimeJst'])?.toString(),
    );

    return AnimeModel(
      id: id,
      idMal: idMal,
      title: title,
      englishTitle: englishTitle,
      romajiTitle: romajiTitle,
      titleRomaji: titleRomaji,
      titleEn: titleEn,
      titleNative: titleNative,
      titleRu: titleRu,
      titleKk: titleKk,
      descriptionRu: descriptionRu,
      descriptionKk: descriptionKk,
      synonyms: synonyms,
      posterUrl: posterUrl,
      coverUrl: coverUrl,
      rating: rating,
      year: year,
      synopsis: synopsis,
      episodes: episodes,
      computedEpisodes: computedEp,
      genres: genres,
      status: status,
      format: format,
      duration: duration,
      studio: resolvedStudio,
      streamingEpisodes: streamingList,
      relationEdges: relEdges,
      franchiseItems: parsedFranchise,
      nextAiring: nextAiring,
      broadcastDay: broadcastDay,
      broadcastTimeAlmaty: broadcastTimeAlmaty,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      if (idMal != null) 'idMal': idMal,
      'title': title,
      'englishTitle': englishTitle,
      'romajiTitle': romajiTitle,
      'titleRomaji': titleRomaji,
      'titleEn': titleEn,
      'titleNative': titleNative,
      'titleRu': titleRu,
      'titleKk': titleKk,
      if (descriptionRu != null) 'descriptionRu': descriptionRu,
      if (descriptionKk != null) 'descriptionKk': descriptionKk,
      'synonyms': synonyms,
      'posterUrl': posterUrl,
      'coverUrl': coverUrl,
      'rating': rating,
      'year': year,
      'synopsis': synopsis,
      'episodes': computedEpisodes,
      'genres': genres,
      'status': status,
      'format': format,
      'duration': duration,
      'studio': studioName,
      'streamingEpisodes': streamingEpisodes.map((e) => e.toJson()).toList(),
      if (franchiseItems.isNotEmpty)
        'franchiseItems': franchiseItems.map((e) => e.toJson()).toList(),
      if (nextAiring != null) 'nextAiring': nextAiring!.toJson(),
      if (broadcastDay != null) 'broadcastDay': broadcastDay,
      if (broadcastTimeAlmaty != null)
        'broadcastTimeAlmaty': broadcastTimeAlmaty,
    };
  }

  AnimeModel copyWith({
    String? id,
    int? idMal,
    String? title,
    String? englishTitle,
    String? romajiTitle,
    String? titleRomaji,
    String? titleEn,
    String? titleNative,
    String? titleRu,
    String? titleKk,
    String? descriptionRu,
    String? descriptionKk,
    List<String>? synonyms,
    String? posterUrl,
    String? coverUrl,
    String? imageUrl,
    String? coverImageUrl,
    String? bannerUrl,
    String? hdBannerUrl,
    double? rating,
    String? year,
    String? synopsis,
    String? episodes,
    int? computedEpisodes,
    List<String>? genres,
    String? status,
    String? format,
    int? duration,
    String? studio,
    List<StreamingEpisodeInfo>? streamingEpisodes,
    List<SeasonRelationEdge>? relationEdges,
    List<FranchiseItem>? franchiseItems,
    NextAiringInfo? nextAiring,
    String? broadcastDay,
    String? broadcastTimeAlmaty,
  }) {
    return AnimeModel(
      id: id ?? this.id,
      idMal: idMal ?? this.idMal,
      title: title ?? this.title,
      englishTitle: englishTitle ?? this.englishTitle,
      romajiTitle: romajiTitle ?? this.romajiTitle,
      titleRomaji: titleRomaji ?? this.titleRomaji,
      titleEn: titleEn ?? this.titleEn,
      titleNative: titleNative ?? this.titleNative,
      titleRu: titleRu ?? this.titleRu,
      titleKk: titleKk ?? this.titleKk,
      descriptionRu: descriptionRu ?? this.descriptionRu,
      descriptionKk: descriptionKk ?? this.descriptionKk,
      synonyms: synonyms ?? this.synonyms,
      posterUrl: posterUrl ?? imageUrl ?? this.posterUrl,
      coverUrl: coverUrl ??
          coverImageUrl ??
          bannerUrl ??
          hdBannerUrl ??
          this.coverUrl,
      rating: rating ?? this.rating,
      year: year ?? this.year,
      synopsis: synopsis ?? this.synopsis,
      episodes: episodes ?? this.episodes,
      computedEpisodes: computedEpisodes ?? this.computedEpisodes,
      genres: genres ?? this.genres,
      status: status ?? this.status,
      format: format ?? this.format,
      duration: duration ?? this.duration,
      studio: studio ?? studioName,
      streamingEpisodes: streamingEpisodes ?? this.streamingEpisodes,
      relationEdges: relationEdges ?? this.relationEdges,
      franchiseItems: franchiseItems ?? this.franchiseItems,
      nextAiring: nextAiring ?? this.nextAiring,
      broadcastDay: broadcastDay ?? this.broadcastDay,
      broadcastTimeAlmaty: broadcastTimeAlmaty ?? this.broadcastTimeAlmaty,
    );
  }

  /// Статус мәтіні (тілге сәйкес):
  String localizedStatus([String? langCode]) {
    return AppLocalizations.displayStatus(status, langCode);
  }

  /// Ұзақтығы: "N мин" / "N min" (null болса бос жол)
  String get durationLabel => (duration != null && duration! > 0)
      ? AppLocalizations.formatDuration(duration)
      : '';

  /// Карточка формат белгісі (тілге сәйкес):
  String get formatLabel {
    final String f = (format ?? '').toUpperCase();
    if (f == 'MOVIE') {
      return AppLocalizations.displayFormat('MOVIE');
    }
    if (f == 'TV' || f == 'TV_SHORT' || f == 'ONA') {
      return '${AppLocalizations.displayFormat(f)} • ${AppLocalizations.formatEpisodes(computedEpisodes)}';
    }
    if (f.isNotEmpty) {
      return AppLocalizations.displayFormat(f);
    }
    return '${AppLocalizations.displayFormat('TV')} • ${AppLocalizations.formatEpisodes(computedEpisodes)}';
  }

  /// Жанрлардың локализацияланған тізімі (API-ге арналған `genres` өзгермейді).
  List<String> get localizedGenres =>
      genres.map((g) => AppLocalizations.displayGenre(g)).toList();

  // Бар интерфейстермен және виджеттермен үйлесімділік геттерлері:
  String get imageUrl => posterUrl;
  String get bannerUrl => coverUrl.isNotEmpty ? coverUrl : posterUrl;
  String get coverImageUrl => coverUrl.isNotEmpty ? coverUrl : posterUrl;
  String get heroCoverUrl => coverUrl.isNotEmpty ? coverUrl : posterUrl;
  String get hdBannerUrl => coverUrl.isNotEmpty ? coverUrl : posterUrl;
  String get posterImageUrl => posterUrl;
  String get originalTitle => romajiTitle.isNotEmpty ? romajiTitle : title;
  String get targetRussianTitle => title;
  String get russianName => title;
  String get studio => studioName;
  String get genre => genres.isNotEmpty
      ? AppLocalizations.displayGenre(genres.first)
      : AppLocalizations.t('anime_default_genre');
  String get subtitle => [
        if (year.isNotEmpty) year,
        formatLabel,
      ].join(' • ');
  bool get isMovie => (format ?? '').toUpperCase() == 'MOVIE';
  int get episodesCount => computedEpisodes;
  String get statusBadge => formatLabel;
  bool get isAccentBadge => rating >= 8.0;
  String get dubbing => 'SUB';
  double get progress => 0.0;
  String get remaining => '';
  String get videoUrl => defaultVideoUrl;
}
