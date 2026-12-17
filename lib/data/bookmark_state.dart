import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/localization/locale_provider.dart';
import '../models/anime_model.dart';
import 'api_service.dart';

export '../models/anime_model.dart';

/// Сақталған анимелердің глобал күйі (бастапқыда бос тізім `[]`, іске қосылғанда жүктеледі).
final ValueNotifier<List<AnimeModel>> savedAnimeNotifier =
    ValueNotifier<List<AnimeModel>>([]);

/// «Таңдаулылар» (жүрекше басылған сүйікті аниме ID-лері) глобал күйі.
final ValueNotifier<Set<String>> favoriteAnimeIdsNotifier =
    ValueNotifier<Set<String>>(<String>{});

/// «Таңдаулылар» (толық модельдер кэші — Сақталғандарда болмаса да Таңдаулылар бетінде көрсетілуі үшін).
final ValueNotifier<Map<String, AnimeModel>> favoriteAnimeModelsNotifier =
    ValueNotifier<Map<String, AnimeModel>>(<String, AnimeModel>{});

/// Әр анименің көру статусы: `animeId -> 'watching' | 'planned' | 'completed' | 'dropped'`.
final ValueNotifier<Map<String, String>> animeWatchStatusNotifier =
    ValueNotifier<Map<String, String>>(<String, String>{});

/// Үйлесімділік үшін BookmarkState ChangeNotifier синглтоны
class BookmarkState extends ChangeNotifier {
  BookmarkState._() {
    savedAnimeNotifier.addListener(notifyListeners);
  }
  static final BookmarkState instance = BookmarkState._();

  List<AnimeModel> get items => savedAnimeNotifier.value;
  bool isSaved(String id) => BookmarkManager.isSaved(id);
  void toggleSave(AnimeModel anime) => BookmarkManager.toggleSave(anime);
  void save(AnimeModel anime) => BookmarkManager.save(anime);
  void remove(String id) => BookmarkManager.remove(id);
  void clearAll() => BookmarkManager.clearAll();
  Future<void> reload() => BookmarkManager.loadBookmarks();

  void update() => notifyListeners();
}

final BookmarkState bookmarkState = BookmarkState.instance;

class BookmarkManager {
  static String get _activeEmail =>
      ApiService.activeUserEmail.trim().toLowerCase();

  static String? get _storageKey =>
      _activeEmail.isEmpty ? null : 'lib_${_activeEmail}_bookmarks';
  static String? get _favoritesStorageKey =>
      _activeEmail.isEmpty ? null : 'lib_${_activeEmail}_favorites_ids';
  static String? get _favoriteModelsStorageKey =>
      _activeEmail.isEmpty ? null : 'lib_${_activeEmail}_favorites_models';
  static String? get _watchStatusStorageKey =>
      _activeEmail.isEmpty ? null : 'lib_${_activeEmail}_watch_statuses';

  static int _mutationGen = 0;

  /// Аккаунттан шыққанда (`logout`) немесе аккаунт ауыстырғанда жадтағы
  /// тізімдерді лезде тазалайды (локалды кэшке немесе серверге тиіспейді).
  static void clearMemoryOnly() {
    _mutationGen++;
    savedAnimeNotifier.value = const [];
    favoriteAnimeIdsNotifier.value = const <String>{};
    favoriteAnimeModelsNotifier.value = const <String, AnimeModel>{};
    animeWatchStatusNotifier.value = const <String, String>{};
  }

  static String getWatchStatus(String animeId) {
    final cleanId = animeId.trim();
    return animeWatchStatusNotifier.value[cleanId] ?? 'planned';
  }

