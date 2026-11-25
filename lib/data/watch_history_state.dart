import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/localization/locale_provider.dart';
import '../models/anime_model.dart';
import 'api_service.dart';

/// Бөлім бойынша көру прогресі мен тарихының моделі.
class WatchProgressItem {
  const WatchProgressItem({
    required this.animeId,
    required this.title,
    this.posterUrl = '',
    this.anime,
    required this.episodeNumber,
    required this.positionSeconds,
    required this.durationSeconds,
    this.selectedVoiceover,
    this.selectedLanguage,
    required this.updatedAt,
    this.watchedEpisodes = const [],
  });

  final String animeId;
  final String title;
  final String posterUrl;
  final AnimeModel? anime;
  final int episodeNumber;
  final int positionSeconds;
  final int durationSeconds;
  final String? selectedVoiceover;
  final String? selectedLanguage;
  final DateTime updatedAt;
  final List<int> watchedEpisodes;

  /// Прогресс (0.0 — 1.0 аралығында).
  double get progress {
    if (durationSeconds <= 0) return 0.0;
    return (positionSeconds / durationSeconds).clamp(0.0, 1.0);
  }

  /// Серия соңына дейін қалған секунд саны.
  int get remainingSeconds {
    if (durationSeconds <= 0) return 0;
    return (durationSeconds - positionSeconds).clamp(0, durationSeconds);
  }

  /// 85%-дан асса, серия толық қаралған болып саналады.
  bool get isEpisodeCompleted =>
      durationSeconds > 0 && (positionSeconds / durationSeconds) >= 0.85;

  /// Тоқтаған секундтың пішімделген уақыты (MM:SS немесе H:MM:SS).
  String get formattedPosition => formatDurationSeconds(positionSeconds);

  /// Қалған уақыттың пішімделген мәні (ұзақтығы белгісіз болса, тоқтаған уақыт).
  String get formattedRemaining => formatDurationSeconds(
        durationSeconds > 0 ? remainingSeconds : positionSeconds,
      );

  static String formatDurationSeconds(int totalSeconds) {
    final int safe = totalSeconds < 0 ? 0 : totalSeconds;
    final int hours = safe ~/ 3600;
    final int minutes = (safe % 3600) ~/ 60;
    final int seconds = safe % 60;
    final String mm = minutes.toString().padLeft(2, '0');
    final String ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }

  /// Сақталған толық `AnimeModel` немесе қолжетімді өрістерден құралған модель.
  AnimeModel resolveAnimeModel() {
    if (anime != null) {
      return anime!;
    }
    return AnimeModel(
      id: animeId,
      title: title,
      posterUrl: posterUrl,
      coverUrl: posterUrl,
    );
  }

  /// Локализацияланған атау.
  String displayTitle([String? langCode]) {
    if (anime != null) {
      final localized = anime!.displayTitle(langCode).trim();
      if (localized.isNotEmpty) return localized;
    }
    return title;
  }

  WatchProgressItem copyWith({
    String? animeId,
    String? title,
    String? posterUrl,
    AnimeModel? anime,
    int? episodeNumber,
    int? positionSeconds,
    int? durationSeconds,
    String? selectedVoiceover,
    String? selectedLanguage,
    DateTime? updatedAt,
    List<int>? watchedEpisodes,
  }) {
    return WatchProgressItem(
      animeId: animeId ?? this.animeId,
      title: title ?? this.title,
      posterUrl: posterUrl ?? this.posterUrl,
      anime: anime ?? this.anime,
      episodeNumber: episodeNumber ?? this.episodeNumber,
      positionSeconds: positionSeconds ?? this.positionSeconds,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      selectedVoiceover: selectedVoiceover ?? this.selectedVoiceover,
      selectedLanguage: selectedLanguage ?? this.selectedLanguage,
      updatedAt: updatedAt ?? this.updatedAt,
      watchedEpisodes: watchedEpisodes ?? this.watchedEpisodes,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'animeId': animeId,
      'title': title,
      'posterUrl': posterUrl,
      if (anime != null) 'anime': anime!.toJson(),
      'episodeNumber': episodeNumber,
      'positionSeconds': positionSeconds,
      'durationSeconds': durationSeconds,
      if (selectedVoiceover != null) 'selectedVoiceover': selectedVoiceover,
      if (selectedLanguage != null) 'selectedLanguage': selectedLanguage,
      'updatedAt': updatedAt.toIso8601String(),
      'watchedEpisodes': watchedEpisodes,
    };
  }

