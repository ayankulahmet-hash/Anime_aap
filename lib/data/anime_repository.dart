import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import '../core/localization/app_localizations.dart';
import '../models/anime_model.dart';
import 'anime_dictionary.dart';
import 'api_service.dart';
import 'russian_title_cache.dart';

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

  /// Ағымдағы тілдегі жанр атауы (API мәні өзгеріссіз ағылшынша қалады).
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

  /// Қатардың тақырыбы тіл ауысқанда бірден жаңарады.
  String get title {
    final translated = AppLocalizations.displayGenre(genreKey);
    return translated.isNotEmpty ? translated : _fallbackTitle;
  }
}

/// Басты беттің біріктірілген деректері (жанр қатарлары + промо-баннерлер)
class HomeFeedData {
  final List<HomeGenreRow> rows;
  final List<AnimeModel> spotlights;

  const HomeFeedData({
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

/// AniList GraphQL API ресми деректер қабаты (ID және сұраныс бойынша кэштеумен)
class AnimeRepository {
  static const String _endpoint = 'https://graphql.anilist.co';
  static const Duration _cacheTtl = Duration(minutes: 10);

  /// AniList rate limit (~90 req/min) сақтау үшін кэштер
  static final Map<String, AnimeModel> _animeCache = {};
  static final Map<String, List<AnimeSeasonItem>> _seasonChainCache = {};
  static _CacheEntry<HomeFeedData>? _homeFeedCache;
  static Future<HomeFeedData>? _homeFeedInFlight;
  static final Map<String, _CacheEntry<PaginatedAnimeResult>> _genrePageCache =
      {};
  static final Map<String, _CacheEntry<List<AnimeModel>>> _listQueryCache = {};
  static final Map<String, _CacheEntry<PaginatedAnimeResult>>
      _multilingualSearchCache = {};

  /// Shikimori API базалық URL мекенжайы (сынақтар кезінде қолжетімсіздікті симуляциялауға болады)
  static String shikimoriBaseUrl = 'https://shikimori.io/api';
  static DateTime _lastShikimoriCall =
      DateTime.fromMillisecondsSinceEpoch(0);

  // Тек негізгі TV маусымдары ғана: SPIN_OFF, SIDE_STORY, SPECIAL, OVA, ONA, MOVIE, ALTERNATIVE алынып тасталады
  static const Set<String> _seasonAllowedFormats = {'TV'};

  /// Басты бет пен Іздеу сүзгісінде қолданылатын 9 негізгі жанр
  static const List<GenreConfig> homeGenres = [
    GenreConfig(
      alias: 'action',
      apiValue: 'Action',
      kazakhLabel: 'Экшен',
      sort: 'POPULARITY_DESC',
    ),
    GenreConfig(
      alias: 'romance',
      apiValue: 'Romance',
      kazakhLabel: 'Романтика',
      sort: 'SCORE_DESC',
    ),
    GenreConfig(
      alias: 'fantasy',
      apiValue: 'Fantasy',
      kazakhLabel: 'Фэнтези',
      sort: 'TRENDING_DESC',
    ),
    GenreConfig(
      alias: 'scifi',
      apiValue: 'Sci-Fi',
      kazakhLabel: 'Ғылыми фантастика',
      sort: 'POPULARITY_DESC',
    ),
    GenreConfig(
      alias: 'adventure',
      apiValue: 'Adventure',
      kazakhLabel: 'Шытырман оқиға',
      sort: 'SCORE_DESC',
    ),
    GenreConfig(
      alias: 'comedy',
      apiValue: 'Comedy',
      kazakhLabel: 'Комедия',
      sort: 'TRENDING_DESC',
    ),
    GenreConfig(
      alias: 'drama',
      apiValue: 'Drama',
      kazakhLabel: 'Драма',
      sort: 'POPULARITY_DESC',
    ),
    GenreConfig(
      alias: 'horror',
      apiValue: 'Horror',
      kazakhLabel: 'Қорқынышты',
      sort: 'SCORE_DESC',
    ),
    GenreConfig(
      alias: 'sports',
      apiValue: 'Sports',
      kazakhLabel: 'Спорт',
      sort: 'TRENDING_DESC',
    ),
  ];

  /// Ортақ GraphQL фрагменті F
  static const String _sharedFragmentF = r'''
fragment F on Media {
  id
  idMal
  title {
    romaji
    english
    native
  }
  description
  averageScore
  genres
  episodes
  format
  seasonYear
  bannerImage
  coverImage {
    large
    extraLarge
  }
}
''';

  static const String _mediaFields = r'''
      id
      idMal
      title {
        romaji
        english
        native
      }
      synonyms
      description
      averageScore
      genres
      episodes
      nextAiringEpisode {
        episode
      }
      streamingEpisodes {
        title
        thumbnail
      }
      status
      format
      duration
      seasonYear
      startDate {
        year
      }
      studios {
        nodes {
          name
          isAnimationStudio
        }
      }
      bannerImage
      coverImage {
        large
        extraLarge
      }
      relations {
        edges {
          relationType
          node {
            id
            type
            format
            episodes
            title {
              romaji
              english
              native
            }
          }
        }
      }
''';

  static const String _pageQuery = '''
query (\$page: Int, \$perPage: Int, \$sort: [MediaSort], \$search: String, \$format: MediaFormat) {
  Page(page: \$page, perPage: \$perPage) {
    media(type: ANIME, sort: \$sort, search: \$search, format: \$format, isAdult: false) {
$_mediaFields
    }
  }
}
''';

  static const String _mediaByIdQuery = '''
query (\$id: Int) {
  Media(id: \$id, type: ANIME, isAdult: false) {
$_mediaFields
  }
}
''';

  static const String _mediaByIdMalInQuery = '''
query (\$ids: [Int], \$page: Int, \$perPage: Int) {
  Page(page: \$page, perPage: \$perPage) {
    pageInfo {
      hasNextPage
    }
    media(idMal_in: \$ids, type: ANIME, isAdult: false) {
      ...F
    }
  }
}
$_sharedFragmentF
''';

  static Future<Map<String, dynamic>> _postGraphQL(
    String query,
    Map<String, dynamic> variables,
  ) async {
    http.Response response;
    try {
      response = await http.post(
        Uri.parse(_endpoint),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'query': query,
          'variables': variables,
        }),
      ).timeout(const Duration(seconds: 10));
    } catch (e) {
      throw Exception('Желі қатесі: $e');
    }

    if (response.statusCode != 200) {
      throw Exception(
        'AniList API қатесі (HTTP ${response.statusCode}): ${response.body}',
      );
    }

    final Map<String, dynamic> body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      throw Exception('JSON декодтау қатесі: $e');
    }

    if (body.containsKey('errors') && body['errors'] != null) {
      throw Exception('AniList GraphQL қатесі: ${body['errors']}');
    }

    return body;
  }

