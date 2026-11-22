import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// SharedPreferences-үйлесімді жергілікті сақтау класы (қосымша пакетсіз,
/// Android және Desktop ішкі жадында сақталады, тесттерде де жұмыс істейді).
class SharedPreferences {
  SharedPreferences._(this._data, this._file);

  final Map<String, Object?> _data;
  final File? _file;

  static SharedPreferences? _instance;
  static Map<String, Object>? _mockInitialValues;

  @visibleForTesting
  static void setMockInitialValues(Map<String, Object> values) {
    _mockInitialValues = Map<String, Object>.from(values);
    _instance = SharedPreferences._(Map<String, Object?>.from(values), null);
  }

  static Future<SharedPreferences> getInstance() async {
    if (_instance != null) return _instance!;
    if (_mockInitialValues != null) {
      _instance = SharedPreferences._(
        Map<String, Object?>.from(_mockInitialValues!),
        null,
      );
      return _instance!;
    }

    final file = await _resolvePrefsFile();
    Map<String, Object?> loaded = <String, Object?>{};
    if (file != null) {
      try {
        if (await file.exists()) {
          final raw = await file.readAsString();
          if (raw.trim().isNotEmpty) {
            final decoded = jsonDecode(raw);
            if (decoded is Map<String, dynamic>) {
              loaded = Map<String, Object?>.from(decoded);
            }
          }
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[LOCALE] Failed to read preferences file: $e');
        }
      }
    }

    _instance = SharedPreferences._(loaded, file);
    return _instance!;
  }

  String? getString(String key) {
    final val = _data[key];
    return val is String ? val : null;
  }

  bool? getBool(String key) {
    final val = _data[key];
    return val is bool ? val : null;
  }

  bool containsKey(String key) => _data.containsKey(key);

  Future<bool> setString(String key, String value) async {
    _data[key] = value;
    return _flush();
  }

  Future<bool> setBool(String key, bool value) async {
    _data[key] = value;
    return _flush();
  }

  Future<bool> remove(String key) async {
    _data.remove(key);
    return _flush();
  }

  Future<bool> _flush() async {
    final file = _file;
    if (file != null) {
      try {
        if (!await file.parent.exists()) {
          await file.parent.create(recursive: true);
        }
        await file.writeAsString(jsonEncode(_data), flush: true);
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[LOCALE] Failed to write preferences file: $e');
        }
        return false;
      }
    }
    return true;
  }

  static Future<File?> _resolvePrefsFile() async {
    if (kIsWeb) return null;
    try {
      // Android: Directory.systemTemp әдетте /data/user/0/<pkg>/code_cache немесе /cache.
      // Оның parent папкасындағы /files ішкі жады қосымша қайта қосылғанда өшпейді.
      final tempDir = Directory.systemTemp;
      final parentDir = tempDir.parent;
      if (Platform.isAndroid) {
        final filesDir = Directory('${parentDir.path}/files');
        if (await parentDir.exists()) {
          return File('${filesDir.path}/arigato_shared_prefs.json');
        }
      }
      final appData = Platform.environment['APPDATA'] ??
          Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['HOME'];
      if (appData != null && appData.isNotEmpty) {
        final dir = Directory('$appData${Platform.pathSeparator}arigato');
        return File('${dir.path}${Platform.pathSeparator}arigato_shared_prefs.json');
      }
      return File('${tempDir.path}${Platform.pathSeparator}arigato_shared_prefs.json');
    } catch (_) {
      return null;
    }
  }
}

/// Тілді басқару провайдері (kk, ru, en).
/// SharedPreferences арқылы сақталады және runApp алдында жүктеледі.
class LocaleNotifier extends ChangeNotifier {
  static const String _prefKey = 'app_language';
  static const List<String> supportedCodes = <String>['kk', 'ru', 'en'];

  String _currentLanguage = 'kk';

  String get currentLanguage => _currentLanguage;

  Locale get locale => Locale(_currentLanguage);

  /// runApp алдында сақталған тілді жүктеу (әдепкі: kk).
  Future<void> loadSavedLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);
      if (saved != null && supportedCodes.contains(saved)) {
        _currentLanguage = saved;
      } else {
        _currentLanguage = 'kk';
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[LOCALE] loadSavedLanguage error: $e');
      }
      _currentLanguage = 'kk';
    }
    notifyListeners();
  }

  /// Тілді ауыстыру және SharedPreferences-ке сақтау.
  Future<void> setLanguage(String langCode) async {
    if (!supportedCodes.contains(langCode)) return;
    if (_currentLanguage == langCode) return;

    _currentLanguage = langCode;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, langCode);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[LOCALE] setLanguage save error: $e');
      }
    }
  }
}

/// Қосымшаның бірыңғай тіл нотифаері.
final LocaleNotifier localeNotifier = LocaleNotifier();