  factory WatchProgressItem.fromJson(Map<String, dynamic> json) {
    AnimeModel? parsedAnime;
    final dynamic rawAnime = json['anime'];
    if (rawAnime is Map<String, dynamic>) {
      try {
        parsedAnime = AnimeModel.fromJson(rawAnime);
      } catch (_) {}
    } else if (rawAnime is Map) {
      try {
        parsedAnime = AnimeModel.fromJson(Map<String, dynamic>.from(rawAnime));
      } catch (_) {}
    }

    final List<int> watched = [];
    if (json['watchedEpisodes'] is List) {
      for (final val in json['watchedEpisodes'] as List) {
        final int? numVal =
            val is num ? val.toInt() : int.tryParse(val.toString());
        if (numVal != null && numVal > 0 && !watched.contains(numVal)) {
          watched.add(numVal);
        }
      }
      watched.sort();
    }

    final int epNum = (json['episodeNumber'] is num)
        ? (json['episodeNumber'] as num).toInt()
        : int.tryParse((json['episodeNumber'] ?? '1').toString()) ?? 1;
    final int posSec = (json['positionSeconds'] is num)
        ? (json['positionSeconds'] as num).toInt()
        : int.tryParse((json['positionSeconds'] ?? '0').toString()) ?? 0;
    final int durSec = (json['durationSeconds'] is num)
        ? (json['durationSeconds'] as num).toInt()
        : int.tryParse((json['durationSeconds'] ?? '0').toString()) ?? 0;

    return WatchProgressItem(
      animeId: (json['animeId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      posterUrl: (json['posterUrl'] ?? '').toString(),
      anime: parsedAnime,
      episodeNumber: epNum < 1 ? 1 : epNum,
      positionSeconds: posSec < 0 ? 0 : posSec,
      durationSeconds: durSec < 0 ? 0 : durSec,
      selectedVoiceover: json['selectedVoiceover']?.toString(),
      selectedLanguage: json['selectedLanguage']?.toString(),
      updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      watchedEpisodes: List<int>.unmodifiable(watched),
    );
  }
}

/// "Көруді жалғастыру" және Қаралған сериялар тарихын басқаратын глобал күй.
class WatchHistoryState extends ChangeNotifier {
  static const String _storageKey = 'arigato_watch_history_v1';
  static const double completionThreshold = 0.85;

  final List<WatchProgressItem> _items = [];
  bool _isInitialized = false;

  bool get isInitialized => _isInitialized;

  /// Ең соңғы қаралған аниме бірінші тұратындай сұрыпталған тарих тізімі.
  List<WatchProgressItem> get items => List<WatchProgressItem>.unmodifiable(_items);

  /// `SharedPreferences`-тен тарихты жүктеу.
  Future<void> init() => loadHistory();

  Future<void> loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? rawJson = prefs.getString(_storageKey);
      _items.clear();
      if (rawJson != null && rawJson.trim().isNotEmpty) {
        final dynamic decoded = jsonDecode(rawJson);
        if (decoded is List) {
          for (final entry in decoded) {
            if (entry is Map) {
              try {
                final item = WatchProgressItem.fromJson(
                  Map<String, dynamic>.from(entry),
                );
                if (ApiService.isValidAnilistId(item.animeId)) {
                  _items.add(item);
                }
              } catch (_) {}
            }
          }
          _items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        }
      }
      _isInitialized = true;
      notifyListeners();
    } catch (e) {
      debugPrint('[WatchHistoryState] Failed to load history: $e');
      _isInitialized = true;
    }

    // Node.js серверінен (`GET /api/history`) синхрондау (offline болса, локалды дерек сақталады)
    final List<WatchProgressItem>? remoteItems = await ApiService.fetchHistory();
    if (remoteItems != null && remoteItems.isNotEmpty) {
      final Map<String, WatchProgressItem> merged = {
        for (final local in _items) local.animeId: local,
      };
      for (final remote in remoteItems) {
        if (!ApiService.isValidAnilistId(remote.animeId)) continue;
        final existing = merged[remote.animeId];
        if (existing == null) {
          merged[remote.animeId] = remote;
        } else {
          final Set<int> combinedWatched = {
            ...existing.watchedEpisodes,
            ...remote.watchedEpisodes,
          };
          final List<int> sortedWatched = combinedWatched.toList()..sort();
          final WatchProgressItem newer =
              remote.updatedAt.isAfter(existing.updatedAt) ? remote : existing;
          final WatchProgressItem older =
              identical(newer, remote) ? existing : remote;
          merged[remote.animeId] = newer.copyWith(
            anime: newer.anime ?? older.anime,
            watchedEpisodes: List<int>.unmodifiable(sortedWatched),
          );
        }
      }
      _items
        ..clear()
        ..addAll(merged.values)
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      notifyListeners();
      await _persist();
    }
  }

  /// Нақты анименің соңғы көру прогресін алу.
  WatchProgressItem? getProgress(String animeId) {
    final String cleanId = animeId.trim();
    if (cleanId.isEmpty) return null;
    for (final item in _items) {
      if (item.animeId == cleanId) return item;
    }
    return null;
  }

