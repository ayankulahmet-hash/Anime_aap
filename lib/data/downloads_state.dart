import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/localization/locale_provider.dart';
import '../models/anime_model.dart';

/// Офлайн жүктелген (немесе жүктеліп жатқан) бөлім моделі.
class DownloadedEpisodeItem {
  const DownloadedEpisodeItem({
    required this.id,
    required this.animeId,
    required this.animeTitle,
    this.posterUrl = '',
    this.bannerUrl = '',
    required this.episodeNumber,
    required this.episodeTitle,
    this.videoUrl = '',
    this.quality = '1080p',
    this.dubbing = 'AniLibria',
    this.format = 'TV',
    this.sizeMb = 340.0,
    this.progress = 0.0,
    this.isCompleted = false,
    this.isPaused = false,
    required this.downloadedAt,
    this.anime,
  });

  final String id;
  final String animeId;
  final String animeTitle;
  final String posterUrl;
  final String bannerUrl;
  final int episodeNumber;
  final String episodeTitle;
  final String videoUrl;
  final String quality;
  final String dubbing;
  final String format;
  final double sizeMb;
  final double progress;
  final bool isCompleted;
  final bool isPaused;
  final DateTime downloadedAt;
  final AnimeModel? anime;

  bool get isMovie => format.toUpperCase() == 'MOVIE';

  String get displayThumbnail =>
      bannerUrl.isNotEmpty ? bannerUrl : posterUrl;

  String get formattedSize {
    if (sizeMb >= 1024) {
      return '${(sizeMb / 1024).toStringAsFixed(2)} ГБ';
    }
    return '${sizeMb.toStringAsFixed(0)} МБ';
  }

  String get formattedDownloadedMb =>
      '${(sizeMb * progress.clamp(0.0, 1.0)).toStringAsFixed(0)} / ${sizeMb.toStringAsFixed(0)} МБ';

  AnimeModel resolveAnimeModel() {
    if (anime != null) return anime!;
    return AnimeModel(
      id: animeId,
      title: animeTitle,
      posterUrl: posterUrl,
      coverUrl: bannerUrl.isNotEmpty ? bannerUrl : posterUrl,
      format: format,
      episodes: episodeNumber.toString(),
      computedEpisodes: episodeNumber,
    );
  }

  DownloadedEpisodeItem copyWith({
    String? animeTitle,
    String? posterUrl,
    String? bannerUrl,
    String? episodeTitle,
    String? videoUrl,
    String? quality,
    String? dubbing,
    String? format,
    double? sizeMb,
    double? progress,
    bool? isCompleted,
    bool? isPaused,
    DateTime? downloadedAt,
    AnimeModel? anime,
  }) {
    return DownloadedEpisodeItem(
      id: id,
      animeId: animeId,
      animeTitle: animeTitle ?? this.animeTitle,
      posterUrl: posterUrl ?? this.posterUrl,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      episodeNumber: episodeNumber,
      episodeTitle: episodeTitle ?? this.episodeTitle,
      videoUrl: videoUrl ?? this.videoUrl,
      quality: quality ?? this.quality,
      dubbing: dubbing ?? this.dubbing,
      format: format ?? this.format,
      sizeMb: sizeMb ?? this.sizeMb,
      progress: progress ?? this.progress,
      isCompleted: isCompleted ?? this.isCompleted,
      isPaused: isPaused ?? this.isPaused,
      downloadedAt: downloadedAt ?? this.downloadedAt,
      anime: anime ?? this.anime,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'animeId': animeId,
      'animeTitle': animeTitle,
      'posterUrl': posterUrl,
      'bannerUrl': bannerUrl,
      'episodeNumber': episodeNumber,
      'episodeTitle': episodeTitle,
      'videoUrl': videoUrl,
      'quality': quality,
      'dubbing': dubbing,
      'format': format,
      'sizeMb': sizeMb,
      'progress': progress,
      'isCompleted': isCompleted,
      'isPaused': isPaused,
      'downloadedAt': downloadedAt.toUtc().toIso8601String(),
      if (anime != null) 'anime': anime!.toJson(),
    };
  }