  static AnimeModel _parseAndCacheMedia(Map<String, dynamic> item) {
    // Егер coverImage.extraLarge бос болып, large бар болса соны қолдану
    if (item['coverImage'] is Map) {
      final coverMap = Map<String, dynamic>.from(item['coverImage'] as Map);
      final extraLarge = (coverMap['extraLarge'] ?? '').toString().trim();
      final large = (coverMap['large'] ?? '').toString().trim();
      if (extraLarge.isEmpty && large.isNotEmpty) {
        coverMap['extraLarge'] = large;
        item = Map<String, dynamic>.from(item)..['coverImage'] = coverMap;
      }
    }
    final model = AnimeModel.fromJson(item);
    if (model.id.isNotEmpty && !_animeCache.containsKey(model.id)) {
      _animeCache[model.id] = model;
    }
    return model;
  }

  /// Барлық карточка постерлері мен баннерлерін ТЕК TMDB суреттерімен байытады!
  /// AniList суреті тек TMDB-де мүлдем сурет болмаған жағдайда ғана (қара экран шықпас үшін) резерв ретінде қалады.
  static Future<List<AnimeModel>> enrichAndFilterWithTmdbArtwork(
    List<AnimeModel> rawList,
  ) async {
    if (rawList.isEmpty) return const [];

    final List<AnimeModel> validList = [];
    for (final anime in rawList) {
      final cleanId = anime.id.trim();
      if (!ApiService.isValidAnilistId(cleanId)) continue;
      _animeCache[cleanId] = anime;
      validList.add(anime);
    }

    if (validList.isEmpty || ApiService.isNetworkSyncDisabled) {
      return validList;
    }

    final Map<String, AnimeArtworkData> artMap =
        await ApiService.fetchBatchAnimeArtwork(
      validList,
      lightweight: true,
    ).catchError((_) => <String, AnimeArtworkData>{});

    if (artMap.isEmpty) return validList;

    final List<AnimeModel> enriched = [];
    for (final anime in validList) {
      final cleanId = anime.id.trim();
      final art = artMap[cleanId];
      if (art != null && (art.hasTmdbPoster || art.hasTmdbBackdrop)) {
        final updated = anime.copyWith(
          posterUrl: art.hasTmdbPoster ? art.posterUrl : anime.posterUrl,
          coverUrl: art.hasTmdbBackdrop ? art.backdropUrl : anime.coverUrl,
        );
        _animeCache[cleanId] = updated;
        enriched.add(updated);
      } else {
        enriched.add(anime);
      }
    }

    return enriched;
  }

  /// Басты бет кэшін тазарту (Pull-to-refresh үшін)
  static void clearHomeCache() {
    _homeFeedCache = null;
    _listQueryCache.clear();
  }

