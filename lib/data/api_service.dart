import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../models/anime_model.dart';
import 'watch_history_state.dart';

/// Arigato Play Node.js / Express.js REST API клиенті.
/// Платформаға қарай базалық адресті автоматты анықтайды:
/// - `--dart-define=API_BASE_URL=...` берілсе — сол адрес қолданылады.
/// - Web (`kIsWeb`, хост `localhost` емес): `${Uri.base.origin}/api`
/// - Мобильді (Android/iOS) және әдепкі режим: `https://arigato-anime.onrender.com/api`
/// Auth & Ban тексеру нәтижесі.
class AuthApiResult {
  const AuthApiResult({
    required this.success,
    this.isBanned = false,
    this.offline = false,
    this.statusCode = 0,
    this.message = '',
    this.token = '',
    this.user,
  });

  final bool success;
  final bool isBanned;
  final bool offline;
  final int statusCode;
  final String message;
  final String token;
  final Map<String, dynamic>? user;
}

class ApiService {
  static const Duration defaultTimeout = Duration(seconds: 12);
  static const Duration authTimeout = Duration(seconds: 15);
  static const String _defaultProductionApiBaseUrl =
      'https://arigato-anime.onrender.com/api';

  /// Қолданушы бұғатталған кезде (403 USER_BANNED) бүкіл қосымшаға хабарлайтын күй.
  static final ValueNotifier<String?> bannedMessageNotifier =
      ValueNotifier<String?>(null);

  static String _activeUserEmail = '';
  static String _activeUserId = '';
  static String _authToken = '';

  static void setSessionIdentity({String? email, String? id, String? token}) {
    _activeUserEmail = (email ?? '').trim().toLowerCase();
    _activeUserId = (id ?? '').trim();
    if (token != null) {
      _authToken = token.trim();
    }
  }

  static void setAuthToken(String? token) {
    _authToken = (token ?? '').trim();
  }

  static String get authToken => _authToken;

  static void setUserEmail(String? email) {
    _activeUserEmail = (email ?? '').trim().toLowerCase();
  }

  static String get activeUserEmail => _activeUserEmail;

  /// Тесттер немесе арнайы сервер мекенжайы үшін уақытша override.
  @visibleForTesting
  static String? baseUrlOverride;

  /// Unit/widget тесттерде фондық желілік синхрондауды өшіруге арналған флаг.
  @visibleForTesting
  static bool disableNetworkSync = false;

  /// Тек оң бүтін сан түріндегі `anilistId` жарамды кілт болып есептеледі.
  static final RegExp _anilistIdPattern = RegExp(r'^[1-9]\d*$');

  static bool isValidAnilistId(String? id) {
    final clean = (id ?? '').trim();
    return _anilistIdPattern.hasMatch(clean);
  }

  /// Желілік синхрондаудың өшірілгенін тексеруге арналған қауіпсіз геттер.
  static bool get isNetworkSyncDisabled => disableNetworkSync;

  /// `--dart-define=API_BASE_URL=https://...` арқылы берілетін өндірістік API мекенжайы.
  static const String _envApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static String _normalizeApiBase(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '';
    return trimmed.endsWith('/api') ? trimmed : '$trimmed/api';
  }

  /// Ағымдағы платформа үшін REST API базалық URL-і.
  static String get baseUrl {
    final override = baseUrlOverride?.trim();
    if (override != null && override.isNotEmpty) {
      return override.replaceAll(RegExp(r'/+$'), '');
    }
    final envBase = _normalizeApiBase(_envApiBaseUrl);
    if (envBase.isNotEmpty) {
      return envBase;
    }
    if (kIsWeb) {
      final String host = Uri.base.host.trim().toLowerCase();
      if (host == 'localhost' || host == '127.0.0.1') {
        return 'http://localhost:3000/api';
      }
      if (host.isNotEmpty) {
        return '${Uri.base.origin}/api';
      }
      return _defaultProductionApiBaseUrl;
    }
    return _defaultProductionApiBaseUrl;
  }

  static bool _isNetworkUnreachableError(Object error) {
    if (error is TimeoutException || error is http.ClientException) {
      return true;
    }
    final String typeName = error.runtimeType.toString().toLowerCase();
    return typeName.contains('socketexception') ||
        typeName.contains('handshakeexception') ||
        typeName.contains('clientexception');
  }

  static String _extractServerMessage(Map<String, dynamic>? decoded) {
    if (decoded == null) return '';
    final String msg = (decoded['message'] ?? '').toString().trim();
    if (msg.isNotEmpty) return msg;
    final String err = (decoded['error'] ?? '').toString().trim();
    return err;
  }

  static Map<String, String> get _jsonHeaders => {
        'Content-Type': 'application/json; charset=utf-8',
        'Accept': 'application/json',
        'Cache-Control': 'no-cache',
        if (_authToken.isNotEmpty) 'Authorization': 'Bearer $_authToken',
      };

