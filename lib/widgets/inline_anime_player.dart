import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:video_player/video_player.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/player/web_player_bridge.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../data/video_repository.dart';
import '../data/watch_history_state.dart';
import '../utils/platform_layout.dart';
import 'kodik_embed_player.dart';
import 'micro_feedback.dart';
import 'screen_skeletons.dart';
import 'shimmer_skeleton.dart';
import 'profile_drawer_overlay.dart';
import 'ui_state_widgets.dart';

/// Оң жақ «Бөлімдер мен дыбыстама» панеліндегі серия моделі.
class InlinePlayerEpisodeItem {
  const InlinePlayerEpisodeItem({
    required this.number,
    required this.title,
    this.thumbnailUrl = '',
  });

  final int number;
  final String title;
  final String thumbnailUrl;
}

/// Оң жақ панельдегі маусым таңдау опциясы.
class InlinePlayerSeasonOption {
  const InlinePlayerSeasonOption({
    required this.seasonNumber,
    required this.label,
  });

  final int seasonNumber;
  final String label;
}

/// Негізгі аниме бетінің ішіндегі кіріктірілген 16:9 плеер (`InlineAnimePlayer`).
/// - Бөлек `AnimePlayerScreen` бетіне ЕШҚАШАН өтпейді: нағыз Native Fullscreen
///   (Веб Fullscreen API / Мобильді immersiveSticky + landscape) режимімен дәл осы
///   виджеттің өзі 100vw x 100vh өлшемге үзіліссіз жайылады.
/// - `showSidePanel == true` (`width >= 850`): сол жақта (~65%) 16:9 плеер +
///   Алдыңғы/Келесі бөлім батырмалары, оң жақта (~35%, бірдей биіктікте) `#0D0D11`
///   «Бөлімдер мен дыбыстама» панелі (Маусым, Дыбыстама чиптері, сырғымалы сериялар тізімі).
class InlineAnimePlayer extends StatefulWidget {
  const InlineAnimePlayer({
    super.key,
    required this.anime,
    required this.episodeNumber,
    required this.episodeTitle,
    required this.totalEpisodes,
    this.episodes = const [],
    this.seasonOptions = const [],
    this.selectedSeasonNumber = 1,
    this.onSeasonChanged,
    this.showSidePanel = false,
    this.initialPositionSeconds = 0,
    this.isFullscreen = false,
    this.onFullscreenChanged,
    required this.onEpisodeChanged,
  });

  final AnimeModel anime;
  final int episodeNumber;
  final String episodeTitle;
  final int totalEpisodes;
  final List<InlinePlayerEpisodeItem> episodes;
  final List<InlinePlayerSeasonOption> seasonOptions;
  final int selectedSeasonNumber;
  final ValueChanged<int>? onSeasonChanged;
  final bool showSidePanel;
  final int initialPositionSeconds;
  final bool isFullscreen;
  final ValueChanged<bool>? onFullscreenChanged;
  final ValueChanged<int> onEpisodeChanged;

  @override
  State<InlineAnimePlayer> createState() => _InlineAnimePlayerState();
}

class _InlineAnimePlayerState extends State<InlineAnimePlayer> {
  static const List<double> _speedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static const List<String> _standardQualities = ['1080p', '720p', '480p'];

  VideoPlayerController? _controller;
  List<DubTrackOption> _tracks = const [];
  List<KodikStudioOption> _kodikStudios = const [];
  DubTrackOption? _selectedTrack;
  KodikStudioOption? _activeKodik;
  String? _selectedQuality;
  double _playbackSpeed = 1.0;

  bool _isLoading = false;
  bool _isLoadingTracks = true;
  bool _isLoadingExtraTracks = false;
  bool _hasStartedPlayback = false;
  bool _pendingPlayWhenReady = false;
  int _pendingInitialPositionSeconds = 0;
  bool _isSwitching = false;
  String? _errorMessage;
  bool _isMuted = false;
  double _volume = 1.0;
  bool _isVolumeHovered = false;
  bool _isAutoplayMutedFallback = false;
  bool _isFullscreen = false;
  bool _showControls = true;

  int _loadToken = 0;
  VideoSearchToken? _searchToken;
  Timer? _progressTimer;
  Timer? _controlsHideTimer;
  Timer? _nextEpisodeTimer;
  SkipTimesData? _skipTimes;
  int? _nextEpisodeCountdown;
  bool _nextEpisodeCancelled = false;
  void Function()? _removeWebFullscreenListener;
  OverlayEntry? _fullscreenOverlayEntry;
  final ValueNotifier<int> _overlayTick = ValueNotifier<int>(0);

  void _notifyOverlay() {
    if (_fullscreenOverlayEntry == null) return;
    _overlayTick.value++;
  }

