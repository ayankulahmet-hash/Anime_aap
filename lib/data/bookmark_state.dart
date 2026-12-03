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
  static const String _storageKey = 'arigato_saved_bookmarks_v1';
  static const String _favoritesStorageKey = 'arigato_favorite_anime_ids_v1';
  static const String _favoriteModelsStorageKey =
      'arigato_favorite_anime_models_v1';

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
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_favoritesStorageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final dynamic decoded = jsonDecode(raw);
        if (decoded is List) {
          final loaded = decoded
              .map((e) => e.toString().trim())
              .where((id) => id.isNotEmpty)
              .toSet();
          favoriteAnimeIdsNotifier.value = Set<String>.unmodifiable(loaded);
        }
      }
      final String? rawModels = prefs.getString(_favoriteModelsStorageKey);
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
      }
    } catch (e) {
      debugPrint('[BookmarkManager] Failed to load favorites: $e');
    }
  }

  static Future<void> _persistFavoritesLocal(
    Set<String> ids,
    Map<String, AnimeModel> models,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_favoritesStorageKey, jsonEncode(ids.toList()));
      await prefs.setString(
        _favoriteModelsStorageKey,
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
    await _loadFavoritesLocal();
    final List<AnimeModel> localList = [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_storageKey);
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
      // Алдымен локалды тізімді бірден көрсетеміз (Optimistic / Local First)
      if (localList.isNotEmpty || savedAnimeNotifier.value.isEmpty) {
        savedAnimeNotifier.value = List<AnimeModel>.unmodifiable(localList);
      }
    } catch (e) {
      debugPrint('[BookmarkManager] Failed to load local bookmarks: $e');
    }

    // Node.js серверімен біріктіру (сервер өшік немесе қате болса, локалды деректер өшпейді!)
    try {
      final List<AnimeModel>? serverList = await ApiService.fetchBookmarks();
      if (serverList != null && serverList.isNotEmpty) {
        final currentLocal = List<AnimeModel>.from(savedAnimeNotifier.value);
        final Map<String, AnimeModel> merged = {};
        // 1. Алдымен жергілікті тізімді сақтаймыз
        for (final item in currentLocal) {
          final cid = item.id.trim();
          if (ApiService.isValidAnilistId(cid)) {
            merged[cid] = item;
          }
        }
        // 2. Серверден келгендерді қосамыз (егер әлі жоқ болса)
        for (final remote in serverList) {
          final rid = remote.id.trim();
          if (ApiService.isValidAnilistId(rid)) {
            merged.putIfAbsent(rid, () => remote);
          }
        }
        final combined = merged.values.toList();
        savedAnimeNotifier.value = List<AnimeModel>.unmodifiable(combined);
        await _persistLocal(combined);
      }
    } catch (e) {
      debugPrint('[BookmarkManager] Server sync failed (safe fallback to local): $e');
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
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(list.map((e) => e.toJson()).toList());
      await prefs.setString(_storageKey, encoded);
    } catch (e) {
      debugPrint('[BookmarkManager] Failed to save local bookmarks: $e');
    }
  }

  static Future<void> _clearLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey);
    } catch (e) {
      debugPrint('[BookmarkManager] Failed to clear local bookmarks: $e');
    }
  }
}