  static bool _checkBannedResponse(http.Response res) {
    if (res.statusCode != 403) return false;
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map &&
          (decoded['isBanned'] == true || decoded['code'] == 'USER_BANNED')) {
        final msg = (decoded['error'] ?? 'Сіздің аккаунтыңыз бұғатталған')
            .toString();
        bannedMessageNotifier.value = msg;
        return true;
      }
    } catch (_) {}
    bannedMessageNotifier.value = 'Сіздің аккаунтыңыз бұғатталған';
    return true;
  }

  static List<dynamic> _extractList(dynamic decoded) {
    if (decoded is List) return decoded;
    if (decoded is Map && decoded['data'] is List) {
      return decoded['data'] as List<dynamic>;
    }
    return const [];
  }

  static Map<String, dynamic>? _extractMap(dynamic decoded) {
    if (decoded is Map<String, dynamic>) {
      if (decoded['data'] is Map) {
        return Map<String, dynamic>.from(decoded['data'] as Map);
      }
      return decoded;
    }
    if (decoded is Map) {
      final mapped = Map<String, dynamic>.from(decoded);
      if (mapped['data'] is Map) {
        return Map<String, dynamic>.from(mapped['data'] as Map);
      }
      return mapped;
    }
    return null;
  }

  /// Auth жауаптарынан (`{ success: true, user: {...} }` немесе `data`) user объектісін қауіпсіз оқиды.
  static Map<String, dynamic>? _extractUserMap(Map<String, dynamic>? decoded) {
    if (decoded == null) return null;
    if (decoded['user'] is Map) {
      return Map<String, dynamic>.from(decoded['user'] as Map);
    }
    if (decoded['data'] is Map) {
      return Map<String, dynamic>.from(decoded['data'] as Map);
    }
    if (decoded['email'] != null || decoded['id'] != null) {
      return Map<String, dynamic>.from(decoded);
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // 1. ANIME CATALOG ENDPOINTS
  // -------------------------------------------------------------------------

  /// `GET /api/animes?genre=...&search=...`
  static Future<List<AnimeModel>> fetchAnimes({
    String? genre,
    String? search,
  }) async {
    if (disableNetworkSync) return const [];
    try {
      final Map<String, String> query = {};
      if (genre != null && genre.trim().isNotEmpty) {
        query['genre'] = genre.trim();
      }
      if (search != null && search.trim().isNotEmpty) {
        query['search'] = search.trim();
      }
      final uri = Uri.parse('$baseUrl/animes').replace(
        queryParameters: query.isEmpty ? null : query,
      );
      final res =
          await http.get(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return const [];
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final list = _extractList(decoded);
        return list
            .whereType<Map>()
            .map((e) => AnimeModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (e) {
      debugPrint('[ApiService] fetchAnimes offline/error: $e');
    }
    return const [];
  }

  /// `GET /api/animes/:id`
  static Future<AnimeModel?> fetchAnimeById(String id) async {
    final cleanId = id.trim();
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return null;
    try {
      final lang = localeNotifier.currentLanguage;
      final uri = Uri.parse('$baseUrl/animes/${Uri.encodeComponent(cleanId)}')
          .replace(queryParameters: {'lang': lang});
      final res =
          await http.get(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return null;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final map = _extractMap(decoded);
        if (map != null) {
          return AnimeModel.fromJson(map);
        }
      }
    } catch (e) {
      debugPrint('[ApiService] fetchAnimeById offline/error: $e');
    }
    return null;
  }

  /// `POST /api/translate/display` — тек UI көрсетілімі үшін (RAM кэш, БД-ға жазылмайды).
  static Future<Map<String, String>> translateDisplayBatch({
    required String targetLang,
    required List<Map<String, String>> items,
  }) async {
    if (disableNetworkSync || items.isEmpty) return const {};
    final String safeLang = targetLang.trim().toLowerCase();
    if (safeLang != 'kk' && safeLang != 'ru') return const {};
    final capped = items.length > 25 ? items.sublist(0, 25) : items;
    try {
      final uri = Uri.parse('$baseUrl/translate/display');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'targetLang': safeLang,
              'items': capped,
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map && decoded['translations'] is Map) {
          final rawMap = decoded['translations'] as Map;
          final Map<String, String> out = {};
          rawMap.forEach((k, v) {
            final keyStr = k.toString().trim();
            final valStr = v?.toString().trim() ?? '';
            if (keyStr.isNotEmpty && valStr.isNotEmpty) {
              out[keyStr] = valStr;
            }
          });
          return out;
        }
      }
    } catch (e) {
      debugPrint('[ApiService] translateDisplayBatch error: $e');
    }
    return const {};
  }

  /// `PATCH /api/bookmarks/:animeId/status` — Көру статусын жаңарту (`watching` | `planned` | `completed` | `dropped`).
  static Future<bool> updateWatchStatus({
    required String animeId,
    required String watchStatus,
    String? title,
    String? posterUrl,
  }) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync || _authToken.isEmpty || cleanId.isEmpty) {
      return false;
    }
    try {
      final uri = Uri.parse(
        '$baseUrl/bookmarks/${Uri.encodeComponent(cleanId)}/status',
      );
      final res = await http
          .patch(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'watchStatus': watchStatus,
              if ((title ?? '').trim().isNotEmpty) 'title': title!.trim(),
              if ((posterUrl ?? '').trim().isNotEmpty)
                'posterUrl': posterUrl!.trim(),
            }),
          )
          .timeout(defaultTimeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] updateWatchStatus error: $e');
      return false;
    }
  }

  /// `GET /api/subscription/me`
  static Future<Map<String, dynamic>?> fetchSubscriptionMe() async {
    if (disableNetworkSync || _authToken.isEmpty) return null;
    try {
      final uri = Uri.parse('$baseUrl/subscription/me');
      final res =
          await http.get(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (e) {
      debugPrint('[ApiService] fetchSubscriptionMe error: $e');
    }
    return null;
  }

  /// `POST /api/subscription/demo-checkout`
  static Future<Map<String, dynamic>?> demoCheckoutSubscription({
    required String plan,
    required String billingCycle,
  }) async {
    if (disableNetworkSync || _authToken.isEmpty) return null;
    try {
      final uri = Uri.parse('$baseUrl/subscription/demo-checkout');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'plan': plan,
              'billingCycle': billingCycle,
            }),
          )
          .timeout(defaultTimeout);
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (e) {
      debugPrint('[ApiService] demoCheckoutSubscription error: $e');
    }
    return null;
  }

  /// `GET /api/ai/quota`
  static Future<Map<String, dynamic>?> fetchAiQuota() async {
    if (disableNetworkSync || _authToken.isEmpty) return null;
    try {
      final uri = Uri.parse('$baseUrl/ai/quota');
      final res =
          await http.get(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (e) {
      debugPrint('[ApiService] fetchAiQuota error: $e');
    }
    return null;
  }

  /// `POST /api/ai/recommend`
  static Future<Map<String, dynamic>?> askAiAssistant({
    required String prompt,
    required String lang,
  }) async {
    if (disableNetworkSync) return null;
    if (_authToken.isEmpty) {
      return const {'statusCode': 401, 'code': 'AUTH_REQUIRED'};
    }
    try {
      final uri = Uri.parse('$baseUrl/ai/recommend');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'prompt': prompt,
              'lang': lang,
            }),
          )
          .timeout(const Duration(seconds: 15));
      try {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          return {
            ...decoded,
            'statusCode': res.statusCode,
          };
        }
      } catch (_) {}
      return {'statusCode': res.statusCode};
    } catch (e) {
      debugPrint('[ApiService] askAiAssistant error: $e');
    }
    return null;
  }

  /// `POST /api/animes`
  static Future<AnimeModel?> createAnime(AnimeModel anime) async {
    if (disableNetworkSync) return null;
    try {
      final uri = Uri.parse('$baseUrl/animes');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode(anime.toJson()),
          )
          .timeout(defaultTimeout);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final map = _extractMap(decoded);
        if (map != null) {
          return AnimeModel.fromJson(map);
        }
      }
    } catch (e) {
      debugPrint('[ApiService] createAnime offline/error: $e');
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // 2. BOOKMARKS ENDPOINTS
  // -------------------------------------------------------------------------

  /// `GET /api/bookmarks` — offline болса `null`, қонақ болса `[]` қайтарады.
  static Future<List<AnimeModel>?> fetchBookmarks() async {
    if (_activeUserEmail.isEmpty) return const [];
    if (disableNetworkSync) return null;
    try {
      final uri = Uri.parse('$baseUrl/bookmarks');
      final res =
          await http.get(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return null;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final rawList = _extractList(decoded);
        final List<AnimeModel> result = [];
        for (final entry in rawList) {
          if (entry is Map) {
            final map = Map<String, dynamic>.from(entry);
            if (map['anime'] is Map) {
              result.add(
                AnimeModel.fromJson(
                  Map<String, dynamic>.from(map['anime'] as Map),
                ),
              );
            } else {
              final animeId = (map['animeId'] ?? map['id'] ?? '').toString();
              if (animeId.isNotEmpty) {
                result.add(
                  AnimeModel.fromJson({
                    ...map,
                    'id': animeId,
                  }),
                );
              }
            }
          }
        }
        return result;
      }
    } catch (e) {
      debugPrint('[ApiService] fetchBookmarks offline/error: $e');
    }
    return null;
  }

  /// `POST /api/bookmarks`
  static Future<bool> addBookmark(
    AnimeModel anime, {
    String status = 'saved',
  }) async {
    final cleanId = anime.id.trim();
    if (disableNetworkSync ||
        _activeUserEmail.isEmpty ||
        !isValidAnilistId(cleanId)) {
      return false;
    }
    try {
      final uri = Uri.parse('$baseUrl/bookmarks');
      final payload = {
        'animeId': cleanId,
        'title': anime.title,
        'posterUrl': anime.posterUrl,
        'status': status,
        'anime': anime.toJson(),
      };
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode(payload),
          )
          .timeout(defaultTimeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] addBookmark offline/error: $e');
      return false;
    }
  }

  /// `DELETE /api/bookmarks/:animeId`
  static Future<bool> removeBookmark(String animeId) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync ||
        _activeUserEmail.isEmpty ||
        !isValidAnilistId(cleanId)) {
      return false;
    }
    try {
      final uri =
          Uri.parse('$baseUrl/bookmarks/${Uri.encodeComponent(cleanId)}');
      final res =
          await http.delete(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] removeBookmark offline/error: $e');
      return false;
    }
  }

  /// `DELETE /api/bookmarks`
  static Future<bool> clearBookmarks() async {
    if (disableNetworkSync || _activeUserEmail.isEmpty) return false;
    try {
      final uri = Uri.parse('$baseUrl/bookmarks');
      final res =
          await http.delete(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] clearBookmarks offline/error: $e');
      return false;
    }
  }

  /// `POST /api/bookmarks/toggle`
  static Future<bool?> toggleBookmark(
    AnimeModel anime, {
    bool? isSaved,
  }) async {
    final cleanId = anime.id.trim();
    if (disableNetworkSync ||
        _activeUserEmail.isEmpty ||
        !isValidAnilistId(cleanId)) {
      return null;
    }
    try {
      final uri = Uri.parse('$baseUrl/bookmarks/toggle');
      final payload = {
        'animeId': cleanId,
        'title': anime.title,
        'posterUrl': anime.posterUrl,
        if (isSaved != null) 'isSaved': isSaved,
        if (_activeUserEmail.isNotEmpty) 'userEmail': _activeUserEmail,
        'anime': anime.toJson(),
      };
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode(payload),
          )
          .timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return null;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map && decoded['isSaved'] is bool) {
          return decoded['isSaved'] as bool;
        }
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] toggleBookmark offline/error: $e');
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // 3. WATCH HISTORY / CONTINUE WATCHING ENDPOINTS
  // -------------------------------------------------------------------------

  /// `GET /api/history` — offline болса `null`, қонақ болса `[]` қайтарады.
  static Future<List<WatchProgressItem>?> fetchHistory() async {
    if (_activeUserEmail.isEmpty) return const [];
    if (disableNetworkSync) return null;
    try {
      final uri = Uri.parse('$baseUrl/history');
      final res =
          await http.get(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return null;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final rawList = _extractList(decoded);
        final List<WatchProgressItem> items = [];
        for (final entry in rawList) {
          if (entry is Map) {
            final map = Map<String, dynamic>.from(entry);
            // Сервердегі `episode` / `voiceover` өрістерін үйлестіру
            map['episodeNumber'] ??= map['episode'];
            map['selectedVoiceover'] ??= map['voiceover'];
            final parsed = WatchProgressItem.fromJson(map);
            if (parsed.animeId.trim().isNotEmpty) {
              items.add(parsed);
            }
          }
        }
        return items;
      }
    } catch (e) {
      debugPrint('[ApiService] fetchHistory offline/error: $e');
    }
    return null;
  }

  /// `PUT /api/history`
  static Future<bool> upsertHistory(
    WatchProgressItem item, {
    int totalEpisodes = 0,
    bool isMovie = false,
  }) async {
    if (disableNetworkSync ||
        _activeUserEmail.isEmpty ||
        item.animeId.trim().isEmpty) {
      return false;
    }
    try {
      final uri = Uri.parse('$baseUrl/history');
      final payload = {
        'animeId': item.animeId,
        'title': item.title,
        'posterUrl': item.posterUrl,
        'episode': item.episodeNumber,
        'episodeNumber': item.episodeNumber,
        'positionSeconds': item.positionSeconds,
        'durationSeconds': item.durationSeconds,
        'totalEpisodes': totalEpisodes,
        'isMovie': isMovie,
        'voiceover': item.selectedVoiceover,
        'selectedVoiceover': item.selectedVoiceover,
        'selectedLanguage': item.selectedLanguage,
        'watchedEpisodes': item.watchedEpisodes,
        'updatedAt': item.updatedAt.toIso8601String(),
        if (item.anime != null) 'anime': item.anime!.toJson(),
      };
      final res = await http
          .put(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode(payload),
          )
          .timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return false;
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] upsertHistory offline/error: $e');
      return false;
    }
  }

  /// `POST /api/library/:animeId/episodes/:episode/toggle`
  static Future<bool> toggleEpisodeWatched({
    required String animeId,
    required int episodeNumber,
    String title = '',
    String posterUrl = '',
    int totalEpisodes = 0,
    bool isMovie = false,
  }) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync || _activeUserEmail.isEmpty || cleanId.isEmpty) {
      return false;
    }
    try {
      final uri = Uri.parse(
        '$baseUrl/library/${Uri.encodeComponent(cleanId)}/episodes/$episodeNumber/toggle',
      );
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'title': title,
              'posterUrl': posterUrl,
              'totalEpisodes': totalEpisodes,
              'isMovie': isMovie,
            }),
          )
          .timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return false;
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] toggleEpisodeWatched offline/error: $e');
      return false;
    }
  }

  /// `DELETE /api/history/:animeId`
  static Future<bool> removeHistory(String animeId) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync || cleanId.isEmpty) return false;
    try {
      final uri = Uri.parse('$baseUrl/history/${Uri.encodeComponent(cleanId)}');
      final res =
          await http.delete(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] removeHistory offline/error: $e');
      return false;
    }
  }

  /// `DELETE /api/history`
  static Future<bool> clearHistory() async {
    if (disableNetworkSync) return false;
    try {
      final uri = Uri.parse('$baseUrl/history');
      final res =
          await http.delete(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] clearHistory offline/error: $e');
      return false;
    }
  }

  // -------------------------------------------------------------------------
  // 4. REGISTERED USERS ENDPOINTS
  // -------------------------------------------------------------------------

  static const String _kFavoriteGenresPrefsKey = 'user_favorite_genres_v1';

  /// Onboarding кезінде таңдалған сүйікті жанрларды локалды сақтайды.
  static Future<void> saveFavoriteGenres(Iterable<String> genres) async {
    try {
      final cleaned = genres
          .map((g) => g.trim())
          .where((g) => g.isNotEmpty)
          .toSet()
          .toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kFavoriteGenresPrefsKey, jsonEncode(cleaned));
    } catch (_) {}
  }

  /// Сақталған сүйікті жанрларды локалды оқиды.
  static Future<List<String>> loadFavoriteGenres() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kFavoriteGenresPrefsKey);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  /// `GET /api/users` — Серверде тіркелген клиенттер тізімін алу.
  static Future<List<Map<String, dynamic>>> fetchUsers() async {
    if (disableNetworkSync) return const [];
    try {
      final uri = Uri.parse('$baseUrl/users');
      final res =
          await http.get(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return const [];
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        return _extractList(decoded)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (e) {
      debugPrint('[ApiService] fetchUsers offline/error: $e');
    }
    return const [];
  }

  /// `POST /api/auth/register` — Тек жаңа аккаунт тіркеу (409 Duplicate / Ban тексеруімен).
  static Future<AuthApiResult> registerWithEmail({
    String? id,
    required String name,
    required String email,
    String? password,
    List<String> favoriteGenres = const [],
    String? avatarUrl,
    String? language,
    DateTime? registeredAt,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final cleanName = name.trim();
    if (normalizedEmail.isEmpty || !normalizedEmail.contains('@')) {
      return AuthApiResult(
        success: false,
        statusCode: 400,
        message: AppLocalizations.t('register_email_invalid'),
      );
    }
    if (cleanName.isEmpty ||
        cleanName.contains('@') ||
        cleanName.toLowerCase() == normalizedEmail) {
      return AuthApiResult(
        success: false,
        statusCode: 400,
        message: AppLocalizations.t('auth_name_required'),
      );
    }
    if ((password ?? '').length < 6) {
      return AuthApiResult(
        success: false,
        statusCode: 400,
        message: AppLocalizations.t('register_password_short'),
      );
    }
    if (disableNetworkSync) {
      return AuthApiResult(
        success: false,
        offline: true,
        message: AppLocalizations.t('error_state_server_unreachable'),
      );
    }

    try {
      final resolvedGenres = favoriteGenres
          .map((g) => g.trim())
          .where((g) => g.isNotEmpty)
          .toSet()
          .toList();
      final genresToSend = resolvedGenres.isNotEmpty
          ? resolvedGenres
          : await loadFavoriteGenres();

      final cleanId = (id ?? '').trim().isNotEmpty
          ? id!.trim()
          : 'usr_${DateTime.now().millisecondsSinceEpoch}';
      final cleanAvatar = (avatarUrl ?? '').trim();
      final timestamp =
          (registeredAt ?? DateTime.now()).toUtc().toIso8601String();

      final uri = Uri.parse('$baseUrl/auth/register');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'id': cleanId,
              'name': cleanName,
              'email': normalizedEmail,
              'password': password,
              'favoriteGenres': genresToSend,
              if (cleanAvatar.isNotEmpty) 'avatarUrl': cleanAvatar,
              if (language != null && language.trim().isNotEmpty)
                'language': language.trim(),
              'registeredAt': timestamp,
            }),
          )
          .timeout(authTimeout);

      if (res.statusCode == 502 || res.statusCode == 503 || res.statusCode == 504) {
        return AuthApiResult(
          success: false,
          offline: true,
          statusCode: res.statusCode,
          message: AppLocalizations.t('error_state_server_unreachable'),
        );
      }

      final decoded = _tryDecodeMap(res);
      final String serverMsg = _extractServerMessage(decoded);

      if (res.statusCode == 403 || decoded?['isBanned'] == true) {
        final msg = serverMsg.isNotEmpty
            ? serverMsg
            : AppLocalizations.t('auth_account_blocked');
        bannedMessageNotifier.value = msg;
        return AuthApiResult(
          success: false,
          isBanned: true,
          statusCode: 403,
          message: msg,
        );
      }

      if (res.statusCode == 409 || decoded?['code'] == 'ALREADY_REGISTERED') {
        return AuthApiResult(
          success: false,
          statusCode: 409,
          message: serverMsg.isNotEmpty
              ? serverMsg
              : AppLocalizations.t('auth_email_already_registered'),
        );
      }

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final userMap = _extractUserMap(decoded);
        final tokenStr = (decoded?['token'] ?? '').toString().trim();
        if (tokenStr.isNotEmpty) {
          setAuthToken(tokenStr);
        }
        return AuthApiResult(
          success: true,
          statusCode: res.statusCode,
          token: tokenStr,
          user: userMap,
        );
      }

      final String code = (decoded?['code'] ?? '').toString();
      final String errMsg = code == 'NAME_REQUIRED'
          ? AppLocalizations.t('auth_name_required')
          : (serverMsg.isNotEmpty
              ? serverMsg
              : AppLocalizations.t('error_state_generic'));
      return AuthApiResult(
        success: false,
        statusCode: res.statusCode,
        message: errMsg,
      );
    } catch (e) {
      debugPrint('[ApiService] registerWithEmail error: $e');
      if (_isNetworkUnreachableError(e)) {
        return AuthApiResult(
          success: false,
          offline: true,
          message: AppLocalizations.t('error_state_server_unreachable'),
        );
      }
      return AuthApiResult(
        success: false,
        message: AppLocalizations.t('error_state_generic'),
      );
    }
  }

  /// `POST /api/auth/login` — Тек бұрын тіркелген аккаунтқа Email + құпиясөзбен кіру.
  /// Базада жоқ аккаунтты ЕШҚАШАН автоматты ашпайды.
  static Future<AuthApiResult> loginWithEmail({
    required String email,
    String? password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final rawPassword = password ?? '';
    if (normalizedEmail.isEmpty ||
        !normalizedEmail.contains('@') ||
        rawPassword.isEmpty) {
      return AuthApiResult(
        success: false,
        statusCode: 400,
        message: AppLocalizations.t('auth_invalid_credentials_msg'),
      );
    }
    if (disableNetworkSync) {
      return AuthApiResult(
        success: false,
        offline: true,
        message: AppLocalizations.t('error_state_server_unreachable'),
      );
    }

    try {
      final uri = Uri.parse('$baseUrl/auth/login');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'email': normalizedEmail,
              'password': rawPassword,
            }),
          )
          .timeout(authTimeout);

      if (res.statusCode == 502 || res.statusCode == 503 || res.statusCode == 504) {
        return AuthApiResult(
          success: false,
          offline: true,
          statusCode: res.statusCode,
          message: AppLocalizations.t('error_state_server_unreachable'),
        );
      }

      final decoded = _tryDecodeMap(res);
      final String serverMsg = _extractServerMessage(decoded);

      if (res.statusCode == 403 || decoded?['isBanned'] == true) {
        final msg = serverMsg.isNotEmpty
            ? serverMsg
            : AppLocalizations.t('auth_account_blocked');
        bannedMessageNotifier.value = msg;
        return AuthApiResult(
          success: false,
          isBanned: true,
          statusCode: 403,
          message: msg,
        );
      }

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final userMap = _extractUserMap(decoded);
        final tokenStr = (decoded?['token'] ?? '').toString().trim();
        if (tokenStr.isNotEmpty) {
          setAuthToken(tokenStr);
        }
        return AuthApiResult(
          success: true,
          statusCode: res.statusCode,
          token: tokenStr,
          user: userMap,
        );
      }

      if (res.statusCode == 401 || res.statusCode == 404) {
        return AuthApiResult(
          success: false,
          statusCode: res.statusCode,
          message: serverMsg.isNotEmpty
              ? serverMsg
              : AppLocalizations.t('auth_invalid_credentials_msg'),
        );
      }

      return AuthApiResult(
        success: false,
        statusCode: res.statusCode,
        message: serverMsg.isNotEmpty
            ? serverMsg
            : AppLocalizations.t('auth_invalid_credentials_msg'),
      );
    } catch (e) {
      debugPrint('[ApiService] loginWithEmail error: $e');
      if (_isNetworkUnreachableError(e)) {
        return AuthApiResult(
          success: false,
          offline: true,
          message: AppLocalizations.t('error_state_server_unreachable'),
        );
      }
      return AuthApiResult(
        success: false,
        message: AppLocalizations.t('auth_invalid_credentials_msg'),
      );
    }
  }

  /// `POST /api/auth/google` — Уақытша өшірілген: ешқандай API сұрауы жіберілмейді,
  /// ешқандай аккаунт ашылмайды.
  static Future<AuthApiResult> loginWithGoogle({
    required String email,
    required String name,
    String? avatarUrl,
    List<String> favoriteGenres = const [],
  }) async {
    return AuthApiResult(
      success: false,
      statusCode: 503,
      message: AppLocalizations.t('feature_unavailable_now'),
    );
  }

  /// `PUT /api/users/:id/profile` (немесе `PATCH /api/users/profile`) —
  /// Тек бұрыннан бар қолданушы профилін жаңарту (аватар, тіл, сүйікті жанрлар).
  /// Ешқашан жаңа аккаунт ашпайды.
  static Future<bool> updateUserProfile({
    String? id,
    String? name,
    required String email,
    List<String>? favoriteGenres,
    String? avatarUrl,
    String? language,
    bool? kodikEnabled,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final resolvedId = (id ?? _activeUserId).trim();
    if (disableNetworkSync || (normalizedEmail.isEmpty && resolvedId.isEmpty)) {
      return false;
    }
    try {
      final payload = <String, dynamic>{
        if (resolvedId.isNotEmpty) 'id': resolvedId,
        if (normalizedEmail.isNotEmpty) 'email': normalizedEmail,
        if (name != null &&
            name.trim().isNotEmpty &&
            !name.trim().contains('@'))
          'name': name.trim(),
        if (avatarUrl != null) 'avatarUrl': avatarUrl.trim(),
        if (language != null && language.trim().isNotEmpty)
          'language': language.trim(),
        if (favoriteGenres != null)
          'favoriteGenres': favoriteGenres
              .map((g) => g.trim())
              .where((g) => g.isNotEmpty)
              .toSet()
              .toList(),
        if (kodikEnabled != null) 'kodikEnabled': kodikEnabled,
      };
      final Uri uri = resolvedId.isNotEmpty
          ? Uri.parse(
              '$baseUrl/users/${Uri.encodeComponent(resolvedId)}/profile',
            )
          : Uri.parse('$baseUrl/users/profile');
      final http.Response res = resolvedId.isNotEmpty
          ? await http
              .put(
                uri,
                headers: _jsonHeaders,
                body: jsonEncode(payload),
              )
              .timeout(defaultTimeout)
          : await http
              .patch(
                uri,
                headers: _jsonHeaders,
                body: jsonEncode(payload),
              )
              .timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return false;
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] updateUserProfile offline/error: $e');
      return false;
    }
  }

  /// `GET /api/auth/status` — Бұғатталу күйін тексеру.
  /// МАҢЫЗДЫ: Интернет үзілсе, сервер жауап бермесе немесе 404/500 қайтарса,
  /// ешқашан `isBanned: true` қайтармайды — локалды сессия сақталады!
  /// Тек сервер нақты HTTP `403` + `isBanned == true` қайтарғанда ғана бұғатталуды растайды.
  static Future<AuthApiResult> checkAuthStatus({String? email}) async {
    final targetEmail = (email ?? _activeUserEmail).trim().toLowerCase();
    if (disableNetworkSync || targetEmail.isEmpty) {
      return const AuthApiResult(success: true, offline: true);
    }

    try {
      final uri = Uri.parse('$baseUrl/auth/status').replace(
        queryParameters: {'email': targetEmail},
      );
      final res =
          await http.get(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      final decoded = _tryDecodeMap(res);
      final bool explicitlyBanned =
          decoded?['isBanned'] == true || decoded?['is_banned'] == true;
      if (res.statusCode == 403 && explicitlyBanned) {
        final msg = (decoded?['error'] ?? 'Сіздің аккаунтыңыз бұғатталған')
            .toString();
        bannedMessageNotifier.value = msg;
        return AuthApiResult(
          success: false,
          isBanned: true,
          statusCode: 403,
          message: msg,
        );
      }
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return AuthApiResult(
          success: true,
          statusCode: res.statusCode,
          user: _extractMap(decoded),
        );
      }
      // 404 / 500 / басқа уақытша қателерде сессияны ешқашан өшірмейміз
      return AuthApiResult(
        success: true,
        offline: true,
        statusCode: res.statusCode,
      );
    } catch (e) {
      debugPrint('[ApiService] checkAuthStatus offline/error: $e');
    }
    return const AuthApiResult(success: true, offline: true);
  }

  /// `GET /api/animes/:id/episodes` — Бэкендтен тек тексерілген (`verified` / `auto`) озвучкаларды алу.
  static Future<Map<String, dynamic>?> fetchAggregatedEpisodeDubs({
    required String animeId,
    int episodeNumber = 1,
    String? title,
    String? englishTitle,
    String? romajiTitle,
    String? russianTitle,
    int? year,
    String? format,
    int? totalEpisodes,
  }) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return null;
    try {
      final query = <String, String>{
        'episode': '$episodeNumber',
        if ((title ?? '').trim().isNotEmpty) 'title': title!.trim(),
        if ((englishTitle ?? '').trim().isNotEmpty)
          'englishTitle': englishTitle!.trim(),
        if ((romajiTitle ?? '').trim().isNotEmpty)
          'romajiTitle': romajiTitle!.trim(),
        if (year != null && year > 1900) 'year': '$year',
        if ((format ?? '').trim().isNotEmpty) 'format': format!.trim(),
        if (totalEpisodes != null && totalEpisodes > 0)
          'totalEpisodes': '$totalEpisodes',
      };
      final uri = Uri.parse(
        '$baseUrl/animes/${Uri.encodeComponent(cleanId)}/episodes',
      ).replace(queryParameters: query);
      final res = await http
          .get(uri, headers: _jsonHeaders)
          .timeout(const Duration(seconds: 12));
      if (_checkBannedResponse(res)) return null;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      }
    } catch (e) {
      debugPrint('[ApiService] fetchAggregatedEpisodeDubs offline/error: $e');
    }
    return null;
  }

  /// `GET /api/stream/external?anilistId=...&episode=...&type=sub|dub`
  /// Жапонша (Sub) немесе Ағылшынша (English Dub) CORS-сыз проксиленген ағынды тек `anilistId` арқылы алу.
  static Future<Map<String, dynamic>?> fetchExternalStream({
    required String animeId,
    required String title,
    String? englishTitle,
    String? romajiTitle,
    int? year,
    String? format,
    int? totalEpisodes,
    int episode = 1,
    required String type,
  }) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return null;
    final cleanTitle = title.trim();
    final cleanEng = (englishTitle ?? '').trim();
    final cleanRom = (romajiTitle ?? '').trim();

    try {
      final rawType = type.trim().toLowerCase();
      final resolvedType = rawType == 'animevost'
          ? 'animevost'
          : (rawType == 'dub' ? 'dub' : 'sub');
      final query = <String, String>{
        'anilistId': cleanId,
        'episode': '${episode < 1 ? 1 : episode}',
        'type': resolvedType,
        if (cleanTitle.isNotEmpty) 'title': cleanTitle,
        if (cleanEng.isNotEmpty) 'englishTitle': cleanEng,
        if (cleanRom.isNotEmpty) 'romajiTitle': cleanRom,
        if (year != null && year > 1900) 'year': '$year',
        if ((format ?? '').trim().isNotEmpty) 'format': format!.trim(),
        if (totalEpisodes != null && totalEpisodes > 0)
          'totalEpisodes': '$totalEpisodes',
      };
      final uri =
          Uri.parse('$baseUrl/stream/external').replace(queryParameters: query);
      final res = await http
          .get(uri, headers: _jsonHeaders)
          .timeout(const Duration(seconds: 12));
      if (_checkBannedResponse(res)) return null;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map && decoded['success'] == true) {
          return Map<String, dynamic>.from(decoded);
        }
      }
    } catch (e) {
      debugPrint('[ApiService] fetchExternalStream offline/error: $e');
    }
    return null;
  }

  /// `GET /api/animes/:anilistId/streams` — 4 негізгі дереккөз (AniLibria, AnimeVost,
  /// AllAnime Sub/Dub) + қосымша Kodik студиялары (тек нақты бар дыбыстамалар ғана).
  static Future<Map<String, dynamic>?> fetchAnimeStreams({
    required String animeId,
    required int episodeNumber,
    String? romajiTitle,
    String? englishTitle,
    String? russianTitle,
    String? title,
    int? malId,
    int? year,
    String? format,
    int? totalEpisodes,
    bool includeKodik = false,
    bool fast = false,
    bool extra = false,
  }) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return null;
    final int ep = episodeNumber < 1 ? 1 : episodeNumber;

    try {
      final query = <String, String>{
        'episode': '$ep',
        'includeKodik': includeKodik ? 'true' : 'false',
        if (fast) 'fast': '1',
        if (extra) 'extra': '1',
        if ((romajiTitle ?? '').trim().isNotEmpty)
          'romaji': romajiTitle!.trim(),
        if ((englishTitle ?? '').trim().isNotEmpty)
          'english': englishTitle!.trim(),
        if ((russianTitle ?? '').trim().isNotEmpty)
          'russian': russianTitle!.trim(),
        if ((title ?? '').trim().isNotEmpty) 'title': title!.trim(),
        if (malId != null && malId > 0) 'malId': '$malId',
        if (year != null && year > 1900) 'year': '$year',
        if ((format ?? '').trim().isNotEmpty) 'format': format!.trim(),
        if (totalEpisodes != null && totalEpisodes > 0)
          'totalEpisodes': '$totalEpisodes',
      };
      final uri = Uri.parse(
        '$baseUrl/animes/${Uri.encodeComponent(cleanId)}/streams',
      ).replace(queryParameters: query);

      final res = await http
          .get(uri, headers: _jsonHeaders)
          .timeout(Duration(seconds: fast ? 7 : 12));
      if (_checkBannedResponse(res)) return null;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      }
    } catch (e) {
      debugPrint('[ApiService] fetchAnimeStreams offline/error: $e');
    }
    return null;
  }

  /// `GET /api/animes/:anilistId/skip-times/:episode` — AniSkip API v2 (Опенинг/Эндинг секундтары)
  static Future<SkipTimesData?> fetchEpisodeSkipTimes({
    required String animeId,
    required int episodeNumber,
  }) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return null;
    final int ep = episodeNumber < 1 ? 1 : episodeNumber;
    try {
      final uri = Uri.parse(
        '$baseUrl/animes/${Uri.encodeComponent(cleanId)}/skip-times/$ep',
      );
      final res = await http
          .get(uri, headers: _jsonHeaders)
          .timeout(const Duration(seconds: 8));
      if (_checkBannedResponse(res)) return null;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) {
          return SkipTimesData.fromJson(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (e) {
      debugPrint('[ApiService] fetchEpisodeSkipTimes offline/error: $e');
    }
    return null;
  }

  /// `POST /api/reports` — «Қате видео?» шағымын PostgreSQL `video_reports` кестесіне жіберу.
  static Future<bool> submitVideoReport({
    required String animeId,
    required String animeTitle,
    required int episode,
    String? voiceover,
    required String reason,
  }) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync || cleanId.isEmpty) return false;
    try {
      final uri = Uri.parse('$baseUrl/reports');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              if (_activeUserId.isNotEmpty) 'userId': _activeUserId,
              if (_activeUserEmail.isNotEmpty) 'userEmail': _activeUserEmail,
              'animeId': cleanId,
              'animeTitle': animeTitle.trim(),
              'episode': episode < 1 ? 1 : episode,
              'voiceover': (voiceover ?? '').trim().isNotEmpty
                  ? voiceover!.trim()
                  : 'AniLibria',
              'reason': reason.trim().isNotEmpty
                  ? reason.trim()
                  : 'Видео ойнамайды',
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (_checkBannedResponse(res)) return false;
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] submitVideoReport offline/error: $e');
      return false;
    }
  }

  /// `POST /api/report-mapping` — Қате видео сәйкестігі туралы шағым жіберу.
  static Future<bool> reportWrongMapping({
    required String anilistId,
    required int episode,
    required String voiceover,
  }) async {
    return submitVideoReport(
      animeId: anilistId,
      animeTitle: 'Anime #$anilistId',
      episode: episode,
      voiceover: voiceover,
      reason: 'Басқа серия',
    );
  }

  /// `POST /api/analytics/watch` — Таңдалған озвучка мен қаралым аналитикасын сақтау.
  static Future<bool> recordWatchAnalytics({
    required String animeId,
    String? title,
    String? posterUrl,
    required int episodeNumber,
    required int positionSeconds,
    int durationSeconds = 0,
    required String dubId,
    required String dubName,
    String? language,
  }) async {
    if (disableNetworkSync || animeId.trim().isEmpty) return false;
    try {
      final uri = Uri.parse('$baseUrl/analytics/watch');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'animeId': animeId.trim(),
              if ((title ?? '').trim().isNotEmpty) 'title': title!.trim(),
              if ((posterUrl ?? '').trim().isNotEmpty)
                'posterUrl': posterUrl!.trim(),
              'episodeNumber': episodeNumber,
              'positionSeconds': positionSeconds,
              'durationSeconds': durationSeconds,
              'dubId': dubId,
              'dubName': dubName,
              if ((language ?? '').trim().isNotEmpty)
                'language': language!.trim(),
            }),
          )
          .timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return false;
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] recordWatchAnalytics offline/error: $e');
      return false;
    }
  }

  /// `GET /api/notifications` — Админ жіберген жалпы хабарламаларды алу.
  static Future<List<Map<String, dynamic>>> fetchNotifications() async {
    if (disableNetworkSync) return const [];
    try {
      final uri = Uri.parse('$baseUrl/notifications');
      final res =
          await http.get(uri, headers: _jsonHeaders).timeout(defaultTimeout);
      if (_checkBannedResponse(res)) return const [];
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        return _extractList(decoded)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (e) {
      debugPrint('[ApiService] fetchNotifications offline/error: $e');
    }
    return const [];
  }

  static Map<String, dynamic>? _tryDecodeMap(http.Response res) {
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  /// Артқы үйлесімділік (legacy callers) үшін профиль жаңарту — жаңа аккаунт ашпайды.
  static Future<bool> registerUser({
    String? id,
    required String name,
    required String email,
    List<String> favoriteGenres = const [],
    String? avatarUrl,
    String? language,
    DateTime? registeredAt,
  }) async {
    return updateUserProfile(
      name: name,
      email: email,
      favoriteGenres: favoriteGenres.isNotEmpty ? favoriteGenres : null,
      avatarUrl: avatarUrl,
      language: language,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 8. CONFIRMED TMDB ARTWORK ENHANCEMENTS (STRICTLY BY ANILIST ID ONLY)
  // ─────────────────────────────────────────────────────────────────────────
  static final Map<String, AnimeArtworkData> _artworkCache = {};
  static final Map<String, Future<AnimeArtworkData?>> _artworkInFlight = {};

  static const String _tmdbImgBase = 'https://image.tmdb.org/t/p/';

  static bool isTmdbImageUrl(String? url) {
    final s = (url ?? '').trim();
    return s.startsWith(_tmdbImgBase) && s.length > _tmdbImgBase.length + 4;
  }

  static bool isFanartImageUrl(String? url) {
    final s = (url ?? '').trim().toLowerCase();
    return s.startsWith('https://assets.fanart.tv/') || s.contains('fanart.tv/');
  }

  static bool isAnilistImageUrl(String? url) {
    final s = (url ?? '').trim().toLowerCase();
    return s.startsWith('https://s4.anilist.co/') || s.contains('anilist.co/file/');
  }

  /// TMDB (`image.tmdb.org`), Fanart.tv (`assets.fanart.tv`) және AniList (`s4.anilist.co`) суреттеріне рұқсат береді.
  static bool isCleanOfficialImageUrl(String? url) =>
      isTmdbImageUrl(url) || isFanartImageUrl(url) || isAnilistImageUrl(url);

  /// Вебте (`kIsWeb`) Fanart.tv PNG логотиптерін `/api/image-proxy` арқылы CORS-сыз береді.
  /// Барлық `http://` сілтемелерін `https://`-ке нормализациялайды; `image.tmdb.org` пен
  /// `s4.anilist.co` тікелей HTTPS арқылы ашылады.
  static String webSafeLogoUrl(String? rawUrl) {
    final trimmed = (rawUrl ?? '').trim().replaceFirst('http://', 'https://');
    if (!isCleanOfficialImageUrl(trimmed)) return '';
    if (!kIsWeb) return trimmed;
    if (trimmed.contains('/api/image-proxy') || trimmed.contains('/api/proxy')) {
      return trimmed;
    }
    if (isFanartImageUrl(trimmed)) {
      return '$baseUrl/image-proxy?url=${Uri.encodeComponent(trimmed)}';
    }
    return trimmed;
  }

  /// Тек `errorWidget` ішінде 1 реттік CORS резерві ретінде `/api/image-proxy` сілтемесін қайтарады.
  static String proxiedImageUrl(String? rawUrl) {
    final trimmed = (rawUrl ?? '').trim().replaceFirst('http://', 'https://');
    if (trimmed.isEmpty ||
        trimmed.contains('/api/image-proxy') ||
        trimmed.contains('/api/proxy')) {
      return '';
    }
    if (!trimmed.startsWith('https://')) return '';
    return '$baseUrl/image-proxy?url=${Uri.encodeComponent(trimmed)}';
  }

  static String webSafeImageUrl(String? rawUrl) => webSafeLogoUrl(rawUrl);

  /// TMDB (`image.tmdb.org/t/p/...`) суретін нақты оптималды өлшемге (`w342`, `w500`, `w780`, `w1280`)
  /// ауыстырып, тікелей HTTPS арқылы қайтарады (TMDB-ді `/api/image-proxy` арқылы өткізбейді).
  static String tmdbSizedImageUrl(String? rawUrl, {required String size}) {
    final String safe = webSafeImageUrl(rawUrl);
    if (!safe.startsWith(_tmdbImgBase)) return safe;
    final int slashIdx = safe.indexOf('/', _tmdbImgBase.length);
    if (slashIdx <= _tmdbImgBase.length) return safe;
    return '$_tmdbImgBase$size${safe.substring(slashIdx)}';
  }

  static String _artworkCacheKey(String animeId, int seasonNumber) {
    final s = seasonNumber < 1 ? 1 : seasonNumber;
    return '${animeId.trim()}:s$s';
  }

  static void seedArtworkCache(AnimeArtworkData data) {
    final cleanId = data.animeId.trim();
    if (!isValidAnilistId(cleanId) || !data.hasAnyVisual) return;
    final key = _artworkCacheKey(cleanId, data.seasonNumber);
    final existing = _artworkCache[key];
    if (existing == null || existing.episodeStillItems.isEmpty) {
      _artworkCache[key] = data;
    }
  }

  static AnimeArtworkData? getCachedArtwork(
    String animeId, {
    String? title,
    int seasonNumber = 1,
  }) {
    final cleanId = animeId.trim();
    if (!isValidAnilistId(cleanId)) return null;
    final key = _artworkCacheKey(cleanId, seasonNumber);
    final cached = _artworkCache[key] ??
        (seasonNumber == 1 ? _artworkCache[cleanId] : null);
    if (cached != null && cached.hasAnyVisual) {
      return cached;
    }
    return null;
  }

  /// `GET /api/animes/:id/artwork?season=N` — `tmdbId` / ID және нақты TMDB маусымы бойынша
  /// 4K обой (TMDB/Fanart), маусымдық постер (`w780`), мөлдір PNG логотип және маусым серияларын алу.
  static Future<AnimeArtworkData?> fetchAnimeArtwork({
    required String animeId,
    String? title,
    String? englishTitle,
    String? romajiTitle,
    String? russianTitle,
    String? mediaType,
    int seasonNumber = 1,
    bool forceRefresh = false,
  }) async {
    final cleanId = animeId.trim();
    if (!isValidAnilistId(cleanId)) return null;
    final int safeSeason = seasonNumber < 1 ? 1 : seasonNumber;
    final String safeMedia =
        (mediaType ?? '').trim().toLowerCase() == 'movie' ? 'movie' : '';
    final String cacheKey = safeMedia.isNotEmpty
        ? '${_artworkCacheKey(cleanId, safeSeason)}:$safeMedia'
        : _artworkCacheKey(cleanId, safeSeason);

    if (!forceRefresh && _artworkCache.containsKey(cacheKey)) {
      final cached = _artworkCache[cacheKey]!;
      if (cached.hasTmdbBackdrop &&
          cached.hasTmdbPoster &&
          (safeMedia == 'movie' || cached.episodeStillItems.isNotEmpty)) {
        return cached;
      }
    }

    final inflightKey = 'full:$cacheKey';
    if (!forceRefresh && _artworkInFlight.containsKey(inflightKey)) {
      return _artworkInFlight[inflightKey];
    }

    final future = _resolveAnimeArtworkInternal(
      cleanId: cleanId,
      seasonNumber: safeSeason,
      mediaType: safeMedia.isNotEmpty ? safeMedia : null,
      title: title,
      englishTitle: englishTitle,
      romajiTitle: romajiTitle,
      forceRefresh: forceRefresh,
    );
    _artworkInFlight[inflightKey] = future;
    try {
      final result = await future;
      if (result != null && result.hasAnyVisual) {
        _artworkCache[cacheKey] = result;
        if (safeSeason == 1) {
          _artworkCache[cleanId] = result;
        }
      }
      return result;
    } finally {
      _artworkInFlight.remove(inflightKey);
    }
  }

  /// Барлық карточкалар мен Hero-баннерлер үшін TMDB постер/фон және Fanart.tv логотиптерін ПАРАЛЛЕЛЬ пакетпен (`POST /api/artwork/batch`) алу.
  static Future<Map<String, AnimeArtworkData>> fetchBatchAnimeArtwork(
    List<AnimeModel> items, {
    bool lightweight = true,
  }) async {
    final Map<String, AnimeArtworkData> resolved = {};
    if (items.isEmpty) return resolved;

    final List<AnimeModel> uncached = [];
    final Set<String> seenIds = {};

    for (final anime in items) {
      final id = anime.id.trim();
      if (!isValidAnilistId(id) || !seenIds.add(id)) continue;
      final cached = getCachedArtwork(id);
      if (cached != null &&
          (cached.hasTmdbBackdrop || cached.hasTmdbPoster) &&
          (lightweight ||
              cached.logoUrl.isNotEmpty ||
              cached.episodeStills.isNotEmpty)) {
        resolved[id] = cached;
      } else {
        uncached.add(anime);
      }
    }

    if (uncached.isEmpty || disableNetworkSync) return resolved;

    try {
      final payloadItems = uncached
          .map((a) => {
                'id': a.id.trim(),
                if (a.title.trim().isNotEmpty) 'title': a.title.trim(),
                if (a.englishTitle.trim().isNotEmpty)
                  'englishTitle': a.englishTitle.trim(),
                if (a.romajiTitle.trim().isNotEmpty)
                  'romajiTitle': a.romajiTitle.trim(),
              })
          .toList();

      final res = await http
          .post(
            Uri.parse('$baseUrl/artwork/batch'),
            headers: _jsonHeaders,
            body: jsonEncode({
              'items': payloadItems,
              'lightweight': lightweight,
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map && decoded['data'] is Map) {
          final dataMap = Map<String, dynamic>.from(decoded['data'] as Map);
          for (final anime in uncached) {
            final id = anime.id.trim();
            final rawEntry = dataMap[id];
            if (rawEntry is Map) {
              final parsed = AnimeArtworkData.fromJson(
                Map<String, dynamic>.from(rawEntry),
                fallbackId: id,
              );
              if (parsed.hasAnyVisual) {
                resolved[id] = parsed;
                _artworkCache[id] = parsed;
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[ApiService] Backend /artwork/batch offline: $e');
    }

    return resolved;
  }

  static Future<AnimeArtworkData?> _resolveAnimeArtworkInternal({
    required String cleanId,
    int seasonNumber = 1,
    String? mediaType,
    String? title,
    String? englishTitle,
    String? romajiTitle,
    bool forceRefresh = false,
  }) async {
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return null;
    try {
      final query = <String, String>{
        'season': '${seasonNumber < 1 ? 1 : seasonNumber}',
        'lang': localeNotifier.currentLanguage,
        if (forceRefresh) 'refresh': 'true',
        if ((mediaType ?? '').trim().isNotEmpty) 'mediaType': mediaType!.trim(),
        if ((title ?? '').trim().isNotEmpty) 'title': title!.trim(),
        if ((englishTitle ?? '').trim().isNotEmpty)
          'englishTitle': englishTitle!.trim(),
        if ((romajiTitle ?? '').trim().isNotEmpty)
          'romajiTitle': romajiTitle!.trim(),
      };
      final uri = Uri.parse(
        '$baseUrl/animes/${Uri.encodeComponent(cleanId)}/artwork',
      ).replace(queryParameters: query.isEmpty ? null : query);

      final res = await http
          .get(uri, headers: _jsonHeaders)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          final payload = map['data'] is Map
              ? Map<String, dynamic>.from(map['data'] as Map)
              : map;
          final parsed = AnimeArtworkData.fromJson(payload, fallbackId: cleanId);
          if (parsed.hasAnyVisual) {
            return parsed;
          }
        }
      }
    } catch (e) {
      debugPrint('[ApiService] Backend /artwork offline: $e');
    }
    return null;
  }

  static List<NewReleaseItem>? _newReleasesCache;
  static DateTime? _newReleasesCacheExpiresAt;

  /// `GET /api/animes/new-releases` — жаңа шыққан сериялар (30 минут кэш + AniList резерв).
  static Future<List<NewReleaseItem>> fetchNewReleases({
    bool forceRefresh = false,
  }) async {
    if (disableNetworkSync) return const [];
    final now = DateTime.now();
    if (!forceRefresh &&
        _newReleasesCache != null &&
        _newReleasesCacheExpiresAt != null &&
        now.isBefore(_newReleasesCacheExpiresAt!)) {
      return _newReleasesCache!;
    }

    final int nowSec = now.millisecondsSinceEpoch ~/ 1000;
    final int sevenDaysAgoSec = nowSec - (7 * 86400);

    try {
      final uri = Uri.parse('$baseUrl/animes/new-releases').replace(
        queryParameters: {
          'lang': localeNotifier.currentLanguage,
          if (forceRefresh) 'refresh': 'true',
        },
      );
      final res = await http
          .get(uri, headers: _jsonHeaders)
          .timeout(const Duration(seconds: 12));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final rawList = _extractList(decoded);
        final parsed = rawList
            .whereType<Map>()
            .map((e) => NewReleaseItem.fromJson(Map<String, dynamic>.from(e)))
            .where((item) =>
                item.anilistId > 0 &&
                item.airingAt >= sevenDaysAgoSec &&
                item.airingAt <= nowSec)
            .toList();
        if (parsed.isNotEmpty) {
          _newReleasesCache = List<NewReleaseItem>.unmodifiable(parsed);
          _newReleasesCacheExpiresAt = now.add(const Duration(minutes: 30));
          return _newReleasesCache!;
        }
      }
    } catch (e) {
      debugPrint('[ApiService] /animes/new-releases backend offline: $e');
    }

    // Резерв: бэкенд қолжетімсіз болса, тікелей AniList GraphQL API-ден тарту
    const gql = '''
      query {
        Page(page: 1, perPage: 30) {
          airingSchedules(notYetAired: false, sort: TIME_DESC) {
            episode
            airingAt
            media {
              id
              isAdult
              title { romaji english }
              coverImage { extraLarge large }
              bannerImage
              episodes
              format
              averageScore
              genres
            }
          }
        }
      }
    ''';
    final res = await http
        .post(
          Uri.parse('https://graphql.anilist.co'),
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({'query': gql}),
        )
        .timeout(const Duration(seconds: 12));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}');
    }

    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    final dynamic dataObj = decoded is Map ? decoded['data'] : null;
    final dynamic pageObj = dataObj is Map ? dataObj['Page'] : null;
    final List<dynamic> schedules =
        (pageObj is Map && pageObj['airingSchedules'] is List)
            ? pageObj['airingSchedules'] as List<dynamic>
            : const [];
    final seen = <int>{};
    final items = <NewReleaseItem>[];
    for (final raw in schedules.whereType<Map>()) {
      final media = raw['media'];
      if (media is! Map) continue;
      if (media['isAdult'] == true) continue;
      final genres = (media['genres'] is List)
          ? (media['genres'] as List).map((g) => g.toString()).toList()
          : const <String>[];
      if (genres.any((g) => g.toLowerCase() == 'hentai')) continue;
      final int id = (media['id'] is num)
          ? (media['id'] as num).toInt()
          : (int.tryParse('${media['id'] ?? 0}') ?? 0);
      if (id <= 0 || !seen.add(id)) continue;

      final titleMap = media['title'] is Map ? media['title'] as Map : const {};
      final en = (titleMap['english'] ?? '').toString().trim();
      final ro = (titleMap['romaji'] ?? '').toString().trim();
      final coverMap =
          media['coverImage'] is Map ? media['coverImage'] as Map : const {};
      final poster =
          (coverMap['extraLarge'] ?? coverMap['large'] ?? '').toString().trim();
      final banner = (media['bannerImage'] ?? '').toString().trim();
      final avgScore = (media['averageScore'] is num)
          ? (media['averageScore'] as num).toDouble() / 10.0
          : 0.0;

      items.add(
        NewReleaseItem(
          anilistId: id,
          title: en.isNotEmpty ? en : (ro.isNotEmpty ? ro : 'Anime #$id'),
          englishTitle: en,
          romajiTitle: ro,
          episode: (raw['episode'] is num)
              ? (raw['episode'] as num).toInt()
              : (int.tryParse('${raw['episode'] ?? 1}') ?? 1),
          airingAt: (raw['airingAt'] is num)
              ? (raw['airingAt'] as num).toInt()
              : (int.tryParse('${raw['airingAt'] ?? 0}') ?? 0),
          posterUrl: poster,
          backdropUrl: banner.isNotEmpty ? banner : poster,
          score: avgScore,
          format: (media['format'] ?? 'TV').toString(),
          totalEpisodes: (media['episodes'] is num)
              ? (media['episodes'] as num).toInt()
              : null,
          genres: genres,
        ),
      );
    }

    _newReleasesCache = List<NewReleaseItem>.unmodifiable(items);
    _newReleasesCacheExpiresAt = now.add(const Duration(minutes: 30));
    return _newReleasesCache!;
  }
}

/// «Новый» бөліміндегі жаңа шыққан серия дерек моделі
class NewReleaseItem {
  const NewReleaseItem({
    required this.anilistId,
    required this.title,
    this.englishTitle = '',
    this.romajiTitle = '',
    required this.episode,
    required this.airingAt,
    required this.posterUrl,
    required this.backdropUrl,
    this.score = 0.0,
    this.format = 'TV',
    this.totalEpisodes,
    this.genres = const [],
  });

  final int anilistId;
  final String title;
  final String englishTitle;
  final String romajiTitle;
  final int episode;
  final int airingAt;
  final String posterUrl;
  final String backdropUrl;
  final double score;
  final String format;
  final int? totalEpisodes;
  final List<String> genres;

  AnimeModel toAnimeModel() {
    return AnimeModel(
      id: '$anilistId',
      title: title,
      englishTitle: englishTitle.isNotEmpty ? englishTitle : title,
      romajiTitle: romajiTitle.isNotEmpty ? romajiTitle : title,
      posterUrl: posterUrl,
      coverUrl: backdropUrl.isNotEmpty ? backdropUrl : posterUrl,
      rating: score,
      format: format,
      episodes: totalEpisodes != null && totalEpisodes! > 0
          ? '$totalEpisodes'
          : '$episode',
      genres: genres,
      status: 'RELEASING',
    );
  }

  factory NewReleaseItem.fromJson(Map<String, dynamic> json) {
    final int id = (json['anilistId'] is num)
        ? (json['anilistId'] as num).toInt()
        : (int.tryParse('${json['anilistId'] ?? json['id'] ?? 0}') ?? 0);
    final int ep = (json['episode'] is num)
        ? (json['episode'] as num).toInt()
        : (int.tryParse('${json['episode'] ?? 1}') ?? 1);
    final int aired = (json['airingAt'] is num)
        ? (json['airingAt'] as num).toInt()
        : (int.tryParse('${json['airingAt'] ?? 0}') ?? 0);
    final double sc = (json['score'] is num)
        ? (json['score'] as num).toDouble()
        : (double.tryParse('${json['score'] ?? 0}') ?? 0.0);
    final rawPoster = (json['posterUrl'] ?? '').toString().trim();
    final rawBackdrop = (json['backdropUrl'] ?? '').toString().trim();
    final genresList = (json['genres'] is List)
        ? (json['genres'] as List).map((g) => g.toString()).toList()
        : const <String>[];

    return NewReleaseItem(
      anilistId: id,
      title: (json['title'] ?? 'Anime #$id').toString().trim(),
      englishTitle: (json['englishTitle'] ?? '').toString().trim(),
      romajiTitle: (json['romajiTitle'] ?? '').toString().trim(),
      episode: ep < 1 ? 1 : ep,
      airingAt: aired,
      posterUrl: rawPoster,
      backdropUrl: rawBackdrop.isNotEmpty ? rawBackdrop : rawPoster,
      score: sc,
      format: (json['format'] ?? 'TV').toString(),
      totalEpisodes: (json['episodes'] is num)
          ? (json['episodes'] as num).toInt()
          : int.tryParse('${json['episodes'] ?? ''}'),
      genres: genresList,
    );
  }
}

/// AniSkip API v2 опенинг/эндинг интервалдары (секундпен)
class SkipTimesData {
  final double? opStart;
  final double? opEnd;
  final double? edStart;
  final double? edEnd;

  const SkipTimesData({
    this.opStart,
    this.opEnd,
    this.edStart,
    this.edEnd,
  });

  bool get hasOp => opStart != null && opEnd != null && opEnd! > opStart!;
  bool get hasEd => edStart != null && edEnd != null && edEnd! > edStart!;

  factory SkipTimesData.fromJson(Map<String, dynamic> json) {
    double? parseNum(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }

    final opMap = json['op'] is Map ? json['op'] as Map : null;
    final edMap = json['ed'] is Map ? json['ed'] as Map : null;
    return SkipTimesData(
      opStart: parseNum(opMap?['startTime']),
      opEnd: parseNum(opMap?['endTime']),
      edStart: parseNum(edMap?['startTime']),
      edEnd: parseNum(edMap?['endTime']),
    );
  }
}

/// Серияның HD кадры (TMDB `/tv/{tmdb_id}/season/{n}` still_path -> w780)
class AnimeEpisodeStill {
  final int episodeNumber;
  final String title;
  final String stillUrl;
  final String overview;
  final double voteAverage;

  const AnimeEpisodeStill({
    required this.episodeNumber,
    required this.title,
    required this.stillUrl,
    this.overview = '',
    this.voteAverage = 0.0,
  });

  factory AnimeEpisodeStill.fromJson(
    Map<String, dynamic> json, {
    int fallbackEpisodeNumber = 1,
  }) {
    final int epNum = (json['episodeNumber'] is num)
        ? (json['episodeNumber'] as num).toInt()
        : (int.tryParse('${json['episodeNumber'] ?? json['episode_number'] ?? ''}') ??
            fallbackEpisodeNumber);
    final String rawUrl = (json['stillUrl'] ??
            json['url'] ??
            json['still_path'] ??
            '')
        .toString()
        .trim();
    final String resolvedUrl = rawUrl.startsWith('/')
        ? 'https://image.tmdb.org/t/p/w500$rawUrl'
        : rawUrl;
    return AnimeEpisodeStill(
      episodeNumber: epNum,
      title: (json['title'] ?? json['name'] ?? 'Episode $epNum')
          .toString()
          .trim(),
      stillUrl: ApiService.isTmdbImageUrl(resolvedUrl) ? resolvedUrl : '',
      overview: (json['overview'] ?? '').toString().trim(),
      voteAverage: (json['voteAverage'] is num)
          ? (json['voteAverage'] as num).toDouble()
          : (double.tryParse('${json['voteAverage'] ?? json['vote_average'] ?? 0}') ??
              0.0),
    );
  }
}

/// `/api/animes/:id/artwork` қайтаратын тек TMDB арт-деректер + маусымдар моделі
class AnimeArtworkData {
  final String animeId;
  final int? tmdbId;
  final int? tvdbId;
  final int seasonNumber;
  final String seasonName;
  final String seasonOverview;
  final int episodeCount;
  final List<AnimeSeasonItem> seasons;
  final List<String> backdrops;
  final bool tmdbConfirmed;
  final String logoUrl;
  final String backdropUrl;
  final String posterUrl;
  final double rating;
  final List<String> episodeStills;
  final List<AnimeEpisodeStill> episodeStillItems;

  const AnimeArtworkData({
    required this.animeId,
    this.tmdbId,
    this.tvdbId,
    this.seasonNumber = 1,
    this.seasonName = '',
    this.seasonOverview = '',
    this.episodeCount = 0,
    this.seasons = const [],
    this.backdrops = const [],
    this.tmdbConfirmed = false,
    this.logoUrl = '',
    this.backdropUrl = '',
    this.posterUrl = '',
    this.rating = 0.0,
    this.episodeStills = const [],
    this.episodeStillItems = const [],
  });

  bool get hasTmdbBackdrop => ApiService.isCleanOfficialImageUrl(backdropUrl);

  bool get hasTmdbPoster =>
      ApiService.isTmdbImageUrl(posterUrl) ||
      ApiService.isAnilistImageUrl(posterUrl);

  bool get hasConfirmedTmdbBackdrop => hasTmdbBackdrop;

  bool get hasStrictTmdbPosterAndBackdrop => hasTmdbBackdrop && hasTmdbPoster;

  bool get hasAnyVisual =>
      hasTmdbBackdrop ||
      hasTmdbPoster ||
      logoUrl.trim().isNotEmpty ||
      episodeStillItems.isNotEmpty ||
      episodeStills.isNotEmpty;

  factory AnimeArtworkData.fromJson(
    Map<String, dynamic> json, {
    String fallbackId = '',
  }) {
    final List<String> stills = [];
    final List<AnimeEpisodeStill> items = [];

    if (json['episodeStillItems'] is List) {
      int idx = 1;
      for (final raw in json['episodeStillItems'] as List) {
        if (raw is Map) {
          final parsed = AnimeEpisodeStill.fromJson(
            Map<String, dynamic>.from(raw),
            fallbackEpisodeNumber: idx,
          );
          // Барлық ресми серияларды сақтаймыз (stillUrl бос болса UI таза нөмірленген блок көрсетеді)
          items.add(parsed);
          if (ApiService.isTmdbImageUrl(parsed.stillUrl)) {
            stills.add(parsed.stillUrl);
          }
        }
        idx++;
      }
    }

    if (items.isEmpty && json['episodeStills'] is List) {
      int idx = 1;
      for (final raw in json['episodeStills'] as List) {
        if (raw is String && raw.trim().isNotEmpty) {
          final url = raw.trim().startsWith('/')
              ? 'https://image.tmdb.org/t/p/w500${raw.trim()}'
              : raw.trim();
          if (ApiService.isTmdbImageUrl(url)) {
            stills.add(url);
            items.add(
              AnimeEpisodeStill(
                episodeNumber: idx,
                title: '$idx-серия',
                stillUrl: url,
              ),
            );
          }
        } else if (raw is Map) {
          final parsed = AnimeEpisodeStill.fromJson(
            Map<String, dynamic>.from(raw),
            fallbackEpisodeNumber: idx,
          );
          items.add(parsed);
          if (ApiService.isTmdbImageUrl(parsed.stillUrl)) {
            stills.add(parsed.stillUrl);
          }
        }
        idx++;
      }
    }

    final resolvedAnimeId = (json['animeId'] ?? fallbackId).toString().trim();
    final List<AnimeSeasonItem> parsedSeasons = [];
    if (json['seasons'] is List) {
      for (final raw in json['seasons'] as List) {
        if (raw is! Map) continue;
        final sNum = (raw['seasonNumber'] is num)
            ? (raw['seasonNumber'] as num).toInt()
            : int.tryParse('${raw['seasonNumber'] ?? raw['season_number'] ?? 0}') ?? 0;
        final epCount = (raw['episodeCount'] is num)
            ? (raw['episodeCount'] as num).toInt()
            : int.tryParse('${raw['episodeCount'] ?? raw['episode_count'] ?? 0}') ?? 0;
        if (sNum < 1 || epCount <= 0) continue;
        final sBg = (raw['backdropUrl'] ?? '').toString().trim();
        final sPoster = (raw['posterUrl'] ?? '').toString().trim();
        parsedSeasons.add(
          AnimeSeasonItem(
            id: resolvedAnimeId,
            title: (raw['name'] ?? '').toString().trim(),
            seasonNumber: sNum,
            episodeCount: epCount,
            backdropUrl: ApiService.isCleanOfficialImageUrl(sBg) ? sBg : '',
            posterUrl: ApiService.isTmdbImageUrl(sPoster) ? sPoster : '',
            overview: (raw['overview'] ?? '').toString().trim(),
            isTmdbSeason: true,
          ),
        );
      }
      parsedSeasons.sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));
    }

    final List<String> parsedBackdrops = (json['backdrops'] is List)
        ? (json['backdrops'] as List)
            .whereType<String>()
            .map((u) => u.trim())
            .where((u) => ApiService.isCleanOfficialImageUrl(u))
            .toList()
        : const <String>[];

    final rawBackdrop = (json['backdropUrl'] ?? '').toString().trim();
    final rawPoster = (json['posterUrl'] ?? '').toString().trim();
    final int parsedSeasonNum = (json['seasonNumber'] is num)
        ? (json['seasonNumber'] as num).toInt()
        : (int.tryParse('${json['seasonNumber'] ?? 1}') ?? 1);
    final int parsedEpCount = (json['episodeCount'] is num)
        ? (json['episodeCount'] as num).toInt()
        : (int.tryParse('${json['episodeCount'] ?? 0}') ?? 0);

    final bool confirmed = json['tmdbConfirmed'] == true ||
        json['hasTmdbArtwork'] == true ||
        ApiService.isCleanOfficialImageUrl(rawBackdrop) ||
        ApiService.isTmdbImageUrl(rawPoster);
    final String rawLogo = (json['logoUrl'] ?? '').toString().trim();
    final String officialLogo =
        ApiService.isCleanOfficialImageUrl(rawLogo) ? rawLogo : '';

    return AnimeArtworkData(
      animeId: resolvedAnimeId,
      tmdbId: (json['tmdbId'] is num)
          ? (json['tmdbId'] as num).toInt()
          : int.tryParse('${json['tmdbId'] ?? ''}'),
      tvdbId: (json['tvdbId'] is num)
          ? (json['tvdbId'] as num).toInt()
          : int.tryParse('${json['tvdbId'] ?? ''}'),
      seasonNumber: parsedSeasonNum < 1 ? 1 : parsedSeasonNum,
      seasonName: (json['seasonName'] ?? '').toString().trim(),
      seasonOverview: (json['seasonOverview'] ?? '').toString().trim(),
      episodeCount: parsedEpCount,
      seasons: parsedSeasons,
      backdrops: parsedBackdrops,
      tmdbConfirmed: confirmed,
      logoUrl: officialLogo,
      backdropUrl:
          ApiService.isCleanOfficialImageUrl(rawBackdrop) ? rawBackdrop : '',
      posterUrl: ApiService.isTmdbImageUrl(rawPoster) ? rawPoster : '',
      rating: (json['rating'] is num)
          ? (json['rating'] as num).toDouble()
          : (double.tryParse('${json['rating'] ?? 0}') ?? 0.0),
      episodeStills: stills,
      episodeStillItems: items,
    );
  }
}
