import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../core/localization/locale_provider.dart';

/// TMDB `ru-RU` тілінен алынған орысша атауларды жергілікті кэште сақтау класы.
class RussianTitleCache {
  static const String _prefKey = 'russian_titles_cache_v1';
  static final Map<int, String> _memoryCache = {};
  static bool _isLoaded = false;
  static final ValueNotifier<int> changeNotifier = ValueNotifier<int>(0);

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

  static String? get(int id) => _memoryCache[id];

  static void put(int id, String titleRu) {
    if (titleRu.trim().isEmpty) return;
    _memoryCache[id] = titleRu.trim();
    changeNotifier.value++;
    _persistCache();
  }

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

  static void requestLazyFetch(int id) {
    // TMDB ru-RU атаулары каталогпен бірге бірден келеді — сыртқы API шақыру қажет емес.
  }

  static Future<Map<int, String>> fetchBatch(List<int> ids) async {
    return const {};
  }
}
