import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:arigato/core/localization/locale_provider.dart';
import 'package:arigato/data/api_service.dart';
import 'package:arigato/data/bookmark_state.dart';
import 'package:arigato/data/watch_history_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ApiService.baseUrlOverride = null;
    ApiService.disableNetworkSync = false;
    BookmarkManager.clearAll(syncRemote: false);
    await watchHistoryState.clearHistory(syncRemote: false);
  });

  tearDown(() async {
    ApiService.baseUrlOverride = null;
    ApiService.disableNetworkSync = false;
    debugDefaultTargetPlatformOverride = null;
    BookmarkManager.clearAll(syncRemote: false);
    await watchHistoryState.clearHistory(syncRemote: false);
  });

  group('1. ApiService Platform URL Detection', () {
    test('Uses 10.0.2.2:3000/api on Android and localhost:3000/api on Windows/iOS', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(ApiService.baseUrl, 'http://10.0.2.2:3000/api');

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(ApiService.baseUrl, 'http://localhost:3000/api');

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(ApiService.baseUrl, 'http://localhost:3000/api');

      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('2. Offline Resilience (Server Down)', () {
    test('BookmarkManager & WatchHistoryState work seamlessly with SharedPreferences when server is offline', () async {
      ApiService.baseUrlOverride = 'http://127.0.0.1:1/api';

      const anime = AnimeModel(
        id: '16498',
        title: 'Attack on Titan',
        englishTitle: 'Attack on Titan',
        posterUrl: 'https://example.com/aot.jpg',
        computedEpisodes: 25,
      );

      // Add bookmark while offline -> must succeed locally and persist in SharedPreferences
      BookmarkManager.save(anime);
      expect(BookmarkManager.isSaved('16498'), isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      savedAnimeNotifier.value = const [];
      await BookmarkManager.loadBookmarks();
      expect(BookmarkManager.isSaved('16498'), isTrue);

      // Save watch progress while offline -> must succeed locally and persist
      await watchHistoryState.saveProgress(
        animeId: '16498',
        title: anime.title,
        posterUrl: anime.posterUrl,
        anime: anime,
        episodeNumber: 3,
        positionSeconds: 900,
        durationSeconds: 1000,
        selectedVoiceover: 'anilibria_ru',
        selectedLanguage: 'ru',
      );
      expect(watchHistoryState.getProgress('16498')?.episodeNumber, 3);
      expect(watchHistoryState.isEpisodeWatched('16498', 3), isTrue);

      final reloadedHistory = WatchHistoryState();
      await reloadedHistory.loadHistory();
      expect(reloadedHistory.getProgress('16498')?.positionSeconds, 900);

      // Direct ApiService fetches gracefully return empty/null when offline
      expect(await ApiService.fetchAnimes(), isEmpty);
      expect(await ApiService.fetchAnimeById('16498'), isNull);
      expect(await ApiService.fetchBookmarks(), isNull);
      expect(await ApiService.fetchHistory(), isNull);
    });
  });

  group('3. Live REST Sync Integration (Mock Express-compatible HttpServer)', () {
    test('Syncs bookmarks, watch history, and anime catalog CRUD cleanly with server', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final List<Map<String, dynamic>> serverBookmarks = [];
      final List<Map<String, dynamic>> serverHistory = [];
      final List<Map<String, dynamic>> serverAnimes = [
        {
          'id': '113415',
          'title': 'Jujutsu Kaisen',
          'genres': ['Action', 'Drama'],
          'episodes': 24,
        }
      ];

      final sub = server.listen((HttpRequest req) async {
        final path = req.uri.path;
        final method = req.method;
        String bodyStr = '';
        if (method == 'POST' || method == 'PUT') {
          bodyStr = await utf8.decoder.bind(req).join();
        }
        final Map<String, dynamic> body =
            bodyStr.isNotEmpty ? Map<String, dynamic>.from(jsonDecode(bodyStr)) : {};

        req.response.headers.contentType = ContentType.json;

        if (method == 'GET' && path == '/api/animes') {
          final genre = (req.uri.queryParameters['genre'] ?? '').toLowerCase();
          final search = (req.uri.queryParameters['search'] ?? '').toLowerCase();
          final filtered = serverAnimes.where((a) {
            if (genre.isNotEmpty &&
                !(a['genres'] as List)
                    .any((g) => g.toString().toLowerCase() == genre)) {
              return false;
            }
            if (search.isNotEmpty &&
                !a['title'].toString().toLowerCase().contains(search)) {
              return false;
            }
            return true;
          }).toList();
          req.response.write(jsonEncode({'success': true, 'data': filtered}));
        } else if (method == 'GET' && path.startsWith('/api/animes/')) {
          final id = path.split('/').last;
          final match = serverAnimes.where((a) => a['id'] == id).toList();
          if (match.isEmpty) {
            req.response.statusCode = 404;
            req.response.write(jsonEncode({'success': false}));
          } else {
            req.response.write(jsonEncode({'success': true, 'data': match.first}));
          }
        } else if (method == 'POST' && path == '/api/animes') {
          serverAnimes.add(body);
          req.response.statusCode = 201;
          req.response.write(jsonEncode({'success': true, 'data': body}));
        } else if (method == 'GET' && path == '/api/bookmarks') {
          req.response.write(jsonEncode({'success': true, 'data': serverBookmarks}));
        } else if (method == 'POST' && path == '/api/bookmarks') {
          serverBookmarks.removeWhere((b) => b['animeId'] == body['animeId']);
          serverBookmarks.add(body);
          req.response.statusCode = 201;
          req.response.write(jsonEncode({'success': true, 'data': body}));
        } else if (method == 'DELETE' && path.startsWith('/api/bookmarks/')) {
          final id = path.split('/').last;
          serverBookmarks.removeWhere((b) => b['animeId'] == id);
          req.response.write(jsonEncode({'success': true}));
        } else if (method == 'GET' && path == '/api/history') {
          req.response.write(jsonEncode({'success': true, 'data': serverHistory}));
        } else if (method == 'PUT' && path == '/api/history') {
          serverHistory.removeWhere((h) => h['animeId'] == body['animeId']);
          serverHistory.add(body);
          req.response.write(jsonEncode({'success': true, 'data': body}));
        } else {
          req.response.statusCode = 404;
          req.response.write(jsonEncode({'success': false}));
        }
        await req.response.close();
      });

      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        ApiService.baseUrlOverride = 'http://127.0.0.1:${server.port}/api';

        // 1. Anime catalog CRUD
        final queried = await ApiService.fetchAnimes(genre: 'Action', search: 'jujutsu');
        expect(queried.length, 1);
        expect(queried.first.id, '113415');

        final single = await ApiService.fetchAnimeById('113415');
        expect(single?.title, 'Jujutsu Kaisen');

        final created = await ApiService.createAnime(
          const AnimeModel(id: '555', title: 'Chainsaw Man', genres: ['Action']),
        );
        expect(created?.id, '555');
        expect(serverAnimes.length, 2);

        // 2. Bookmarks sync via BookmarkManager
        const aot = AnimeModel(
          id: '16498',
          title: 'Attack on Titan',
          posterUrl: 'https://example.com/aot.jpg',
        );
        BookmarkManager.save(aot);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(serverBookmarks.length, 1);
        expect(serverBookmarks.first['animeId'], '16498');

        BookmarkManager.remove('16498');
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(serverBookmarks, isEmpty);

        // 3. History sync via WatchHistoryState
        await watchHistoryState.saveProgress(
          animeId: '113415',
          title: 'Jujutsu Kaisen',
          episodeNumber: 4,
          positionSeconds: 510,
          durationSeconds: 1400,
          selectedVoiceover: 'animevost_ru',
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(serverHistory.length, 1);
        expect(serverHistory.first['animeId'], '113415');
        expect(serverHistory.first['episode'], 4);
        expect(serverHistory.first['positionSeconds'], 510);
        expect(serverHistory.first['voiceover'], 'animevost_ru');

        // Load history into fresh WatchHistoryState from server
        SharedPreferences.setMockInitialValues({});
        final freshHistory = WatchHistoryState();
        await freshHistory.loadHistory();
        expect(freshHistory.getProgress('113415')?.episodeNumber, 4);
        expect(freshHistory.getProgress('113415')?.positionSeconds, 510);
      } finally {
        HttpOverrides.global = previousOverrides;
        await sub.cancel();
        await server.close(force: true);
      }
    });

    test('ApiService.registerUser & fetchUsers persist users and deduplicate email cleanly', () async {
      final List<Map<String, dynamic>> serverUsers = [];

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((HttpRequest req) async {
        final rawBody = await utf8.decoder.bind(req).join();
        final dynamic body = rawBody.trim().isNotEmpty ? jsonDecode(rawBody) : {};

        req.response.headers.contentType = ContentType.json;
        if (req.method == 'GET' && req.uri.path == '/api/users') {
          req.response.write(jsonEncode({
            'success': true,
            'count': serverUsers.length,
            'data': serverUsers,
          }));
        } else if (req.method == 'POST' && req.uri.path == '/api/users/register') {
          final email = (body['email'] ?? '').toString().trim().toLowerCase();
          expect(body.containsKey('password'), isFalse);
          final idx = serverUsers.indexWhere((u) => u['email'] == email);
          final record = {
            'id': body['id'],
            'name': body['name'],
            'email': email,
            'favoriteGenres': body['favoriteGenres'] ?? const [],
            'registeredAt': body['registeredAt'],
          };
          if (idx >= 0) {
            serverUsers[idx] = record;
            req.response.statusCode = 200;
            req.response.write(jsonEncode({'success': true, 'updated': true, 'data': record}));
          } else {
            serverUsers.insert(0, record);
            req.response.statusCode = 201;
            req.response.write(jsonEncode({'success': true, 'updated': false, 'data': record}));
          }
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        ApiService.baseUrlOverride = 'http://127.0.0.1:${server.port}/api';

        await ApiService.saveFavoriteGenres(['Action', 'Fantasy']);
        expect(await ApiService.loadFavoriteGenres(), ['Action', 'Fantasy']);

        final ok1 = await ApiService.registerUser(
          id: 'u-1',
          name: 'Ayan',
          email: 'Ayan@Example.com',
        );
        expect(ok1, isTrue);

        final ok2 = await ApiService.registerUser(
          id: 'u-1',
          name: 'Ayan Updated',
          email: 'ayan@example.com',
          favoriteGenres: const ['Action', 'Drama'],
        );
        expect(ok2, isTrue);

        final users = await ApiService.fetchUsers();
        expect(users.length, 1);
        expect(users.first['name'], 'Ayan Updated');
        expect(users.first['email'], 'ayan@example.com');
        expect(users.first['favoriteGenres'], ['Action', 'Drama']);

        // Offline fallback check
        ApiService.baseUrlOverride = 'http://127.0.0.1:1/api';
        final offlineOk = await ApiService.registerUser(
          name: 'Offline User',
          email: 'offline@example.com',
        );
        expect(offlineOk, isFalse);
        expect(await ApiService.fetchUsers(), isEmpty);
      } finally {
        HttpOverrides.global = previousOverrides;
        await sub.cancel();
        await server.close(force: true);
      }
    });
  });
}

