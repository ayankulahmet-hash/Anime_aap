import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../models/anime_model.dart';
import 'api_service.dart';

/// Жанр конфигурациясы (API мәні -> локализацияланған атауы + сұрыптау түрі)
class GenreConfig {
  final String alias;
  final String apiValue;
  final String kazakhLabel;
  final String sort;

  const GenreConfig({
    required this.alias,
    required this.apiValue,
    required this.kazakhLabel,
    required this.sort,
  });

  String get localizedLabel => AppLocalizations.displayGenre(apiValue);
}

/// Басты беттегі бір жанр қатары
class HomeGenreRow {
  final String genreKey;
  final String _fallbackTitle;
  final List<AnimeModel> items;

  const HomeGenreRow({
    required this.genreKey,
    required String title,
    required this.items,
  }) : _fallbackTitle = title;

  String get title {
    final translated = AppLocalizations.displayGenre(genreKey);
    return translated.isNotEmpty ? translated : _fallbackTitle;
  }
}

/// Басты беттің біріктірілген деректері (100% TMDB 4K + Fanart.tv, нөль қайталану)
class HomeFeedData {
  final List<AnimeModel> hero;
  final List<AnimeModel> popular;
  final List<AnimeModel> topRated;
  final List<AnimeModel> movies;
  final List<HomeGenreRow> rows;
  final List<AnimeModel> spotlights;

  const HomeFeedData({
    this.hero = const [],
    this.popular = const [],
    this.topRated = const [],
    this.movies = const [],
    required this.rows,
    required this.spotlights,
  });
}

/// Беттелген (paginated) аниме нәтижесі
class PaginatedAnimeResult {
  final List<AnimeModel> items;
  final bool hasNextPage;
  final bool isKazakhNoMatch;

  const PaginatedAnimeResult({
    required this.items,
    required this.hasNextPage,
    this.isKazakhNoMatch = false,
  });
}

class _CacheEntry<T> {
  final T data;
  final DateTime timestamp;

  const _CacheEntry({
    required this.data,
    required this.timestamp,
  });

  bool isValid(Duration ttl) => DateTime.now().difference(timestamp) < ttl;
}

/// 100% TMDB API + Fanart.tv API негізіндегі таза деректер қабаты (бірыңғай кілт: tmdbId).
class AnimeRepository {
  static const Duration _cacheTtl = Duration(minutes: 10);

  static final Map<String, AnimeModel> _animeCache = {};
  static final Map<String, _CacheEntry<AnimeModel>> _fullDetailCache = {};
  static final Map<String, _CacheEntry<List<AnimeModel>>> _scheduleDayCache =
      {};
  static final Map<String, List<AnimeSeasonItem>> _seasonChainCache = {};
  static _CacheEntry<HomeFeedData>? _homeFeedCache;
  static Future<HomeFeedData>? _homeFeedInFlight;
  static final Map<String, _CacheEntry<PaginatedAnimeResult>> _genrePageCache =
      {};
  static final Map<String, _CacheEntry<List<AnimeModel>>> _listQueryCache = {};
  static final Map<String, _CacheEntry<PaginatedAnimeResult>>
      _multilingualSearchCache = {};

  static const List<GenreConfig> homeGenres = [
    GenreConfig(
      alias: 'romance',
      apiValue: 'Romance',
      kazakhLabel: 'Романтика',
      sort: 'popularity',
    ),
    GenreConfig(
      alias: 'action',
      apiValue: 'Action',
      kazakhLabel: 'Экшен',
      sort: 'popularity',
    ),
    GenreConfig(
      alias: 'fantasy',
      apiValue: 'Fantasy',
      kazakhLabel: 'Фэнтези',
      sort: 'popularity',
    ),
    GenreConfig(
      alias: 'drama',
      apiValue: 'Drama',
      kazakhLabel: 'Драма',
      sort: 'ranked',
    ),
    GenreConfig(
      alias: 'comedy',
      apiValue: 'Comedy',
      kazakhLabel: 'Комедия',
      sort: 'popularity',
    ),
    GenreConfig(
      alias: 'scifi',
      apiValue: 'Sci-Fi',
      kazakhLabel: 'Ғылыми фантастика',
      sort: 'popularity',
    ),
    GenreConfig(
      alias: 'adventure',
      apiValue: 'Adventure',
      kazakhLabel: 'Шытырман оқиға',
      sort: 'popularity',
    ),
  ];