  @override
  void initState() {
    super.initState();
    _isFullscreen = false;
    _isMuted = false;
    _isAutoplayMutedFallback = false;
    ProfileDrawerOverlay.extraStudiosKodikNotifier
        .addListener(_onKodikToggleChanged);
    HardwareKeyboard.instance.addHandler(_handleKeyboardShortcut);
    if (kIsWeb) {
      _removeWebFullscreenListener = listenWebFullscreenChange((isFs) {
        if (!mounted) return;
        if (!isFs && _isFullscreen) {
          unawaited(_setFullscreen(false, syncNative: false));
        }
      });
    }
    _progressTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _persistWatchProgress();
    });
    _loadEpisode(
      widget.episodeNumber,
      initialPositionSeconds: widget.initialPositionSeconds,
    );
    unawaited(_loadSkipTimes(widget.episodeNumber));
    if (widget.isFullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isFullscreen) {
          unawaited(_setFullscreen(true));
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant InlineAnimePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isFullscreen != widget.isFullscreen &&
        widget.isFullscreen != _isFullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isFullscreen != _isFullscreen) {
          unawaited(_setFullscreen(widget.isFullscreen));
        }
      });
    }
    if (oldWidget.anime.id != widget.anime.id ||
        oldWidget.episodeNumber != widget.episodeNumber) {
      _persistWatchProgress();
      _cancelNextEpisodeCountdown(markCancelled: false);
      _nextEpisodeCancelled = false;
      _skipTimes = null;
      _loadEpisode(
        widget.episodeNumber,
        initialPositionSeconds: oldWidget.anime.id != widget.anime.id
            ? widget.initialPositionSeconds
            : 0,
      );
      unawaited(_loadSkipTimes(widget.episodeNumber));
    } else if (oldWidget.episodeTitle != widget.episodeTitle ||
        oldWidget.totalEpisodes != widget.totalEpisodes) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _notifyOverlay();
      });
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyboardShortcut);
    _nextEpisodeTimer?.cancel();
    ProfileDrawerOverlay.extraStudiosKodikNotifier
        .removeListener(_onKodikToggleChanged);
    _removeWebFullscreenListener?.call();
    _controlsHideTimer?.cancel();
    _fullscreenOverlayEntry?.remove();
    _fullscreenOverlayEntry = null;
    if (_isFullscreen) {
      if (kIsWeb) {
        unawaited(exitWebFullscreen());
      } else if (PlatformLayout.isMobilePlatform) {
        unawaited(_restoreMobileSystemUi());
      }
    }
    _persistWatchProgress();
    _progressTimer?.cancel();
    _searchToken?.cancel();
    final ctrl = _controller;
    _controller = null;
    ctrl?.removeListener(_onControllerTick);
    ctrl?.dispose();
    _overlayTick.dispose();
    super.dispose();
  }

  Future<void> _restoreMobileSystemUi() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
    } catch (_) {}
  }

  void _scheduleControlsAutoHide() {
    _controlsHideTimer?.cancel();
    if (_controller?.value.isPlaying != true) return;
    _controlsHideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      if (_controller?.value.isPlaying == true && !_isVolumeHovered) {
        setState(() => _showControls = false);
        _notifyOverlay();
      }
    });
  }

  void _revealControls() {
    if (!_showControls) {
      setState(() => _showControls = true);
      _notifyOverlay();
    }
    _scheduleControlsAutoHide();
  }

  void _revealFullscreenControls() => _revealControls();

  void _ensureContinuousPlaybackAfterReparent({
    required VideoPlayerController? ctrl,
    required bool wasPlaying,
    required Duration savedPosition,
  }) {
    if (ctrl == null || !ctrl.value.isInitialized) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _controller != ctrl || !ctrl.value.isInitialized) return;
      try {
        final Duration currentPos = ctrl.value.position;
        if (savedPosition.inSeconds >= 2 &&
            (currentPos.inSeconds - savedPosition.inSeconds).abs() > 2) {
          await ctrl.seekTo(savedPosition);
        }
        await ctrl.setVolume(_isMuted ? 0.0 : _volume);
        if (kIsWeb && !_isMuted) {
          unmuteActiveWebVideo();
        }
        if (wasPlaying && !ctrl.value.isPlaying) {
          await ctrl.play();
        }
      } catch (_) {}
      if (mounted) _notifyOverlay();
    });
  }

  Future<void> _setFullscreen(
    bool target, {
    bool syncNative = true,
  }) async {
    if (_isFullscreen == target) return;
    final ctrl = _controller;
    final bool wasPlaying =
        ctrl != null && ctrl.value.isInitialized && ctrl.value.isPlaying;
    final Duration savedPos =
        ctrl != null && ctrl.value.isInitialized
            ? ctrl.value.position
            : Duration.zero;

    if (target) {
      setState(() {
        _isFullscreen = true;
        _showControls = true;
      });
      _fullscreenOverlayEntry?.remove();
      _fullscreenOverlayEntry = OverlayEntry(
        builder: (overlayCtx) {
          return ValueListenableBuilder<int>(
            valueListenable: _overlayTick,
            builder: (ctx, _, __) {
              final c = _controller;
              final bool isReady = c != null && c.value.isInitialized;
              final Duration pos = isReady ? c.value.position : Duration.zero;
              final Duration dur = isReady ? c.value.duration : Duration.zero;
              final double progress = dur.inMilliseconds > 0
                  ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
                  : 0.0;
              final bool hasPrev = widget.episodeNumber > 1;
              final bool hasNext = widget.totalEpisodes > 0 &&
                  widget.episodeNumber < widget.totalEpisodes;
              return Positioned.fill(
                child: Material(
                  key: const ValueKey('inline_player_fullscreen_root'),
                  color: const Color(0xFF000000),
                  child: _buildFullscreenPlayer(
                    ctx,
                    ctrl: c,
                    isReady: isReady,
                    pos: pos,
                    dur: dur,
                    progress: progress,
                    hasPrev: hasPrev,
                    hasNext: hasNext,
                  ),
                ),
              );
            },
          );
        },
      );
      Overlay.of(context, rootOverlay: true).insert(_fullscreenOverlayEntry!);
    } else {
      _fullscreenOverlayEntry?.remove();
      _fullscreenOverlayEntry = null;
      setState(() {
        _isFullscreen = false;
        _showControls = true;
      });
    }

    widget.onFullscreenChanged?.call(target);

    if (syncNative) {
      if (kIsWeb) {
        if (target) {
          await enterWebFullscreen();
        } else {
          await exitWebFullscreen();
        }
      } else if (PlatformLayout.isMobilePlatform) {
        try {
          if (target) {
            await SystemChrome.setEnabledSystemUIMode(
              SystemUiMode.immersiveSticky,
            );
            await SystemChrome.setPreferredOrientations(const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]);
          } else {
            await _restoreMobileSystemUi();
          }
        } catch (_) {}
      }
    }

    _ensureContinuousPlaybackAfterReparent(
      ctrl: ctrl,
      wasPlaying: wasPlaying,
      savedPosition: savedPos,
    );

    _scheduleControlsAutoHide();
  }

  Future<void> _toggleFullscreen() => _setFullscreen(!_isFullscreen);

  void _onKodikToggleChanged() {
    if (!mounted) return;
    final bool enabled = ProfileDrawerOverlay.extraStudiosKodikNotifier.value;
    if (!enabled) {
      final bool wasKodik = _activeKodik != null;
      setState(() {
        _kodikStudios = const [];
        _activeKodik = null;
      });
      if (wasKodik && _tracks.isNotEmpty) {
        unawaited(_switchToTrack(_tracks.first));
      }
    } else {
      unawaited(_refreshKodikOnly());
    }
  }

  Future<void> _refreshKodikOnly() async {
    final int token = _loadToken;
    final bundle = await VideoRepository.fetchEpisodeStreams(
      widget.anime,
      widget.episodeNumber,
      includeKodik: true,
    );
    if (!mounted || token != _loadToken) return;
    setState(() {
      _kodikStudios = bundle.kodikStudios;
      if (_tracks.isEmpty && bundle.tracks.isNotEmpty) {
        _tracks = bundle.tracks;
      }
    });
  }

  Future<void> _loadSkipTimes(int epNum) async {
    try {
      final data = await ApiService.fetchEpisodeSkipTimes(
        animeId: widget.anime.id,
        episodeNumber: epNum,
      );
      if (!mounted || widget.episodeNumber != epNum) return;
      setState(() => _skipTimes = data);
    } catch (_) {}
  }

  void _cancelNextEpisodeCountdown({bool markCancelled = true}) {
    _nextEpisodeTimer?.cancel();
    _nextEpisodeTimer = null;
    if (markCancelled) _nextEpisodeCancelled = true;
    if (_nextEpisodeCountdown != null && mounted) {
      setState(() => _nextEpisodeCountdown = null);
      _notifyOverlay();
    } else {
      _nextEpisodeCountdown = null;
    }
  }

  void _maybeStartNextEpisodeCountdown(VideoPlayerController ctrl) {
    if (_nextEpisodeCancelled ||
        _nextEpisodeCountdown != null ||
        widget.episodeNumber >= widget.totalEpisodes ||
        _activeKodik != null) {
      return;
    }
    final durSec = ctrl.value.duration.inSeconds;
    final posSec = ctrl.value.position.inSeconds;
    if (durSec < 15) return;
    final remaining = durSec - posSec;
    if (remaining <= 6 && remaining >= 0) {
      _nextEpisodeCountdown = 5;
      _nextEpisodeTimer?.cancel();
      _nextEpisodeTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        final cur = _nextEpisodeCountdown;
        if (cur == null || _nextEpisodeCancelled) {
          t.cancel();
          return;
        }
        if (cur <= 1) {
          t.cancel();
          setState(() => _nextEpisodeCountdown = null);
          _notifyOverlay();
          widget.onEpisodeChanged(widget.episodeNumber + 1);
        } else {
          setState(() => _nextEpisodeCountdown = cur - 1);
          _notifyOverlay();
        }
      });
    }
  }

  bool _handleKeyboardShortcut(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus?.context?.widget is EditableText) return false;
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _activeKodik != null) {
      return false;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      if (ctrl.value.isPlaying) {
        unawaited(ctrl.pause());
      } else {
        unawaited(ctrl.play());
      }
      setState(() => _showControls = true);
      _scheduleControlsAutoHide();
      _notifyOverlay();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      final next = ctrl.value.position - const Duration(seconds: 10);
      unawaited(ctrl.seekTo(next < Duration.zero ? Duration.zero : next));
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      final dur = ctrl.value.duration;
      final next = ctrl.value.position + const Duration(seconds: 10);
      unawaited(ctrl.seekTo(next > dur ? dur : next));
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      final nextVol = (_volume + 0.1).clamp(0.0, 1.0);
      _volume = nextVol;
      _isMuted = nextVol == 0.0;
      unawaited(ctrl.setVolume(_volume));
      setState(() {});
      _notifyOverlay();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      final nextVol = (_volume - 0.1).clamp(0.0, 1.0);
      _volume = nextVol;
      _isMuted = nextVol == 0.0;
      unawaited(ctrl.setVolume(_volume));
      setState(() {});
      _notifyOverlay();
      return true;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _isMuted = !_isMuted;
      unawaited(ctrl.setVolume(_isMuted ? 0.0 : (_volume > 0 ? _volume : 1.0)));
      setState(() {});
      _notifyOverlay();
      return true;
    }
    if (key == LogicalKeyboardKey.keyF) {
      unawaited(_setFullscreen(!_isFullscreen));
      return true;
    }
    return false;
  }

  void _onControllerTick() {
    if (mounted) {
      final ctrl = _controller;
      if (ctrl != null && ctrl.value.isInitialized) {
        _maybeStartNextEpisodeCountdown(ctrl);
      }
      setState(() {});
      _notifyOverlay();
    }
  }

  void _persistWatchProgress() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final int pos = ctrl.value.position.inSeconds;
    final int dur = ctrl.value.duration.inSeconds;
    if (pos <= 0 || dur <= 0) return;
    watchHistoryState.saveProgress(
      animeId: widget.anime.id,
      title: widget.anime.displayTitle(),
      posterUrl: widget.anime.posterUrl,
      anime: widget.anime,
      episodeNumber: widget.episodeNumber,
      positionSeconds: pos,
      durationSeconds: dur,
      selectedVoiceover: _selectedTrack?.name ?? _selectedTrack?.id,
      selectedLanguage: _selectedTrack?.language,
    );
  }

  String _effectiveUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (!kIsWeb || trimmed.isEmpty) return trimmed;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return trimmed;
    }
    if (trimmed.contains('/api/proxy')) return trimmed;
    return '${ApiService.baseUrl}/proxy?url=${Uri.encodeComponent(trimmed)}';
  }

  Future<void> _disposeController() async {
    final old = _controller;
    _controller = null;
    old?.removeListener(_onControllerTick);
    await old?.dispose();
  }

  String _resolvePreviewImageUrl() {
    final matched = widget.episodes
        .where((e) => e.number == widget.episodeNumber)
        .firstOrNull;
    final String epStill = (matched?.thumbnailUrl ?? '').trim();
    if (epStill.isNotEmpty) return ApiService.webSafeImageUrl(epStill);
    final String cover = widget.anime.coverUrl.trim();
    if (cover.isNotEmpty) return ApiService.webSafeImageUrl(cover);
    final String poster = widget.anime.posterUrl.trim();
    if (poster.isNotEmpty) return ApiService.webSafeImageUrl(poster);
    return '';
  }

  List<String> _availableStandardQualitiesForSelectedTrack() {
    final track = _selectedTrack;
    if (track == null || _activeKodik != null) return const [];
    final qMap = track.qualities;
    if (qMap.isEmpty) return const [];
    final List<String> found = [];
    for (final q in _standardQualities) {
      final norm = q.replaceAll('p', '');
      final hasExact = qMap.keys.any((k) {
        final lk = k.toLowerCase();
        return lk.contains(norm) ||
            (norm == '1080' && (lk.contains('fhd') || lk.contains('full'))) ||
            (norm == '720' && lk == 'hd') ||
            (norm == '480' && lk == 'sd');
      });
      if (hasExact) found.add(q);
    }
    if (found.isEmpty) {
      return qMap.keys.take(3).toList();
    }
    return found;
  }

  Future<DubTrackOption> _pickPreferredTrack(
    List<DubTrackOption> readyTracks, {
    String? prevTrackId,
  }) async {
    final String? savedPref = prevTrackId ??
        await PreferredAudioStorage.getPreferredAudioForAnime(
          widget.anime.id,
        ) ??
        await PreferredAudioStorage.getGlobalPreferredAudio();
    final String? normPref = savedPref != null
        ? (AudioSourceRegistry.getById(savedPref)?.id ?? savedPref)
        : null;

    return (normPref != null
            ? readyTracks.where((t) => t.id == normPref).firstOrNull
            : null) ??
        readyTracks.where((t) => t.language == 'ru').firstOrNull ??
        readyTracks.first;
  }

  Future<void> _loadEpisode(
    int episodeNumber, {
    int initialPositionSeconds = 0,
  }) async {
    final int token = ++_loadToken;
    _searchToken?.cancel();
    final searchToken = VideoSearchToken(tokenId: token);
    _searchToken = searchToken;

    final String? prevTrackId = _selectedTrack?.id;
    final String? prevKodikId = _activeKodik?.id;

    setState(() {
      // Серияны басқанда АВТООЙНАТПАЙМЫЗ: тек превью + «▶ Көру» күту күйі!
      _hasStartedPlayback = false;
      _pendingPlayWhenReady = false;
      _pendingInitialPositionSeconds =
          initialPositionSeconds > 0 ? initialPositionSeconds : 0;
      _isLoading = false;
      _isLoadingTracks = true;
      _isLoadingExtraTracks = false;
      _isSwitching = false;
      _errorMessage = null;
      _activeKodik = null;
      _selectedTrack = null;
      _tracks = const [];
      _kodikStudios = const [];
      // Жаңадан ашқанда немесе серияны ауыстырғанда дыбыс міндетті түрде қосулы болсын
      _isMuted = false;
      _volume = 1.0;
      _isAutoplayMutedFallback = false;
      _showControls = true;
    });
    _notifyOverlay();

    await _disposeController();
    if (!mounted || token != _loadToken) return;

    try {
      await ProfileDrawerOverlay.ensureKodikPrefLoaded();
      final bool kodikEnabled =
          ProfileDrawerOverlay.extraStudiosKodikNotifier.value;

      // 1-ҚАДАМ (FAST-FIRST): Ең жылдам көздер (AniLibria + AnimeVost / RAM кэш)
      final EpisodeStreamsBundle fastBundle =
          await VideoRepository.fetchEpisodeStreams(
        widget.anime,
        episodeNumber,
        includeKodik: kodikEnabled,
        fast: true,
        cancelToken: searchToken,
      );

      if (!mounted || token != _loadToken) return;

      final List<DubTrackOption> fastTracks =
          fastBundle.tracks.where((t) => t.hasStream).toList();
      final List<KodikStudioOption> fastKodik =
          kodikEnabled ? fastBundle.kodikStudios : const [];

      DubTrackOption? initialTrack;
      String? initialQuality;
      KodikStudioOption? initialKodik;

      if (kodikEnabled && prevKodikId != null && fastKodik.isNotEmpty) {
        initialKodik =
            fastKodik.where((k) => k.id == prevKodikId).firstOrNull;
      }
      if (initialKodik == null && fastTracks.isNotEmpty) {
        initialTrack = await _pickPreferredTrack(
          fastTracks,
          prevTrackId: prevTrackId,
        );
        if (!mounted || token != _loadToken) return;
        initialQuality =
            initialTrack.toStreamResult().pickClosestQuality(_selectedQuality);
      } else if (initialKodik == null && kodikEnabled && fastKodik.isNotEmpty) {
        initialKodik = fastKodik.first;
      }

      final bool shouldFetchExtra =
          fastBundle.hasMoreSources || fastTracks.isEmpty;

      setState(() {
        _tracks = fastTracks;
        _kodikStudios = fastKodik;
        _selectedTrack = initialTrack;
        _selectedQuality = initialQuality;
        _activeKodik = initialKodik;
        _isLoadingTracks = false;
        _isLoadingExtraTracks = shouldFetchExtra;
      });
      _notifyOverlay();

      if (_pendingPlayWhenReady &&
          (_selectedTrack != null || _activeKodik != null)) {
        _pendingPlayWhenReady = false;
        unawaited(_startPlaybackFromPreview());
      }

      // 2-ҚАДАМ (АРТҚЫ ПЛАН): SovetRomantica / AllAnime / Anify-Miruro көздерін толықтыру
      if (shouldFetchExtra) {
        unawaited(
          _fetchExtraSourcesInBackground(
            episodeNumber: episodeNumber,
            token: token,
            kodikEnabled: kodikEnabled,
            prevTrackId: prevTrackId,
            searchToken: searchToken,
          ),
        );
      } else if (fastTracks.isEmpty && fastKodik.isEmpty) {
        setState(() {
          _errorMessage = AppLocalizations.t('player_episode_unavailable');
        });
        _notifyOverlay();
      }
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _isLoading = false;
        _isLoadingTracks = false;
        _isLoadingExtraTracks = false;
        _errorMessage = AppLocalizations.t('player_episode_unavailable');
      });
      _notifyOverlay();
    }
  }

  Future<void> _fetchExtraSourcesInBackground({
    required int episodeNumber,
    required int token,
    required bool kodikEnabled,
    required String? prevTrackId,
    required VideoSearchToken searchToken,
  }) async {
    try {
      final EpisodeStreamsBundle extraBundle =
          await VideoRepository.fetchEpisodeStreams(
        widget.anime,
        episodeNumber,
        includeKodik: kodikEnabled && _kodikStudios.isEmpty,
        extra: true,
        cancelToken: searchToken,
      );
      if (!mounted || token != _loadToken) return;

      final List<DubTrackOption> merged = List<DubTrackOption>.from(_tracks);
      final Set<String> seenIds = merged.map((t) => t.id).toSet();
      for (final t in extraBundle.tracks) {
        if (t.hasStream && seenIds.add(t.id)) {
          merged.add(t);
        }
      }

      final List<KodikStudioOption> mergedKodik = _kodikStudios.isNotEmpty
          ? _kodikStudios
          : (kodikEnabled ? extraBundle.kodikStudios : const []);

      DubTrackOption? nextTrack = _selectedTrack;
      String? nextQuality = _selectedQuality;
      KodikStudioOption? nextKodik = _activeKodik;

      // Пайдаланушының қазіргі таңдауын БҰЗБАЙМЫЗ; тек бос болса ғана таңдаймыз
      if (nextTrack == null && nextKodik == null) {
        if (merged.isNotEmpty) {
          nextTrack = await _pickPreferredTrack(
            merged,
            prevTrackId: prevTrackId,
          );
          if (!mounted || token != _loadToken) return;
          nextQuality =
              nextTrack.toStreamResult().pickClosestQuality(_selectedQuality);
        } else if (mergedKodik.isNotEmpty) {
          nextKodik = mergedKodik.first;
        }
      }

      setState(() {
        _tracks = merged;
        _kodikStudios = mergedKodik;
        _selectedTrack = nextTrack;
        _selectedQuality = nextQuality;
        _activeKodik = nextKodik;
        _isLoadingExtraTracks = false;
        if (merged.isEmpty && mergedKodik.isEmpty && _hasStartedPlayback) {
          _isLoading = false;
          _errorMessage = AppLocalizations.t('player_episode_unavailable');
        }
      });
      _notifyOverlay();

      if (_pendingPlayWhenReady &&
          (_selectedTrack != null || _activeKodik != null)) {
        _pendingPlayWhenReady = false;
        unawaited(_startPlaybackFromPreview());
      } else if (_pendingPlayWhenReady &&
          merged.isEmpty &&
          mergedKodik.isEmpty) {
        _pendingPlayWhenReady = false;
        setState(() {
          _isLoading = false;
          _errorMessage = AppLocalizations.t('player_episode_unavailable');
        });
        _notifyOverlay();
      }
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() => _isLoadingExtraTracks = false);
      _notifyOverlay();
    }
  }

  /// Тек пайдаланушы «▶ Көру (Play)» батырмасын басқанда ғана VideoPlayerController құрып ойнатуды бастайды.
  Future<void> _startPlaybackFromPreview() async {
    if (_activeKodik != null) {
      setState(() {
        _hasStartedPlayback = true;
        _isLoading = false;
        _errorMessage = null;
      });
      _notifyOverlay();
      return;
    }

    final track = _selectedTrack;
    if (track == null) {
      if (_isLoadingTracks || _isLoadingExtraTracks) {
        setState(() {
          _pendingPlayWhenReady = true;
          _hasStartedPlayback = true;
          _isLoading = true;
          _errorMessage = null;
        });
        _notifyOverlay();
      } else {
        setState(() {
          _hasStartedPlayback = true;
          _isLoading = false;
          _errorMessage = AppLocalizations.t('player_episode_unavailable');
        });
        _notifyOverlay();
      }
      return;
    }

    final int token = _loadToken;
    final int resumeSec = _pendingInitialPositionSeconds;
    _pendingInitialPositionSeconds = 0;

    setState(() {
      _hasStartedPlayback = true;
      _isLoading = true;
      _errorMessage = null;
      _isMuted = false;
      _volume = _volume <= 0.05 ? 1.0 : _volume;
      _isAutoplayMutedFallback = false;
    });
    _notifyOverlay();

    await _initVideoForTrack(
      track,
      token: token,
      preferredQualityOverride: _selectedQuality,
      startAt: resumeSec > 0 ? Duration(seconds: resumeSec) : null,
      autoPlay: true,
    );
  }

  Future<void> _initVideoForTrack(
    DubTrackOption track, {
    required int token,
    String? preferredQualityOverride,
    Duration? startAt,
    required bool autoPlay,
  }) async {
    final res = track.toStreamResult();
    final String? quality = res.pickClosestQuality(
      preferredQualityOverride ?? _selectedQuality,
    );
    final String rawUrl =
        (quality != null ? res.qualities[quality] : null) ??
            res.preferredUrl ??
            track.videoUrl;
    if (rawUrl.isEmpty) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _isLoading = false;
        _isSwitching = false;
        _errorMessage = AppLocalizations.t('player_episode_unavailable');
      });
      return;
    }

    final String url = _effectiveUrl(rawUrl);
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(url),
      httpHeaders: (kIsWeb && url.contains('/api/proxy'))
          ? const {}
          : track.headers,
    );

    try {
      await controller.initialize().timeout(const Duration(seconds: 15));
      if (!mounted || token != _loadToken) {
        await controller.dispose();
        return;
      }

      if (startAt != null && startAt > Duration.zero) {
        final dur = controller.value.duration;
        if (dur == Duration.zero || startAt < dur) {
          await controller.seekTo(startAt);
        }
      }

      await controller.setVolume(_isMuted ? 0.0 : 1.0);
      if (kIsWeb && !_isMuted) {
        unmuteActiveWebVideo();
      }
      await controller.setPlaybackSpeed(_playbackSpeed);
      await _disposeController();
      controller.addListener(_onControllerTick);
      _controller = controller;

      if (autoPlay) {
        try {
          await controller.setVolume(_isMuted ? 0.0 : 1.0);
          if (kIsWeb && !_isMuted) {
            unmuteActiveWebVideo();
          }
          await controller.play();
          _isAutoplayMutedFallback = false;
        } catch (_) {
          // Вебте браузер автоойнату саясаты дыбысты ойнатуды бұғаттаған жағдайда ғана:
          // уақытша дыбыссыз ойнатып, видео үстінде «🔊 Дыбысты қосу» батырмасын көрсетеміз
          if (kIsWeb) {
            try {
              _isMuted = true;
              _isAutoplayMutedFallback = true;
              await controller.setVolume(0.0);
              await controller.play();
            } catch (_) {}
          }
        }
      }

      if (!mounted || token != _loadToken) return;
      setState(() {
        _activeKodik = null;
        _selectedTrack = track;
        _selectedQuality = quality;
        _isLoading = false;
        _isSwitching = false;
        _errorMessage = null;
      });
      _notifyOverlay();
      if (autoPlay) {
        _scheduleControlsAutoHide();
      }
    } catch (_) {
      await controller.dispose();
      if (!mounted || token != _loadToken) return;
      setState(() {
        _isLoading = false;
        _isSwitching = false;
        _errorMessage = AppLocalizations.t('player_episode_unavailable');
      });
      _notifyOverlay();
    }
  }

  Future<void> _switchToTrack(DubTrackOption track) async {
    if (_activeKodik == null && _selectedTrack?.id == track.id) return;
    PreferredAudioStorage.setPreferredAudioForAnime(widget.anime.id, track.id);
    PreferredAudioStorage.setGlobalPreferredAudio(track.id);

    // Егер видео әлі басталмаған (превью) болса — контроллерді бекерге құрмай, тек күйді жаңартамыз!
    if (!_hasStartedPlayback) {
      final String? nextQuality =
          track.toStreamResult().pickClosestQuality(_selectedQuality);
      setState(() {
        _activeKodik = null;
        _selectedTrack = track;
        _selectedQuality = nextQuality;
        _errorMessage = null;
      });
      _notifyOverlay();
      return;
    }

    final int token = ++_loadToken;
    final Duration pos =
        (_controller != null && _controller!.value.isInitialized)
            ? _controller!.value.position
            : Duration.zero;
    final bool wasPlaying = _controller?.value.isPlaying ?? true;

    setState(() {
      _isSwitching = true;
      _errorMessage = null;
    });

    await _initVideoForTrack(
      track,
      token: token,
      startAt: pos,
      autoPlay: wasPlaying,
    );
  }

  Future<void> _switchToQuality(String targetQuality) async {
    final track = _selectedTrack;
    if (track == null || _activeKodik != null) return;
    final res = track.toStreamResult();
    final String? resolvedKey = _matchQualityKey(res.qualities, targetQuality);
    if (resolvedKey == null || resolvedKey == _selectedQuality) {
      setState(() => _selectedQuality = targetQuality);
      return;
    }

    // Превью күйінде контроллер құрмай, тек таңдалған сапаны жаңартамыз!
    if (!_hasStartedPlayback) {
      setState(() => _selectedQuality = resolvedKey);
      _notifyOverlay();
      return;
    }

    final int token = ++_loadToken;
    final Duration pos =
        (_controller != null && _controller!.value.isInitialized)
            ? _controller!.value.position
            : Duration.zero;
    final bool wasPlaying = _controller?.value.isPlaying ?? true;

    setState(() {
      _isSwitching = true;
      _errorMessage = null;
    });

    await _initVideoForTrack(
      track,
      token: token,
      preferredQualityOverride: resolvedKey,
      startAt: pos,
      autoPlay: wasPlaying,
    );
  }

  String? _matchQualityKey(Map<String, String> qualities, String desired) {
    if (qualities.isEmpty) return null;
    final norm = desired.toLowerCase().replaceAll('p', '').trim();
    for (final key in qualities.keys) {
      if (key.toLowerCase().contains(norm)) return key;
    }
    if (norm == '1080') {
      for (final key in qualities.keys) {
        if (key.toLowerCase().contains('fhd') ||
            key.toLowerCase().contains('full')) {
          return key;
        }
      }
    }
    if (norm == '720') {
      for (final key in qualities.keys) {
        if (key.toLowerCase() == 'hd') return key;
      }
    }
    if (norm == '480') {
      for (final key in qualities.keys) {
        if (key.toLowerCase() == 'sd') return key;
      }
    }
    return qualities.keys.first;
  }

  String _normalizedSelectedQualityLabel() {
    final q = (_selectedQuality ?? '').toLowerCase();
    if (q.contains('1080') || q.contains('fhd')) return '1080p';
    if (q.contains('720') || q == 'hd') return '720p';
    if (q.contains('480') || q == 'sd') return '480p';
    final track = _selectedTrack;
    if (track != null && track.qualities.isNotEmpty) {
      final first = track.qualities.keys.first.toLowerCase();
      if (first.contains('1080') || first.contains('fhd')) return '1080p';
      if (first.contains('720') || first == 'hd') return '720p';
      if (first.contains('480') || first == 'sd') return '480p';
    }
    return '720p';
  }

  Future<void> _setPlaybackSpeed(double speed) async {
    setState(() => _playbackSpeed = speed);
    final ctrl = _controller;
    if (ctrl != null && ctrl.value.isInitialized) {
      try {
        await ctrl.setPlaybackSpeed(speed);
      } catch (_) {}
    }
  }

  Future<void> _seekBySeconds(int deltaSeconds) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final Duration dur = ctrl.value.duration;
    final int targetMs = (ctrl.value.position.inMilliseconds +
            deltaSeconds * 1000)
        .clamp(0, dur.inMilliseconds > 0 ? dur.inMilliseconds : 1 << 30);
    await ctrl.seekTo(Duration(milliseconds: targetMs));
    _revealFullscreenControls();
  }

  Future<void> _switchToKodik(KodikStudioOption studio) async {
    if (!_hasStartedPlayback) {
      setState(() {
        _activeKodik = studio;
        _isLoading = false;
        _isSwitching = false;
        _errorMessage = null;
      });
      _notifyOverlay();
      return;
    }
    ++_loadToken;
    await _disposeController();
    if (!mounted) return;
    setState(() {
      _activeKodik = studio;
      _isLoading = false;
      _isSwitching = false;
      _errorMessage = null;
    });
    _notifyOverlay();
  }

  Future<void> _showReportVideoDialog() async {
    _revealFullscreenControls();
    final List<String> reasons = [
      AppLocalizations.t('player_report_reason_not_playing'),
      AppLocalizations.t('player_report_reason_no_audio'),
      AppLocalizations.t('player_report_reason_wrong_ep'),
      AppLocalizations.t('player_report_reason_quality'),
    ];
    String selectedReason = reasons.first;
    bool isSubmitting = false;
    bool isSent = false;

    final bool? sent = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF121218),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
              ),
              titlePadding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
              contentPadding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
              title: Row(
                children: [
                  const Icon(
                    Icons.flag_outlined,
                    color: Color(0xFF910029),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      AppLocalizations.t('player_report_title'),
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 310,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                      child: Text(
                        '${widget.anime.displayTitle()} • ${AppLocalizations.tp('episode_number', {'num': '${widget.episodeNumber}'})} (${_activeKodik?.studio ?? _selectedTrack?.name ?? 'AniLibria'})',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.lato(
                          color: Colors.white60,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    for (final reason in reasons)
                      _buildMenuOptionTile(
                        label: reason,
                        selected: selectedReason == reason,
                        onTap: () {
                          if (isSubmitting) return;
                          setDialogState(() => selectedReason = reason);
                        },
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed:
                      isSubmitting ? null : () => Navigator.of(dialogCtx).pop(false),
                  child: Text(
                    AppLocalizations.t('cancel'),
                    style: GoogleFonts.lato(
                      color: Colors.white60,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ElevatedButton(
                  onPressed: (isSubmitting || isSent)
                      ? null
                      : () async {
                          setDialogState(() => isSubmitting = true);
                          final ok = await ApiService.submitVideoReport(
                            animeId: widget.anime.id,
                            animeTitle: widget.anime.displayTitle(),
                            episode: widget.episodeNumber,
                            voiceover: _activeKodik?.studio ??
                                _selectedTrack?.name ??
                                'AniLibria',
                            reason: selectedReason,
                          );
                          if (!dialogCtx.mounted) return;
                          if (ok) {
                            setDialogState(() {
                              isSubmitting = false;
                              isSent = true;
                            });
                            await Future<void>.delayed(
                              const Duration(milliseconds: 950),
                            );
                            if (dialogCtx.mounted) {
                              Navigator.of(dialogCtx).pop(true);
                            }
                          } else {
                            Navigator.of(dialogCtx).pop(false);
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isSent
                        ? const Color(0xFF16A34A)
                        : const Color(0xFF910029),
                    disabledBackgroundColor: isSent
                        ? const Color(0xFF16A34A)
                        : const Color(0xFF910029).withValues(alpha: 0.6),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    elevation: 0,
                  ),
                  child: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : isSent
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.check_rounded, size: 16),
                                const SizedBox(width: 6),
                                Text(
                                  AppLocalizations.t('sent_short'),
                                  style: GoogleFonts.montserrat(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            )
                          : Text(
                              AppLocalizations.t('player_report_send_btn'),
                              style: GoogleFonts.montserrat(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || sent == null) return;
    if (!sent) {
      ArigatoTopNotice.show(
        context,
        message: AppLocalizations.t('error_state_generic'),
        isError: true,
      );
    }
  }

  Widget _buildReportVideoButton({bool compact = false}) {
    return InkWell(
      onTap: _showReportVideoDialog,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.flag_outlined,
              color: Colors.white70,
              size: 14,
            ),
            if (!compact) ...[
              const SizedBox(width: 6),
              Text(
                AppLocalizations.t('player_wrong_video'),
                style: GoogleFonts.lato(
                  color: Colors.white70,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _handleCastTap() async {
    _revealFullscreenControls();
    if (kIsWeb) {
      final bool triggered = await triggerWebRemotePlaybackPrompt();
      if (triggered) return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF121218),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          ),
          title: Row(
            children: [
              const Icon(
                Icons.cast_connected_rounded,
                color: Color(0xFF910029),
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  AppLocalizations.t('player_cast_title'),
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Smart TV, Chromecast немесе AirPlay құрылғыларымен бір Wi-Fi желісінде екеніңізге көз жеткізіңіз.',
                style: GoogleFonts.lato(
                  color: Colors.white70,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.tv_rounded,
                      color: Colors.white54,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        kIsWeb
                            ? 'Браузер мәзірінен «Трансляция / Cast» немесе AirPlay белгішесін таңдаңыз.'
                            : 'Құрылғының басқару орталығынан Screen Mirroring / Cast таңдаңыз.',
                        style: GoogleFonts.lato(
                          color: Colors.white60,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF910029),
              ),
              child: Text(
                'Жабу',
                style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showVoiceoverMenu() async {
    _revealFullscreenControls();
    final bool showKodik =
        ProfileDrawerOverlay.extraStudiosKodikNotifier.value &&
            _kodikStudios.isNotEmpty;
    if (_tracks.isEmpty && !showKodik) return;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF121218),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          ),
          titlePadding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
          contentPadding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
          title: Row(
            children: [
              const Icon(
                Icons.record_voice_over_rounded,
                color: Color(0xFF910029),
                size: 20,
              ),
              const SizedBox(width: 10),
              Text(
                AppLocalizations.t('player_audio_lang_label'),
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 300,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final track in _tracks)
                    _buildMenuOptionTile(
                      label: '${track.flagEmoji} ${track.name}',
                      selected: _activeKodik == null &&
                          _selectedTrack?.id == track.id,
                      onTap: () {
                        Navigator.of(dialogCtx).pop();
                        unawaited(_switchToTrack(track));
                      },
                    ),
                  if (showKodik) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
                      child: Text(
                        AppLocalizations.t('player_kodik_studios_header'),
                        style: GoogleFonts.lato(
                          color: Colors.white54,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    for (final studio in _kodikStudios)
                      _buildMenuOptionTile(
                        label: studio.studio,
                        selected: _activeKodik?.id == studio.id,
                        onTap: () {
                          Navigator.of(dialogCtx).pop();
                          unawaited(_switchToKodik(studio));
                        },
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showSettingsMenu() async {
    _revealFullscreenControls();
    final String activeQuality = _normalizedSelectedQualityLabel();
    final Map<String, String> availableMap = _selectedTrack?.qualities ?? const {};

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF121218),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
              ),
              titlePadding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
              contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              title: Row(
                children: [
                  const Icon(
                    Icons.settings_rounded,
                    color: Color(0xFF910029),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    AppLocalizations.t('nav_settings'),
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 310,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppLocalizations.t('player_quality_label'),
                        style: GoogleFonts.lato(
                          color: Colors.white60,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final q in _standardQualities)
                            _buildCompactPill(
                              label: q,
                              selected: activeQuality == q,
                              enabled: _activeKodik == null &&
                                  (availableMap.isEmpty ||
                                      _matchQualityKey(availableMap, q) != null),
                              onTap: () {
                                Navigator.of(dialogCtx).pop();
                                unawaited(_switchToQuality(q));
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        AppLocalizations.t('player_speed_label'),
                        style: GoogleFonts.lato(
                          color: Colors.white60,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final speed in _speedOptions)
                            _buildCompactPill(
                              label: '${speed}x',
                              selected: (_playbackSpeed - speed).abs() < 0.01,
                              enabled: _activeKodik == null,
                              onTap: () {
                                unawaited(_setPlaybackSpeed(speed));
                                setDialogState(() {});
                                Navigator.of(dialogCtx).pop();
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMenuOptionTile({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF910029).withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? const Color(0xFF910029)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.lato(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_rounded,
                color: Color(0xFFFF4D79),
                size: 18,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactPill({
    required String label,
    required bool selected,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF910029)
              : Colors.white.withValues(alpha: enabled ? 0.08 : 0.03),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? const Color(0xFF910029)
                : Colors.white.withValues(alpha: enabled ? 0.16 : 0.06),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.lato(
            color: enabled ? Colors.white : Colors.white38,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  String _formatTime(Duration d) {
    final int totalSec = d.inSeconds.clamp(0, 359999);
    final int m = totalSec ~/ 60;
    final int s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _unmuteFromOverlay() async {
    final ctrl = _controller;
    setState(() {
      _isMuted = false;
      _volume = _volume <= 0.05 ? 1.0 : _volume;
      _isAutoplayMutedFallback = false;
    });
    if (ctrl != null && ctrl.value.isInitialized) {
      try {
        await ctrl.setVolume(_volume);
        if (kIsWeb) {
          unmuteActiveWebVideo();
        }
        if (!ctrl.value.isPlaying) {
          await ctrl.play();
        }
      } catch (_) {}
    }
    _notifyOverlay();
    _scheduleControlsAutoHide();
  }

  double _computeBufferedProgress(VideoPlayerController? ctrl, Duration dur) {
    if (ctrl == null || !ctrl.value.isInitialized || dur.inMilliseconds <= 0) {
      return 0.0;
    }
    final ranges = ctrl.value.buffered;
    if (ranges.isEmpty) return 0.0;
    int maxEndMs = 0;
    for (final r in ranges) {
      if (r.end.inMilliseconds > maxEndMs) {
        maxEndMs = r.end.inMilliseconds;
      }
    }
    return (maxEndMs / dur.inMilliseconds).clamp(0.0, 1.0);
  }

  Widget _buildPreviewPlayOverlay() {
    final String previewImg = _resolvePreviewImageUrl();
    final List<String> availableQualities =
        _availableStandardQualitiesForSelectedTrack();
    final String activeQualityLabel = _normalizedSelectedQualityLabel();
    final String activeDubName = _activeKodik?.studio ??
        _selectedTrack?.name ??
        '';
    final bool hasResume = _pendingInitialPositionSeconds > 0;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (previewImg.isNotEmpty)
          CachedNetworkImage(
            imageUrl: previewImg,
            fit: BoxFit.cover,
            placeholder: (_, __) => const PosterShimmerPlaceholder(),
            errorWidget: (_, __, ___) =>
                const ColoredBox(color: Color(0xFF0A0A0E)),
          )
        else
          const ColoredBox(color: Color(0xFF0A0A0E)),

        // Қараңғылатылған кинотеатр градиенті
        Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.center,
              radius: 0.95,
              colors: [
                Colors.black.withValues(alpha: 0.38),
                Colors.black.withValues(alpha: 0.80),
              ],
            ),
          ),
        ),

        // Ортадағы ірі «▶ Көру» батырмасы және дайын сапа таңдағышы
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: const ValueKey('inline_player_preview_play_btn'),
                    onTap: _startPlaybackFromPreview,
                    customBorder: const StadiumBorder(),
                    child: Container(
                      height: 54,
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      decoration: ShapeDecoration(
                        color: const Color(0xFF910029),
                        shape: const StadiumBorder(),
                        shadows: [
                          BoxShadow(
                            color: const Color(0xFF910029)
                                .withValues(alpha: 0.55),
                            blurRadius: 22,
                            spreadRadius: 2,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 30,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            hasResume
                                ? '${AppLocalizations.t('watch_now')} • ${_formatTime(Duration(seconds: _pendingInitialPositionSeconds))}'
                                : AppLocalizations.t('watch_now'),
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (_isLoadingTracks)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ShimmerBox(
                        width: 82,
                        height: 28,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      ShimmerBox(
                        width: 74,
                        height: 28,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      ShimmerBox(
                        width: 68,
                        height: 28,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ],
                  )
                else if (availableQualities.isNotEmpty || activeDubName.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (activeDubName.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                          child: Text(
                            activeDubName,
                            style: GoogleFonts.lato(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      for (final q in availableQualities)
                        InkWell(
                          onTap: () => _switchToQuality(q),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: activeQualityLabel == q
                                  ? const Color(0xFF910029)
                                  : Colors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: activeQualityLabel == q
                                    ? const Color(0xFF910029)
                                    : Colors.white.withValues(alpha: 0.18),
                              ),
                            ),
                            child: Text(
                              q,
                              style: GoogleFonts.lato(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: activeQualityLabel == q
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVideoSurface({
    required VideoPlayerController? ctrl,
    required bool isReady,
  }) {
    if (!_hasStartedPlayback) {
      return _buildPreviewPlayOverlay();
    }
    return Container(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_activeKodik != null)
            KodikEmbedPlayer(
              embedUrl: _activeKodik!.embedUrl,
              studioName: _activeKodik!.studio,
            )
          else if (isReady && ctrl != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (!_showControls) {
                  _revealControls();
                  return;
                }
                if (ctrl.value.isPlaying) {
                  ctrl.pause();
                  _persistWatchProgress();
                  _controlsHideTimer?.cancel();
                  setState(() => _showControls = true);
                } else {
                  if (!_isMuted) {
                    unawaited(ctrl.setVolume(_volume));
                    if (kIsWeb) unmuteActiveWebVideo();
                  }
                  ctrl.play();
                  _scheduleControlsAutoHide();
                }
                _notifyOverlay();
              },
              child: Center(
                child: AspectRatio(
                  aspectRatio: ctrl.value.aspectRatio > 0
                      ? ctrl.value.aspectRatio
                      : 16 / 9,
                  child: VideoPlayer(ctrl),
                ),
              ),
            ),
          if (_isAutoplayMutedFallback &&
              _isMuted &&
              isReady &&
              _activeKodik == null)
            Positioned(
              top: 64,
              left: 20,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _unmuteFromOverlay,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF910029),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.volume_up_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          AppLocalizations.t('player_unmute_btn'),
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_isLoading)
            const Positioned.fill(
              child: PlayerCinemaSkeleton(
                borderRadius: BorderRadius.zero,
              ),
            )
          else if (_errorMessage != null && _activeKodik == null)
            ColoredBox(
              color: const Color(0xFF09090C),
              child: Center(
                child: AppErrorState(
                  type: AppErrorType.notFound,
                  messageOverride: _errorMessage,
                  onRetry: () => _loadEpisode(widget.episodeNumber),
                ),
              ),
            ),
          if (_isSwitching)
            const Positioned.fill(
              child: PlayerCinemaSkeleton(
                borderRadius: BorderRadius.zero,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGlassCapsuleButton({
    required IconData icon,
    required VoidCallback? onTap,
    String? label,
    String? tooltip,
    double iconSize = 18,
    bool compact = false,
  }) {
    final Widget pill = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Container(
          height: compact ? 32 : 34,
          padding: EdgeInsets.symmetric(
            horizontal: label != null ? (compact ? 10 : 12) : (compact ? 8 : 10),
          ),
          decoration: ShapeDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            shape: const StadiumBorder(
              side: BorderSide(color: Colors.white12, width: 1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: iconSize),
              if (label != null) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 96),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (tooltip != null && tooltip.isNotEmpty) {
      return Tooltip(message: tooltip, child: pill);
    }
    return pill;
  }

  Widget _buildCinemaControlsRow({
    required BuildContext context,
    required VideoPlayerController? ctrl,
    required bool isReady,
    required Duration pos,
    required Duration dur,
    required bool isNarrow,
    required bool showTimeText,
  }) {
    final String activeDubLabel = _activeKodik?.studio ??
        _selectedTrack?.name ??
        'Озвучка';
    final bool isPlaying = isReady && ctrl!.value.isPlaying;

    return Row(
      children: [
        // СОЛ ЖАҚ: Play/Pause, -10с/+10с, Hover Volume Slider, Уақыт (04:12 / 24:59)
        if (_activeKodik == null) ...[
          IconButton(
            tooltip: isPlaying ? 'Пауза' : 'Ойнату',
            onPressed: !_hasStartedPlayback
                ? _startPlaybackFromPreview
                : (isReady
                    ? () {
                        if (ctrl!.value.isPlaying) {
                          ctrl.pause();
                          _persistWatchProgress();
                          _controlsHideTimer?.cancel();
                          setState(() => _showControls = true);
                        } else {
                          if (!_isMuted) {
                            unawaited(ctrl.setVolume(_volume));
                            if (kIsWeb) unmuteActiveWebVideo();
                          }
                          ctrl.play();
                          _scheduleControlsAutoHide();
                        }
                        _notifyOverlay();
                      }
                    : null),
            icon: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: Colors.white,
              size: isNarrow ? 26 : 30,
            ),
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(
              minWidth: isNarrow ? 34 : 38,
              minHeight: isNarrow ? 34 : 38,
            ),
          ),
          IconButton(
            tooltip: '-10 сек',
            onPressed: isReady ? () => _seekBySeconds(-10) : null,
            icon: Icon(
              Icons.replay_10_rounded,
              color: Colors.white.withValues(alpha: 0.88),
              size: isNarrow ? 20 : 22,
            ),
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(
              minWidth: isNarrow ? 30 : 34,
              minHeight: 34,
            ),
          ),
          IconButton(
            tooltip: '+10 сек',
            onPressed: isReady ? () => _seekBySeconds(10) : null,
            icon: Icon(
              Icons.forward_10_rounded,
              color: Colors.white.withValues(alpha: 0.88),
              size: isNarrow ? 20 : 22,
            ),
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(
              minWidth: isNarrow ? 30 : 34,
              minHeight: 34,
            ),
          ),

          // Динамик иконкасы + меңзер апарғанда жанынан ашылатын дыбыс жолағы
          MouseRegion(
            onEnter: (_) {
              if (!isNarrow) {
                setState(() => _isVolumeHovered = true);
                _notifyOverlay();
              }
            },
            onExit: (_) {
              if (_isVolumeHovered) {
                setState(() => _isVolumeHovered = false);
                _notifyOverlay();
                _scheduleControlsAutoHide();
              }
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: _isMuted
                      ? AppLocalizations.t('player_unmute_btn')
                      : AppLocalizations.t('player_mute_btn'),
                  onPressed: isReady
                      ? () {
                          final bool nextMuted = !_isMuted;
                          setState(() {
                            _isMuted = nextMuted;
                            if (!nextMuted) {
                              _isAutoplayMutedFallback = false;
                              if (_volume <= 0.05) _volume = 1.0;
                            }
                          });
                          ctrl!.setVolume(nextMuted ? 0.0 : _volume);
                          if (kIsWeb && !nextMuted) {
                            unmuteActiveWebVideo();
                          }
                          _notifyOverlay();
                          _revealControls();
                        }
                      : null,
                  icon: Icon(
                    (_isMuted || _volume <= 0.01)
                        ? Icons.volume_off_rounded
                        : (_volume < 0.5
                            ? Icons.volume_down_rounded
                            : Icons.volume_up_rounded),
                    color: Colors.white.withValues(alpha: 0.9),
                    size: isNarrow ? 20 : 22,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: BoxConstraints(
                    minWidth: isNarrow ? 30 : 34,
                    minHeight: 34,
                  ),
                ),
                if (!isNarrow)
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: _isVolumeHovered
                        ? SizedBox(
                            width: 76,
                            height: 28,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 5.5,
                                ),
                                activeTrackColor: const Color(0xFF910029),
                                inactiveTrackColor: Colors.white24,
                                thumbColor: Colors.white,
                                overlayShape: SliderComponentShape.noOverlay,
                              ),
                              child: Slider(
                                value: _isMuted ? 0.0 : _volume.clamp(0.0, 1.0),
                                onChanged: isReady
                                    ? (v) {
                                        setState(() {
                                          _volume = v;
                                          _isMuted = v <= 0.01;
                                          if (!_isMuted) {
                                            _isAutoplayMutedFallback = false;
                                          }
                                        });
                                        ctrl!.setVolume(_isMuted ? 0.0 : v);
                                        if (kIsWeb && !_isMuted) {
                                          unmuteActiveWebVideo();
                                        }
                                        _notifyOverlay();
                                      }
                                    : null,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),

          if (showTimeText) ...[
            const SizedBox(width: 8),
            Text(
              '${_formatTime(pos)} / ${_formatTime(dur)}',
              style: GoogleFonts.lato(
                color: Colors.white.withValues(alpha: 0.9),
                fontSize: isNarrow ? 11 : 12.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],

        const Spacer(),

        // ОҢ ЖАҚ: Мөлдір әйнек стиліндегі капсула батырмалар
        if (_tracks.isNotEmpty || _kodikStudios.isNotEmpty) ...[
          _buildGlassCapsuleButton(
            icon: Icons.record_voice_over_rounded,
            label: isNarrow ? null : activeDubLabel,
            tooltip: AppLocalizations.t('player_audio_lang_label'),
            iconSize: isNarrow ? 16 : 17,
            compact: isNarrow,
            onTap: _showVoiceoverMenu,
          ),
          SizedBox(width: isNarrow ? 6 : 8),
        ],

        if (_activeKodik == null) ...[
          _buildGlassCapsuleButton(
            icon: Icons.settings_rounded,
            tooltip: AppLocalizations.t('nav_settings'),
            iconSize: isNarrow ? 16 : 18,
            compact: isNarrow,
            onTap: _showSettingsMenu,
          ),
          SizedBox(width: isNarrow ? 6 : 8),
        ],

        _buildGlassCapsuleButton(
          icon: Icons.cast_rounded,
          tooltip: 'Cast / AirPlay',
          iconSize: isNarrow ? 16 : 18,
          compact: isNarrow,
          onTap: _handleCastTap,
        ),
        SizedBox(width: isNarrow ? 6 : 8),

        _buildGlassCapsuleButton(
          icon: _isFullscreen
              ? Icons.fullscreen_exit_rounded
              : Icons.fullscreen_rounded,
          tooltip: _isFullscreen
              ? 'Толық экраннан шығу'
              : AppLocalizations.t('player_fullscreen_btn'),
          iconSize: isNarrow ? 18 : 20,
          compact: isNarrow,
          onTap: _toggleFullscreen,
        ),
      ],
    );
  }

  /// Бірыңғай `Stack(fit: StackFit.expand)` кинотеатр плеері:
  /// - Видео: `Positioned.fill`
  /// - Жоғарғы градиент панель: `Positioned(top: 0, left: 0, right: 0)`
  List<Widget> _buildSkipAndNextEpisodeOverlays(
    VideoPlayerController ctrl, {
    required bool isNarrow,
  }) {
    final List<Widget> overlays = [];
    final double posSec = ctrl.value.position.inMilliseconds / 1000.0;
    final skip = _skipTimes;

    // 1. AniSkip: Опенинг / Эндинг өткізу батырмасы
    String? skipLabel;
    double? skipTargetSec;
    if (skip != null) {
      if (skip.hasOp && posSec >= skip.opStart! && posSec < skip.opEnd! - 1) {
        skipLabel = AppLocalizations.t('player_skip_opening');
        skipTargetSec = skip.opEnd!;
      } else if (skip.hasEd &&
          posSec >= skip.edStart! &&
          posSec < skip.edEnd! - 1) {
        skipLabel = AppLocalizations.t('player_skip_ending');
        skipTargetSec = skip.edEnd!;
      }
    }

    if (skipLabel != null && skipTargetSec != null && _nextEpisodeCountdown == null) {
      final target = skipTargetSec;
      overlays.add(
        Positioned(
          right: isNarrow ? 12 : 20,
          bottom: _showControls ? 96 : 24,
          child: ElevatedButton.icon(
            onPressed: () {
              unawaited(
                ctrl.seekTo(Duration(milliseconds: (target * 1000).round())),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.black.withValues(alpha: 0.78),
              foregroundColor: Colors.white,
              shape: StadiumBorder(
                side: BorderSide(
                  color: const Color(0xFF910029).withValues(alpha: 0.9),
                  width: 1.4,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            icon: const Icon(Icons.fast_forward_rounded, size: 18),
            label: Text(
              skipLabel,
              style: GoogleFonts.montserrat(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      );
    }

    // 2. 5 секундтық кері санағы бар «Келесі бөлім» карточкасы
    final int? countdown = _nextEpisodeCountdown;
    if (countdown != null && widget.episodeNumber < widget.totalEpisodes) {
      final int nextEp = widget.episodeNumber + 1;
      overlays.add(
        Positioned(
          right: isNarrow ? 12 : 20,
          bottom: _showControls ? 96 : 24,
          child: Container(
            width: isNarrow ? 236 : 276,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xEE0E0E13),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF910029),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.65),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${AppLocalizations.t('player_next_episode_short')} ($countdown)',
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  AppLocalizations.tp('episode_item_title', {'num': '$nextEp'}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          _cancelNextEpisodeCountdown(markCancelled: false);
                          widget.onEpisodeChanged(nextEp);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF910029),
                          foregroundColor: Colors.white,
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        child: Text(
                          AppLocalizations.t('play'),
                          style: GoogleFonts.montserrat(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () =>
                          _cancelNextEpisodeCountdown(markCancelled: true),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      child: Text(
                        AppLocalizations.t('cancel'),
                        style: GoogleFonts.montserrat(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return overlays;
  }

  /// - Төменгі 2 деңгейлі басқару панелі: `Positioned(bottom: 0, left: 0, right: 0)`
  Widget _buildCinemaPlayerStage(
    BuildContext context, {
    required VideoPlayerController? ctrl,
    required bool isReady,
    required Duration pos,
    required Duration dur,
    required double progress,
    required bool hasPrev,
    required bool hasNext,
    required bool isFullscreenStage,
    required double stageWidth,
  }) {
    final bool isNarrow = stageWidth < 520;
    final bool showTimeText = stageWidth >= 400;
    final double bufferedProgress = _computeBufferedProgress(ctrl, dur);
    final double topSafePad =
        isFullscreenStage ? MediaQuery.paddingOf(context).top : 0.0;
    final double bottomSafePad =
        isFullscreenStage ? MediaQuery.paddingOf(context).bottom : 0.0;

    return MouseRegion(
      onHover: (_) => _revealControls(),
      onExit: (_) => _scheduleControlsAutoHide(),
      child: Container(
        color: const Color(0xFF000000),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Видео қабаты (100% аумақты толтырады)
            Positioned.fill(
              child: _buildVideoSurface(ctrl: ctrl, isReady: isReady),
            ),

            // 2. Жоғарғы панель — қатаң top: 0, left: 0, right: 0
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 250),
                opacity: _showControls ? 1.0 : 0.0,
                child: IgnorePointer(
                  ignoring: !_showControls,
                  child: Container(
                    padding: EdgeInsets.fromLTRB(
                      isNarrow ? 12 : 20,
                      topSafePad + (isNarrow ? 10 : 14),
                      isNarrow ? 12 : 20,
                      24,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black87,
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: Row(
                      children: [
                        if (isFullscreenStage) ...[
                          IconButton(
                            tooltip: 'Кішірейту',
                            onPressed: _toggleFullscreen,
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 34,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF910029),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            AppLocalizations.tp(
                              'episode_number',
                              {'num': '${widget.episodeNumber}'},
                            ),
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: isNarrow ? 11 : 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isFullscreenStage
                                ? '${widget.anime.displayTitle()} — ${widget.episodeTitle}'
                                : widget.episodeTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: isNarrow ? 13 : 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        _buildReportVideoButton(compact: isNarrow),
                        if (isFullscreenStage && hasPrev)
                          IconButton(
                            tooltip: AppLocalizations.t('player_prev_episode'),
                            onPressed: () =>
                                widget.onEpisodeChanged(widget.episodeNumber - 1),
                            icon: const Icon(
                              Icons.skip_previous_rounded,
                              color: Colors.white,
                            ),
                          ),
                        if (isFullscreenStage && hasNext)
                          IconButton(
                            tooltip:
                                AppLocalizations.t('player_next_episode_short'),
                            onPressed: () =>
                                widget.onEpisodeChanged(widget.episodeNumber + 1),
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              color: Colors.white,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // 2.5. AniSkip (Опенинг / Эндинг өткізу) және 5 сек «Келесі бөлім» кері санақ карточкасы
            if (_activeKodik == null && ctrl != null && ctrl.value.isInitialized)
              ..._buildSkipAndNextEpisodeOverlays(ctrl, isNarrow: isNarrow),

            // 3. Төменгі 2 деңгейлі кинотеатр панелі — қатаң bottom: 0, left: 0, right: 0
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 250),
                opacity: _showControls ? 1.0 : 0.0,
                child: IgnorePointer(
                  ignoring: !_showControls,
                  child: Container(
                    padding: EdgeInsets.only(top: 28, bottom: bottomSafePad),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.92),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1-қатар: Толық енді уақыт жолағы (Timeline)
                        if (_activeKodik == null)
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: isNarrow ? 12 : 20,
                            ),
                            child: _CinemaTimelineBar(
                              progress: progress,
                              bufferedProgress: bufferedProgress,
                              duration: dur,
                              enabled: isReady && dur.inMilliseconds > 0,
                              formatTime: _formatTime,
                              onInteraction: _revealControls,
                              onSeek: (ratio) {
                                if (!isReady || dur.inMilliseconds <= 0) return;
                                final targetMs =
                                    (ratio * dur.inMilliseconds).round();
                                ctrl!.seekTo(Duration(milliseconds: targetMs));
                                _notifyOverlay();
                                _revealControls();
                              },
                            ),
                          ),

                        // 2-қатар: Жинақы басқару батырмалары
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            isNarrow ? 12 : 20,
                            6,
                            isNarrow ? 12 : 20,
                            isNarrow ? 10 : 16,
                          ),
                          child: _buildCinemaControlsRow(
                            context: context,
                            ctrl: ctrl,
                            isReady: isReady,
                            pos: pos,
                            dur: dur,
                            isNarrow: isNarrow,
                            showTimeText: showTimeText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFullscreenPlayer(
    BuildContext context, {
    required VideoPlayerController? ctrl,
    required bool isReady,
    required Duration pos,
    required Duration dur,
    required double progress,
    required bool hasPrev,
    required bool hasNext,
  }) {
    final double fullWidth = MediaQuery.sizeOf(context).width;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_isFullscreen) unawaited(_toggleFullscreen());
        },
        const SingleActivator(LogicalKeyboardKey.space): () {
          if (isReady && ctrl != null) {
            if (ctrl.value.isPlaying) {
              ctrl.pause();
              _persistWatchProgress();
              _controlsHideTimer?.cancel();
              setState(() => _showControls = true);
            } else {
              if (!_isMuted) {
                unawaited(ctrl.setVolume(_volume));
                if (kIsWeb) unmuteActiveWebVideo();
              }
              ctrl.play();
              _scheduleControlsAutoHide();
            }
            _notifyOverlay();
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: SizedBox.expand(
          child: _buildCinemaPlayerStage(
            context,
            ctrl: ctrl,
            isReady: isReady,
            pos: pos,
            dur: dur,
            progress: progress,
            hasPrev: hasPrev,
            hasNext: hasNext,
            isFullscreenStage: true,
            stageWidth: fullWidth,
          ),
        ),
      ),
    );
  }

  Widget _buildEpisodeNavButtons({
    required bool hasPrev,
    required bool hasNext,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          onPressed: hasPrev
              ? () => widget.onEpisodeChanged(widget.episodeNumber - 1)
              : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white24,
            side: BorderSide(
              color: hasPrev ? Colors.white24 : Colors.white10,
            ),
            shape: const StadiumBorder(),
            minimumSize: const Size(0, 44),
            fixedSize: const Size.fromHeight(44),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          icon: const Icon(Icons.skip_previous_rounded, size: 18),
          label: Text(
            AppLocalizations.t('player_prev_episode'),
            style: GoogleFonts.lato(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 10),
        ElevatedButton.icon(
          onPressed: hasNext
              ? () => widget.onEpisodeChanged(widget.episodeNumber + 1)
              : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF910029),
            foregroundColor: Colors.white,
            disabledBackgroundColor: Colors.white10,
            disabledForegroundColor: Colors.white24,
            elevation: 0,
            shape: const StadiumBorder(),
            minimumSize: const Size(0, 44),
            fixedSize: const Size.fromHeight(44),
            padding: const EdgeInsets.symmetric(horizontal: 18),
          ),
          icon: const Icon(Icons.skip_next_rounded, size: 18),
          label: Text(
            AppLocalizations.t('player_next_episode_short'),
            style: GoogleFonts.lato(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _buildRightEpisodesAndDubsPanel({
    required double height,
    required bool showKodik,
  }) {
    final List<InlinePlayerEpisodeItem> episodeItems = widget.episodes.isNotEmpty
        ? widget.episodes
        : List<InlinePlayerEpisodeItem>.generate(
            widget.totalEpisodes > 0 ? widget.totalEpisodes : 12,
            (i) => InlinePlayerEpisodeItem(
              number: i + 1,
              title: AppLocalizations.tp('episode_item_title', {'num': '${i + 1}'}),
            ),
          );

    return ListenableBuilder(
      listenable: watchHistoryState,
      builder: (context, _) {
        final WatchProgressItem? progressItem =
            watchHistoryState.getProgress(widget.anime.id);
        final Set<int> watchedSet =
            (progressItem?.watchedEpisodes ?? const <int>[]).toSet();

        return Container(
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFF0E0E13),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Панель тақырыбы
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.playlist_play_rounded,
                      color: Color(0xFF910029),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AppLocalizations.t('panel_episodes_dubs_title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      '${episodeItems.length}',
                      style: GoogleFonts.lato(
                        color: Colors.white54,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),

              // 2. Маусым таңдағыш (егер бірнеше маусым болса)
              if (widget.seasonOptions.length > 1)
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.06),
                      ),
                    ),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final season in widget.seasonOptions) ...[
                          _buildTrackChip(
                            label: season.label,
                            isSelected:
                                season.seasonNumber == widget.selectedSeasonNumber,
                            onTap: () => widget.onSeasonChanged?.call(
                              season.seasonNumber,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ),

              // 3. Дыбыстама (Озвучка) және сапа таңдау чиптері
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          AppLocalizations.t('panel_dubs_label'),
                          style: GoogleFonts.lato(
                            color: Colors.white54,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                        if (_isLoadingTracks || _isLoadingExtraTracks) ...[
                          const SizedBox(width: 8),
                          ShimmerBox(
                            width: 44,
                            height: 12,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_tracks.isEmpty && !showKodik)
                      (_isLoadingTracks || _isLoadingExtraTracks)
                          ? Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: List.generate(
                                3,
                                (_) => ShimmerBox(
                                  width: 78,
                                  height: 30,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            )
                          : Text(
                              AppLocalizations.t('player_episode_unavailable'),
                              style: GoogleFonts.lato(
                                color: Colors.white38,
                                fontSize: 12,
                              ),
                            )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final track in _tracks)
                            _buildTrackChip(
                              label: '${track.flagEmoji} ${track.name}',
                              isSelected: _activeKodik == null &&
                                  _selectedTrack?.id == track.id,
                              onTap: () => _switchToTrack(track),
                            ),
                          if (showKodik)
                            for (final studio in _kodikStudios)
                              _buildTrackChip(
                                label: 'Kodik • ${studio.studio}',
                                isSelected: _activeKodik?.id == studio.id,
                                onTap: () => _switchToKodik(studio),
                              ),
                        ],
                      ),
                    if (_availableStandardQualitiesForSelectedTrack()
                        .isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${AppLocalizations.t('player_quality_label')}:',
                            style: GoogleFonts.lato(
                              color: Colors.white54,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          for (final q
                              in _availableStandardQualitiesForSelectedTrack())
                            _buildTrackChip(
                              label: q,
                              isSelected: _normalizedSelectedQualityLabel() == q,
                              onTap: () => _switchToQuality(q),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              // 4. Сырғымалы бөлімдер тізімі (ListView.builder)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Text(
                  AppLocalizations.t('panel_episodes_label'),
                  style: GoogleFonts.lato(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  physics: const BouncingScrollPhysics(),
                  itemCount: episodeItems.length,
                  itemBuilder: (context, index) {
                    final ep = episodeItems[index];
                    final bool isActive = ep.number == widget.episodeNumber;
                    final bool isWatched = watchedSet.contains(ep.number);
                    final double epProgress =
                        (progressItem != null &&
                                progressItem.episodeNumber == ep.number)
                            ? progressItem.progress
                            : (isWatched ? 1.0 : 0.0);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => widget.onEpisodeChanged(ep.number),
                          child: Container(
                            decoration: BoxDecoration(
                              color: isActive
                                  ? const Color(0xFF910029).withValues(alpha: 0.22)
                                  : Colors.white.withValues(alpha: 0.03),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isActive
                                    ? const Color(0xFF910029)
                                    : Colors.white.withValues(alpha: 0.07),
                                width: isActive ? 1.2 : 1.0,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 30,
                                        height: 24,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: isActive
                                              ? const Color(0xFF910029)
                                              : Colors.white
                                                  .withValues(alpha: 0.08),
                                          borderRadius: BorderRadius.circular(7),
                                        ),
                                        child: Text(
                                          ep.number.toString().padLeft(2, '0'),
                                          style: GoogleFonts.montserrat(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        ep.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.lato(
                                          color: isActive
                                              ? Colors.white
                                              : Colors.white.withValues(
                                                  alpha: isWatched ? 0.58 : 0.88,
                                                ),
                                          fontSize: 12.5,
                                          fontWeight: isActive
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (isActive)
                                      const Padding(
                                        padding: EdgeInsets.only(left: 6),
                                        child: Icon(
                                          Icons.equalizer_rounded,
                                          color: Color(0xFFFF4D79),
                                          size: 16,
                                        ),
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.only(left: 6),
                                      child: Tooltip(
                                        message: AppLocalizations.t(
                                          'episode_watched',
                                        ),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          onTap: () {
                                            watchHistoryState
                                                .toggleEpisodeWatched(
                                              animeId: widget.anime.id,
                                              episodeNumber: ep.number,
                                              title: widget.anime.displayTitle(),
                                              posterUrl: widget.anime.posterUrl,
                                              anime: widget.anime,
                                            );
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.all(3),
                                            child: Icon(
                                              isWatched
                                                  ? Icons.check_circle_rounded
                                                  : Icons
                                                      .check_circle_outline_rounded,
                                              color: isWatched
                                                  ? const Color(0xFF22C55E)
                                                  : Colors.white.withValues(
                                                      alpha: 0.28,
                                                    ),
                                              size: 17,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (epProgress > 0.01)
                                LinearProgressIndicator(
                                  value: epProgress.clamp(0.0, 1.0),
                                  minHeight: 2.5,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.08),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    isWatched
                                        ? const Color(0xFF22C55E)
                                        : const Color(0xFF910029),
                                  ),
                                ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        localeNotifier,
        ProfileDrawerOverlay.extraStudiosKodikNotifier,
      ]),
      builder: (context, _) {
        final ctrl = _controller;
        final bool isReady = ctrl != null && ctrl.value.isInitialized;
        final Duration pos = isReady ? ctrl.value.position : Duration.zero;
        final Duration dur = isReady ? ctrl.value.duration : Duration.zero;
        final double progress = dur.inMilliseconds > 0
            ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
            : 0.0;

        final bool hasPrev = widget.episodeNumber > 1;
        final bool hasNext = widget.totalEpisodes > 0 &&
            widget.episodeNumber < widget.totalEpisodes;
        final bool showKodik =
            ProfileDrawerOverlay.extraStudiosKodikNotifier.value &&
                _kodikStudios.isNotEmpty;

        return LayoutBuilder(
          builder: (context, box) {
            final bool useSplitLayout =
                widget.showSidePanel && box.maxWidth >= 780;

            if (useSplitLayout) {
              const double gap = 20.0;
              final double leftWidth = (box.maxWidth - gap) * 0.65;
              final double videoHeight = leftWidth * 9 / 16;
              // Сол жақ 16:9 плеер + 12px бос орын + 44px төменгі навигация батырмаларының биіктігіне дәл тең
              final double matchedPanelHeight =
                  (videoHeight + 58).clamp(380.0, 760.0);

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // СОЛ ЖАҚ БАҒАН (~65%): 16:9 Кинотеатр Плеері (Stack HUD) + Алдыңғы/Келесі бөлім
                  Expanded(
                    flex: 65,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white10),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: _isFullscreen
                                  ? const ColoredBox(color: Color(0xFF000000))
                                  : _buildCinemaPlayerStage(
                                      context,
                                      ctrl: ctrl,
                                      isReady: isReady,
                                      pos: pos,
                                      dur: dur,
                                      progress: progress,
                                      hasPrev: hasPrev,
                                      hasNext: hasNext,
                                      isFullscreenStage: false,
                                      stageWidth: leftWidth,
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${_normalizedSelectedQualityLabel()} • ${_playbackSpeed}x',
                              style: GoogleFonts.lato(
                                color: Colors.white54,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            _buildEpisodeNavButtons(
                              hasPrev: hasPrev,
                              hasNext: hasNext,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: gap),

                  // ОҢ ЖАҚ БАҒАН (~35%): Қараңғы #0E0E13 «Бөлімдер мен дыбыстама» панелі
                  Expanded(
                    flex: 35,
                    child: _buildRightEpisodesAndDubsPanel(
                      height: matchedPanelHeight,
                      showKodik: showKodik,
                    ),
                  ),
                ],
              );
            }

            // МОБИЛЬДІ / ТАР ЭКРАН (width < 850): толық 100% енді 1 бағанды 16:9 кинотеатр плеері
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: _isFullscreen
                          ? const ColoredBox(color: Color(0xFF000000))
                          : _buildCinemaPlayerStage(
                              context,
                              ctrl: ctrl,
                              isReady: isReady,
                              pos: pos,
                              dur: dur,
                              progress: progress,
                              hasPrev: hasPrev,
                              hasNext: hasNext,
                              isFullscreenStage: false,
                              stageWidth: box.maxWidth,
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final track in _tracks)
                          _buildTrackChip(
                            label: '${track.flagEmoji} ${track.name}',
                            isSelected: _activeKodik == null &&
                                _selectedTrack?.id == track.id,
                            onTap: () => _switchToTrack(track),
                          ),
                        if (showKodik) ...[
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: Text(
                              AppLocalizations.t(
                                'player_kodik_studios_header',
                              ),
                              style: GoogleFonts.lato(
                                color: Colors.white54,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          for (final studio in _kodikStudios)
                            _buildTrackChip(
                              label: studio.studio,
                              isSelected: _activeKodik?.id == studio.id,
                              onTap: () => _switchToKodik(studio),
                            ),
                        ],
                      ],
                    ),
                    _buildEpisodeNavButtons(
                      hasPrev: hasPrev,
                      hasNext: hasNext,
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildTrackChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: isSelected ? null : onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF910029)
              : Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF910029)
                : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.lato(
            color: Colors.white,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// 1-қатар: Толық енді заманауи кинотеатр уақыт жолағы (Timeline):
/// - Қалыпты күйде 3.5px, меңзер апарғанда 6px жуандайтын `#910029` прогресс сызығы
/// - Жүктелген буфер сызығы (`Colors.white24`)
/// - Жарқыраған `#910029` дөңгелек нүкте
/// - Меңзер апарғанда үстінде `MM:SS` қара капсуласы
class _CinemaTimelineBar extends StatefulWidget {
  const _CinemaTimelineBar({
    required this.progress,
    required this.bufferedProgress,
    required this.duration,
    required this.enabled,
    required this.formatTime,
    required this.onSeek,
    required this.onInteraction,
  });

  final double progress;
  final double bufferedProgress;
  final Duration duration;
  final bool enabled;
  final String Function(Duration) formatTime;
  final ValueChanged<double> onSeek;
  final VoidCallback onInteraction;

  @override
  State<_CinemaTimelineBar> createState() => _CinemaTimelineBarState();
}

class _CinemaTimelineBarState extends State<_CinemaTimelineBar> {
  bool _isHovered = false;
  bool _isDragging = false;
  double? _hoverRatio;
  double? _dragRatio;

  double _ratioFromDx(double dx, double width) {
    if (width <= 0) return 0.0;
    return (dx / width).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final bool active = _isHovered || _isDragging;
    final double barHeight = active ? 6.0 : 3.5;
    final double thumbSize = active ? 14.0 : 10.0;
    final double effectiveProgress =
        (_isDragging && _dragRatio != null ? _dragRatio! : widget.progress)
            .clamp(0.0, 1.0);
    final double? previewRatio = _isDragging ? _dragRatio : _hoverRatio;

    return LayoutBuilder(
      builder: (context, constraints) {
        final double trackWidth =
            constraints.maxWidth > 0 ? constraints.maxWidth : 1.0;
        final double filledWidth = trackWidth * effectiveProgress;
        final double bufferedWidth =
            trackWidth * widget.bufferedProgress.clamp(0.0, 1.0);
        final double thumbLeft =
            (filledWidth - thumbSize / 2).clamp(0.0, trackWidth - thumbSize);

        return MouseRegion(
          cursor:
              widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) {
            setState(() => _isHovered = true);
            widget.onInteraction();
          },
          onHover: (event) {
            setState(() {
              _isHovered = true;
              _hoverRatio = _ratioFromDx(event.localPosition.dx, trackWidth);
            });
            widget.onInteraction();
          },
          onExit: (_) {
            setState(() {
              _isHovered = false;
              _hoverRatio = null;
            });
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: widget.enabled
                ? (details) {
                    final r = _ratioFromDx(details.localPosition.dx, trackWidth);
                    widget.onSeek(r);
                  }
                : null,
            onHorizontalDragStart: widget.enabled
                ? (details) {
                    final r = _ratioFromDx(details.localPosition.dx, trackWidth);
                    setState(() {
                      _isDragging = true;
                      _dragRatio = r;
                    });
                    widget.onInteraction();
                  }
                : null,
            onHorizontalDragUpdate: widget.enabled
                ? (details) {
                    final r = _ratioFromDx(details.localPosition.dx, trackWidth);
                    setState(() => _dragRatio = r);
                    widget.onSeek(r);
                  }
                : null,
            onHorizontalDragEnd: widget.enabled
                ? (_) {
                    if (_dragRatio != null) {
                      widget.onSeek(_dragRatio!);
                    }
                    setState(() {
                      _isDragging = false;
                      _dragRatio = null;
                    });
                  }
                : null,
            child: SizedBox(
              height: 26,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  // Меңзер үстіндегі MM:SS қара капсуласы
                  if (active &&
                      previewRatio != null &&
                      widget.duration.inMilliseconds > 0)
                    Positioned(
                      bottom: 24,
                      left: (previewRatio * trackWidth - 28)
                          .clamp(0.0, (trackWidth - 56).clamp(0.0, trackWidth)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A0A0E).withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Text(
                          widget.formatTime(
                            Duration(
                              milliseconds: (previewRatio *
                                      widget.duration.inMilliseconds)
                                  .round(),
                            ),
                          ),
                          style: GoogleFonts.lato(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),

                  // Негізгі трек + Буфер + Шие-қызыл прогресс
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                    height: barHeight,
                    width: trackWidth,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.20),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Stack(
                      children: [
                        if (bufferedWidth > 0)
                          Container(
                            width: bufferedWidth,
                            height: barHeight,
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        Container(
                          width: filledWidth,
                          height: barHeight,
                          decoration: BoxDecoration(
                            color: const Color(0xFF910029),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Жарқыраған #910029 дөңгелек нүкте
                  Positioned(
                    left: thumbLeft,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      width: thumbSize,
                      height: thumbSize,
                      decoration: BoxDecoration(
                        color: const Color(0xFF910029),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.85),
                          width: active ? 1.5 : 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF910029).withValues(alpha: 0.85),
                            blurRadius: active ? 10 : 6,
                            spreadRadius: active ? 1.5 : 0.5,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
