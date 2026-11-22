import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../data/anime_dictionary.dart';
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
    final String lang = langCode ?? localeNotifier.currentLanguage;
    final String? kk = AnimeDictionary.getKazakhTitleById(nodeId);
    final String? ru = AnimeDictionary.getRussianTitleById(nodeId);
    final String? en =
        (titleEn != null && titleEn!.trim().isNotEmpty) ? titleEn!.trim() : null;
    final String? rom = (titleRomaji != null && titleRomaji!.trim().isNotEmpty)
        ? titleRomaji!.trim()
        : null;
    switch (lang) {
      case 'en':
        return en ?? rom ?? nodeTitle;
      case 'ru':
        return ru ?? en ?? rom ?? nodeTitle;
      case 'kk':
      default:
        return kk ?? ru ?? en ?? rom ?? nodeTitle;
    }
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

/// Тізбектелген маусым моделі
class AnimeSeasonItem {
  final String id;
  final String title;
  final int seasonNumber;

  const AnimeSeasonItem({
    required this.id,
    required this.title,
    required this.seasonNumber,
  });

  String displayTitle([String? langCode]) {
    final String lang = langCode ?? localeNotifier.currentLanguage;
    final String? kk = AnimeDictionary.getKazakhTitleById(id);
    final String? ru = AnimeDictionary.getRussianTitleById(id);
    switch (lang) {
      case 'en':
        return title;
      case 'ru':
        return ru ?? title;
      case 'kk':
      default:
        return kk ?? ru ?? title;
    }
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

  /// Көрсетуге арналған атау (Display-only):
  /// - en -> titleEn ?? titleRomaji
  /// - ru -> titleRu ?? titleEn ?? titleRomaji (немесе Shikimori RussianTitleCache)
  /// - kk -> titleKk ?? titleRu ?? titleEn ?? titleRomaji
  /// ЕСКЕРТУ: Іздеу мен видео көздерін сәйкестендіруде бұл қолданылмайды!
  String displayTitle([String? langCode]) {
    final String lang = langCode ?? localeNotifier.currentLanguage;
    final String? en = _nonEmpty(titleEn) ?? _nonEmpty(englishTitle);
    final String? romaji =
        _nonEmpty(titleRomaji) ?? _nonEmpty(romajiTitle) ?? _nonEmpty(title);
    final String? ru = _nonEmpty(titleRu) ??
        AnimeDictionary.getRussianTitleById(id) ??
        (idMal != null ? RussianTitleCache.get(idMal!) : null);
    final String? kk =
        _nonEmpty(titleKk) ?? AnimeDictionary.getKazakhTitleById(id);
    final String fallback = _nonEmpty(title) ?? '';

    switch (lang) {
      case 'en':
        return en ?? romaji ?? fallback;
      case 'ru':
        return ru ?? en ?? romaji ?? fallback;
      case 'kk':
      default:
        return kk ?? ru ?? en ?? romaji ?? fallback;
    }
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
    final String? titleRu = _nonEmpty(json['titleRu']?.toString()) ??
        AnimeDictionary.getRussianTitleById(id);
    final String? titleKk = _nonEmpty(json['titleKk']?.toString()) ??
        AnimeDictionary.getKazakhTitleById(id);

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
