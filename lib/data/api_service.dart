import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/localization/locale_provider.dart';
import '../models/anime_model.dart';
import 'watch_history_state.dart';

/// Arigato Play Node.js / Express.js REST API клиенті.
/// Платформаға қарай базалық адресті автоматты анықтайды:
/// - Android эмулятор: `http://10.0.2.2:3000/api`
/// - Web / Windows / iOS / macOS / Linux: `http://localhost:3000/api`
/// Сервер өшірулі болса (offline), ешқандай қате лақтырмай қауіпсіз fallback жасайды.
/// Auth & Ban тексеру нәтижесі.
class AuthApiResult {
  const AuthApiResult({
    required this.success,
    this.isBanned = false,
    this.offline = false,
    this.statusCode = 0,
    this.message = '',
    this.user,
  });

  final bool success;
  final bool isBanned;
  final bool offline;
  final int statusCode;
  final String message;
  final Map<String, dynamic>? user;
}

class ApiService {
  static const Duration defaultTimeout = Duration(seconds: 3);

  /// Қолданушы бұғатталған кезде (403 USER_BANNED) бүкіл қосымшаға хабарлайтын күй.
  static final ValueNotifier<String?> bannedMessageNotifier =
      ValueNotifier<String?>(null);

  static String _activeUserEmail = '';
  static String _activeUserId = '';

  static void setSessionIdentity({String? email, String? id}) {
    _activeUserEmail = (email ?? '').trim().toLowerCase();
    _activeUserId = (id ?? '').trim();
  }

  /// Тесттер немесе арнайы сервер мекенжайы үшін уақытша override.
  @visibleForTesting
  static String? baseUrlOverride;

  /// Unit/widget тесттерде фондық желілік синхрондауды өшіруге арналған флаг.
  @visibleForTesting
  static bool disableNetworkSync = false;

  /// Ағымдағы платформа үшін REST API базалық URL-і.
  static String get baseUrl {
    final override = baseUrlOverride?.trim();
    if (override != null && override.isNotEmpty) {
      return override.replaceAll(RegExp(r'/+$'), '');
    }
    if (kIsWeb) {
      return 'http://localhost:3000/api';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://localhost:3000/api';
    }
    return 'http://localhost:3000/api';
  }

