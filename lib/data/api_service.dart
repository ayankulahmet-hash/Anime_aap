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

  /// Тек оң бүтін сан түріндегі `anilistId` жарамды кілт болып есептеледі.
  static final RegExp _anilistIdPattern = RegExp(r'^[1-9]\d*$');

  static bool isValidAnilistId(String? id) {
    final clean = (id ?? '').trim();
    return _anilistIdPattern.hasMatch(clean);
  }

  /// Желілік синхрондаудың өшірілгенін тексеруге арналған қауіпсіз геттер.
  static bool get isNetworkSyncDisabled => disableNetworkSync;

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
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return null;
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
    final cleanId = anime.id.trim();
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return false;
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
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return false;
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
    final cleanId = anime.id.trim();
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return null;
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
          : ((rawType == 'dreamcast' || rawType == 'sovetromantica')
              ? 'dreamcast'
              : (rawType == 'dub' ? 'dub' : 'sub'));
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

  /// `POST /api/report-mapping` — Қате видео сәйкестігі туралы шағым жіберу.
  static Future<bool> reportWrongMapping({
    required String anilistId,
    required int episode,
    required String voiceover,
  }) async {
    final cleanId = anilistId.trim();
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return false;
    try {
      final uri = Uri.parse('$baseUrl/report-mapping');
      final res = await http
          .post(
            uri,
            headers: _jsonHeaders,
            body: jsonEncode({
              'anilistId': cleanId,
              'episode': episode < 1 ? 1 : episode,
              'voiceover':
                  voiceover.trim().isNotEmpty ? voiceover.trim() : 'AniLibria',
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (_checkBannedResponse(res)) return false;
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[ApiService] reportWrongMapping offline/error: $e');
      return false;
    }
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
    return s.contains('fanart.tv/');
  }

  /// Вебте (`kIsWeb`) Fanart.tv мөлдір PNG логотиптері CORS-пен бұғатталмас үшін `/api/image-proxy` арқылы өткізеді.
  /// TMDB резерв логотиптері тікелей қайтарылады.
  static String webSafeLogoUrl(String? rawUrl) {
    final trimmed = (rawUrl ?? '').trim();
    if (trimmed.isEmpty) return '';
    if (!kIsWeb) return trimmed;
    if (trimmed.contains('/api/image-proxy') || trimmed.contains('/api/proxy')) {
      return trimmed;
    }
    if (isFanartImageUrl(trimmed)) {
      return '$baseUrl/image-proxy?url=${Uri.encodeComponent(trimmed)}';
    }
    return trimmed;
  }

  static AnimeArtworkData? getCachedArtwork(
    String animeId, {
    String? title,
    int seasonNumber = 1,
  }) {
    final cleanId = animeId.trim();
    if (!isValidAnilistId(cleanId)) return null;
    final cached = _artworkCache[cleanId];
    if (cached != null && cached.hasAnyVisual) {
      return cached;
    }
    return null;
  }

  /// `GET /api/animes/:id/artwork` — `anilistId` бойынша TMDB 4K фон/постер,
  /// ТЕК Fanart.tv мөлдір PNG логотипі және TMDB серия кадрларын (`w780`) алу.
  static Future<AnimeArtworkData?> fetchAnimeArtwork({
    required String animeId,
    String? title,
    String? englishTitle,
    String? romajiTitle,
    String? russianTitle,
    int seasonNumber = 1,
    bool forceRefresh = false,
  }) async {
    final cleanId = animeId.trim();
    if (!isValidAnilistId(cleanId)) return null;

    if (!forceRefresh && _artworkCache.containsKey(cleanId)) {
      final cached = _artworkCache[cleanId]!;
      if ((cached.hasTmdbBackdrop || cached.hasTmdbPoster) &&
          (cached.episodeStills.isNotEmpty || cached.logoUrl.isNotEmpty)) {
        return cached;
      }
    }

    final inflightKey = 'full:$cleanId';
    if (!forceRefresh && _artworkInFlight.containsKey(inflightKey)) {
      return _artworkInFlight[inflightKey];
    }

    final future = _resolveAnimeArtworkInternal(
      cleanId: cleanId,
      title: title,
      englishTitle: englishTitle,
      romajiTitle: romajiTitle,
      forceRefresh: forceRefresh,
    );
    _artworkInFlight[inflightKey] = future;
    try {
      final result = await future;
      if (result != null && result.hasAnyVisual) {
        _artworkCache[cleanId] = result;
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
    String? title,
    String? englishTitle,
    String? romajiTitle,
    bool forceRefresh = false,
  }) async {
    if (disableNetworkSync || !isValidAnilistId(cleanId)) return null;
    try {
      final query = <String, String>{
        if (forceRefresh) 'refresh': 'true',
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
      debugPrint('[ApiService] Backend /artwork offline: $e');
    }
    return null;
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
        ? 'https://image.tmdb.org/t/p/w780$rawUrl'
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

  bool get hasTmdbBackdrop => ApiService.isTmdbImageUrl(backdropUrl);

  bool get hasTmdbPoster => ApiService.isTmdbImageUrl(posterUrl);

  bool get hasConfirmedTmdbBackdrop => hasTmdbBackdrop;

  bool get hasStrictTmdbPosterAndBackdrop => hasTmdbBackdrop && hasTmdbPoster;

  bool get hasAnyVisual =>
      hasTmdbBackdrop ||
      hasTmdbPoster ||
      logoUrl.trim().isNotEmpty ||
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
          if (ApiService.isTmdbImageUrl(parsed.stillUrl)) {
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
              ? 'https://image.tmdb.org/t/p/w780${raw.trim()}'
              : raw.trim();
          if (ApiService.isTmdbImageUrl(url)) {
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
          }
        } else if (raw is Map) {
          final parsed = AnimeEpisodeStill.fromJson(
            Map<String, dynamic>.from(raw),
            fallbackEpisodeNumber: idx,
          );
          if (ApiService.isTmdbImageUrl(parsed.stillUrl)) {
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
            backdropUrl: ApiService.isTmdbImageUrl(sBg) ? sBg : '',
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
            .where((u) => ApiService.isTmdbImageUrl(u))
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
        ApiService.isTmdbImageUrl(rawBackdrop) ||
        ApiService.isTmdbImageUrl(rawPoster);
    final String rawLogo = (json['logoUrl'] ?? '').toString().trim();

    return AnimeArtworkData(
      animeId: resolvedAnimeId,
      tmdbId: (json['tmdbId'] is num)
          ? (json['tmdbId'] as num).toInt()
          : int.tryParse('${json['tmdbId'] ?? ''}'),
      tvdbId: (json['tvdbId'] is num)
          ? (json['tvdbId'] as num).toInt()
          : int.tryParse('${json['tvdbId'] ?? ''}'),
      seasonNumber: parsedSeasonNum < 0 ? 1 : parsedSeasonNum,
      seasonName: (json['seasonName'] ?? '').toString().trim(),
      seasonOverview: (json['seasonOverview'] ?? '').toString().trim(),
      episodeCount: parsedEpCount,
      seasons: parsedSeasons,
      backdrops: parsedBackdrops,
      tmdbConfirmed: confirmed,
      logoUrl: rawLogo,
      backdropUrl: ApiService.isTmdbImageUrl(rawBackdrop) ? rawBackdrop : '',
      posterUrl: ApiService.isTmdbImageUrl(rawPoster) ? rawPoster : '',
      rating: (json['rating'] is num)
          ? (json['rating'] as num).toDouble()
          : (double.tryParse('${json['rating'] ?? 0}') ?? 0.0),
      episodeStills: stills,
      episodeStillItems: items,
    );
  }
}
