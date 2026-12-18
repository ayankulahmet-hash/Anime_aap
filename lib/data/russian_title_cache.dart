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
  static final Map<String, int> _attemptCountByKey = {};
  static final Map<String, Map<String, String>> _queuedByLang = {};
  static Timer? _debounceTimer;
  static const int _maxAttemptsPerKey = 2; // 1 initial + 1 retry max (never infinite loop)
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

  /// Жеке элементті қысқа дебаунс (80ms) арқылы біртұтас пакетке жинап аударады.
  /// Әр кілт ең көбі 2 рет (1 негізгі + 1 retry) сұралады — шексіз цикл болмайды.
  static void queueLazyTranslateItem({
    required String targetLang,
    required String key,
    required String text,
    String? sourceLang,
  }) {
    final safeLang = targetLang.trim().toLowerCase();
    final cleanKey = key.trim();
    final cleanText = text.trim();
    if ((safeLang != 'kk' && safeLang != 'ru') ||
        cleanKey.isEmpty ||
        cleanText.isEmpty) {
      return;
    }
    final fullKey = _displayKey(safeLang, cleanKey);
    if (_displayCache.containsKey(fullKey) ||
        _inFlightDisplayKeys.contains(fullKey)) {
      return;
    }
    final attempts = _attemptCountByKey[fullKey] ?? 0;
    if (attempts >= _maxAttemptsPerKey) return;

    final langQueue = _queuedByLang.putIfAbsent(safeLang, () => {});
    if (langQueue.containsKey(cleanKey)) return;
    langQueue[cleanKey] = cleanText;

    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 80), _flushQueuedTranslations);
  }

  static void _flushQueuedTranslations() {
    _debounceTimer = null;
    if (_queuedByLang.isEmpty) return;
    final snapshot = Map<String, Map<String, String>>.from(_queuedByLang);
    _queuedByLang.clear();
    snapshot.forEach((lang, entries) {
      if (entries.isEmpty) return;
      final items = entries.entries
          .map((e) => <String, String>{'key': e.key, 'text': e.value})
          .toList();
      requestLazyTranslate(targetLang: lang, items: items);
    });
  }

  /// Тек экранда көрініп тұрған элементтерді артқы планда `POST /api/translate/display`
  /// арқылы аударып, RAM кэшке толтырады (макс 25 элемент/сұраныс, ең көбі 1 рет retry).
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
      final attempts = _attemptCountByKey[fullKey] ?? 0;
      if (attempts >= _maxAttemptsPerKey) continue;

      _attemptCountByKey[fullKey] = attempts + 1;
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
    final List<Map<String, String>> missedForRetry = [];
    try {
      final result = await ApiService.translateDisplayBatch(
        targetLang: targetLang,
        items: batch,
      );
      if (result.isNotEmpty) {
        putDisplayBatch(targetLang, result);
      }
      for (final item in batch) {
        final key = (item['key'] ?? '').trim();
        if (key.isEmpty) continue;
        final fullKey = _displayKey(targetLang, key);
        if (!_displayCache.containsKey(fullKey) &&
            (_attemptCountByKey[fullKey] ?? 0) < _maxAttemptsPerKey) {
          missedForRetry.add(item);
        }
      }
    } catch (e) {
      debugPrint('[RussianTitleCache] lazy translate error: $e');
      for (final item in batch) {
        final key = (item['key'] ?? '').trim();
        if (key.isEmpty) continue;
        final fullKey = _displayKey(targetLang, key);
        if ((_attemptCountByKey[fullKey] ?? 0) < _maxAttemptsPerKey) {
          missedForRetry.add(item);
        }
      }
    } finally {
      for (final item in batch) {
        final key = (item['key'] ?? '').trim();
        if (key.isNotEmpty) {
          _inFlightDisplayKeys.remove(_displayKey(targetLang, key));
        }
      }
    }

    // 1 реттік артқы план қайта сұрауы (тек сәтсіз/бос болған кілттерге)
    if (missedForRetry.isNotEmpty) {
      Future<void>.delayed(const Duration(milliseconds: 1400), () {
        requestLazyTranslate(targetLang: targetLang, items: missedForRetry);
      });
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
