import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/localization/locale_provider.dart';

/// Shikimori-ден алынған орысша атауларды (titleRu) idMal бойынша сақтайтын
/// және жаппай (batch) ленивый түрде жүктейтін тұрақты кэш.
class RussianTitleCache {
  static const String _prefKey = 'russian_titles_cache_v1';
  static final Map<int, String> _memoryCache = {};
  static final Set<int> _pendingIds = {};
  static final Set<int> _failedIds = {};
  static bool _isLoaded = false;
  static final ValueNotifier<int> changeNotifier = ValueNotifier<int>(0);

  static Timer? _batchTimer;
  static final Set<int> _queuedForBatch = {};
  static DateTime _lastRequestTime = DateTime.fromMillisecondsSinceEpoch(0);

  /// SharedPreferences-тен кэштелген орысша атауларды жүктеу
  static Future<void> init() async {
    if (_isLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          decoded.forEach((key, value) {
            final id = int.tryParse(key);
            if (id != null && value is String && value.isNotEmpty) {
              _memoryCache[id] = value;
            }
          });
        }
      }
      _isLoaded = true;
    } catch (e) {
      debugPrint('[RussianTitleCache] init error: $e');
    }
  }

  /// Кэштен idMal бойынша алу
  static String? get(int idMal) {
    return _memoryCache[idMal];
  }

  /// Кэшке қолмен қою (мысалы, іздеу кезінде Shikimori нәтижесінен)
  static void put(int idMal, String titleRu) {
    if (titleRu.trim().isEmpty) return;
    _memoryCache[idMal] = titleRu.trim();
    changeNotifier.value++;
    _persistCache();
  }

  /// Кэшке жаппай сақтау
  static void putAll(Map<int, String> map) {
    if (map.isEmpty) return;
    _memoryCache.addAll(map);
    changeNotifier.value++;
    _persistCache();
  }

  static Future<void> _persistCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stringKeyed = <String, String>{};
      _memoryCache.forEach((k, v) {
        stringKeyed[k.toString()] = v;
      });
      await prefs.setString(_prefKey, jsonEncode(stringKeyed));
    } catch (_) {}
  }

  /// Көрінетін карточкалар үшін орысша атауларды ленивый батчпен жүктеуді сұрау.
  /// Рендерингті ЕШҚАШАН бұғаттамайды.
  static void requestLazyFetch(int idMal) {
    if (_memoryCache.containsKey(idMal) ||
        _pendingIds.contains(idMal) ||
        _failedIds.contains(idMal)) {
      return;
    }
    _queuedForBatch.add(idMal);
    _batchTimer?.cancel();
    _batchTimer = Timer(const Duration(milliseconds: 200), () {
      _flushQueuedBatch();
    });
  }

  static Future<void> _flushQueuedBatch() async {
    if (_queuedForBatch.isEmpty) return;
    final toFetch = _queuedForBatch.take(50).toList();
    _queuedForBatch.removeAll(toFetch);
    await fetchBatch(toFetch);
    if (_queuedForBatch.isNotEmpty) {
      _flushQueuedBatch();
    }
  }

  /// Shikimori API-ден ids= параметрі арқылы батчпен алу (макс 50, rate limit 250ms, 10s timeout)
  static Future<Map<int, String>> fetchBatch(List<int> idMals) async {
    final uncached = idMals
        .where((id) =>
            !_memoryCache.containsKey(id) &&
            !_pendingIds.contains(id) &&
            !_failedIds.contains(id))
        .toList();
    if (uncached.isEmpty) return const {};

    _pendingIds.addAll(uncached);
    final resultMap = <int, String>{};

    for (int i = 0; i < uncached.length; i += 50) {
      final chunk = uncached.skip(i).take(50).toList();
      final url = Uri.parse(
        'https://shikimori.io/api/animes?ids=${chunk.join(',')}&limit=50',
      );

      // Shikimori rate limit: кемінде 250 мс аралық сақтау
      final now = DateTime.now();
      final diff = now.difference(_lastRequestTime);
      if (diff.inMilliseconds < 250) {
        await Future.delayed(
          Duration(milliseconds: 250 - diff.inMilliseconds),
        );
      }
      _lastRequestTime = DateTime.now();

      try {
        final response = await http.get(
          url,
          headers: {'User-Agent': 'ArigatoPlay/1.0'},
        ).timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map<String, dynamic>) {
                final id = item['id'] is int
                    ? item['id'] as int
                    : int.tryParse(item['id']?.toString() ?? '');
                final ru = item['russian']?.toString().trim();
                if (id != null && ru != null && ru.isNotEmpty) {
                  resultMap[id] = ru;
                }
              }
            }
          }
        } else if (response.statusCode == 429) {
          await Future.delayed(const Duration(seconds: 1));
        } else {
          _failedIds.addAll(chunk);
        }
      } catch (e) {
        debugPrint('[RussianTitleCache] fetchBatch error: $e');
        _failedIds.addAll(chunk);
      } finally {
        _pendingIds.removeAll(chunk);
      }
    }

    if (resultMap.isNotEmpty) {
      putAll(resultMap);
    }

    return resultMap;
  }
}