  /// 1. Басты беттің барлық жанр қатарлары мен промо-баннерлерін БІР GraphQL сұранысымен алу
  static Future<HomeFeedData> fetchHomeFeed({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _homeFeedCache != null &&
        _homeFeedCache!.isValid(_cacheTtl)) {
      return _homeFeedCache!.data;
    }

    if (!forceRefresh && _homeFeedInFlight != null) {
      return _homeFeedInFlight!;
    }

    final future = _executeHomeFeedFetch();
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

  static Future<HomeFeedData> _executeHomeFeedFetch() async {
    final StringBuffer queryBuffer = StringBuffer('query {\n');
    for (final g in homeGenres) {
      queryBuffer.writeln(
        '  ${g.alias}: Page(page: 1, perPage: 50) { '
        'media(type: ANIME, genre_in: ["${g.apiValue}"], sort: [${g.sort}], isAdult: false) { ...F } '
        '}',
      );
    }
    queryBuffer.writeln(
      '  spotlightTrending: Page(page: 1, perPage: 50) { '
      'media(type: ANIME, sort: [TRENDING_DESC], isAdult: false) { ...F } '
      '}',
    );
    queryBuffer.writeln(
      '  spotlightPopular: Page(page: 1, perPage: 50) { '
      'media(type: ANIME, sort: [POPULARITY_DESC], isAdult: false) { ...F } '
      '}',
    );
    queryBuffer.writeln('}');
    queryBuffer.writeln(_sharedFragmentF);

    final body = await _postGraphQL(queryBuffer.toString(), const {});
    final data = body['data'];
    if (data is! Map<String, dynamic>) {
      throw Exception('AniList деректері бос қайтты');
    }

    // Бүкіл басты бет лентасы үшін бірыңғай Set<int> usedIds (DISPLAY ретімен дедупликация)
    final Set<int> usedIds = <int>{};
    final List<HomeGenreRow> rows = [];

    for (final g in homeGenres) {
      final pageObj = data[g.alias];
      final List<dynamic> rawMedia =
          (pageObj is Map<String, dynamic> && pageObj['media'] is List)
              ? pageObj['media'] as List<dynamic>
              : const [];

      final List<AnimeModel> rowCandidateItems = [];
      final List<int> rowCandidateIds = [];

      for (final rawItem in rawMedia) {
        if (rawItem is! Map<String, dynamic>) continue;
        final int? id = (rawItem['id'] is int)
            ? rawItem['id'] as int
            : int.tryParse((rawItem['id'] ?? '').toString());
        if (id == null || usedIds.contains(id) || rowCandidateIds.contains(id)) {
          continue;
        }

        final model = _parseAndCacheMedia(rawItem);
        rowCandidateItems.add(model);
        rowCandidateIds.add(id);

        if (rowCandidateItems.length >= 15) {
          break;
        }
      }

      // 3 элементтен аз қатарды көрсетпейміз және дубликатпен толтырмаймыз
      if (rowCandidateItems.length >= 3) {
        usedIds.addAll(rowCandidateIds);
        rows.add(
          HomeGenreRow(
            genreKey: g.apiValue,
            title: g.kazakhLabel,
            items: rowCandidateItems,
          ),
        );
      }
    }

    // Промо (spotlight) баннерлер пулы: bannerImage != null және description бар, usedIds-те жоқ
    final List<dynamic> rawSpotlightPool = [
      if (data['spotlightTrending'] is Map<String, dynamic> &&
          data['spotlightTrending']['media'] is List)
        ...(data['spotlightTrending']['media'] as List<dynamic>),
      if (data['spotlightPopular'] is Map<String, dynamic> &&
          data['spotlightPopular']['media'] is List)
        ...(data['spotlightPopular']['media'] as List<dynamic>),
    ];

    final List<AnimeModel> spotlights = [];
    for (final rawItem in rawSpotlightPool) {
      if (rawItem is! Map<String, dynamic>) continue;
      final int? id = (rawItem['id'] is int)
          ? rawItem['id'] as int
          : int.tryParse((rawItem['id'] ?? '').toString());
      if (id == null || usedIds.contains(id)) continue;

      final String? rawBanner = rawItem['bannerImage']?.toString().trim();
      final String? rawDesc = rawItem['description']?.toString().trim();
      if (rawBanner == null ||
          rawBanner.isEmpty ||
          rawDesc == null ||
          rawDesc.isEmpty) {
        continue;
      }

      final model = _parseAndCacheMedia(rawItem);
      if (model.synopsis.trim().isEmpty) continue;

      usedIds.add(id);
      spotlights.add(model);
    }

    // Басты беттегі барлық карточкалар мен промо-баннерлерді БІР ПАРАЛЛЕЛЬ пакетпен TMDB суреттеріне ауыстырамыз
    final List<AnimeModel> allUnique = [];
    final Set<String> seenUnique = {};
    for (final row in rows) {
      for (final item in row.items) {
        if (seenUnique.add(item.id)) allUnique.add(item);
      }
    }
    for (final sp in spotlights) {
      if (seenUnique.add(sp.id)) allUnique.add(sp);
    }

    final List<AnimeModel> verifiedList =
        await enrichAndFilterWithTmdbArtwork(allUnique);
    final Map<String, AnimeModel> verifiedById = {
      for (final a in verifiedList) a.id: a,
    };

    final List<HomeGenreRow> tmdbRows = [];
    for (final row in rows) {
      final filteredItems = row.items
          .map((item) => verifiedById[item.id])
          .whereType<AnimeModel>()
          .toList();
      if (filteredItems.isNotEmpty) {
        tmdbRows.add(
          HomeGenreRow(
            genreKey: row.genreKey,
            title: row.title,
            items: filteredItems,
          ),
        );
      }
    }

    final List<AnimeModel> tmdbSpotlights = spotlights
        .map((sp) => verifiedById[sp.id])
        .whereType<AnimeModel>()
        .toList();

    return HomeFeedData(
      rows: tmdbRows,
      spotlights: tmdbSpotlights,
    );
  }

  /// 2. Жанр бойынша беттелген тізім алу (GenreDetailScreen үшін, дедупликациясыз, 10 мин кэшпен)
  static Future<PaginatedAnimeResult> fetchAnimeByGenre(
    String genre, {
    int page = 1,
    int perPage = 30,
    bool forceRefresh = false,
  }) async {
    final String cacheKey = '${genre.trim()}:$page:$perPage';
    if (!forceRefresh) {
      final cached = _genrePageCache[cacheKey];
      if (cached != null && cached.isValid(_cacheTtl)) {
        return cached.data;
      }
    }

    const String query = '''
query (\$page: Int, \$perPage: Int, \$genre: String) {
  Page(page: \$page, perPage: \$perPage) {
    pageInfo {
      hasNextPage
    }
    media(type: ANIME, genre: \$genre, sort: [POPULARITY_DESC], isAdult: false) {
      ...F
    }
  }
}
$_sharedFragmentF
''';

    final body = await _postGraphQL(query, {
      'page': page,
      'perPage': perPage,
      'genre': genre.trim(),
    });

    final rawResult = _parsePaginatedResponse(body);
    final tmdbItems = await enrichAndFilterWithTmdbArtwork(rawResult.items);
    final result = PaginatedAnimeResult(
      items: tmdbItems,
      hasNextPage: rawResult.hasNextPage,
    );
    _genrePageCache[cacheKey] = _CacheEntry(
      data: result,
      timestamp: DateTime.now(),
    );
    return result;
  }

  /// 3. Іздеу және сүзгілер бойынша аниме іздеу (динамикалық айнымалылармен)
  /// year: нақты жыл (мысалы 2024) немесе "Older" үшін <= 0 (мысалы -1).
  static Future<PaginatedAnimeResult> searchAnimeWithFilters({
    String? query,
    String? genre,
    int? year,
    String? status,
    String? format,
    int page = 1,
    int perPage = 30,
  }) async {
    final List<String> varDefs = [
      r'$page: Int',
      r'$perPage: Int',
      r'$sort: [MediaSort]',
    ];
    final List<String> mediaArgs = [
      'type: ANIME',
      'isAdult: false',
      r'sort: $sort',
    ];
    final Map<String, dynamic> variables = {
      'page': page,
      'perPage': perPage,
    };

    final String trimmedQuery = (query ?? '').trim();
    if (trimmedQuery.isNotEmpty) {
      varDefs.add(r'$search: String');
      mediaArgs.add(r'search: $search');
      variables['search'] = trimmedQuery;
      variables['sort'] = ['SEARCH_MATCH'];
    } else {
      variables['sort'] = ['POPULARITY_DESC'];
    }

    final String trimmedGenre = (genre ?? '').trim();
    if (trimmedGenre.isNotEmpty && trimmedGenre != 'All') {
      varDefs.add(r'$genre: String');
      mediaArgs.add(r'genre: $genre');
      variables['genre'] = trimmedGenre;
    }

    final String trimmedStatus = (status ?? '').trim();
    if (trimmedStatus.isNotEmpty && trimmedStatus != 'All') {
      varDefs.add(r'$status: MediaStatus');
      mediaArgs.add(r'status: $status');
      variables['status'] = trimmedStatus;
    }

    final String trimmedFormat = (format ?? '').trim();
    if (trimmedFormat.isNotEmpty && trimmedFormat != 'All') {
      if (trimmedFormat == 'TV') {
        varDefs.add(r'$format_in: [MediaFormat]');
        mediaArgs.add(r'format_in: $format_in');
        variables['format_in'] = ['TV', 'TV_SHORT'];
      } else if (trimmedFormat == 'MOVIE') {
        varDefs.add(r'$format: MediaFormat');
        mediaArgs.add(r'format: $format');
        variables['format'] = 'MOVIE';
      } else if (trimmedFormat == 'OVA_ONA' || trimmedFormat == 'OVA/ONA') {
        varDefs.add(r'$format_in: [MediaFormat]');
        mediaArgs.add(r'format_in: $format_in');
        variables['format_in'] = ['OVA', 'ONA'];
      }
    }

    if (year != null) {
      if (year <= 0 || year < 2020) {
        // "Older" -> startDate_lesser: 20200101
        varDefs.add(r'$startDate_lesser: FuzzyDateInt');
        mediaArgs.add(r'startDate_lesser: $startDate_lesser');
        variables['startDate_lesser'] = 20200101;
      } else {
        // Нақты жыл -> startDate_greater: (year-1)1231 және startDate_lesser: (year+1)0101
        varDefs.add(r'$startDate_greater: FuzzyDateInt');
        varDefs.add(r'$startDate_lesser: FuzzyDateInt');
        mediaArgs.add(r'startDate_greater: $startDate_greater');
        mediaArgs.add(r'startDate_lesser: $startDate_lesser');
        variables['startDate_greater'] = (year - 1) * 10000 + 1231;
        variables['startDate_lesser'] = (year + 1) * 10000 + 101;
      }
    }

    final String gqlQuery = '''
query (${varDefs.join(', ')}) {
  Page(page: \$page, perPage: \$perPage) {
    pageInfo {
      hasNextPage
    }
    media(${mediaArgs.join(', ')}) {
      ...F
    }
  }
}
$_sharedFragmentF
''';

    final body = await _postGraphQL(gqlQuery, variables);
    final rawResult = _parsePaginatedResponse(body);
    final tmdbItems = await enrichAndFilterWithTmdbArtwork(rawResult.items);
    return PaginatedAnimeResult(
      items: tmdbItems,
      hasNextPage: rawResult.hasNextPage,
    );
  }

  /// 4. Shikimori API арқылы аниме іздеу (10s timeout, custom User-Agent, 250ms rate limit)
  static Future<List<({int id, String name, String? russian, String? kind})>>
      _searchShikimori(String query, {int limit = 12}) async {
    final now = DateTime.now();
    final diff = now.difference(_lastShikimoriCall);
    if (diff.inMilliseconds < 250) {
      await Future.delayed(Duration(milliseconds: 250 - diff.inMilliseconds));
    }
    _lastShikimoriCall = DateTime.now();

    final uri = Uri.parse(
      '$shikimoriBaseUrl/animes?search=${Uri.encodeQueryComponent(query)}&limit=$limit&censored=true',
    );

    try {
      final response = await http.get(
        uri,
        headers: const {'User-Agent': 'ArigatoPlay/1.0'},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is List) {
          final results =
              <({int id, String name, String? russian, String? kind})>[];
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final id = item['id'] is int
                  ? item['id'] as int
                  : int.tryParse(item['id']?.toString() ?? '');
              final name = item['name']?.toString() ?? '';
              final ru = item['russian']?.toString();
              final kind = item['kind']?.toString();
              if (id != null && name.isNotEmpty) {
                results.add((
                  id: id,
                  name: name,
                  russian: (ru != null && ru.trim().isNotEmpty) ? ru.trim() : null,
                  kind: kind,
                ));
              }
            }
          }
          return results;
        }
      } else if (response.statusCode == 429) {
        await Future.delayed(const Duration(milliseconds: 1000));
        return [];
      }
    } catch (_) {
      // Timeout немесе желі қатесі
      return [];
    }
    return [];
  }

  static bool _matchesFilters(
    AnimeModel anime, {
    String? genre,
    int? year,
    String? status,
    String? format,
  }) {
    if (genre != null && genre.isNotEmpty && genre != 'All') {
      if (!anime.genres.any((g) => g.toLowerCase() == genre.toLowerCase())) {
        return false;
      }
    }
    if (status != null && status.isNotEmpty && status != 'All') {
      if (anime.status?.toUpperCase() != status.toUpperCase()) {
        return false;
      }
    }
    if (format != null && format.isNotEmpty && format != 'All') {
      final f = anime.format?.toUpperCase();
      if (format == 'TV') {
        if (f != 'TV' && f != 'TV_SHORT') return false;
      } else if (format == 'MOVIE') {
        if (f != 'MOVIE') return false;
      } else if (format == 'OVA_ONA' || format == 'OVA/ONA') {
        if (f != 'OVA' && f != 'ONA') return false;
      }
    }
    if (year != null) {
      final animeYear = int.tryParse(anime.year);
      if (animeYear != null) {
        if (year <= 0 || year < 2020) {
          if (animeYear >= 2020) return false;
        } else {
          if (animeYear != year) return false;
        }
      }
    }
    return true;
  }

  /// 5. Көптілді іздеу ағыны (Қазақша / Орысша / Ағылшынша / Жапонша ромадзи)
  static Future<PaginatedAnimeResult> searchMultilingual({
    required String query,
    String? genre,
    int? year,
    String? status,
    String? format,
    int page = 1,
    int perPage = 30,
    bool forceRefresh = false,
  }) async {
    final String trimmed = query.trim();
    if (trimmed.isEmpty) {
      return searchAnimeWithFilters(
        query: null,
        genre: genre,
        year: year,
        status: status,
        format: format,
        page: page,
        perPage: perPage,
      );
    }

    final String normalized = AnimeDictionary.normalize(trimmed);
    final String cacheKey =
        '$normalized:${genre ?? ""}:${format ?? ""}:${status ?? ""}:${year ?? ""}:$page:$perPage';

    if (!forceRefresh && page == 1) {
      final cached = _multilingualSearchCache[cacheKey];
      if (cached != null && cached.isValid(_cacheTtl)) {
        return cached.data;
      }
    }

    // 1. Егер сұраныста қазақ тіліне ғана тән әріптер болса (ә, і, ң, ғ, ү, ұ, қ, ө, һ):
    if (AnimeDictionary.hasKazakhSpecificLetters(trimmed)) {
      final dictMatch = AnimeDictionary.lookupExact(trimmed);
      if (dictMatch != null) {
        final anime = await fetchAnimeById(dictMatch.aniListId);
        if (anime != null &&
            _matchesFilters(
              anime,
              genre: genre,
              year: year,
              status: status,
              format: format,
            )) {
          final res = PaginatedAnimeResult(items: [anime], hasNextPage: false);
          _multilingualSearchCache[cacheKey] =
              _CacheEntry(data: res, timestamp: DateTime.now());
          return res;
        }
      }
      // Сөздікте жоқ -> ЕШҚАШАН AniList-ке жалған іздеу жібермеу!
      const res = PaginatedAnimeResult(
        items: [],
        hasNextPage: false,
        isKazakhNoMatch: true,
      );
      _multilingualSearchCache[cacheKey] =
          _CacheEntry(data: res, timestamp: DateTime.now());
      return res;
    }

    // 2. Егер сұраныста кириллица болса:
    if (AnimeDictionary.hasCyrillic(trimmed)) {
      // 2a. Жергілікті нақты сөздіктен іздеу (exact normalized key)
      final dictMatch = AnimeDictionary.lookupExact(trimmed);
      if (dictMatch != null) {
        final anime = await fetchAnimeById(dictMatch.aniListId);
        if (anime != null &&
            _matchesFilters(
              anime,
              genre: genre,
              year: year,
              status: status,
              format: format,
            )) {
          final res = PaginatedAnimeResult(items: [anime], hasNextPage: false);
          _multilingualSearchCache[cacheKey] =
              _CacheEntry(data: res, timestamp: DateTime.now());
          return res;
        }
      }

      // 2b. Сөздікте табылмаса -> Shikimori API іздеу
      final shikimoriItems = await _searchShikimori(trimmed, limit: 12);
      if (shikimoriItems.isNotEmpty) {
        final List<int> malIds = shikimoriItems.map((s) => s.id).toList();
        final Map<int, String> shikimoriRuMap = {};
        for (final s in shikimoriItems) {
          if (s.russian != null && s.russian!.isNotEmpty) {
            shikimoriRuMap[s.id] = s.russian!;
          }
        }

        try {
          final body = await _postGraphQL(_mediaByIdMalInQuery, {
            'ids': malIds,
            'page': 1,
            'perPage': 25,
          });
          final paginated = _parsePaginatedResponse(body);

          final Map<int, AnimeModel> byMalId = {};
          for (final item in paginated.items) {
            if (item.idMal != null) {
              final ruTitle = shikimoriRuMap[item.idMal];
              AnimeModel updated = item;
              if (ruTitle != null) {
                updated = item.copyWith(titleRu: ruTitle);
                RussianTitleCache.put(item.idMal!, ruTitle);
              }
              byMalId[item.idMal!] = updated;
            }
          }

          final List<AnimeModel> orderedResults = [];
          final Set<String> seenAniListIds = {};

          for (final malId in malIds) {
            final model = byMalId[malId];
            if (model != null &&
                !seenAniListIds.contains(model.id) &&
                _matchesFilters(
                  model,
                  genre: genre,
                  year: year,
                  status: status,
                  format: format,
                )) {
              seenAniListIds.add(model.id);
              orderedResults.add(model);
            }
          }

          if (orderedResults.isNotEmpty) {
            final tmdbOrdered =
                await enrichAndFilterWithTmdbArtwork(orderedResults);
            if (tmdbOrdered.isNotEmpty) {
              final res = PaginatedAnimeResult(
                items: tmdbOrdered,
                hasNextPage: false,
              );
              _multilingualSearchCache[cacheKey] =
                  _CacheEntry(data: res, timestamp: DateTime.now());
              return res;
            }
          }
        } catch (_) {
          // AniList idMal сұранысы қате болса, төмендегі fallback-ке өтеді
        }
      }

      // 2c. Shikimori қате болса немесе нәтиже бермесе -> AniList тікелей іздеуіне fallback
      try {
        final anilistRes = await searchAnimeWithFilters(
          query: trimmed,
          genre: genre,
          year: year,
          status: status,
          format: format,
          page: page,
          perPage: perPage,
        );
        if (anilistRes.items.isNotEmpty) {
          _multilingualSearchCache[cacheKey] =
              _CacheEntry(data: anilistRes, timestamp: DateTime.now());
          return anilistRes;
        }
      } catch (_) {}

      // Кириллица бойынша ештеңе табылмаса -> бос күй + кеңес
      const emptyRes = PaginatedAnimeResult(
        items: [],
        hasNextPage: false,
        isKazakhNoMatch: true,
      );
      _multilingualSearchCache[cacheKey] =
          _CacheEntry(data: emptyRes, timestamp: DateTime.now());
      return emptyRes;
    }

    // 3. Латын (ағылшын / ромадзи) немесе жапон таңбалары -> тікелей AniList-ке
    final anilistRes = await searchAnimeWithFilters(
      query: trimmed,
      genre: genre,
      year: year,
      status: status,
      format: format,
      page: page,
      perPage: perPage,
    );
    _multilingualSearchCache[cacheKey] =
        _CacheEntry(data: anilistRes, timestamp: DateTime.now());
    return anilistRes;
  }

  static PaginatedAnimeResult _parsePaginatedResponse(
    Map<String, dynamic> body,
  ) {
    final data = body['data'];
    if (data is Map<String, dynamic>) {
      final pageData = data['Page'];
      if (pageData is Map<String, dynamic>) {
        bool hasNextPage = false;
        if (pageData['pageInfo'] is Map<String, dynamic>) {
          hasNextPage = pageData['pageInfo']['hasNextPage'] == true;
        }
        final media = pageData['media'];
        if (media is List) {
          final List<AnimeModel> items = media
              .whereType<Map<String, dynamic>>()
              .map(_parseAndCacheMedia)
              .toList();
          return PaginatedAnimeResult(
            items: items,
            hasNextPage: hasNextPage,
          );
        }
      }
    }
    return const PaginatedAnimeResult(items: [], hasNextPage: false);
  }

  /// AniList GraphQL тізім сұранысы
  static Future<List<AnimeModel>> _queryAniList({
    int page = 1,
    int perPage = 20,
    List<String>? sort,
    String? search,
    String? format,
    bool forceRefresh = false,
  }) async {
    final String cacheKey =
        '$page:$perPage:${sort?.join(",") ?? ""}:${search ?? ""}:${format ?? ""}';
    if (!forceRefresh) {
      final cached = _listQueryCache[cacheKey];
      if (cached != null && cached.isValid(_cacheTtl)) {
        return cached.data;
      }
    }

    final Map<String, dynamic> variables = {
      'page': page,
      'perPage': perPage,
      if (sort != null) 'sort': sort,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (format != null && format.trim().isNotEmpty) 'format': format.trim(),
    };

    final body = await _postGraphQL(_pageQuery, variables);
    final data = body['data'];
    if (data is Map<String, dynamic>) {
      final pageData = data['Page'];
      if (pageData is Map<String, dynamic>) {
        final media = pageData['media'];
        if (media is List) {
          final List<AnimeModel> rawList = media
              .whereType<Map<String, dynamic>>()
              .map((item) => AnimeModel.fromJson(item))
              .toList();
          final List<AnimeModel> list =
              await enrichAndFilterWithTmdbArtwork(rawList);
          for (final anime in list) {
            if (anime.id.isNotEmpty) {
              _animeCache[anime.id] = anime;
            }
          }
          _listQueryCache[cacheKey] = _CacheEntry(
            data: list,
            timestamp: DateTime.now(),
          );
          return list;
        }
      }
    }

    return [];
  }

  /// fetchTrendingAnime: sort TRENDING_DESC, perPage 20
  static Future<List<AnimeModel>> fetchTrendingAnime({
    int page = 1,
    int perPage = 20,
  }) async {
    return _queryAniList(
      page: page,
      perPage: perPage,
      sort: ['TRENDING_DESC'],
    );
  }

  /// fetchPopularAnime: sort POPULARITY_DESC, perPage 20
  static Future<List<AnimeModel>> fetchPopularAnime([
    int? page,
    int? limit,
  ]) async {
    return _queryAniList(
      page: page ?? 1,
      perPage: limit ?? 20,
      sort: ['POPULARITY_DESC'],
    );
  }

  /// fetchAnimeMovies: type: ANIME, format: MOVIE, sort: POPULARITY_DESC, perPage 20
  static Future<List<AnimeModel>> fetchAnimeMovies({
    int page = 1,
    int perPage = 20,
  }) async {
    return _queryAniList(
      page: page,
      perPage: perPage,
      format: 'MOVIE',
      sort: ['POPULARITY_DESC'],
    );
  }

  /// searchAnime(String query): search айнымалысымен, sort SEARCH_MATCH (формат сүзгісіз)
  static Future<List<AnimeModel>> searchAnime(
    String query, [
    int? page,
    int? limit,
  ]) async {
    if (query.trim().isEmpty) return [];
    return _queryAniList(
      page: page ?? 1,
      perPage: limit ?? 20,
      search: query.trim(),
      sort: ['SEARCH_MATCH'],
    );
  }

  /// Басты бет каруселі үшін трендтегі анимелер
  static Future<List<AnimeModel>> fetchTopAnime([
    int? page,
    int? limit,
  ]) async {
    return fetchTrendingAnime(
      page: page ?? 1,
      perPage: limit ?? 20,
    );
  }

  /// Категория/Жанр бойынша сұраныс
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

  /// Тек бүтін сан `anilistId` арқылы аниме туралы толық мәлімет алу (TMDB постері мен баннерін бірінші кезекте қолданады)
  static Future<AnimeModel?> fetchAnimeById(dynamic id) async {
    final String idStr = (id ?? '').toString().trim();
    if (!ApiService.isValidAnilistId(idStr)) return null;

    final cached = _animeCache[idStr];
    if (cached != null &&
        (cached.relationEdges.isNotEmpty || cached.status != null)) {
      return cached;
    }

    final int? idInt = int.tryParse(idStr);
    if (idInt == null || idInt <= 0) return cached;

    try {
      final body = await _postGraphQL(_mediaByIdQuery, {'id': idInt});
      final data = body['data'];
      if (data is Map<String, dynamic> &&
          data['Media'] is Map<String, dynamic>) {
        AnimeModel model =
            AnimeModel.fromJson(data['Media'] as Map<String, dynamic>);
        if (!ApiService.isNetworkSyncDisabled) {
          final artMap = await ApiService.fetchBatchAnimeArtwork(
            [model],
            lightweight: true,
          ).catchError((_) => <String, AnimeArtworkData>{});
          final art = artMap[idStr];
          if (art != null && (art.hasTmdbPoster || art.hasTmdbBackdrop)) {
            model = model.copyWith(
              posterUrl: art.hasTmdbPoster ? art.posterUrl : model.posterUrl,
              coverUrl: art.hasTmdbBackdrop ? art.backdropUrl : model.coverUrl,
            );
          }
        }
        _animeCache[idStr] = model;
        return model;
      }
    } catch (_) {
      return cached;
    }
    return cached;
  }

  /// Маусымдар тізбегін құру (PREQUEL арқылы 1-маусымға дейін, SEQUEL арқылы соңғы маусымға дейін)
  /// Максималды 10 қадам, циклден қорғау (visited жиыны), тек TV, TV_SHORT, ONA форматтары.
  static Future<List<AnimeSeasonItem>> fetchSeasonChain(
    AnimeModel currentAnime,
  ) async {
    final String startId = currentAnime.id.trim();
    if (startId.isEmpty) {
      return [
        AnimeSeasonItem(
          id: currentAnime.id,
          title: currentAnime.title,
          seasonNumber: 1,
        ),
      ];
    }

    if (_seasonChainCache.containsKey(startId)) {
      return _seasonChainCache[startId]!;
    }

    final AnimeModel rootModel =
        (await fetchAnimeById(startId)) ?? currentAnime;

    final Set<String> visited = {rootModel.id};
    int steps = 0;

    // 1. PREQUEL арқылы бірінші маусымға дейін кері жүру
    final List<AnimeModel> prequels = [];
    AnimeModel? cursor = rootModel;
    while (cursor != null && steps < 10) {
      SeasonRelationEdge? prequelEdge;
      for (final edge in cursor.relationEdges) {
        if (edge.relationType == 'PREQUEL' &&
            edge.nodeType == 'ANIME' &&
            _seasonAllowedFormats.contains(edge.nodeFormat) &&
            edge.nodeId.isNotEmpty &&
            !visited.contains(edge.nodeId)) {
          prequelEdge = edge;
          break;
        }
      }
      if (prequelEdge == null) break;

      visited.add(prequelEdge.nodeId);
      steps++;
      final AnimeModel? prevAnime = await fetchAnimeById(prequelEdge.nodeId);
      if (prevAnime != null) {
        prequels.insert(0, prevAnime);
        cursor = prevAnime;
      } else {
        prequels.insert(
          0,
          AnimeModel(
            id: prequelEdge.nodeId,
            title: prequelEdge.nodeTitle.isNotEmpty
                ? prequelEdge.nodeTitle
                : 'Season',
            episodesCount: prequelEdge.nodeEpisodes ?? 1,
            computedEpisodes: prequelEdge.nodeEpisodes ?? 1,
            format: prequelEdge.nodeFormat,
          ),
        );
        break;
      }
    }

    // 2. SEQUEL арқылы соңғы маусымға дейін алға жүру
    final List<AnimeModel> sequels = [];
    cursor = rootModel;
    while (cursor != null && steps < 10) {
      SeasonRelationEdge? sequelEdge;
      for (final edge in cursor.relationEdges) {
        if (edge.relationType == 'SEQUEL' &&
            edge.nodeType == 'ANIME' &&
            _seasonAllowedFormats.contains(edge.nodeFormat) &&
            edge.nodeId.isNotEmpty &&
            !visited.contains(edge.nodeId)) {
          sequelEdge = edge;
          break;
        }
      }
      if (sequelEdge == null) break;

      visited.add(sequelEdge.nodeId);
      steps++;
      final AnimeModel? nextAnime = await fetchAnimeById(sequelEdge.nodeId);
      if (nextAnime != null) {
        sequels.add(nextAnime);
        cursor = nextAnime;
      } else {
        sequels.add(
          AnimeModel(
            id: sequelEdge.nodeId,
            title: sequelEdge.nodeTitle.isNotEmpty
                ? sequelEdge.nodeTitle
                : 'Season',
            episodesCount: sequelEdge.nodeEpisodes ?? 1,
            computedEpisodes: sequelEdge.nodeEpisodes ?? 1,
            format: sequelEdge.nodeFormat,
          ),
        );
        break;
      }
    }

    final List<AnimeModel> fullChainModels = [
      ...prequels,
      rootModel,
      ...sequels,
    ];

    final List<AnimeSeasonItem> result = [];
    for (int i = 0; i < fullChainModels.length; i++) {
      final m = fullChainModels[i];
      result.add(
        AnimeSeasonItem(
          id: m.id,
          title: m.displayTitle(),
          seasonNumber: i + 1,
          episodeCount: m.computedEpisodes > 0 ? m.computedEpisodes : null,
          posterUrl: m.posterUrl,
          backdropUrl: m.coverUrl,
          overview: m.synopsis,
          isTmdbSeason: false,
        ),
      );
    }

    if (result.isEmpty) {
      result.add(
        AnimeSeasonItem(
          id: rootModel.id,
          title: rootModel.title,
          seasonNumber: 1,
        ),
      );
    }

    for (final item in result) {
      if (item.id.isNotEmpty) {
        _seasonChainCache[item.id] = result;
      }
    }

    return result;
  }

  /// Аниме бөлімдерінің тізімі (streamingEpisodes + толық тізім генерациясы үшін)
  static Future<List<Map<String, dynamic>>> fetchAnimeEpisodes(
    dynamic id,
  ) async {
    return [];
  }
}