  factory DownloadedEpisodeItem.fromJson(Map<String, dynamic> json) {
    final String animeId = (json['animeId'] ?? '').toString();
    final int epNum = (json['episodeNumber'] is num)
        ? (json['episodeNumber'] as num).toInt()
        : int.tryParse((json['episodeNumber'] ?? '1').toString()) ?? 1;
    final String rawId = (json['id'] ?? '').toString().trim();
    final AnimeModel? parsedAnime = json['anime'] is Map<String, dynamic>
        ? AnimeModel.fromJson(json['anime'] as Map<String, dynamic>)
        : (json['anime'] is Map
            ? AnimeModel.fromJson(
                Map<String, dynamic>.from(json['anime'] as Map),
              )
            : null);

    return DownloadedEpisodeItem(
      id: rawId.isNotEmpty ? rawId : '${animeId}_ep_$epNum',
      animeId: animeId,
      animeTitle: (json['animeTitle'] ?? '').toString(),
      posterUrl: (json['posterUrl'] ?? '').toString(),
      bannerUrl: (json['bannerUrl'] ?? '').toString(),
      episodeNumber: epNum < 1 ? 1 : epNum,
      episodeTitle: (json['episodeTitle'] ?? '').toString(),
      videoUrl: (json['videoUrl'] ?? '').toString(),
      quality: (json['quality'] ?? '1080p').toString(),
      dubbing: (json['dubbing'] ?? 'AniLibria').toString(),
      format: (json['format'] ?? parsedAnime?.format ?? 'TV').toString(),
      sizeMb: (json['sizeMb'] is num)
          ? (json['sizeMb'] as num).toDouble()
          : double.tryParse((json['sizeMb'] ?? '').toString()) ?? 340.0,
      progress: ((json['progress'] is num)
              ? (json['progress'] as num).toDouble()
              : double.tryParse((json['progress'] ?? '').toString()) ?? 0.0)
          .clamp(0.0, 1.0),
      isCompleted: json['isCompleted'] == true,
      isPaused: json['isPaused'] == true,
      downloadedAt: DateTime.tryParse(
            (json['downloadedAt'] ?? '').toString(),
          )?.toLocal() ??
          DateTime.now(),
      anime: parsedAnime,
    );
  }
}

/// Офлайн жүктеулер мен прогресті SharedPreferences арқылы басқаратын күй менеджері.
class DownloadsState extends ChangeNotifier {
  static const String _storageKey = 'arigato_downloaded_episodes_v1';

  final List<DownloadedEpisodeItem> _items = [];
  final Map<String, Timer> _activeTimers = {};
  bool _initialized = false;

  List<DownloadedEpisodeItem> get items => List.unmodifiable(_items);

  List<DownloadedEpisodeItem> get completedItems =>
      List.unmodifiable(_items.where((e) => e.isCompleted));

  List<DownloadedEpisodeItem> get activeItems =>
      List.unmodifiable(_items.where((e) => !e.isCompleted));

  double get totalUsedMb {
    double sum = 0.0;
    for (final item in _items) {
      if (item.isCompleted) {
        sum += item.sizeMb;
      } else {
        sum += item.sizeMb * item.progress.clamp(0.0, 1.0);
      }
    }
    return sum;
  }

