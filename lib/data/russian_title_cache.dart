import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../core/localization/locale_provider.dart';
import 'api_service.dart';

/// TMDB `ru-RU` атаулары және UI көрсетіліміне арналған жедел жадтағы (RAM)
/// аударма кэші (`kk` / `ru`). Дерекқорға (PostgreSQL / `user_library`) ЕШҚАШАН жазылмайды.
class RussianTitleCache {
  static const String _prefKey = 'russian_titles_cache_v1';
  static const int _maxDisplayEntries = 600;

  static final Map<int, String> _memoryCache = {};
  static final Map<String, String> _displayCache = {};
  static final Set<String> _inFlightDisplayKeys = {};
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

  static String _displayKey(String lang, String key) =>
      '${lang.trim().toLowerCase()}:${key.trim()}';

  /// RAM кэштен локализацияланған UI мәтінін оқу (`kk` немесе `ru`).
  static String? getDisplay(String lang, String key) {
    final val = _displayCache[_displayKey(lang, key)];
    return (val != null && val.trim().isNotEmpty) ? val : null;
  }

  /// RAM кэшке бірнеше аударылған UI мәтінін салу (тек жедел жадта).
  static void putDisplayBatch(String lang, Map<String, String> values) {
    if (values.isEmpty) return;
    bool changed = false;
    values.forEach((k, v) {
      final cleanVal = v.trim();
      if (cleanVal.isEmpty) return;
      final fullKey = _displayKey(lang, k);
      if (_displayCache[fullKey] != cleanVal) {
        if (_displayCache.length >= _maxDisplayEntries) {
          _displayCache.remove(_displayCache.keys.first);
        }
        _displayCache[fullKey] = cleanVal;
        changed = true;
      }
    });
    if (changed) {
      changeNotifier.value++;
    }
  }

  /// Тек экранда көрініп тұрған элементтерді артқы планда `POST /api/translate/display`
  /// арқылы аударып, RAM кэшке толтырады (макс 25 элемент/сұраныс).
  static void requestLazyTranslate({
    required String targetLang,
    required List<Map<String, String>> items,
  }) {
    final safeLang = targetLang.trim().toLowerCase();
    if ((safeLang != 'kk' && safeLang != 'ru') || items.isEmpty) {
      return;
    }

    final List<Map<String, String>> pending = [];
    for (final raw in items) {
      final key = (raw['key'] ?? '').trim();
      final text = (raw['text'] ?? '').trim();
      if (key.isEmpty || text.isEmpty) continue;
      final fullKey = _displayKey(safeLang, key);
      if (_displayCache.containsKey(fullKey) ||
          _inFlightDisplayKeys.contains(fullKey)) {
        continue;
      }
      _inFlightDisplayKeys.add(fullKey);
      pending.add({
        'key': key,
        'text': text,
        if ((raw['sourceLang'] ?? '').trim().isNotEmpty)
          'sourceLang': raw['sourceLang']!.trim(),
      });
      if (pending.length >= 25) break;
    }

    if (pending.isEmpty) return;

    unawaited(_executeLazyTranslate(safeLang, pending));
  }

  static Future<void> _executeLazyTranslate(
    String targetLang,
    List<Map<String, String>> batch,
  ) async {
    try {
      final result = await ApiService.translateDisplayBatch(
        targetLang: targetLang,
        items: batch,
      );
      if (result.isNotEmpty) {
        putDisplayBatch(targetLang, result);
      }
    } catch (e) {
      debugPrint('[RussianTitleCache] lazy translate error: $e');
    } finally {
      for (final item in batch) {
        final key = (item['key'] ?? '').trim();
        if (key.isNotEmpty) {
          _inFlightDisplayKeys.remove(_displayKey(targetLang, key));
        }
      }
    }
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