  /// Осы аниме бойынша толық қаралған сериялар тізімі.
  List<int> getWatchedEpisodes(String animeId) {
    return getProgress(animeId)?.watchedEpisodes ?? const [];
  }

  /// Нақты серия 85%-дан аса қаралған ба?
  bool isEpisodeWatched(String animeId, int episodeNumber) {
    return getWatchedEpisodes(animeId).contains(episodeNumber);
  }

  /// Прогресті сақтау және >= 85% болса серияны автоматты түрде қаралғандарға қосу.
  Future<void> saveProgress({
    required String animeId,
    required String title,
    String posterUrl = '',
    AnimeModel? anime,
    required int episodeNumber,
    required int positionSeconds,
    required int durationSeconds,
    String? selectedVoiceover,
    String? selectedLanguage,
    DateTime? updatedAt,
  }) async {
    final String cleanId = animeId.trim();
    if (!ApiService.isValidAnilistId(cleanId)) return;

    final int safeEp = episodeNumber < 1 ? 1 : episodeNumber;
    final int safeDur = durationSeconds < 0 ? 0 : durationSeconds;
    final int safePos = safeDur > 0
        ? positionSeconds.clamp(0, safeDur)
        : (positionSeconds < 0 ? 0 : positionSeconds);

    final int existingIndex = _items.indexWhere((i) => i.animeId == cleanId);
    final WatchProgressItem? existing =
        existingIndex >= 0 ? _items[existingIndex] : null;

    final Set<int> watchedSet = Set<int>.from(
      existing?.watchedEpisodes ?? const <int>[],
    );
    if (safeDur > 0 && (safePos / safeDur) >= completionThreshold) {
      watchedSet.add(safeEp);
    }
    final List<int> sortedWatched = watchedSet.toList()..sort();

    final String resolvedPoster =
        posterUrl.trim().isNotEmpty ? posterUrl.trim() : (existing?.posterUrl ?? '');
    final String resolvedTitle =
        title.trim().isNotEmpty ? title.trim() : (existing?.title ?? '');

    final WatchProgressItem nextItem = WatchProgressItem(
      animeId: cleanId,
      title: resolvedTitle,
      posterUrl: resolvedPoster,
      anime: anime ?? existing?.anime,
      episodeNumber: safeEp,
      positionSeconds: safePos,
      durationSeconds: safeDur,
      selectedVoiceover: selectedVoiceover ?? existing?.selectedVoiceover,
      selectedLanguage: selectedLanguage ?? existing?.selectedLanguage,
      updatedAt: updatedAt ?? DateTime.now(),
      watchedEpisodes: List<int>.unmodifiable(sortedWatched),
    );

    if (existingIndex >= 0) {
      _items.removeAt(existingIndex);
    }
    _items.insert(0, nextItem);
    _items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    notifyListeners();
    await _persist();
    unawaited(ApiService.upsertHistory(nextItem));
  }

  /// Таңдалған озвучка мен тілді жаңарту.
  Future<void> updateVoiceoverPreference(
    String animeId, {
    required String voiceover,
    String? language,
  }) async {
    final String cleanId = animeId.trim();
    if (!ApiService.isValidAnilistId(cleanId)) return;
    final int idx = _items.indexWhere((i) => i.animeId == cleanId);
    if (idx < 0) return;

    final updated = _items[idx].copyWith(
      selectedVoiceover: voiceover,
      selectedLanguage: language ?? _items[idx].selectedLanguage,
    );
    _items[idx] = updated;
    notifyListeners();
    await _persist();
    unawaited(ApiService.upsertHistory(updated));
  }

  /// Жеке анимені тарихтан өшіру.
  Future<void> removeFromHistory(String animeId) async {
    final String cleanId = animeId.trim();
    if (!ApiService.isValidAnilistId(cleanId)) return;
    final int beforeLen = _items.length;
    _items.removeWhere((item) => item.animeId == cleanId);
    if (_items.length != beforeLen) {
      notifyListeners();
      await _persist();
      unawaited(ApiService.removeHistory(cleanId));
    }
  }

  /// Барлық көру тарихын толық тазалау.
  Future<void> clearHistory({bool syncRemote = true}) async {
    _items.clear();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey);
    } catch (e) {
      debugPrint('[WatchHistoryState] Failed to clear history: $e');
    }
    if (syncRemote) {
      unawaited(ApiService.clearHistory());
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String encoded = jsonEncode(
        _items.map((e) => e.toJson()).toList(),
      );
      await prefs.setString(_storageKey, encoded);
    } catch (e) {
      debugPrint('[WatchHistoryState] Failed to save history: $e');
    }
  }
}

/// Қосымша бойынша бірыңғай көру тарихы күйі.
final WatchHistoryState watchHistoryState = WatchHistoryState();