  String get formattedTotalSize {
    final double mb = totalUsedMb;
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(2)} ГБ';
    }
    return '${mb.toStringAsFixed(0)} МБ';
  }

  static String itemIdFor(String animeId, int episodeNumber) =>
      '${animeId.trim()}_ep_${episodeNumber < 1 ? 1 : episodeNumber}';

  DownloadedEpisodeItem? getItem(String animeId, int episodeNumber) {
    final String key = itemIdFor(animeId, episodeNumber);
    for (final item in _items) {
      if (item.id == key) return item;
    }
    return null;
  }

  bool isDownloaded(String animeId, int episodeNumber) {
    final item = getItem(animeId, episodeNumber);
    return item != null && item.isCompleted;
  }

  bool isDownloading(String animeId, int episodeNumber) {
    final item = getItem(animeId, episodeNumber);
    return item != null && !item.isCompleted;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _items.clear();
          for (final entry in decoded) {
            if (entry is Map<String, dynamic>) {
              _items.add(DownloadedEpisodeItem.fromJson(entry));
            } else if (entry is Map) {
              _items.add(
                DownloadedEpisodeItem.fromJson(
                  Map<String, dynamic>.from(entry),
                ),
              );
            }
          }
          // Аяқталмай қалған жүктеулерді кідіртілген күйде қалпына келтіру
          for (int i = 0; i < _items.length; i++) {
            if (!_items[i].isCompleted && !_items[i].isPaused) {
              _items[i] = _items[i].copyWith(isPaused: true);
            }
          }
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[DownloadsState] init error: $e');
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_items.map((e) => e.toJson()).toList());
      await prefs.setString(_storageKey, encoded);
    } catch (e) {
      debugPrint('[DownloadsState] persist error: $e');
    }
  }

  /// Жүктеуді бастайды немесе бар болса өшіреді (`true` — жүктеу басталды, `false` — өшірілді).
  Future<bool> startOrToggleDownload({
    required AnimeModel anime,
    required int episodeNumber,
    required String episodeTitle,
    String? thumbnailUrl,
    String videoUrl = '',
    String quality = '1080p',
    String dubbing = 'AniLibria',
  }) async {
    final String safeAnimeId =
        anime.id.trim().isNotEmpty ? anime.id.trim() : anime.displayTitle();
    final int safeEp = episodeNumber < 1 ? 1 : episodeNumber;
    final String id = itemIdFor(safeAnimeId, safeEp);

    final int existingIdx = _items.indexWhere((e) => e.id == id);
    if (existingIdx >= 0) {
      await removeDownload(id);
      return false;
    }

    final String resolvedBanner =
        (thumbnailUrl ?? '').trim().isNotEmpty
            ? thumbnailUrl!.trim()
            : (anime.bannerUrl.isNotEmpty ? anime.bannerUrl : anime.posterUrl);
    final double computedSizeMb = anime.isMovie
        ? (1150.0 + (safeEp * 45) % 450)
        : (280.0 + ((safeEp * 37) % 145));

    final newItem = DownloadedEpisodeItem(
      id: id,
      animeId: safeAnimeId,
      animeTitle: anime.displayTitle(),
      posterUrl: anime.posterUrl,
      bannerUrl: resolvedBanner,
      episodeNumber: safeEp,
      episodeTitle: episodeTitle,
      videoUrl: videoUrl,
      quality: quality,
      dubbing: dubbing,
      format: anime.format ?? 'TV',
      sizeMb: computedSizeMb,
      progress: 0.04,
      isCompleted: false,
      isPaused: false,
      downloadedAt: DateTime.now(),
      anime: anime,
    );

    _items.insert(0, newItem);
    notifyListeners();
    unawaited(_persist());

    _startProgressTimer(id);
    return true;
  }

  void _startProgressTimer(String id) {
    _activeTimers[id]?.cancel();
    _activeTimers[id] = Timer.periodic(
      const Duration(milliseconds: 140),
      (timer) {
        final int idx = _items.indexWhere((e) => e.id == id);
        if (idx < 0) {
          timer.cancel();
          _activeTimers.remove(id);
          return;
        }
        final item = _items[idx];
        if (item.isCompleted) {
          timer.cancel();
          _activeTimers.remove(id);
          return;
        }
        if (item.isPaused) return;

        final double nextProgress = (item.progress + 0.06).clamp(0.0, 1.0);
        if (nextProgress >= 1.0) {
          _items[idx] = item.copyWith(
            progress: 1.0,
            isCompleted: true,
            isPaused: false,
            downloadedAt: DateTime.now(),
          );
          timer.cancel();
          _activeTimers.remove(id);
          notifyListeners();
          unawaited(_persist());
        } else {
          _items[idx] = item.copyWith(progress: nextProgress);
          notifyListeners();
        }
      },
    );
  }

  Future<void> togglePause(String id) async {
    final int idx = _items.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final item = _items[idx];
    if (item.isCompleted) return;

    final bool nextPaused = !item.isPaused;
    _items[idx] = item.copyWith(isPaused: nextPaused);
    if (!nextPaused && !_activeTimers.containsKey(id)) {
      _startProgressTimer(id);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> removeDownload(String id) async {
    _activeTimers[id]?.cancel();
    _activeTimers.remove(id);
    final int before = _items.length;
    _items.removeWhere((e) => e.id == id);
    if (_items.length != before) {
      notifyListeners();
      await _persist();
    }
  }

  Future<void> clearAll() async {
    for (final timer in _activeTimers.values) {
      timer.cancel();
    }
    _activeTimers.clear();
    _items.clear();
    notifyListeners();
    await _persist();
  }
}

/// Қосымша бойынша ортақ жүктеулер менеджері.
final DownloadsState downloadsState = DownloadsState();