  static Map<String, String> get _jsonHeaders => {
        'Content-Type': 'application/json; charset=utf-8',
        'Accept': 'application/json',
        'Cache-Control': 'no-cache',
        if (_activeUserEmail.isNotEmpty) 'X-User-Email': _activeUserEmail,
        if (_activeUserId.isNotEmpty) 'X-User-Id': _activeUserId,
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
    if (disableNetworkSync || cleanId.isEmpty) return null;
    try {
      final uri = Uri.parse('$baseUrl/animes/${Uri.encodeComponent(cleanId)}');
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

  /// `GET /api/bookmarks` — offline болса `null` қайтарады (локалды деректі өшірмеу үшін).
  static Future<List<AnimeModel>?> fetchBookmarks() async {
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
    if (disableNetworkSync || anime.id.trim().isEmpty) return false;
    try {
      final uri = Uri.parse('$baseUrl/bookmarks');
      final payload = {
        'animeId': anime.id,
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
    if (disableNetworkSync || cleanId.isEmpty) return false;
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
    if (disableNetworkSync) return false;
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
    if (disableNetworkSync || anime.id.trim().isEmpty) return null;
    try {
      final uri = Uri.parse('$baseUrl/bookmarks/toggle');
      final payload = {
        'animeId': anime.id,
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

  /// `GET /api/history` — offline болса `null` қайтарады (локалды деректі сақтау үшін).
  static Future<List<WatchProgressItem>?> fetchHistory() async {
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
  static Future<bool> upsertHistory(WatchProgressItem item) async {
    if (disableNetworkSync || item.animeId.trim().isEmpty) return false;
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

  /// `POST /api/auth/register` — Email арқылы тіркелу (Ban тексеруімен).
  static Future<AuthApiResult> registerWithEmail({
    String? id,
    required String name,
    required String email,
    String? password,
    List<String> favoriteGenres = const [],
    String? avatarUrl,
    DateTime? registeredAt,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (disableNetworkSync || normalizedEmail.isEmpty) {
      return const AuthApiResult(success: true, offline: true);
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
      final cleanName =
          name.trim().isNotEmpty ? name.trim() : normalizedEmail.split('@').first;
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
              if (password != null && password.isNotEmpty) 'password': password,
              'favoriteGenres': genresToSend,
              if (cleanAvatar.isNotEmpty) 'avatarUrl': cleanAvatar,
              'registeredAt': timestamp,
            }),
          )
          .timeout(defaultTimeout);

      final decoded = _tryDecodeMap(res);
      if (res.statusCode == 403 || decoded?['isBanned'] == true) {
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
        final userMap = _extractMap(decoded);
        return AuthApiResult(
          success: true,
          statusCode: res.statusCode,
          user: userMap,
        );
      }

      return AuthApiResult(
        success: false,
        statusCode: res.statusCode,
        message: (decoded?['error'] ?? 'Тіркелу қатесі').toString(),
      );
    } catch (e) {
      debugPrint('[ApiService] registerWithEmail offline/error: $e');
      return const AuthApiResult(success: true, offline: true);
    }
  }

  /// `POST /api/auth/login` — Email & құпиясөзбен кіру (403 Ban тексеруімен).
  static Future<AuthApiResult> loginWithEmail({
    required String email,
    String? password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (disableNetworkSync || normalizedEmail.isEmpty) {
      return const AuthApiResult(success: true, offline: true);
    }

    try {
      final uri = Uri.parse('$baseUrl/auth/login');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'email': normalizedEmail,
              if (password != null && password.isNotEmpty) 'password': password,
            }),
          )
          .timeout(defaultTimeout);

      final decoded = _tryDecodeMap(res);
      if (res.statusCode == 403 || decoded?['isBanned'] == true) {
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
        final userMap = _extractMap(decoded);
        return AuthApiResult(
          success: true,
          statusCode: res.statusCode,
          user: userMap,
        );
      }

      return AuthApiResult(
        success: false,
        statusCode: res.statusCode,
        message: (decoded?['error'] ?? 'Кіру қатесі').toString(),
      );
    } catch (e) {
      debugPrint('[ApiService] loginWithEmail offline/error: $e');
      return const AuthApiResult(success: true, offline: true);
    }
  }

  /// `POST /api/auth/google` — Google арқылы кіру (email, аты, фото, Ban тексеру).
  static Future<AuthApiResult> loginWithGoogle({
    required String email,
    required String name,
    String? avatarUrl,
    List<String> favoriteGenres = const [],
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (disableNetworkSync || normalizedEmail.isEmpty) {
      return const AuthApiResult(success: true, offline: true);
    }

    try {
      final genresToSend = favoriteGenres.isNotEmpty
          ? favoriteGenres
          : await loadFavoriteGenres();
      final uri = Uri.parse('$baseUrl/auth/google');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'email': normalizedEmail,
              'name': name.trim().isNotEmpty
                  ? name.trim()
                  : normalizedEmail.split('@').first,
              if ((avatarUrl ?? '').trim().isNotEmpty)
                'avatarUrl': avatarUrl!.trim(),
              'favoriteGenres': genresToSend,
            }),
          )
          .timeout(defaultTimeout);

      final decoded = _tryDecodeMap(res);
      if (res.statusCode == 403 || decoded?['isBanned'] == true) {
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
        final userMap = _extractMap(decoded);
        return AuthApiResult(
          success: true,
          statusCode: res.statusCode,
          user: userMap,
        );
      }

      return AuthApiResult(
        success: false,
        statusCode: res.statusCode,
        message: (decoded?['error'] ?? 'Google Auth қатесі').toString(),
      );
    } catch (e) {
      debugPrint('[ApiService] loginWithGoogle offline/error: $e');
      return const AuthApiResult(success: true, offline: true);
    }
  }

  /// `GET /api/auth/status` — Бұғатталу күйін тексеру.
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
      if (res.statusCode == 403 || decoded?['isBanned'] == true) {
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
    } catch (e) {
      debugPrint('[ApiService] checkAuthStatus offline/error: $e');
    }
    return const AuthApiResult(success: true, offline: true);
  }

  /// `GET /api/animes/:id/episodes` — Бэкендтен барлық озвучкаларды (`dubs`) алу.
  static Future<Map<String, dynamic>?> fetchAggregatedEpisodeDubs({
    required String animeId,
    int episodeNumber = 1,
    String? title,
    String? englishTitle,
    String? romajiTitle,
    String? russianTitle,
  }) async {
    final cleanId = animeId.trim();
    if (disableNetworkSync || cleanId.isEmpty) return null;
    try {
      final query = <String, String>{
        'episode': '$episodeNumber',
        if ((title ?? '').trim().isNotEmpty) 'title': title!.trim(),
        if ((englishTitle ?? '').trim().isNotEmpty)
          'englishTitle': englishTitle!.trim(),
        if ((romajiTitle ?? '').trim().isNotEmpty)
          'romajiTitle': romajiTitle!.trim(),
        if ((russianTitle ?? '').trim().isNotEmpty)
          'russianTitle': russianTitle!.trim(),
      };
      final uri = Uri.parse(
        '$baseUrl/animes/${Uri.encodeComponent(cleanId)}/episodes',
      ).replace(queryParameters: query);
      final res = await http
          .get(uri, headers: _jsonHeaders)
          .timeout(const Duration(milliseconds: 3500));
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

  /// Артқы үйлесімділік (legacy callers) үшін `registerUser`.
  static Future<bool> registerUser({
    String? id,
    required String name,
    required String email,
    List<String> favoriteGenres = const [],
    String? avatarUrl,
    DateTime? registeredAt,
  }) async {
    final res = await registerWithEmail(
      id: id,
      name: name,
      email: email,
      favoriteGenres: favoriteGenres,
      avatarUrl: avatarUrl,
      registeredAt: registeredAt,
    );
    return res.success && !res.offline;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 8. TMDB + FANART.TV 4K ARTWORK, TRANSPARENT PNG LOGO & EPISODE STILLS
  // ─────────────────────────────────────────────────────────────────────────
  static final Map<String, AnimeArtworkData> _artworkCache = {};
  static final Map<String, Future<AnimeArtworkData?>> _artworkInFlight = {};

  static const String _fallbackTmdbKey = '0116d8857b2750b234ce67ebc2fd0c42';
  static const String _fallbackFanartKey = '3ea3847c9b4976b62e9e18eda9707b5a';

  static AnimeArtworkData? getCachedArtwork(String animeId, {String? title}) {
    final cleanId = animeId.trim();
    if (cleanId.isNotEmpty && _artworkCache.containsKey(cleanId)) {
      return _artworkCache[cleanId];
    }
    final cleanTitle = (title ?? '').trim().toLowerCase();
    if (cleanTitle.isNotEmpty && _artworkCache.containsKey(cleanTitle)) {
      return _artworkCache[cleanTitle];
    }
    return null;
  }

  /// `GET /api/animes/:id/artwork?title=...` — Бэкендтен (немесе резервтік TMDB + Fanart.tv API-ден)
  /// 4K `backdropUrl`, мөлдір PNG `logoUrl`, `posterUrl` (`w780`), `rating` және алғашқы 3 серияның
  /// HD кадрларын (`episodeStills`) алу.
  static Future<AnimeArtworkData?> fetchAnimeArtwork({
    required String animeId,
    String? title,
    String? englishTitle,
    String? romajiTitle,
    String? russianTitle,
    bool forceRefresh = false,
  }) async {
    final cleanId = animeId.trim();
    final primaryTitle = [
      englishTitle,
      romajiTitle,
      title,
      russianTitle,
    ]
        .where((s) => s != null && s.trim().isNotEmpty)
        .map((s) => s!.trim())
        .firstOrNull ??
        '';

    final cacheKey =
        cleanId.isNotEmpty ? cleanId : primaryTitle.toLowerCase();
    if (cacheKey.isEmpty) return null;

    if (!forceRefresh && _artworkCache.containsKey(cacheKey)) {
      return _artworkCache[cacheKey];
    }

    if (!forceRefresh && _artworkInFlight.containsKey(cacheKey)) {
      return _artworkInFlight[cacheKey];
    }

    final future = _resolveAnimeArtworkInternal(
      cleanId: cleanId,
      cacheKey: cacheKey,
      title: title,
      englishTitle: englishTitle,
      romajiTitle: romajiTitle,
      russianTitle: russianTitle,
      forceRefresh: forceRefresh,
    );
    _artworkInFlight[cacheKey] = future;
    try {
      final result = await future;
      if (result != null && result.hasAnyVisual) {
        _artworkCache[cacheKey] = result;
        if (cleanId.isNotEmpty) {
          _artworkCache[cleanId] = result;
        }
        if (primaryTitle.isNotEmpty) {
          _artworkCache[primaryTitle.toLowerCase()] = result;
        }
      }
      return result;
    } finally {
      _artworkInFlight.remove(cacheKey);
    }
  }

  static Future<AnimeArtworkData?> _resolveAnimeArtworkInternal({
    required String cleanId,
    required String cacheKey,
    String? title,
    String? englishTitle,
    String? romajiTitle,
    String? russianTitle,
    bool forceRefresh = false,
  }) async {
    // 1. Алдымен Node.js бэкендтегі GET /api/animes/:id/artwork маршрутын шақырамыз (db.json кэшімен)
    if (!disableNetworkSync) {
      try {
        final targetId = cleanId.isNotEmpty ? cleanId : '0';
        final query = <String, String>{
          if ((title ?? '').trim().isNotEmpty) 'title': title!.trim(),
          if ((englishTitle ?? '').trim().isNotEmpty)
            'englishTitle': englishTitle!.trim(),
          if ((romajiTitle ?? '').trim().isNotEmpty)
            'romajiTitle': romajiTitle!.trim(),
          if ((russianTitle ?? '').trim().isNotEmpty)
            'russianTitle': russianTitle!.trim(),
          if (forceRefresh) 'refresh': 'true',
        };
        final uri = Uri.parse(
          '$baseUrl/animes/${Uri.encodeComponent(targetId)}/artwork',
        ).replace(queryParameters: query.isEmpty ? null : query);

        final res = await http
            .get(uri, headers: _jsonHeaders)
            .timeout(const Duration(seconds: 6));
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
        debugPrint('[ApiService] Backend /artwork offline, using direct TMDB+Fanart fallback: $e');
      }
    }

    // 2. Егер локалды бэкенд өшіп тұрса, тікелей TMDB + Fanart.tv API арқылы дәл сол логикамен тартамыз
    if (disableNetworkSync) return null;
    try {
      return await _fetchDirectTmdbAndFanart(
        animeId: cleanId,
        rawTitles: [
          englishTitle,
          romajiTitle,
          title,
          russianTitle,
        ].whereType<String>().toList(),
      );
    } catch (e) {
      debugPrint('[ApiService] Direct TMDB+Fanart fallback error: $e');
      return null;
    }
  }

  static List<String> _buildArtworkSearchCandidates(List<String> rawTitles) {
    final seen = <String>{};
    final out = <String>[];
    void addCandidate(String s) {
      final clean = s.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.length < 2) return;
      final key = clean.toLowerCase();
      if (seen.add(key)) out.add(clean);
    }

    for (final raw in rawTitles) {
      if (raw.trim().isEmpty) continue;
      addCandidate(raw);
      final stripped = raw
          .replaceAll(
            RegExp(r'\b(?:season|part|cour)\s*\d+\b', caseSensitive: false),
            '',
          )
          .replaceAll(
            RegExp(r'\b\d+(?:st|nd|rd|th)\s+season\b', caseSensitive: false),
            '',
          )
          .replaceAll(RegExp(r'[:\-–—]\s*$'), '')
          .trim();
      if (stripped.isNotEmpty && stripped != raw) {
        addCandidate(stripped);
      }
      if (raw.contains(':')) {
        final prefix = raw.split(':').first.trim();
        if (prefix.length >= 3) addCandidate(prefix);
      }
    }
    return out;
  }

  static Future<AnimeArtworkData?> _fetchDirectTmdbAndFanart({
    required String animeId,
    required List<String> rawTitles,
  }) async {
    final candidates = _buildArtworkSearchCandidates(rawTitles);
    if (candidates.isEmpty) return null;

    Map<String, dynamic>? bestMatch;
    String mediaType = 'tv';

    for (final query in candidates) {
      final tvUri = Uri.parse(
        'https://api.themoviedb.org/3/search/tv'
        '?api_key=$_fallbackTmdbKey'
        '&query=${Uri.encodeQueryComponent(query)}'
        '&include_adult=false',
      );
      final tvRes = await http
          .get(tvUri)
          .timeout(const Duration(milliseconds: 3500));
      if (tvRes.statusCode == 200) {
        final body = jsonDecode(utf8.decode(tvRes.bodyBytes));
        final results = (body is Map && body['results'] is List)
            ? (body['results'] as List).whereType<Map>().toList()
            : const <Map>[];
        if (results.isNotEmpty) {
          // Prefer animation genre (16)
          final anim = results.firstWhere(
            (r) =>
                (r['genre_ids'] is List) &&
                (r['genre_ids'] as List).contains(16),
            orElse: () => results.first,
          );
          bestMatch = Map<String, dynamic>.from(anim);
          mediaType = 'tv';
          break;
        }
      }
    }

    if (bestMatch == null) return null;
    final int? tmdbId = (bestMatch['id'] is num)
        ? (bestMatch['id'] as num).toInt()
        : int.tryParse('${bestMatch['id']}');
    if (tmdbId == null) return null;

    final String tmdbBackdrop =
        (bestMatch['backdrop_path'] ?? '').toString().trim().isNotEmpty
            ? 'https://image.tmdb.org/t/p/original${bestMatch['backdrop_path']}'
            : '';
    final String tmdbPoster =
        (bestMatch['poster_path'] ?? '').toString().trim().isNotEmpty
            ? 'https://image.tmdb.org/t/p/w780${bestMatch['poster_path']}'
            : '';
    final double rating = (bestMatch['vote_average'] is num)
        ? double.parse(
            (bestMatch['vote_average'] as num).toDouble().toStringAsFixed(1),
          )
        : 0.0;

    final extFuture = http
        .get(
          Uri.parse(
            'https://api.themoviedb.org/3/$mediaType/$tmdbId/external_ids?api_key=$_fallbackTmdbKey',
          ),
        )
        .timeout(const Duration(milliseconds: 3500));
    final imgFuture = http
        .get(
          Uri.parse(
            'https://api.themoviedb.org/3/$mediaType/$tmdbId/images?api_key=$_fallbackTmdbKey&include_image_language=en,ja,ru,null',
          ),
        )
        .timeout(const Duration(milliseconds: 3500));
    final seasonFuture = http
        .get(
          Uri.parse(
            'https://api.themoviedb.org/3/tv/$tmdbId/season/1?api_key=$_fallbackTmdbKey',
          ),
        )
        .timeout(const Duration(milliseconds: 3500));

    int? tvdbId;
    Map<String, dynamic>? imgData;
    Map<String, dynamic>? seasonData;

    try {
      final extRes = await extFuture;
      if (extRes.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(extRes.bodyBytes));
        if (decoded is Map && decoded['tvdb_id'] != null) {
          tvdbId = (decoded['tvdb_id'] is num)
              ? (decoded['tvdb_id'] as num).toInt()
              : int.tryParse('${decoded['tvdb_id']}');
        }
      }
    } catch (_) {}

    try {
      final imgRes = await imgFuture;
      if (imgRes.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(imgRes.bodyBytes));
        if (decoded is Map) imgData = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}

    try {
      final seasonRes = await seasonFuture;
      if (seasonRes.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(seasonRes.bodyBytes));
        if (decoded is Map) seasonData = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}

    String fanartLogo = '';
    String fanartBackdrop = '';
    if (tvdbId != null && tvdbId > 0) {
      try {
        final fanartRes = await http
            .get(
              Uri.parse(
                'https://webservice.fanart.tv/v3/tv/$tvdbId?api_key=$_fallbackFanartKey',
              ),
            )
            .timeout(const Duration(milliseconds: 3500));
        if (fanartRes.statusCode == 200) {
          final fanartJson = jsonDecode(utf8.decode(fanartRes.bodyBytes));
          if (fanartJson is Map) {
            final logos = <Map>[
              if (fanartJson['hdtvlogo'] is List)
                ...(fanartJson['hdtvlogo'] as List).whereType<Map>(),
              if (fanartJson['clearlogo'] is List)
                ...(fanartJson['clearlogo'] as List).whereType<Map>(),
            ];
            if (logos.isNotEmpty) {
              logos.sort((a, b) {
                int langScore(String? l) {
                  final s = (l ?? '').toLowerCase();
                  if (s == 'en') return 3;
                  if (s == 'ja' || s == 'jp') return 2;
                  return 1;
                }

                final diff =
                    langScore(b['lang']?.toString()) -
                    langScore(a['lang']?.toString());
                if (diff != 0) return diff;
                final likesA = int.tryParse('${a['likes'] ?? 0}') ?? 0;
                final likesB = int.tryParse('${b['likes'] ?? 0}') ?? 0;
                return likesB.compareTo(likesA);
              });
              fanartLogo = (logos.first['url'] ?? '').toString().trim();
            }

            if (fanartJson['showbackground'] is List) {
              final bgs = (fanartJson['showbackground'] as List)
                  .whereType<Map>()
                  .toList();
              if (bgs.isNotEmpty) {
                fanartBackdrop = (bgs.first['url'] ?? '').toString().trim();
              }
            }
          }
        }
      } catch (_) {}
    }

    String tmdbLogo = '';
    if (imgData != null && imgData['logos'] is List) {
      final logos = (imgData['logos'] as List)
          .whereType<Map>()
          .where(
            (l) =>
                (l['file_path'] ?? '').toString().isNotEmpty &&
                !(l['file_path'] ?? '').toString().toLowerCase().endsWith('.svg'),
          )
          .toList();
      if (logos.isNotEmpty) {
        tmdbLogo =
            'https://image.tmdb.org/t/p/original${logos.first['file_path']}';
      }
    }

    final List<AnimeEpisodeStill> stillItems = [];
    if (seasonData != null && seasonData['episodes'] is List) {
      final eps = (seasonData['episodes'] as List).whereType<Map>();
      for (final ep in eps) {
        final sp = (ep['still_path'] ?? '').toString().trim();
        if (sp.isEmpty) continue;
        final epNum = (ep['episode_number'] is num)
            ? (ep['episode_number'] as num).toInt()
            : (stillItems.length + 1);
        final epTitle = (ep['name'] ?? 'Episode $epNum').toString().trim();
        final epVote = (ep['vote_average'] is num)
            ? (ep['vote_average'] as num).toDouble()
            : rating;
        stillItems.add(
          AnimeEpisodeStill(
            episodeNumber: epNum,
            title: epTitle,
            stillUrl: 'https://image.tmdb.org/t/p/w1280$sp',
            voteAverage: epVote,
          ),
        );
        if (stillItems.length >= 3) break;
      }
    }

    return AnimeArtworkData(
      animeId: animeId,
      tmdbId: tmdbId,
      tvdbId: tvdbId,
      logoUrl: fanartLogo.isNotEmpty ? fanartLogo : tmdbLogo,
      backdropUrl: fanartBackdrop.isNotEmpty ? fanartBackdrop : tmdbBackdrop,
      posterUrl: tmdbPoster,
      rating: rating,
      episodeStills: stillItems.map((e) => e.stillUrl).toList(),
      episodeStillItems: stillItems,
    );
  }
}

/// Серияның HD кадры (TMDB `/tv/{tmdb_id}/season/1` still_path)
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
        ? 'https://image.tmdb.org/t/p/w1280$rawUrl'
        : rawUrl;
    return AnimeEpisodeStill(
      episodeNumber: epNum,
      title: (json['title'] ?? json['name'] ?? 'Episode $epNum')
          .toString()
          .trim(),
      stillUrl: resolvedUrl,
      overview: (json['overview'] ?? '').toString().trim(),
      voteAverage: (json['voteAverage'] is num)
          ? (json['voteAverage'] as num).toDouble()
          : (double.tryParse('${json['voteAverage'] ?? json['vote_average'] ?? 0}') ??
              0.0),
    );
  }
}

/// `/api/animes/:id/artwork` қайтаратын 4K арт-деректер моделі
class AnimeArtworkData {
  final String animeId;
  final int? tmdbId;
  final int? tvdbId;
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
    this.logoUrl = '',
    this.backdropUrl = '',
    this.posterUrl = '',
    this.rating = 0.0,
    this.episodeStills = const [],
    this.episodeStillItems = const [],
  });

  bool get hasAnyVisual =>
      backdropUrl.trim().isNotEmpty ||
      logoUrl.trim().isNotEmpty ||
      posterUrl.trim().isNotEmpty ||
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
          if (parsed.stillUrl.isNotEmpty) {
            items.add(parsed);
          }
        }
        idx++;
      }
    }

    if (json['episodeStills'] is List) {
      int idx = 1;
      for (final raw in json['episodeStills'] as List) {
        if (raw is String && raw.trim().isNotEmpty) {
          final url = raw.trim().startsWith('/')
              ? 'https://image.tmdb.org/t/p/w1280${raw.trim()}'
              : raw.trim();
          stills.add(url);
          if (items.length < stills.length) {
            items.add(
              AnimeEpisodeStill(
                episodeNumber: idx,
                title: 'Episode $idx',
                stillUrl: url,
              ),
            );
          }
        } else if (raw is Map) {
          final parsed = AnimeEpisodeStill.fromJson(
            Map<String, dynamic>.from(raw),
            fallbackEpisodeNumber: idx,
          );
          if (parsed.stillUrl.isNotEmpty) {
            stills.add(parsed.stillUrl);
            if (!items.any((e) => e.stillUrl == parsed.stillUrl)) {
              items.add(parsed);
            }
          }
        }
        idx++;
      }
    }

    if (stills.isEmpty && items.isNotEmpty) {
      stills.addAll(items.map((e) => e.stillUrl));
    }

    return AnimeArtworkData(
      animeId: (json['animeId'] ?? fallbackId).toString().trim(),
      tmdbId: (json['tmdbId'] is num)
          ? (json['tmdbId'] as num).toInt()
          : int.tryParse('${json['tmdbId'] ?? ''}'),
      tvdbId: (json['tvdbId'] is num)
          ? (json['tvdbId'] as num).toInt()
          : int.tryParse('${json['tvdbId'] ?? ''}'),
      logoUrl: (json['logoUrl'] ?? '').toString().trim(),
      backdropUrl: (json['backdropUrl'] ?? '').toString().trim(),
      posterUrl: (json['posterUrl'] ?? '').toString().trim(),
      rating: (json['rating'] is num)
          ? (json['rating'] as num).toDouble()
          : (double.tryParse('${json['rating'] ?? 0}') ?? 0.0),
      episodeStills: stills,
      episodeStillItems: items,
    );
  }
}