  static void setWatchStatus(AnimeModel anime, String status) {
    final cleanId = anime.id.trim();
    if (cleanId.isEmpty) return;
    const valid = <String>{'watching', 'planned', 'completed', 'dropped'};
    final cleanStatus = valid.contains(status) ? status : 'planned';
    if (!isSaved(cleanId)) {
      save(anime);
    }
    final next = Map<String, String>.from(animeWatchStatusNotifier.value);
    next[cleanId] = cleanStatus;
    animeWatchStatusNotifier.value = Map<String, String>.unmodifiable(next);
    unawaited(_persistWatchStatusesLocal(next));
    unawaited(
      ApiService.updateWatchStatus(
        animeId: cleanId,
        watchStatus: cleanStatus,
        title: anime.title,
        posterUrl: anime.posterUrl,
      ),
    );
  }

  static Future<void> _persistWatchStatusesLocal(Map<String, String> map) async {
    final key = _watchStatusStorageKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(map));
    } catch (_) {}
  }

  static Future<void> loadWatchStatusesLocal() async {
    final key = _watchStatusStorageKey;
    if (key == null) {
      animeWatchStatusNotifier.value = const <String, String>{};
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final loaded = <String, String>{};
          decoded.forEach((k, v) {
            final ks = k.toString().trim();
            final vs = v.toString().trim();
            if (ks.isNotEmpty && vs.isNotEmpty) loaded[ks] = vs;
          });
          animeWatchStatusNotifier.value = Map<String, String>.unmodifiable(loaded);
        }
      }
    } catch (_) {}
  }

  static bool isFavorite(String id) {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return false;
    return favoriteAnimeIdsNotifier.value.contains(cleanId);
  }

  static void toggleFavorite(AnimeModel anime) {
    final cleanId = anime.id.trim();
    if (cleanId.isEmpty) return;
    final next = Set<String>.from(favoriteAnimeIdsNotifier.value);
    final nextModels =
        Map<String, AnimeModel>.from(favoriteAnimeModelsNotifier.value);
    if (next.contains(cleanId)) {
      next.remove(cleanId);
      nextModels.remove(cleanId);
    } else {
      next.add(cleanId);
      nextModels[cleanId] = anime;
    }
    favoriteAnimeIdsNotifier.value = Set<String>.unmodifiable(next);
    favoriteAnimeModelsNotifier.value =
        Map<String, AnimeModel>.unmodifiable(nextModels);
    unawaited(_persistFavoritesLocal(next, nextModels));
  }

  static Future<void> _loadFavoritesLocal() async {
    final String? idsKey = _favoritesStorageKey;
    final String? modelsKey = _favoriteModelsStorageKey;
    if (idsKey == null || modelsKey == null) {
      favoriteAnimeIdsNotifier.value = const <String>{};
      favoriteAnimeModelsNotifier.value = const <String, AnimeModel>{};
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(idsKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final dynamic decoded = jsonDecode(raw);
        if (decoded is List) {
          final loaded = decoded
              .map((e) => e.toString().trim())
              .where((id) => id.isNotEmpty)
              .toSet();
          favoriteAnimeIdsNotifier.value = Set<String>.unmodifiable(loaded);
        }
      } else {
        favoriteAnimeIdsNotifier.value = const <String>{};
      }
      final String? rawModels = prefs.getString(modelsKey);
      if (rawModels != null && rawModels.trim().isNotEmpty) {
        final dynamic decodedModels = jsonDecode(rawModels);
        if (decodedModels is List) {
          final Map<String, AnimeModel> loadedMap = {};
          for (final item in decodedModels) {
            if (item is Map) {
              try {
                final model = AnimeModel.fromJson(
                  Map<String, dynamic>.from(item),
                );
                final cid = model.id.trim();
                if (cid.isNotEmpty) {
                  loadedMap[cid] = model;
                }
              } catch (_) {}
            }
          }
          favoriteAnimeModelsNotifier.value =
              Map<String, AnimeModel>.unmodifiable(loadedMap);
        }
      } else {
        favoriteAnimeModelsNotifier.value = const <String, AnimeModel>{};
      }
    } catch (e) {
      debugPrint('[BookmarkManager] Failed to load favorites: $e');
    }
  }

  static Future<void> _persistFavoritesLocal(
    Set<String> ids,
    Map<String, AnimeModel> models,
  ) async {
    final String? idsKey = _favoritesStorageKey;
    final String? modelsKey = _favoriteModelsStorageKey;
    if (idsKey == null || modelsKey == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(idsKey, jsonEncode(ids.toList()));
      await prefs.setString(
        modelsKey,
        jsonEncode(models.values.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('[BookmarkManager] Failed to save favorites: $e');
    }
  }

  static bool isSaved(String id) {
    final cleanId = id.trim();
    if (!ApiService.isValidAnilistId(cleanId)) return false;
    return savedAnimeNotifier.value.any((anime) => anime.id.trim() == cleanId);
  }

  /// `SharedPreferences` және Node.js серверінен (`GET /api/bookmarks`) сақталғандарды жүктеу.
  static Future<void> init() => loadBookmarks();

  static Future<void> loadBookmarks() async {
    final String activeEmail = _activeEmail;
    final String? key = _storageKey;
    // Қонақ болса — жадты тазалап, ешкімнің дерегін жүктемейміз
    if (activeEmail.isEmpty || key == null) {
      clearMemoryOnly();
      return;
    }

    // Ескі аккаунттың дерегі араласып кетпеуі үшін алдымен жадты тазалаймыз
    clearMemoryOnly();
    final int loadGen = _mutationGen;
    await _loadFavoritesLocal();
    await loadWatchStatusesLocal();
    if (_activeEmail != activeEmail || _mutationGen != loadGen) return;

    final List<AnimeModel> localList = [];
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_activeEmail != activeEmail || _mutationGen != loadGen) return;
      final String? raw = prefs.getString(key);
      if (raw != null && raw.trim().isNotEmpty) {
        final dynamic decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              try {
                final model = AnimeModel.fromJson(
                  Map<String, dynamic>.from(item),
                );
                final cleanId = model.id.trim();
                if (ApiService.isValidAnilistId(cleanId) &&
                    !localList.any((a) => a.id.trim() == cleanId)) {
                  localList.add(model);
                }
              } catch (_) {}
            }
          }
        }
      }
      if (_activeEmail == activeEmail && _mutationGen == loadGen) {
        savedAnimeNotifier.value = List<AnimeModel>.unmodifiable(localList);
      }
    } catch (e) {
      debugPrint('[BookmarkManager] Failed to load local bookmarks: $e');
    }

    // Тек осы аккаунттың жеке тізімін серверден жүктеу (ескі аккаунтпен араластырмайды)
    try {
      final List<AnimeModel>? serverList = await ApiService.fetchBookmarks();
      if (_activeEmail != activeEmail || _mutationGen != loadGen) return;
      if (serverList != null) {
        final Map<String, AnimeModel> deduped = {};
        for (final remote in serverList) {
          final rid = remote.id.trim();
          if (ApiService.isValidAnilistId(rid)) {
            deduped.putIfAbsent(rid, () => remote);
          }
        }
        final synced = deduped.values.toList();
        savedAnimeNotifier.value = List<AnimeModel>.unmodifiable(synced);
        await _persistLocal(synced);
      }
    } catch (e) {
      debugPrint(
          '[BookmarkManager] Server sync failed (safe fallback to local): $e');
    }

    unawaited(_upgradeBookmarksToTmdbArtwork());
  }

  static Future<void> _upgradeBookmarksToTmdbArtwork() async {
    if (ApiService.isNetworkSyncDisabled) return;
    final current = List<AnimeModel>.from(savedAnimeNotifier.value);
    if (current.isEmpty) return;
    try {
      final artMap = await ApiService.fetchBatchAnimeArtwork(
        current,
        lightweight: true,
      );
      if (artMap.isEmpty) return;
      bool changed = false;
      final latest = List<AnimeModel>.from(savedAnimeNotifier.value);
      for (int i = 0; i < latest.length; i++) {
        final item = latest[i];
        final art = artMap[item.id.trim()];
        if (art == null) continue;
        final nextPoster = art.hasTmdbPoster ? art.posterUrl : item.posterUrl;
        final nextCover = art.hasTmdbBackdrop ? art.backdropUrl : item.coverUrl;
        if (nextPoster != item.posterUrl || nextCover != item.coverUrl) {
          latest[i] = item.copyWith(
            posterUrl: nextPoster,
            coverUrl: nextCover,
          );
          changed = true;
        }
      }
      if (changed) {
        savedAnimeNotifier.value = List<AnimeModel>.unmodifiable(latest);
        await _persistLocal(latest);
      }
    } catch (_) {}
  }

  /// 1. Optimistic UI: Дереу локалды тізімге қосып немесе өшіріп, интерфейсті лезде жаңартады.
  /// 2. Фондық режимде серверге POST /api/bookmarks/toggle немесе add/remove жібереді.
  /// 3. Егер желі болмаса да, телефондағы деректер қалады.
  static void toggleSave(AnimeModel anime) {
    if (isSaved(anime.id)) {
      remove(anime.id);
    } else {
      save(anime);
    }
  }

  static void save(AnimeModel anime) {
    final cleanId = anime.id.trim();
    if (!ApiService.isValidAnilistId(cleanId)) return;

    if (!isSaved(cleanId)) {
      _mutationGen++;
      // 1. Жергілікті күйді лезде жаңарту (Optimistic UI)
      final updatedList = List<AnimeModel>.from(savedAnimeNotifier.value)
        ..insert(0, anime);
      savedAnimeNotifier.value = List<AnimeModel>.unmodifiable(updatedList);

      // 2. SharedPreferences-ке сақтау
      unawaited(_persistLocal(updatedList));

      // 3. Фондық режимде сервермен синхрондау (POST /api/bookmarks/toggle)
      unawaited(
        ApiService.toggleBookmark(anime, isSaved: true).catchError((e) {
          debugPrint('[BookmarkManager] Background sync toggle failed: $e');
          return null;
        }),
      );
    }
  }

  static void remove(String id) {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return;

    if (isSaved(cleanId)) {
      _mutationGen++;
      final target = savedAnimeNotifier.value.firstWhere(
        (a) => a.id.trim() == cleanId,
        orElse: () => AnimeModel(id: cleanId, title: ''),
      );

      // 1. Жергілікті күйді лезде жаңарту (Optimistic UI)
      final updatedList = List<AnimeModel>.from(savedAnimeNotifier.value)
        ..removeWhere((item) => item.id.trim() == cleanId);
      savedAnimeNotifier.value = List<AnimeModel>.unmodifiable(updatedList);

      // 2. SharedPreferences-те жаңарту
      unawaited(_persistLocal(updatedList));

      // 3. Фондық режимде серверге хабарлау (POST /api/bookmarks/toggle)
      unawaited(
        ApiService.toggleBookmark(target, isSaved: false).catchError((e) {
          debugPrint('[BookmarkManager] Background sync toggle failed: $e');
          return null;
        }),
      );
    }
  }

  static void clearAll({bool syncRemote = true}) {
    savedAnimeNotifier.value = const [];
    unawaited(_clearLocal());
    if (syncRemote) {
      unawaited(
        ApiService.clearBookmarks().catchError((e) {
          debugPrint('[BookmarkManager] Clear remote failed: $e');
          return false;
        }),
      );
    }
  }

  static Future<void> _persistLocal(List<AnimeModel> list) async {
    final String? key = _storageKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(list.map((e) => e.toJson()).toList());
      await prefs.setString(key, encoded);
    } catch (e) {
      debugPrint('[BookmarkManager] Failed to save local bookmarks: $e');
    }
  }

  static Future<void> _clearLocal() async {
    final String? key = _storageKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (e) {
      debugPrint('[BookmarkManager] Failed to clear local bookmarks: $e');
    }
  }
}