  static Future<Map<String, dynamic>> _getBackendJson(
    String path, {
    Map<String, String>? query,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final uri = Uri.parse('${ApiService.baseUrl}$path').replace(
      queryParameters: (query != null && query.isNotEmpty) ? query : null,
    );
    final response = await http
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Catalog API HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw Exception('Invalid catalog JSON response');
  }

  static AnimeModel _parseAndCacheCatalogItem(Map<String, dynamic> raw) {
    final model = AnimeModel.fromJson(raw);
    if (model.id.isNotEmpty) {
      _animeCache[model.id] = model;
    }

    // Бэкендтен келген TMDB 4K обой, постер, логотип және ресми маусымдарды 0ms кэшке сақтау
    final String bg = (raw['backdropUrl'] ?? raw['coverUrl'] ?? '')
        .toString()
        .trim();
    final String poster = (raw['posterUrl'] ?? '').toString().trim();
    final String logo = (raw['logoUrl'] ?? '').toString().trim();
    if (model.id.isNotEmpty &&
        (ApiService.isCleanOfficialImageUrl(bg) ||
            ApiService.isTmdbImageUrl(poster) ||
            logo.isNotEmpty)) {
      final seeded = AnimeArtworkData.fromJson(
        {
          'animeId': model.id,
          'tmdbId': raw['tmdbId'],
          'tvdbId': raw['tvdbId'],
          'seasonNumber': raw['seasonNumber'] ?? 1,
          'seasonName': raw['seasonName'] ?? '',
          'seasonOverview': raw['synopsis'] ?? '',
          'episodeCount': raw['computedEpisodes'] ?? 1,
          'seasons': raw['seasons'] ?? const [],
          'backdrops': raw['backdrops'] ?? const [],
          'tmdbConfirmed': true,
          'hasTmdbArtwork': true,
          'logoUrl': logo,
          'backdropUrl': bg,
          'posterUrl': poster,
          'rating': model.rating,
          'episodeStillItems': raw['episodeStillItems'] ?? const [],
          'episodeStills': raw['episodeStills'] ?? const [],
        },
        fallbackId: model.id,
      );
      ApiService.seedArtworkCache(seeded);
      if (seeded.seasons.isNotEmpty) {
        _seasonChainCache[model.id] = seeded.seasons;
      }
    }

    return model;
  }

  static List<AnimeModel> _parseItemList(dynamic rawList) {
    if (rawList is! List) return const [];
    final List<AnimeModel> out = [];
    for (final item in rawList) {
      if (item is Map) {
        out.add(_parseAndCacheCatalogItem(Map<String, dynamic>.from(item)));
      }
    }
    return out;
  }

  /// Барлық карточкалар TMDB/Fanart суреттерімен бэкендте дайын келеді; бұл метод тек тазалығын тексереді.
  static Future<List<AnimeModel>> enrichAndFilterWithTmdbArtwork(
    List<AnimeModel> rawList,
  ) async {
    return rawList
        .where((a) => ApiService.isValidAnilistId(a.id))
        .toList();
  }

  static void clearHomeCache() {
    _homeFeedCache = null;
    _listQueryCache.clear();
    _genrePageCache.clear();
    _multilingualSearchCache.clear();
  }

  /// 1. Басты беттің бүкіл дерегін БІР сұраныспен алу (`GET /api/catalog/home`):
  /// Hero (5) + Танымал (16) + Жоғары рейтингті (16) + Фильмдер (16) + 7 жанр қатары (15-17)
  /// Бүкіл бет бойынша `tmdbId` қайталануы = 0!
  static Future<HomeFeedData> fetchHomeFeed({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _homeFeedCache != null &&
        _homeFeedCache!.isValid(_cacheTtl)) {
      return _homeFeedCache!.data;
    }

    if (!forceRefresh && _homeFeedInFlight != null) {
      return _homeFeedInFlight!;
    }

    final future = _executeHomeFeedFetch(forceRefresh: forceRefresh);
    _homeFeedInFlight = future;
    try {
      final result = await future;
      _homeFeedCache = _CacheEntry(
        data: result,
        timestamp: DateTime.now(),
      );
      return result;
    } finally {
      if (_homeFeedInFlight == future) {
        _homeFeedInFlight = null;
      }
    }
  }

  static Future<HomeFeedData> _executeHomeFeedFetch({
    bool forceRefresh = false,
  }) async {
    final String lang = localeNotifier.currentLanguage;
    final body = await _getBackendJson(
      '/catalog/home',
      query: {
        'lang': lang,
        if (forceRefresh) 'refresh': 'true',
      },
      timeout: const Duration(seconds: 40),
    );
    final payload = body['data'] is Map<String, dynamic>
        ? body['data'] as Map<String, dynamic>
        : body;

    final hero = _parseItemList(payload['hero']);
    final popular = _parseItemList(payload['popular']);
    final topRated = _parseItemList(payload['topRated']);
    final movies = _parseItemList(payload['movies']);
    final spotlights = _parseItemList(payload['spotlights']);

    final List<HomeGenreRow> rows = [];
    if (payload['rows'] is List) {
      for (final rawRow in payload['rows'] as List) {
        if (rawRow is! Map) continue;
        final rowMap = Map<String, dynamic>.from(rawRow);
        final items = _parseItemList(rowMap['items']);
        if (items.isNotEmpty) {
          rows.add(
            HomeGenreRow(
              genreKey: (rowMap['genreKey'] ?? '').toString().trim(),
              title: (rowMap['title'] ?? '').toString().trim(),
              items: items,
            ),
          );
        }
      }
    }

    return HomeFeedData(
      hero: hero,
      popular: popular,
      topRated: topRated,
      movies: movies,
      rows: rows,
      spotlights: spotlights,
    );
  }

  /// Канондық AniList ағылшынша жанр атауларына сәйкестендіру кестесі (Genre Mapper).
  /// Қазақша (`kk`), орысша (`ru`) немесе ағылшынша (`en`) кез келген жанр атауын
  /// сервер мен AniList GraphQL түсінетін ресми ағылшынша кілтке айналдырады.
  static const Map<String, String> _canonicalGenreMap = {
    // Action
    'action': 'Action',
    'экшен': 'Action',
    'экшн': 'Action',
    'боевик': 'Action',
    // Adventure
    'adventure': 'Adventure',
    'шытырман оқиға': 'Adventure',
    'шытырман': 'Adventure',
    'приключения': 'Adventure',
    // Comedy
    'comedy': 'Comedy',
    'комедия': 'Comedy',
    // Drama
    'drama': 'Drama',
    'драма': 'Drama',
    // Fantasy
    'fantasy': 'Fantasy',
    'фэнтези': 'Fantasy',
    // Romance
    'romance': 'Romance',
    'романтика': 'Romance',
    // Sci-Fi
    'sci-fi': 'Sci-Fi',
    'scifi': 'Sci-Fi',
    'sci fi': 'Sci-Fi',
    'science fiction': 'Sci-Fi',
    'ғылыми фантастика': 'Sci-Fi',
    'фантастика': 'Sci-Fi',
    // Slice of Life
    'slice of life': 'Slice of Life',
    'slice-of-life': 'Slice of Life',
    'күнделікті өмір': 'Slice of Life',
    'повседневность': 'Slice of Life',
    // Sports
    'sports': 'Sports',
    'sport': 'Sports',
    'спорт': 'Sports',
    // Supernatural
    'supernatural': 'Supernatural',
    'мистика': 'Supernatural',
    'тылсым күштер': 'Supernatural',
    'тылсым': 'Supernatural',
    'сверхъестественное': 'Supernatural',
    // Thriller
    'thriller': 'Thriller',
    'триллер': 'Thriller',
    'детектив және триллер': 'Thriller',
    'детектив и триллер': 'Thriller',
    // Horror
    'horror': 'Horror',
    'қорқынышты': 'Horror',
    'ужасы': 'Horror',
    'хоррор': 'Horror',
    // Mystery
    'mystery': 'Mystery',
    'детектив': 'Mystery',
    'тайна': 'Mystery',
    'құпия': 'Mystery',
    // Psychological
    'psychological': 'Psychological',
    'психологиялық': 'Psychological',
    'психология': 'Psychological',
    // Mecha
    'mecha': 'Mecha',
    'меха': 'Mecha',
    // Music
    'music': 'Music',
    'музыка': 'Music',
    'музыкалық': 'Music',
    // Extra AniList genres
    'mahou shoujo': 'Mahou Shoujo',
    'сиқырлы қыздар': 'Mahou Shoujo',
    'махо-сёдзё': 'Mahou Shoujo',
    'ecchi': 'Ecchi',
    'этти': 'Ecchi',
    'экчи': 'Ecchi',
  };

  /// Кез келген локализацияланған жанрды (kk/ru/en) AniList-тің канондық ағылшынша атауына айналдырады.
  static String normalizeGenreToCanonical(String rawGenre) {
    final String trimmed = rawGenre.trim();
    if (trimmed.isEmpty) return '';
    final String lowered =
        trimmed.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (lowered == 'all' || lowered == 'барлығы' || lowered == 'все') {
      return '';
    }
    return _canonicalGenreMap[lowered] ?? trimmed;
  }

  /// 2. Жанр бойынша беттелген тізім (`GET /api/catalog/genre/:genre`)
  static Future<PaginatedAnimeResult> fetchAnimeByGenre(
    String genre, {
    int page = 1,
    int perPage = 30,
    bool forceRefresh = false,
  }) async {
    final String canonicalGenre = normalizeGenreToCanonical(genre);
    if (canonicalGenre.isEmpty) {
      return const PaginatedAnimeResult(items: [], hasNextPage: false);
    }
    final String cacheKey = '$canonicalGenre:$page:$perPage';
    if (!forceRefresh) {
      final cached = _genrePageCache[cacheKey];
      if (cached != null &&
          cached.data.items.isNotEmpty &&
          cached.isValid(_cacheTtl)) {
        return cached.data;
      }
    }

    final body = await _getBackendJson(
      '/catalog/genre/${Uri.encodeComponent(canonicalGenre)}',
      query: {
        'page': '$page',
        'limit': '$perPage',
      },
    );
    final items = _parseItemList(body['items'] ?? body['data']);
    final result = PaginatedAnimeResult(
      items: items,
      hasNextPage: body['hasNextPage'] == true,
    );
    if (items.isNotEmpty) {
      _genrePageCache[cacheKey] = _CacheEntry(
        data: result,
        timestamp: DateTime.now(),
      );
    }
    return result;
  }

  /// 3. Іздеу және сүзгілер (`GET /api/catalog/search`) — TMDB ru-RU + en-US (Кириллица + Латын)
  static Future<PaginatedAnimeResult> searchAnimeWithFilters({
    String? query,
    String? genre,
    int? year,
    String? status,
    String? format,
    int page = 1,
    int perPage = 20,
  }) async {
    final String canonicalGenre =
        genre != null ? normalizeGenreToCanonical(genre) : '';
    final q = <String, String>{
      'page': '$page',
      'limit': '$perPage',
      if ((query ?? '').trim().isNotEmpty) 'q': query!.trim(),
      if (canonicalGenre.isNotEmpty) 'genre': canonicalGenre,
      if ((status ?? '').trim().isNotEmpty && status!.trim() != 'All')
        'status': status.trim(),
      if ((format ?? '').trim().isNotEmpty && format!.trim() != 'All')
        'format': format.trim() == 'OVA_ONA' || format.trim() == 'OVA/ONA'
            ? 'OVA'
            : format.trim(),
      if (year != null && year > 1900) 'year': '$year',
    };

    final body = await _getBackendJson('/catalog/search', query: q);
    final items = _parseItemList(body['items'] ?? body['data']);
    return PaginatedAnimeResult(
      items: items,
      hasNextPage: body['hasNextPage'] == true,
      isKazakhNoMatch:
          (query ?? '').trim().isNotEmpty && items.isEmpty && page == 1,
    );
  }

  /// 4. Көптілді (Кириллица + Латын) тірі іздеу — тікелей TMDB бэкенді арқылы
  static Future<PaginatedAnimeResult> searchMultilingual({
    String? query,
    String? genre,
    int? year,
    String? status,
    String? format,
    int page = 1,
    int perPage = 20,
  }) =>
      searchAnimeMultilingual(
        query: query ?? '',
        genre: genre,
        year: year,
        status: status,
        format: format,
        page: page,
        perPage: perPage,
      );

  static Future<PaginatedAnimeResult> searchAnimeMultilingual({
    required String query,
    String? genre,
    int? year,
    String? status,
    String? format,
    int page = 1,
    int perPage = 20,
  }) async {
    final trimmed = query.trim();
    final canonicalGenre =
        genre != null ? normalizeGenreToCanonical(genre) : '';
    final cacheKey =
        '${trimmed.toLowerCase()}|$canonicalGenre|${year ?? ""}|${status ?? ""}|${format ?? ""}|$page|$perPage';
    final cached = _multilingualSearchCache[cacheKey];
    if (cached != null &&
        (cached.data.items.isNotEmpty || trimmed.isNotEmpty) &&
        cached.isValid(_cacheTtl)) {
      return cached.data;
    }

    final result = await searchAnimeWithFilters(
      query: trimmed,
      genre: canonicalGenre.isNotEmpty ? canonicalGenre : null,
      year: year,
      status: status,
      format: format,
      page: page,
      perPage: perPage,
    );
    if (result.items.isNotEmpty || trimmed.isNotEmpty) {
      _multilingualSearchCache[cacheKey] = _CacheEntry(
        data: result,
        timestamp: DateTime.now(),
      );
    }
    return result;
  }

  static Future<List<AnimeModel>> fetchTrendingAnime({
    int page = 1,
    int perPage = 20,
  }) async {
    if (page == 1) {
      final home = await fetchHomeFeed();
      final combined = [...home.hero, ...home.popular, ...home.topRated];
      if (combined.isNotEmpty) return combined;
    }
    final res = await searchAnimeWithFilters(page: page, perPage: perPage);
    return res.items;
  }

  static Future<List<AnimeModel>> fetchPopularAnime([
    int? page,
    int? limit,
  ]) async {
    final p = page ?? 1;
    if (p == 1) {
      final home = await fetchHomeFeed();
      if (home.popular.isNotEmpty) return home.popular;
    }
    final res = await searchAnimeWithFilters(
      page: p,
      perPage: limit ?? 20,
    );
    return res.items;
  }

  static Future<List<AnimeModel>> fetchAnimeMovies({
    int page = 1,
    int perPage = 16,
  }) async {
    if (page == 1) {
      final home = await fetchHomeFeed();
      if (home.movies.isNotEmpty) return home.movies;
    }
    final res = await searchAnimeWithFilters(
      format: 'MOVIE',
      page: page,
      perPage: perPage,
    );
    return res.items;
  }

  static Future<List<AnimeModel>> searchAnime(
    String query, [
    int? page,
    int? limit,
  ]) async {
    if (query.trim().isEmpty) return [];
    final res = await searchAnimeMultilingual(
      query: query.trim(),
      page: page ?? 1,
      perPage: limit ?? 12,
    );
    return res.items;
  }

  static Future<List<AnimeModel>> fetchTopAnime([
    int? page,
    int? limit,
  ]) async {
    final home = await fetchHomeFeed();
    final combined = [...home.hero, ...home.popular, ...home.topRated];
    if (combined.isNotEmpty) return combined;
    final res = await searchAnimeWithFilters(
      page: page ?? 1,
      perPage: limit ?? 20,
    );
    return res.items;
  }

  static Future<List<AnimeModel>> fetchAnimeByCategory(
    String category, [
    int? page,
    int? limit,
  ]) async {
    final res = await fetchAnimeByGenre(
      category,
      page: page ?? 1,
      perPage: limit ?? 20,
    );
    return res.items;
  }

  /// Апталық онгоинг кестесі (`GET /api/schedule?day=monday..sunday`) — 100% TMDB w780 постерлерімен
  static Future<List<AnimeModel>> fetchDaySchedule(
    String day, {
    bool forceRefresh = false,
  }) async {
    final cleanDay = day.trim().toLowerCase();
    if (cleanDay.isEmpty) return const [];

    if (!forceRefresh) {
      final hit = _scheduleDayCache[cleanDay];
      if (hit != null && hit.isValid(const Duration(minutes: 30))) {
        return hit.data;
      }
    }

    try {
      final body = await _getBackendJson(
        '/schedule',
        query: {
          'day': cleanDay,
          if (forceRefresh) 'refresh': '1',
        },
        timeout: const Duration(seconds: 30),
      );
      final list = _parseItemList(body['items'] ?? body['data']);
      _scheduleDayCache[cleanDay] = _CacheEntry(
        data: list,
        timestamp: DateTime.now(),
      );
      return list;
    } catch (_) {
      return _scheduleDayCache[cleanDay]?.data ?? const [];
    }
  }

  /// Бірыңғай `tmdbId` бойынша толық аниме дерегін (`nextAiring` таймерімен бірге) алу
  static Future<AnimeModel?> fetchAnimeById(
    dynamic id, {
    int seasonNumber = 1,
    String? mediaType,
    bool forceRefresh = false,
  }) async {
    final String idStr = (id ?? '').toString().trim();
    if (!ApiService.isValidAnilistId(idStr)) return null;

    final String safeMedia =
        (mediaType ?? '').trim().toLowerCase() == 'movie' ? 'movie' : '';
    final String lang = localeNotifier.currentLanguage;
    final String detailKey =
        '$idStr:${safeMedia.isEmpty ? "tv" : safeMedia}:s$seasonNumber:$lang';
    if (!forceRefresh) {
      final fullHit = _fullDetailCache[detailKey];
      if (fullHit != null && fullHit.isValid(const Duration(minutes: 15))) {
        return fullHit.data;
      }
    }

    try {
      final body = await _getBackendJson(
        '/catalog/anime/${Uri.encodeComponent(idStr)}',
        query: {
          'season': '$seasonNumber',
          'lang': lang,
          if (safeMedia.isNotEmpty) 'mediaType': safeMedia,
        },
      );
      if (body['data'] is Map) {
        final parsed = _parseAndCacheCatalogItem(
          Map<String, dynamic>.from(body['data'] as Map),
        );
        _fullDetailCache[detailKey] = _CacheEntry(
          data: parsed,
          timestamp: DateTime.now(),
        );
        return parsed;
      }
    } catch (_) {
      return _fullDetailCache[detailKey]?.data ?? _animeCache[idStr];
    }
    return _fullDetailCache[detailKey]?.data ?? _animeCache[idStr];
  }

  /// Тек TMDB-дің ресми маусымдарын (`season_number >= 1` және `episode_count > 0`) қайтару!
  /// Жасанды `5-маусым` / `6-маусым` болмайды.
  static Future<List<AnimeSeasonItem>> fetchSeasonChain(
    AnimeModel currentAnime,
  ) async {
    final String cleanId = currentAnime.id.trim();
    if (!ApiService.isValidAnilistId(cleanId)) {
      return [
        AnimeSeasonItem(
          id: cleanId,
          title: 'Season 1',
          seasonNumber: 1,
          episodeCount: currentAnime.computedEpisodes,
          isTmdbSeason: true,
        ),
      ];
    }

    final cached = _seasonChainCache[cleanId];
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    final art = await ApiService.fetchAnimeArtwork(
      animeId: cleanId,
      title: currentAnime.displayTitle(),
      englishTitle: currentAnime.englishTitle,
      romajiTitle: currentAnime.romajiTitle,
      seasonNumber: 1,
    );

    if (art != null && art.seasons.isNotEmpty) {
      _seasonChainCache[cleanId] = art.seasons;
      return art.seasons;
    }

    return [
      AnimeSeasonItem(
        id: cleanId,
        title: 'Season 1',
        seasonNumber: 1,
        episodeCount: currentAnime.computedEpisodes > 0
            ? currentAnime.computedEpisodes
            : 1,
        posterUrl: currentAnime.posterUrl,
        backdropUrl: currentAnime.coverUrl,
        overview: currentAnime.synopsis,
        isTmdbSeason: true,
      ),
    ];
  }

  static Future<List<Map<String, dynamic>>> fetchAnimeEpisodes(
    dynamic id,
  ) async {
    return [];
  }
}
