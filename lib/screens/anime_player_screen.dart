import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../data/downloads_state.dart';
import '../data/video_repository.dart';
import '../data/watch_history_state.dart';
import '../models/anime_model.dart';
import '../utils/platform_layout.dart';
import '../utils/web_fullscreen.dart';
import '../widgets/kodik_embed_player.dart';
import '../widgets/profile_drawer_overlay.dart';
import '../widgets/ui_state_widgets.dart';

/// Плеер экраны белсенді екенін білдіретін жаһандық флаг (телефон жақтауын айналып өту үшін)
final ValueNotifier<bool> isPlayerRouteActiveNotifier =
    ValueNotifier<bool>(false);

/// Плеер ішіндегі эпизод карточкасының моделі
class PlayerEpisodeItem {
  final int number;
  final String title;
  final String thumbnailUrl;

  const PlayerEpisodeItem({
    required this.number,
    required this.title,
    required this.thumbnailUrl,
  });
}

/// WebVTT (.vtt) субтитр фрагменті
class _VttCue {
  final Duration start;
  final Duration end;
  final String text;

  const _VttCue({
    required this.start,
    required this.end,
    required this.text,
  });
}

/// Тек прогресс пен ойнату батырмаларын қайта салатын жеңіл күй моделі (толық экран rebuild болмайды)
class _PlaybackState {
  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final double volume;
  final bool isDragging;
  final double dragMs;

  const _PlaybackState({
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.isPlaying = false,
    this.volume = 1.0,
    this.isDragging = false,
    this.dragMs = 0.0,
  });

  _PlaybackState copyWith({
    Duration? position,
    Duration? duration,
    bool? isPlaying,
    double? volume,
    bool? isDragging,
    double? dragMs,
  }) {
    return _PlaybackState(
      position: position ?? this.position,
      duration: duration ?? this.duration,
      isPlaying: isPlaying ?? this.isPlaying,
      volume: volume ?? this.volume,
      isDragging: isDragging ?? this.isDragging,
      dragMs: dragMs ?? this.dragMs,
    );
  }
}

/// Тікелей ашылатын толық экранды YouTube-стиліндегі видео плеер экраны.
class AnimePlayerScreen extends StatefulWidget {
  final AnimeModel? anime;
  final String animeTitle;
  final String originalTitle;
  final String russianTitle;
  final String episodeTitle;
  final int episodeNumber;
  final int initialPosition;
  final String thumbnailUrl;
  final String videoUrl;
  final List<PlayerEpisodeItem>? episodes;

  const AnimePlayerScreen({
    super.key,
    this.anime,
    required this.animeTitle,
    this.originalTitle = '',
    this.russianTitle = '',
    required this.episodeTitle,
    this.episodeNumber = 1,
    this.initialPosition = 0,
    required this.thumbnailUrl,
    this.videoUrl = '',
    this.episodes,
  });

  @override
  State<AnimePlayerScreen> createState() => _AnimePlayerScreenState();
}

class _AnimePlayerScreenState extends State<AnimePlayerScreen> {
  VideoPlayerController? _videoController;
  Timer? _hideControlsTimer;
  Timer? _historySaveTimer;
  Duration _lastKnownPosition = Duration.zero;
  Duration _lastKnownDuration = Duration.zero;
  int _pendingInitialPositionSeconds = 0;

  late int _currentEpisodeNumber;
  late String _currentEpisodeTitle;
  late List<PlayerEpisodeItem> _episodes;
  AnimeModel? _resolvedAnime;

  StreamResult _streamResult = const StreamResult();
  String _selectedAudioSourceId = 'anilibria_ru';
  String _selectedDubName = 'AniLibria';
  AudioSourceType _selectedAudioSource = AudioSourceType.anilibriaRussian;
  List<DubTrackOption> _availableDubs = [];
  List<KodikStudioOption> _kodikStudios = const [];
  KodikStudioOption? _activeKodikStudio;
  final Map<String, StreamResult> _availableStreams = {};
  final Map<AudioSourceType, EpisodeStreamResult> _availableSources = {};
  final Set<String> _probedUnavailableSourceIds = {};
  final Map<String, StreamResult> _sourceResults = {};
  String? _fallbackBannerText;
  Timer? _fallbackBannerTimer;

  String? _selectedQuality;
  SubtitleTrackInfo? _selectedSubtitle; // null == Off
  List<_VttCue> _vttCues = const [];
  final ValueNotifier<String> _activeSubtitleNotifier = ValueNotifier<String>('');
  final ValueNotifier<_PlaybackState> _playbackNotifier =
      ValueNotifier<_PlaybackState>(const _PlaybackState());
  DateTime _lastPlaybackUiPush = DateTime.fromMillisecondsSinceEpoch(0);
  double _volumeBeforeMute = 1.0;

  bool _isLoadingStream = true;
  bool _isSwitchingStream = false;
  bool _isSubmittingReport = false;
  String _switchingStatusText = '';
  bool _isBlockedByRegion = false;
  String? _errorMessage;

  bool _showControls = true;
  bool _isLandscape = false;
  bool _isFullscreen = false;
  bool _isEpisodePanelVisible = false;
  bool _hasHandledEpisodeEnd = false;
  bool _hasSkippedOpening = false;
  SkipTimesData? _skipTimes;
  VoidCallback? _removeWebFullscreenListener;
  final FocusNode _keyboardFocusNode = FocusNode();

  int _activeLoadToken = 0;
  int _activeSubtitleToken = 0;
  VideoSearchToken? _activeSearchToken;
  Timer? _totalSearchTimer;
  String _loadingStatusText = AppLocalizations.t('status_searching_anilibria');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      isPlayerRouteActiveNotifier.value = true;
    });
    _currentEpisodeNumber = widget.episodeNumber < 1 ? 1 : widget.episodeNumber;
    _currentEpisodeTitle = widget.episodeTitle;
    _pendingInitialPositionSeconds =
        widget.initialPosition > 0 ? widget.initialPosition : 0;
    _resolvedAnime = widget.anime;
    _episodes = _buildInitialEpisodes();

    _historySaveTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      final ctrl = _videoController;
      if (ctrl != null && ctrl.value.isInitialized && ctrl.value.isPlaying) {
        _saveCurrentWatchProgress();
      }
    });

    _enablePlayerOrientations();
    if (kIsWeb) {
      WebFullscreen.ensureVideoOverlayClickable();
      _removeWebFullscreenListener = WebFullscreen.addChangeListener((isFs) {
        if (!mounted || _isFullscreen == isFs) return;
        setState(() {
          _isFullscreen = isFs;
          _showControls = true;
        });
        _startAutoHideTimer();
      });
    }
    WakelockPlus.enable();
    ProfileDrawerOverlay.extraStudiosKodikNotifier
        .addListener(_onKodikPreferenceChanged);
    unawaited(ProfileDrawerOverlay.ensureKodikPrefLoaded());
    _initAndLoadEpisode();
  }

  void _onKodikPreferenceChanged() {
    if (!mounted) return;
    final bool enabled = ProfileDrawerOverlay.extraStudiosKodikNotifier.value;
    if (!enabled) {
      final bool wasWatchingKodik = _activeKodikStudio != null;
      setState(() {
        _kodikStudios = const [];
        _activeKodikStudio = null;
      });
      if (wasWatchingKodik) {
        if (_availableDubs.isNotEmpty) {
          unawaited(_switchToDub(_availableDubs.first));
        } else {
          setState(() {
            _errorMessage = AppLocalizations.t('player_episode_unavailable');
            _showControls = true;
          });
        }
      }
      return;
    }
    // Kodik жаңа ғана қосылды -> ағымдағы серияның студияларын дереу жүктеу
    unawaited(_refreshKodikStudiosForCurrentEpisode());
  }

  Future<void> _refreshKodikStudiosForCurrentEpisode() async {
    final AnimeModel? anime = _resolvedAnime ?? widget.anime;
    if (anime == null || !ApiService.isValidAnilistId(anime.id)) return;
    final int token = _activeLoadToken;
    final bundle = await VideoRepository.fetchEpisodeStreams(
      anime,
      _currentEpisodeNumber,
      includeKodik: true,
    );
    if (!mounted || token != _activeLoadToken) return;
    setState(() {
      _kodikStudios = bundle.kodikStudios;
      if (_availableDubs.isEmpty && bundle.tracks.isNotEmpty) {
        _availableDubs = bundle.tracks;
      }
    });
    if (_videoController == null &&
        _activeKodikStudio == null &&
        bundle.kodikStudios.isNotEmpty) {
      await _switchToKodikStudio(bundle.kodikStudios.first);
    }
  }

  @override
  void didUpdateWidget(covariant AnimePlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final String oldId = (oldWidget.anime?.id ?? '').trim();
    final String newId = (widget.anime?.id ?? '').trim();
    final bool animeChanged =
        oldId != newId || oldWidget.animeTitle != widget.animeTitle;
    final bool episodeChanged = oldWidget.episodeNumber != widget.episodeNumber;
    if (animeChanged || episodeChanged) {
      _saveCurrentWatchProgress();
      _cancelActiveSearch();
      _currentEpisodeNumber =
          widget.episodeNumber < 1 ? 1 : widget.episodeNumber;
      _currentEpisodeTitle = widget.episodeTitle;
      _pendingInitialPositionSeconds =
          widget.initialPosition > 0 ? widget.initialPosition : 0;
      _resolvedAnime = widget.anime;
      _episodes = _buildInitialEpisodes();
      _initAndLoadEpisode();
    }
  }

  void _cancelActiveSearch() {
    _activeLoadToken++;
    _activeSubtitleToken++;
    _totalSearchTimer?.cancel();
    _totalSearchTimer = null;
    _fallbackBannerTimer?.cancel();
    _fallbackBannerTimer = null;
    _activeSearchToken?.cancel();
    _activeSearchToken = null;
  }

  Future<void> _initAndLoadEpisode() async {
    if (!mounted) return;
    await _loadEpisodeStream(_currentEpisodeNumber);
  }

  List<PlayerEpisodeItem> _buildInitialEpisodes() {
    if (widget.episodes != null && widget.episodes!.isNotEmpty) {
      return List<PlayerEpisodeItem>.from(widget.episodes!);
    }
    if (widget.anime != null) {
      return _generateEpisodesFromModel(widget.anime!);
    }
    return [
      PlayerEpisodeItem(
        number: _currentEpisodeNumber,
        title: _currentEpisodeTitle.isNotEmpty
            ? _currentEpisodeTitle
            : AppLocalizations.tp(
                'episode_item_title',
                {'num': '$_currentEpisodeNumber'},
              ),
        thumbnailUrl: widget.thumbnailUrl,
      ),
    ];
  }

  List<PlayerEpisodeItem> _generateEpisodesFromModel(AnimeModel anime) {
    final int totalCount = math.max(1, anime.computedEpisodes);
    final Map<int, StreamingEpisodeInfo> streamingByEp = {};
    for (final item in anime.streamingEpisodes) {
      if (item.episodeNumber != null && item.episodeNumber! > 0) {
        streamingByEp.putIfAbsent(item.episodeNumber!, () => item);
      }
    }
    final String fallbackThumb = anime.bannerUrl.isNotEmpty
        ? anime.bannerUrl
        : (anime.posterUrl.isNotEmpty ? anime.posterUrl : widget.thumbnailUrl);

    return List<PlayerEpisodeItem>.generate(totalCount, (index) {
      final int epNum = index + 1;
      final StreamingEpisodeInfo? matched = streamingByEp[epNum];
      final String epTitle = (matched != null && matched.title.isNotEmpty)
          ? matched.title
          : AppLocalizations.tp('episode_item_title', {'num': '$epNum'});
      final String epThumb = (matched != null && matched.thumbnail.isNotEmpty)
          ? matched.thumbnail
          : fallbackThumb;
      return PlayerEpisodeItem(
        number: epNum,
        title: epTitle,
        thumbnailUrl: epThumb,
      );
    });
  }

  Future<void> _ensureAnimeAndEpisodesLoaded({
    required int loadToken,
    required VideoSearchToken searchToken,
  }) async {
    if (searchToken.isCancelled) return;
    String? id = widget.anime?.id;
    if (id != null && id.trim().isNotEmpty) {
      try {
        final AnimeModel? fetched = await AnimeRepository.fetchAnimeById(id)
            .timeout(sourceRequestTimeout);
        if (!mounted ||
            loadToken != _activeLoadToken ||
            searchToken.isCancelled ||
            fetched == null) {
          return;
        }
        setState(() {
          _resolvedAnime = fetched;
          if (widget.episodes == null || widget.episodes!.isEmpty) {
            _episodes = _generateEpisodesFromModel(fetched);
          }
        });
      } catch (_) {}
      return;
    }

    // Егер AniList ID берілмесе, атауы бойынша AniList-тен тауып қою
    if (widget.animeTitle.trim().isNotEmpty) {
      try {
        final results = await AnimeRepository.searchAnime(
          widget.animeTitle.trim(),
          1,
          5,
        ).timeout(sourceRequestTimeout);
        if (!mounted ||
            loadToken != _activeLoadToken ||
            searchToken.isCancelled ||
            results.isEmpty) {
          return;
        }
        final normTarget =
            VideoMatchingHelper.normalizeTitle(widget.animeTitle);
        AnimeModel? matched;
        for (final item in results) {
          if (VideoMatchingHelper.normalizeTitle(item.title) == normTarget ||
              VideoMatchingHelper.normalizeTitle(item.englishTitle) ==
                  normTarget ||
              VideoMatchingHelper.normalizeTitle(item.romajiTitle) ==
                  normTarget) {
            matched = item;
            break;
          }
        }
        if (matched == null) return;
        setState(() {
          _resolvedAnime = matched;
          if (widget.episodes == null || widget.episodes!.isEmpty) {
            _episodes = _generateEpisodesFromModel(matched!);
          }
        });
      } catch (_) {}
    }
  }

  void _saveCurrentWatchProgress() {
    final AnimeModel? anime = _resolvedAnime ?? widget.anime;
    final String rawId = (anime?.id ?? '').trim();
    final String animeId = rawId.isNotEmpty ? rawId : widget.animeTitle.trim();
    if (animeId.isEmpty) return;

    final ctrl = _videoController;
    final bool ctrlReady = ctrl != null && ctrl.value.isInitialized;
    final Duration pos = ctrlReady ? ctrl.value.position : _lastKnownPosition;
    final Duration dur = ctrlReady ? ctrl.value.duration : _lastKnownDuration;
    if (dur <= Duration.zero) return;

    final String title = (anime != null && anime.title.isNotEmpty)
        ? anime.title
        : widget.animeTitle;
    final String poster = (anime != null && anime.posterUrl.isNotEmpty)
        ? anime.posterUrl
        : ((anime != null && anime.coverUrl.isNotEmpty)
            ? anime.coverUrl
            : widget.thumbnailUrl);
    final String? matchedDubLang = _availableDubs
        .where((d) => d.id == _selectedAudioSourceId)
        .map((d) => d.language)
        .firstOrNull;
    final String? lang = matchedDubLang ??
        AudioSourceRegistry.getById(_selectedAudioSourceId)?.language;

    watchHistoryState.saveProgress(
      animeId: animeId,
      title: title,
      posterUrl: poster,
      anime: anime,
      episodeNumber: _currentEpisodeNumber,
      positionSeconds: pos.inSeconds,
      durationSeconds: dur.inSeconds,
      selectedVoiceover: _selectedAudioSourceId,
      selectedLanguage: lang,
    );
  }

  @override
  void dispose() {
    ProfileDrawerOverlay.extraStudiosKodikNotifier
        .removeListener(_onKodikPreferenceChanged);
    _saveCurrentWatchProgress();
    _historySaveTimer?.cancel();
    _historySaveTimer = null;
    _fallbackBannerTimer?.cancel();
    _fallbackBannerTimer = null;
    _cancelActiveSearch();
    _removeWebFullscreenListener?.call();
    _removeWebFullscreenListener = null;
    if (kIsWeb && WebFullscreen.isFullscreen) {
      WebFullscreen.exit();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      isPlayerRouteActiveNotifier.value = false;
    });
    try {
      if (PlatformLayout.isMobilePlatform) {
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
        ]);
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    } finally {
      _hideControlsTimer?.cancel();
      _hideControlsTimer = null;
      _videoController?.removeListener(_onVideoListener);
      _videoController?.dispose();
      _videoController = null;
      _playbackNotifier.dispose();
      _activeSubtitleNotifier.dispose();
      _keyboardFocusNode.dispose();
      WakelockPlus.disable();
      super.dispose();
    }
  }

  void _syncPlaybackNotifier(
    VideoPlayerController? ctrl, {
    bool force = false,
  }) {
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final val = ctrl.value;
    final prev = _playbackNotifier.value;
    if (prev.isDragging && !force) return;

    final now = DateTime.now();
    final bool stateChanged =
        val.isPlaying != prev.isPlaying ||
        val.volume != prev.volume ||
        val.duration != prev.duration;
    if (!force &&
        !stateChanged &&
        now.difference(_lastPlaybackUiPush) < const Duration(milliseconds: 450)) {
      return;
    }

    _lastPlaybackUiPush = now;
    _playbackNotifier.value = prev.copyWith(
      position: val.position,
      duration: val.duration,
      isPlaying: val.isPlaying,
      volume: val.volume,
      isDragging: force ? false : prev.isDragging,
    );
  }

  Future<void> _toggleMute() async {
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final double currentVol = ctrl.value.volume;
    if (currentVol > 0.01) {
      _volumeBeforeMute = currentVol;
      await ctrl.setVolume(0.0);
    } else {
      await ctrl.setVolume(_volumeBeforeMute > 0.05 ? _volumeBeforeMute : 1.0);
    }
    _syncPlaybackNotifier(ctrl, force: true);
    _startAutoHideTimer();
  }

  Future<void> _toggleFullscreen() async {
    if (PlatformLayout.isMobilePlatform) {
      await _toggleOrientation();
      return;
    }
    final bool nextFs = !_isFullscreen;
    if (kIsWeb) {
      if (nextFs) {
        WebFullscreen.enter();
      } else {
        WebFullscreen.exit();
      }
    }
    if (!mounted) return;
    setState(() {
      _isFullscreen = nextFs;
      _showControls = true;
    });
    _startAutoHideTimer();
  }

  void _onMouseHover(PointerEvent _) {
    if (!_showControls) {
      setState(() {
        _showControls = true;
      });
    }
    _startAutoHideTimer();
  }

  Future<void> _enablePlayerOrientations() async {
    _isLandscape = false;
    _isEpisodePanelVisible = false;
    if (PlatformLayout.isMobilePlatform) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  Future<void> _setPortraitMode() async {
    _isLandscape = false;
    _isEpisodePanelVisible = false;
    if (PlatformLayout.isMobilePlatform) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  Future<void> _setLandscapeMode() async {
    _isLandscape = true;
    if (PlatformLayout.isMobilePlatform) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  Future<void> _toggleOrientation() async {
    final bool currentlyLandscape =
        _isLandscape ||
        (PlatformLayout.isMobilePlatform &&
            MediaQuery.orientationOf(context) == Orientation.landscape);
    if (currentlyLandscape) {
      await _setPortraitMode();
    } else {
      await _setLandscapeMode();
      final ctrl = _videoController;
      if (ctrl != null && ctrl.value.isInitialized && !ctrl.value.isPlaying) {
        _isEpisodePanelVisible = true;
      }
    }
    if (mounted) {
      setState(() {});
      _startAutoHideTimer();
    }
  }

  Future<void> _handleBackPress() async {
    if (_isFullscreen) {
      await _toggleFullscreen();
      return;
    }
    if (_isLandscape) {
      await _setPortraitMode();
      if (mounted) setState(() {});
      return;
    }
    _saveCurrentWatchProgress();
    _cancelActiveSearch();
    if (kIsWeb && WebFullscreen.isFullscreen) {
      WebFullscreen.exit();
    }
    await _setPortraitMode();
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _loadEpisodeStream(int episodeNumber) async {
    _saveCurrentWatchProgress();
    _lastKnownPosition = Duration.zero;
    _lastKnownDuration = Duration.zero;

    _totalSearchTimer?.cancel();
    _totalSearchTimer = null;
    _fallbackBannerTimer?.cancel();
    _fallbackBannerTimer = null;
    _activeSearchToken?.cancel();

    final int loadToken = ++_activeLoadToken;
    final VideoSearchToken searchToken = VideoSearchToken(
      tokenId: loadToken,
      totalTimeout: totalVideoFindTimeout,
    );
    _activeSearchToken = searchToken;
    _hideControlsTimer?.cancel();

    final String? previousKodikStudioId = _activeKodikStudio?.id;
    final String previousNativeDubId =
        _activeKodikStudio == null ? _selectedAudioSourceId : '';

    setState(() {
      _currentEpisodeNumber = episodeNumber;
      final matchedEp = _episodes
          .where((e) => e.number == episodeNumber)
          .cast<PlayerEpisodeItem?>()
          .firstWhere((e) => e != null, orElse: () => null);
      if (matchedEp != null) {
        _currentEpisodeTitle = matchedEp.title;
      } else {
        _currentEpisodeTitle = AppLocalizations.tp(
          'episode_item_title',
          {'num': '$episodeNumber'},
        );
      }
      _availableDubs = [];
      _kodikStudios = const [];
      _activeKodikStudio = null;
      _availableStreams.clear();
      _availableSources.clear();
      _probedUnavailableSourceIds.clear();
      _sourceResults.clear();
      _fallbackBannerText = null;
      _vttCues = const [];
      _activeSubtitleNotifier.value = '';
      _playbackNotifier.value = const _PlaybackState();
      _selectedSubtitle = null;
      _isLoadingStream = true;
      _loadingStatusText = AppLocalizations.t('status_searching_anilibria');
      _isBlockedByRegion = false;
      _errorMessage = null;
      _hasHandledEpisodeEnd = false;
      _hasSkippedOpening = false;
      _skipTimes = null;
      _isEpisodePanelVisible = false;
      _showControls = true;
    });

    // 30 секундтық жалпы лимит таймері: уақыт бітсе іздеуді тоқтатып, нәтижені көрсетеді
    _totalSearchTimer = Timer(totalVideoFindTimeout, () {
      if (!mounted || loadToken != _activeLoadToken) return;
      searchToken.cancel(timedOut: true);
      if (_isLoadingStream) {
        setState(() {
          _isLoadingStream = false;
          _errorMessage = AppLocalizations.t('player_episode_unavailable');
          _showControls = true;
        });
      }
    });

    final oldController = _videoController;
    _videoController = null;
    oldController?.removeListener(_onVideoListener);
    await oldController?.dispose();

    if (!mounted || loadToken != _activeLoadToken || searchToken.isCancelled) {
      return;
    }

    if (_resolvedAnime == null) {
      // Видео іздеуді бұғаттамау үшін AniList дерегін артқы планда параллель жүктейміз
      unawaited(
        _ensureAnimeAndEpisodesLoaded(
          loadToken: loadToken,
          searchToken: searchToken,
        ),
      );
    }

    final AnimeModel? anime = _resolvedAnime ?? widget.anime;
    final String animeId = (anime?.id ?? '').trim();
    if (!ApiService.isValidAnilistId(animeId)) {
      _totalSearchTimer?.cancel();
      setState(() {
        _isLoadingStream = false;
        _errorMessage = AppLocalizations.t('player_episode_unavailable');
        _showControls = true;
      });
      return;
    }

    // AniSkip API v2 (Опенинг/Эндинг уақыттарын бөлек артқы планда жүктеу)
    unawaited(_loadSkipTimes(animeId, episodeNumber, loadToken));

    final String primaryTitle = (anime != null && anime.englishTitle.isNotEmpty)
        ? anime.englishTitle
        : ((anime != null && anime.romajiTitle.isNotEmpty)
            ? anime.romajiTitle
            : widget.animeTitle.trim());
    final String englishTitle = (anime?.englishTitle.isNotEmpty == true)
        ? anime!.englishTitle
        : primaryTitle;
    final String romajiTitle = (anime?.romajiTitle.isNotEmpty == true)
        ? anime!.romajiTitle
        : widget.originalTitle;

    try {
      await ProfileDrawerOverlay.ensureKodikPrefLoaded();
      final bool kodikEnabled =
          ProfileDrawerOverlay.extraStudiosKodikNotifier.value;

      // 1. Пайдаланушының осы аниме үшін таңдаулы дыбыстамасын анықтау
      final String? historyVoiceover =
          watchHistoryState.getProgress(animeId)?.selectedVoiceover;
      final String? perAnimePref =
          await PreferredAudioStorage.getPreferredAudioForAnime(animeId);
      final String? globalPref =
          await PreferredAudioStorage.getGlobalPreferredAudio();
      final String rawPreferred = previousNativeDubId.isNotEmpty
          ? previousNativeDubId
          : (historyVoiceover ?? perAnimePref ?? globalPref ?? 'anilibria_ru');
      final String preferredSourceId =
          AudioSourceRegistry.getById(rawPreferred)?.id ?? rawPreferred;

      // 2. Бірыңғай `/api/animes/:anilistId/streams` арқылы осы серияда НАҚТЫ БАР тректерді ғана алу
      final AnimeModel targetLookupAnime = anime ??
          AnimeModel(
            id: animeId,
            title: primaryTitle,
            englishTitle: englishTitle,
            romajiTitle: romajiTitle,
            posterUrl: widget.thumbnailUrl,
            coverUrl: widget.thumbnailUrl,
          );

      final EpisodeStreamsBundle bundle =
          await VideoRepository.fetchEpisodeStreams(
        targetLookupAnime,
        episodeNumber,
        includeKodik: kodikEnabled,
        cancelToken: searchToken,
      );

      if (!mounted ||
          loadToken != _activeLoadToken ||
          searchToken.isCancelled) {
        return;
      }

      final List<DubTrackOption> readyTracks =
          bundle.tracks.where((d) => d.hasStream).toList();
      final List<KodikStudioOption> readyKodik =
          kodikEnabled ? bundle.kodikStudios : const [];

      setState(() {
        _availableDubs = readyTracks;
        _kodikStudios = readyKodik;
        for (final dub in readyTracks) {
          final res = dub.toStreamResult();
          _availableStreams[dub.id] = res;
          _sourceResults[dub.id] = res;
          final legacyType = AudioSourceType.fromId(dub.id);
          if (legacyType != null) {
            _availableSources[legacyType] = EpisodeStreamResult(
              sourceId: dub.id,
              sourceType: legacyType,
              url: res.preferredUrl ?? res.url,
              qualities: res.qualities,
              audioSources: res.audioSources,
              subtitles: res.subtitles,
              headers: res.headers,
              opStart: res.opStart,
              opEnd: res.opEnd,
              isAnimeFound: true,
              isFallbackStream: false,
            );
          }
        }
      });

      // Егер пайдаланушы бұрын Kodik студиясын көріп отырса және келесі серияда сол студия бар болса — жалғастыру
      if (kodikEnabled &&
          previousKodikStudioId != null &&
          readyKodik.isNotEmpty) {
        final matchedKodik = readyKodik
            .where((k) => k.id == previousKodikStudioId)
            .firstOrNull;
        if (matchedKodik != null) {
          _totalSearchTimer?.cancel();
          await _switchToKodikStudio(matchedKodik);
          return;
        }
      }

      if (readyTracks.isEmpty) {
        if (kodikEnabled && readyKodik.isNotEmpty) {
          _totalSearchTimer?.cancel();
          await _switchToKodikStudio(readyKodik.first);
          return;
        }
        _totalSearchTimer?.cancel();
        setState(() {
          _isLoadingStream = false;
          _errorMessage = AppLocalizations.t('player_episode_unavailable');
          _showControls = true;
        });
        return;
      }

      // Бұрын таңдап тұрған озвучка келесі серияда бар болса — соны автоматты түрде жалғастыру
      final DubTrackOption firstFastDub = readyTracks
              .where((d) => d.id == preferredSourceId)
              .firstOrNull ??
          readyTracks.where((d) => d.language == 'ru').firstOrNull ??
          readyTracks.first;

      final StreamResult chosenResult = firstFastDub.toStreamResult();
      _availableStreams[firstFastDub.id] = chosenResult;
      _sourceResults[firstFastDub.id] = chosenResult;

      final String? initialQuality = chosenResult.preferredQuality;
      final String? initialUrl = chosenResult.preferredUrl;

      if (initialUrl == null || initialUrl.isEmpty) {
        _totalSearchTimer?.cancel();
        setState(() {
          _isLoadingStream = false;
          _errorMessage = AppLocalizations.t('player_episode_unavailable');
          _showControls = true;
        });
        return;
      }

      _fallbackBannerText = null;
      _streamResult = chosenResult;
      _selectedAudioSourceId = firstFastDub.id;
      _selectedDubName = firstFastDub.name;
      _selectedAudioSource = AudioSourceType.fromId(firstFastDub.id) ??
          AudioSourceType.anilibriaRussian;
      _selectedQuality = initialQuality;

      final validSubs = chosenResult.validVttSubtitles;
      _selectedSubtitle = validSubs.isNotEmpty ? validSubs.first : null;
      if (_selectedSubtitle != null) {
        _loadVttSubtitles(_selectedSubtitle!, chosenResult.headers);
      }

      if (mounted && loadToken == _activeLoadToken) {
        setState(() {
          _loadingStatusText = AppLocalizations.t('player_loading_video');
        });
      }

      final int startSeconds = (episodeNumber == widget.episodeNumber &&
              _pendingInitialPositionSeconds > 0)
          ? _pendingInitialPositionSeconds
          : 0;
      _pendingInitialPositionSeconds = 0;

      await _initializeControllerWithUrl(
        initialUrl,
        headers: chosenResult.headers,
        loadToken: loadToken,
        searchToken: searchToken,
        startAt: startSeconds > 0 ? Duration(seconds: startSeconds) : null,
        autoPlay: true,
      );

      _totalSearchTimer?.cancel();
      if (!mounted ||
          loadToken != _activeLoadToken ||
          searchToken.isCancelled) {
        return;
      }

      if (_videoController != null && _videoController!.value.isInitialized) {
        _showSnack(
          AppLocalizations.tp(
            'player_playing_source',
            {'source': firstFastDub.name},
          ),
        );
        unawaited(
          ApiService.recordWatchAnalytics(
            animeId: targetLookupAnime.id,
            title: targetLookupAnime.title,
            posterUrl: targetLookupAnime.posterUrl,
            episodeNumber: episodeNumber,
            positionSeconds: startSeconds,
            durationSeconds: _videoController!.value.duration.inSeconds,
            dubId: firstFastDub.id,
            dubName: firstFastDub.name,
            language: firstFastDub.language,
          ),
        );
      }
    } catch (_) {
      _totalSearchTimer?.cancel();
      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isLoadingStream = false;
        _errorMessage = AppLocalizations.t('player_episode_unavailable');
        _showControls = true;
      });
    } finally {
      if (loadToken == _activeLoadToken) {
        _totalSearchTimer?.cancel();
        if (mounted &&
            _isLoadingStream &&
            _videoController == null &&
            _activeKodikStudio == null) {
          setState(() {
            _isLoadingStream = false;
            _errorMessage ??= AppLocalizations.t('player_episode_unavailable');
            _showControls = true;
          });
        }
      }
    }
  }

  String _effectiveVideoUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (!kIsWeb || trimmed.isEmpty) return trimmed;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return trimmed;
    }
    final host = uri.host.toLowerCase();
    if (host == 'localhost' ||
        host == '127.0.0.1' ||
        trimmed.contains('/api/proxy')) {
      return trimmed;
    }
    final lower = trimmed.toLowerCase();
    if (lower.contains('.m3u8') ||
        lower.contains('.mp4') ||
        uri.scheme == 'http') {
      return '${ApiService.baseUrl}/proxy?url=${Uri.encodeComponent(trimmed)}';
    }
    return trimmed;
  }

  Map<String, String> _effectiveVideoHeaders(
    String url,
    Map<String, String> rawHeaders,
  ) {
    if (kIsWeb && url.contains('/api/proxy')) {
      return const {};
    }
    return rawHeaders;
  }

  /// Осы аниме мен серияда НАҚТЫ БАР дыбыстамалар ғана (қатты жазылған бос опцияларсыз!)
  List<DubTrackOption> _availableDubOptions() {
    return _availableDubs.where((d) => d.hasStream).toList(growable: false);
  }

  /// Kodik студиясына ауысу (нативті контроллерді босатып, sandboxed iframe/WebView ашу)
  Future<void> _switchToKodikStudio(KodikStudioOption studio) async {
    final currentController = _videoController;
    _videoController = null;
    currentController?.removeListener(_onVideoListener);
    await currentController?.dispose();

    if (!mounted) return;
    setState(() {
      _activeKodikStudio = studio;
      _selectedAudioSourceId = studio.id;
      _selectedDubName = studio.studio;
      _isLoadingStream = false;
      _isSwitchingStream = false;
      _errorMessage = null;
      _showControls = true;
    });
    _showSnack(
      AppLocalizations.tp(
        'player_playing_source',
        {'source': 'Kodik • ${studio.studio}'},
      ),
    );
  }

  Future<void> _initializeControllerWithUrl(
    String url, {
    required Map<String, String> headers,
    required int loadToken,
    required VideoSearchToken searchToken,
    Duration? startAt,
    required bool autoPlay,
  }) async {
    if (searchToken.isCancelled) return;
    final Duration remaining = searchToken.remainingTime;
    if (remaining <= Duration.zero) {
      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isLoadingStream = false;
        _isSwitchingStream = false;
        _errorMessage = AppLocalizations.t('player_anime_unavailable');
      });
      return;
    }
    const Duration maxInit = Duration(seconds: 15);
    final Duration effectiveTimeout =
        remaining < maxInit ? remaining : maxInit;

    final String effectiveUrl = _effectiveVideoUrl(url);
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(effectiveUrl),
      httpHeaders: _effectiveVideoHeaders(effectiveUrl, headers),
    );
    try {
      await controller.initialize().timeout(effectiveTimeout);
      if (!mounted ||
          loadToken != _activeLoadToken ||
          searchToken.isCancelled) {
        await controller.dispose();
        return;
      }

      if (startAt != null && startAt > Duration.zero) {
        final dur = controller.value.duration;
        final Duration targetSeek =
            (dur > Duration.zero && startAt >= dur) ? Duration.zero : startAt;
        if (targetSeek > Duration.zero) {
          await controller.seekTo(targetSeek);
        }
      }

      _lastKnownPosition = controller.value.position;
      _lastKnownDuration = controller.value.duration;
      controller.addListener(_onVideoListener);
      _videoController = controller;
      _syncPlaybackNotifier(controller, force: true);
      _saveCurrentWatchProgress();

      if (autoPlay) {
        await controller.play();
        await WakelockPlus.enable();
        _syncPlaybackNotifier(controller, force: true);
      }

      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isLoadingStream = false;
        _isSwitchingStream = false;
        _errorMessage = null;
        _showControls = true;
      });
      _startAutoHideTimer();
    } on PlatformException catch (_) {
      await controller.dispose();
      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isLoadingStream = false;
        _isSwitchingStream = false;
        _errorMessage = AppLocalizations.t('player_anime_unavailable');
      });
    } catch (_) {
      await controller.dispose();
      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isLoadingStream = false;
        _isSwitchingStream = false;
        _errorMessage = AppLocalizations.t('player_anime_unavailable');
      });
    }
  }

  Future<void> _switchToDub(DubTrackOption dub) async {
    final String targetDubId =
        AudioSourceRegistry.getById(dub.id)?.id ?? dub.id;
    if (targetDubId == _selectedAudioSourceId && _activeKodikStudio == null) {
      return;
    }

    final currentController = _videoController;
    final Duration previousPosition =
        (currentController != null && currentController.value.isInitialized)
            ? currentController.value.position
            : _lastKnownPosition;
    final bool wasPlaying = currentController?.value.isPlaying ?? true;

    StreamResult targetStream = _availableStreams[targetDubId] != null &&
            _availableStreams[targetDubId]!.hasStream
        ? _availableStreams[targetDubId]!
        : dub.toStreamResult();
    String? targetQuality =
        targetStream.pickClosestQuality(_selectedQuality);
    String targetUrl = (targetQuality != null
            ? targetStream.qualities[targetQuality]
            : null) ??
        targetStream.preferredUrl ??
        dub.videoUrl;

    if (targetUrl.isEmpty) {
      if (mounted) {
        _showSnack(
          AppLocalizations.tp('player_dub_not_found', {'dub': dub.name}),
        );
      }
      return;
    }

    final int loadToken = ++_activeLoadToken;
    final KodikStudioOption? prevKodikStudio = _activeKodikStudio;
    final String prevSourceId = _selectedAudioSourceId;
    final String prevDubName = _selectedDubName;
    final AudioSourceType prevAudioType = _selectedAudioSource;
    final StreamResult prevStreamResult = _streamResult;
    final String? prevQuality = _selectedQuality;
    final SubtitleTrackInfo? prevSubtitle = _selectedSubtitle;

    setState(() {
      _activeKodikStudio = null;
      _selectedAudioSourceId = targetDubId;
      _selectedDubName = dub.name;
      _selectedAudioSource =
          AudioSourceType.fromId(targetDubId) ?? AudioSourceType.anilibriaRussian;
      _streamResult = targetStream;
      _selectedQuality = targetQuality;
      _isSwitchingStream = true;
      _switchingStatusText = AppLocalizations.tp(
        'player_switching_to',
        {'target': dub.name},
      );
      _vttCues = const [];
      _activeSubtitleNotifier.value = '';
    });

    final validSubs = targetStream.validVttSubtitles;
    _selectedSubtitle = validSubs.isNotEmpty ? validSubs.first : null;
    if (_selectedSubtitle != null) {
      _loadVttSubtitles(_selectedSubtitle!, targetStream.headers);
    }

    final String effectiveUrl = _effectiveVideoUrl(targetUrl);
    final newController = VideoPlayerController.networkUrl(
      Uri.parse(effectiveUrl),
      httpHeaders: _effectiveVideoHeaders(effectiveUrl, targetStream.headers),
    );
    try {
      await newController.initialize().timeout(const Duration(seconds: 15));
      if (!mounted || loadToken != _activeLoadToken) {
        await newController.dispose();
        return;
      }

      if (previousPosition > Duration.zero) {
        final dur = newController.value.duration;
        final safeSeek = (dur > Duration.zero && previousPosition >= dur)
            ? Duration.zero
            : previousPosition;
        if (safeSeek > Duration.zero) {
          await newController.seekTo(safeSeek);
        }
      }

      currentController?.removeListener(_onVideoListener);
      newController.addListener(_onVideoListener);
      _videoController = newController;
      _lastKnownPosition = newController.value.position;
      _lastKnownDuration = newController.value.duration;

      if (wasPlaying) {
        await newController.play();
      } else {
        await newController.pause();
      }
      _syncPlaybackNotifier(newController, force: true);

      await currentController?.dispose();

      final AnimeModel? anime = _resolvedAnime ?? widget.anime;
      final String animeId = (anime?.id ?? widget.animeTitle).trim();
      if (animeId.isNotEmpty) {
        PreferredAudioStorage.setPreferredAudioForAnime(animeId, targetDubId);
        PreferredAudioStorage.setGlobalPreferredAudio(targetDubId);
        watchHistoryState.updateVoiceoverPreference(
          animeId,
          voiceover: targetDubId,
          language: dub.language,
        );
        _saveCurrentWatchProgress();
      }

      unawaited(
        ApiService.recordWatchAnalytics(
          animeId: animeId,
          title: anime?.title ?? widget.animeTitle,
          posterUrl: anime?.posterUrl ?? widget.thumbnailUrl,
          episodeNumber: _currentEpisodeNumber,
          positionSeconds: previousPosition.inSeconds,
          durationSeconds: _lastKnownDuration.inSeconds,
          dubId: targetDubId,
          dubName: dub.name,
          language: dub.language,
        ),
      );

      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isSwitchingStream = false;
      });
      _showSnack(
        AppLocalizations.tp(
          'player_playing_source',
          {'source': dub.name},
        ),
      );
      _startAutoHideTimer();
    } catch (e) {
      debugPrint(
        '[DIAG][Player] Failed to load stream on _switchToDub("${dub.name}"): $e',
      );
      await newController.dispose();
      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _activeKodikStudio = prevKodikStudio;
        _selectedAudioSourceId = prevSourceId;
        _selectedDubName = prevDubName;
        _selectedAudioSource = prevAudioType;
        _streamResult = prevStreamResult;
        _selectedQuality = prevQuality;
        _selectedSubtitle = prevSubtitle;
        _isSwitchingStream = false;
      });
      if (prevSubtitle != null) {
        _loadVttSubtitles(prevSubtitle, prevStreamResult.headers);
      }
      _showSnack(
        AppLocalizations.tp('player_dub_kept_prev', {'dub': dub.name}),
      );
    }
  }

  Future<void> _switchQuality(String qualityKey) async {
    final String? targetUrl = _streamResult.qualities[qualityKey];
    if (targetUrl == null ||
        targetUrl.isEmpty ||
        qualityKey == _selectedQuality) {
      return;
    }

    final currentController = _videoController;
    final Duration previousPosition =
        currentController?.value.position ?? Duration.zero;
    final bool wasPlaying = currentController?.value.isPlaying ?? true;
    final int loadToken = ++_activeLoadToken;

    setState(() {
      _selectedQuality = qualityKey;
      _isSwitchingStream = true;
      _switchingStatusText = AppLocalizations.tp(
        'player_switching_to',
        {'target': qualityKey},
      );
    });

    final String effectiveUrl = _effectiveVideoUrl(targetUrl);
    final newController = VideoPlayerController.networkUrl(
      Uri.parse(effectiveUrl),
      httpHeaders: _effectiveVideoHeaders(effectiveUrl, _streamResult.headers),
    );
    try {
      await newController.initialize().timeout(const Duration(seconds: 15));
      if (!mounted || loadToken != _activeLoadToken) {
        await newController.dispose();
        return;
      }

      if (previousPosition > Duration.zero) {
        await newController.seekTo(previousPosition);
      }

      currentController?.removeListener(_onVideoListener);
      newController.addListener(_onVideoListener);
      _videoController = newController;

      if (wasPlaying) {
        await newController.play();
      } else {
        await newController.pause();
      }
      _syncPlaybackNotifier(newController, force: true);

      await currentController?.dispose();

      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isSwitchingStream = false;
      });
      _startAutoHideTimer();
    } catch (_) {
      await newController.dispose();
      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isSwitchingStream = false;
      });
      _showSnack(AppLocalizations.t('player_failed_switch_quality'));
    }
  }

  Future<void> _loadVttSubtitles(
    SubtitleTrackInfo track,
    Map<String, String> headers,
  ) async {
    final int subToken = ++_activeSubtitleToken;
    setState(() {
      _vttCues = const [];
      _activeSubtitleNotifier.value = '';
    });

    try {
      final res = await http
          .get(
            Uri.parse(track.url),
            headers: _effectiveVideoHeaders(track.url, headers),
          )
          .timeout(const Duration(seconds: 10));
      if (!mounted || subToken != _activeSubtitleToken) return;
      if (res.statusCode == 200) {
        final String content = utf8.decode(res.bodyBytes, allowMalformed: true);
        final List<_VttCue> parsed = _parseWebVtt(content);
        setState(() {
          _vttCues = parsed;
        });
      }
    } catch (_) {}
  }

  List<_VttCue> _parseWebVtt(String rawVtt) {
    final List<_VttCue> cues = [];
    final List<String> lines =
        rawVtt.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final RegExp timeLineRegex = RegExp(
      r'((?:\d{1,2}:)?\d{2}:\d{2}[\.,]\d{3})\s*-->\s*((?:\d{1,2}:)?\d{2}:\d{2}[\.,]\d{3})',
    );

    int i = 0;
    while (i < lines.length) {
      final String line = lines[i].trim();
      final match = timeLineRegex.firstMatch(line);
      if (match != null) {
        final Duration? start = _parseVttTimestamp(match.group(1)!);
        final Duration? end = _parseVttTimestamp(match.group(2)!);
        i++;
        final List<String> textLines = [];
        while (i < lines.length && lines[i].trim().isNotEmpty) {
          final String cleaned = lines[i]
              .replaceAll(RegExp(r'<[^>]*>'), '')
              .replaceAll('&nbsp;', ' ')
              .replaceAll('&amp;', '&')
              .replaceAll('&lt;', '<')
              .replaceAll('&gt;', '>')
              .trim();
          if (cleaned.isNotEmpty) {
            textLines.add(cleaned);
          }
          i++;
        }
        if (start != null && end != null && textLines.isNotEmpty) {
          cues.add(
            _VttCue(
              start: start,
              end: end,
              text: textLines.join('\n'),
            ),
          );
        }
      } else {
        i++;
      }
    }
    return cues;
  }

  Duration? _parseVttTimestamp(String raw) {
    final parts = raw.replaceAll(',', '.').split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    try {
      int hours = 0;
      int minutes = 0;
      double seconds = 0;
      if (parts.length == 3) {
        hours = int.parse(parts[0]);
        minutes = int.parse(parts[1]);
        seconds = double.parse(parts[2]);
      } else {
        minutes = int.parse(parts[0]);
        seconds = double.parse(parts[1]);
      }
      final int totalMs =
          ((hours * 3600 + minutes * 60 + seconds) * 1000).round();
      return Duration(milliseconds: totalMs);
    } catch (_) {
      return null;
    }
  }

  String _findActiveCueText(Duration position) {
    if (_selectedSubtitle == null || _vttCues.isEmpty) return '';
    for (final cue in _vttCues) {
      if (position >= cue.start && position <= cue.end) {
        return cue.text;
      }
    }
    return '';
  }

  void _onVideoListener() {
    final ctrl = _videoController;
    if (ctrl == null || !mounted) return;

    final value = ctrl.value;
    if (!value.isInitialized) return;

    _lastKnownPosition = value.position;
    _lastKnownDuration = value.duration;

    final String nextCue = _findActiveCueText(value.position);
    if (nextCue != _activeSubtitleNotifier.value) {
      _activeSubtitleNotifier.value = nextCue;
    }

    final bool isEnded = value.duration > Duration.zero &&
        value.position >= value.duration - const Duration(milliseconds: 300) &&
        !value.isPlaying;

    if (isEnded && !_hasHandledEpisodeEnd) {
      _hasHandledEpisodeEnd = true;
      _saveCurrentWatchProgress();
      _syncPlaybackNotifier(ctrl, force: true);
      if (_hasNextEpisode) {
        _playNextEpisode();
        return;
      }
      _hideControlsTimer?.cancel();
      setState(() {
        _showControls = true;
        if (_isLandscape) {
          _isEpisodePanelVisible = true;
        }
      });
      return;
    }

    if (value.isPlaying && _hasHandledEpisodeEnd) {
      _hasHandledEpisodeEnd = false;
    }

    _syncPlaybackNotifier(ctrl);
  }

  void _startAutoHideTimer() {
    _hideControlsTimer?.cancel();
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized || !ctrl.value.isPlaying) {
      return;
    }
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      final c = _videoController;
      if (c != null && c.value.isPlaying && !_isEpisodePanelVisible) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  void _onTapVideoSurface() {
    if (_isEpisodePanelVisible) {
      setState(() {
        _isEpisodePanelVisible = false;
      });
      _startAutoHideTimer();
      return;
    }

    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls) {
      _startAutoHideTimer();
    } else {
      _hideControlsTimer?.cancel();
    }
  }

  Future<void> _togglePlayPause() async {
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized) return;

    if (ctrl.value.isPlaying) {
      await ctrl.pause();
      _saveCurrentWatchProgress();
      _syncPlaybackNotifier(ctrl, force: true);
      _hideControlsTimer?.cancel();
      setState(() {
        _showControls = true;
        if (_isLandscape) {
          _isEpisodePanelVisible = true;
        }
      });
    } else {
      if (_hasHandledEpisodeEnd) {
        await ctrl.seekTo(Duration.zero);
        _hasHandledEpisodeEnd = false;
      }
      await ctrl.play();
      _syncPlaybackNotifier(ctrl, force: true);
      setState(() {
        _isEpisodePanelVisible = false;
        _showControls = true;
      });
      _startAutoHideTimer();
    }
  }

  Future<void> _seekRelative(Duration offset) async {
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final Duration duration = ctrl.value.duration;
    final Duration current = ctrl.value.position;
    Duration target = current + offset;
    if (target < Duration.zero) {
      target = Duration.zero;
    } else if (duration > Duration.zero && target > duration) {
      target = duration;
    }
    await ctrl.seekTo(target);
    _lastKnownPosition = target;
    _lastKnownDuration = duration;
    _syncPlaybackNotifier(ctrl, force: true);
    _saveCurrentWatchProgress();
    if (!mounted) return;
    if (!_showControls) {
      setState(() {
        _showControls = true;
      });
    }
    _startAutoHideTimer();
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (!_isLandscape) return;
    final double velocity = details.primaryVelocity ?? 0.0;
    if (velocity < -150) {
      _hideControlsTimer?.cancel();
      setState(() {
        _isEpisodePanelVisible = true;
        _showControls = true;
      });
    } else if (velocity > 150) {
      setState(() {
        _isEpisodePanelVisible = false;
      });
      _startAutoHideTimer();
    }
  }

  bool get _hasNextEpisode {
    final nextNumber = _currentEpisodeNumber + 1;
    final int maxEp = _resolvedAnime?.computedEpisodes ?? 0;
    if (maxEp > 0 && nextNumber <= maxEp) return true;
    return _episodes.any((e) => e.number == nextNumber);
  }

  Future<void> _loadSkipTimes(
    String animeId,
    int episodeNumber,
    int loadToken,
  ) async {
    final skipData = await ApiService.fetchEpisodeSkipTimes(
      animeId: animeId,
      episodeNumber: episodeNumber,
    );
    if (!mounted || loadToken != _activeLoadToken) return;
    _skipTimes = skipData;
    _syncPlaybackNotifier(_videoController, force: true);
  }

  bool get _hasExactOpeningInterval {
    if (_skipTimes?.hasOp == true) return true;
    final int? s = _streamResult.opStart;
    final int? e = _streamResult.opEnd;
    return s != null && e != null && e > s;
  }

  bool get _isOpeningActive {
    if (_hasSkippedOpening) return false;
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized || !ctrl.value.isPlaying) {
      return false;
    }
    final double posSec = ctrl.value.position.inMilliseconds / 1000.0;
    final int durSec = ctrl.value.duration.inSeconds;
    if (durSec <= 0) return false;

    if (_skipTimes?.hasOp == true) {
      return posSec >= _skipTimes!.opStart! && posSec <= _skipTimes!.opEnd!;
    }
    if (_streamResult.opStart != null &&
        _streamResult.opEnd != null &&
        _streamResult.opEnd! > _streamResult.opStart!) {
      return posSec >= _streamResult.opStart! && posSec <= _streamResult.opEnd!;
    }

    // Резерв: AniSkip дерегі болмаса, 0:30–2:30 аралығында +85 сек батырмасы
    return posSec >= 30.0 && posSec <= 150.0;
  }

  Future<void> _skipOpening() async {
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final Duration maxDur = ctrl.value.duration;

    final Duration rawTarget;
    if (_skipTimes?.hasOp == true) {
      rawTarget = Duration(milliseconds: (_skipTimes!.opEnd! * 1000).round());
    } else if (_streamResult.opEnd != null &&
        _streamResult.opEnd! > ctrl.value.position.inSeconds) {
      rawTarget = Duration(seconds: _streamResult.opEnd!);
    } else {
      rawTarget = ctrl.value.position + const Duration(seconds: 85);
    }

    final Duration target =
        (maxDur > Duration.zero && rawTarget > maxDur) ? maxDur : rawTarget;
    await ctrl.seekTo(target);
    _lastKnownPosition = target;
    _hasSkippedOpening = true;
    _syncPlaybackNotifier(ctrl, force: true);
    _saveCurrentWatchProgress();
  }

  bool get _isEndingActive {
    if (!_hasNextEpisode) return false;
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized) return false;
    final duration = ctrl.value.duration;
    final position = ctrl.value.position;
    if (duration <= Duration.zero) return false;

    final double posSec = position.inMilliseconds / 1000.0;
    if (_skipTimes?.hasEd == true &&
        posSec >= _skipTimes!.edStart! &&
        posSec <= _skipTimes!.edEnd!) {
      return true;
    }

    final int remainingSec = (duration - position).inSeconds;
    return remainingSec <= 10;
  }

  void _playNextEpisode() {
    if (!_hasNextEpisode) return;
    final nextNumber = _currentEpisodeNumber + 1;
    _loadEpisodeStream(nextNumber);
  }

  Widget _buildFloatingActionPrompt({
    required bool controlsVisible,
    required double episodePanelHeight,
  }) {
    final double bottomOffset = controlsVisible
        ? (_isLandscape && _isEpisodePanelVisible
            ? episodePanelHeight + 52
            : 56.0)
        : (_isLandscape && _isEpisodePanelVisible
            ? episodePanelHeight + 12
            : 24.0);

    return Positioned(
      right: 16,
      bottom: bottomOffset,
      child: ValueListenableBuilder<_PlaybackState>(
        valueListenable: _playbackNotifier,
        builder: (context, _, __) {
          final bool showSkip = _isOpeningActive;
          final bool showNext = !showSkip && _isEndingActive;
          final bool anyVisible = showSkip || showNext;

          return AnimatedSlide(
            offset: anyVisible ? Offset.zero : const Offset(0.35, 0.0),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeInOut,
            child: AnimatedOpacity(
              opacity: anyVisible ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeInOut,
              child: IgnorePointer(
                ignoring: !anyVisible,
                child: showSkip
                    ? _buildSkipOpeningButton()
                    : (showNext
                        ? _buildNextEpisodeButton()
                        : const SizedBox.shrink()),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSkipOpeningButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _skipOpening,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.accent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.accent.withValues(alpha: 0.45),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.fast_forward_rounded,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 6),
              Text(
                _hasExactOpeningInterval
                    ? '${AppLocalizations.t('player_skip_opening')} ⏭'
                    : AppLocalizations.t('player_skip_opening_85'),
                style: GoogleFonts.lato(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNextEpisodeButton() {
    final ctrl = _videoController;
    final Duration duration = (ctrl != null && ctrl.value.isInitialized)
        ? ctrl.value.duration
        : Duration.zero;
    final Duration position = (ctrl != null && ctrl.value.isInitialized)
        ? ctrl.value.position
        : Duration.zero;
    final double posSec = position.inMilliseconds / 1000.0;
    final bool inAniSkipEnding = _skipTimes?.hasEd == true &&
        posSec >= _skipTimes!.edStart! &&
        posSec <= _skipTimes!.edEnd!;
    final int remainingSec = (duration - position).inSeconds.clamp(1, 10);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _playNextEpisode,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.accent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppColors.accent,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.accent.withValues(alpha: 0.5),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.skip_next_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 6),
              Text(
                inAniSkipEnding
                    ? '${AppLocalizations.t('player_next_episode_btn')} ⏭'
                    : AppLocalizations.tp(
                        'player_next_episode_countdown',
                        {'sec': '$remainingSec'},
                      ),
                style: GoogleFonts.lato(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSnack(String message) {
    if (!mounted) return;
    final theme = Theme.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: GoogleFonts.lato(
              color: theme.colorScheme.onSurface,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          backgroundColor: theme.cardColor,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1600),
        ),
      );
  }

  void _openSettingsBottomSheet() {
    _hideControlsTimer?.cancel();
    final List<String> qualityKeys = _streamResult.qualities.keys.toList();

    // Тек нақты .vtt субтитрлері бар болған жағдайда ғана көрсету
    final List<SubtitleTrackInfo> vttSubtitles =
        _streamResult.validVttSubtitles;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      isScrollControlled: true,
      builder: (sheetContext) {
        final sheetTheme = Theme.of(sheetContext);
        final sheetColors = AppColors.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: sheetColors.secondaryText.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 1. Quality (тек осы эпизодта нақты бар сапалар ғана)
                  if (qualityKeys.isNotEmpty) ...[
                    Text(
                      AppLocalizations.t('player_video_quality'),
                      style: GoogleFonts.lato(
                        color: sheetColors.secondaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: qualityKeys.map((qKey) {
                        final bool isSelected = qKey == _selectedQuality;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            _switchQuality(qKey);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.accentBtn
                                  : sheetColors.secondarySurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.accentBtn
                                    : sheetColors.border,
                              ),
                            ),
                            child: Text(
                              qKey.toLowerCase() == 'auto'
                                  ? AppLocalizations.t('player_quality_auto')
                                  : qKey,
                              style: GoogleFonts.lato(
                                color: isSelected
                                    ? Colors.white
                                    : sheetTheme.colorScheme.onSurface,
                                fontSize: 13,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),
                  ],

                  // 2. Audio / Dub (Барлық қолжетімді озвучкалар тізімі)
                  Text(
                    AppLocalizations.t('player_audio_lang_label'),
                    style: GoogleFonts.lato(
                      color: sheetColors.secondaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _buildVoiceoverListColumn(sheetContext),

                  // 3. Subtitles (тек нақты .vtt жолдары бар болғанда ғана көрсету: Off + тілдер)
                  if (vttSubtitles.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(
                      AppLocalizations.t('player_subtitles_label'),
                      style: GoogleFonts.lato(
                        color: sheetColors.secondaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        // Off опциясы
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            _activeSubtitleToken++;
                            _activeSubtitleNotifier.value = '';
                            setState(() {
                              _selectedSubtitle = null;
                              _vttCues = const [];
                            });
                            Navigator.of(sheetContext).pop();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _selectedSubtitle == null
                                  ? AppColors.accentBtn
                                  : sheetColors.secondarySurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _selectedSubtitle == null
                                    ? AppColors.accentBtn
                                    : sheetColors.border,
                              ),
                            ),
                            child: Text(
                              AppLocalizations.t('player_subtitles_off'),
                              style: GoogleFonts.lato(
                                color: _selectedSubtitle == null
                                    ? Colors.white
                                    : sheetTheme.colorScheme.onSurface,
                                fontSize: 13,
                                fontWeight: _selectedSubtitle == null
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        // Қолжетімді .vtt тілдері
                        ...vttSubtitles.map((sub) {
                          final bool isSelected =
                              _selectedSubtitle?.url == sub.url;
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              setState(() {
                                _selectedSubtitle = sub;
                              });
                              _loadVttSubtitles(sub, _streamResult.headers);
                              Navigator.of(sheetContext).pop();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AppColors.accentBtn
                                    : sheetColors.secondarySurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSelected
                                      ? AppColors.accentBtn
                                      : sheetColors.border,
                                ),
                              ),
                              child: Text(
                                sub.label,
                                style: GoogleFonts.lato(
                                  color: isSelected
                                      ? Colors.white
                                      : sheetTheme.colorScheme.onSurface,
                                  fontSize: 13,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ).whenComplete(_startAutoHideTimer);
  }

  /// Осы аниме мен серияда НАҚТЫ БАР дыбыстамалар + (қосылған болса) Kodik студиялары
  Widget _buildVoiceoverListColumn(BuildContext sheetContext) {
    final sheetTheme = Theme.of(sheetContext);
    final sheetColors = AppColors.of(sheetContext);
    final List<DubTrackOption> dubOptions = _availableDubOptions();
    final bool showKodik = ProfileDrawerOverlay.extraStudiosKodikNotifier.value &&
        _kodikStudios.isNotEmpty;

    if (dubOptions.isEmpty && !showKodik) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          AppLocalizations.t('player_episode_unavailable'),
          style: GoogleFonts.lato(
            color: sheetColors.secondaryText,
            fontSize: 13,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...dubOptions.map((dub) {
          final bool isSelected =
              _activeKodikStudio == null && dub.id == _selectedAudioSourceId;
          final qKeys = dub.qualities.keys.toList();
          final String badge = qKeys.isNotEmpty
              ? '${dub.language.toUpperCase()} • ${qKeys.take(3).join(', ')}'
              : '${dub.language.toUpperCase()} • ${dub.kind}';

          return Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: isSelected
                  ? null
                  : () {
                      Navigator.of(sheetContext).pop();
                      _switchToDub(dub);
                    },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.accentBtn.withValues(alpha: 0.18)
                      : sheetColors.secondarySurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.accentBtn
                        : sheetColors.border.withValues(alpha: 0.6),
                    width: isSelected ? 1.5 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      dub.flagEmoji,
                      style: const TextStyle(fontSize: 16),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dub.name,
                            style: GoogleFonts.lato(
                              color: sheetTheme.colorScheme.onSurface,
                              fontSize: 13.5,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            badge,
                            style: GoogleFonts.lato(
                              color: AppColors.accentBtn,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isSelected)
                      const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.accentBtn,
                        size: 20,
                      )
                    else
                      Icon(
                        Icons.chevron_right_rounded,
                        color: sheetColors.secondaryText,
                        size: 20,
                      ),
                  ],
                ),
              ),
            ),
          );
        }),
        if (showKodik) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.layers_outlined,
                color: Color(0xFF910029),
                size: 15,
              ),
              const SizedBox(width: 6),
              Text(
                AppLocalizations.t('player_kodik_studios_header'),
                style: GoogleFonts.lato(
                  color: sheetColors.secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ..._kodikStudios.map((studio) {
            final bool isSelected = _activeKodikStudio?.id == studio.id;
            final String typeTag = studio.type == 'subtitles'
                ? AppLocalizations.t('player_kodik_sub_tag')
                : AppLocalizations.t('player_kodik_voice_tag');
            return Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: isSelected
                    ? null
                    : () {
                        Navigator.of(sheetContext).pop();
                        _switchToKodikStudio(studio);
                      },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.accentBtn.withValues(alpha: 0.18)
                        : sheetColors.secondarySurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? AppColors.accentBtn
                          : sheetColors.border.withValues(alpha: 0.6),
                      width: isSelected ? 1.5 : 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      const Text('🎬', style: TextStyle(fontSize: 15)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              studio.studio,
                              style: GoogleFonts.lato(
                                color: sheetTheme.colorScheme.onSurface,
                                fontSize: 13.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Kodik • $typeTag',
                              style: GoogleFonts.lato(
                                color: sheetColors.secondaryText,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isSelected)
                        const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.accentBtn,
                          size: 20,
                        )
                      else
                        Icon(
                          Icons.chevron_right_rounded,
                          color: sheetColors.secondaryText,
                          size: 20,
                        ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  /// Арнайы «Озвучка / Дыбыстама» таңдау парағы
  void _openDubSelectorSheet() {
    _hideControlsTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      isScrollControlled: true,
      builder: (sheetContext) {
        final sheetTheme = Theme.of(sheetContext);
        final sheetColors = AppColors.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: sheetColors.secondaryText.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    AppLocalizations.t('player_audio_lang_label'),
                    style: GoogleFonts.montserrat(
                      color: sheetTheme.colorScheme.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildVoiceoverListColumn(sheetContext),
                ],
              ),
            ),
          ),
        );
      },
    ).whenComplete(_startAutoHideTimer);
  }

  String _formatDuration(Duration duration) {
    final int totalSeconds = math.max(0, duration.inSeconds);
    final int hours = totalSeconds ~/ 3600;
    final int minutes = (totalSeconds % 3600) ~/ 60;
    final int seconds = totalSeconds % 60;

    final String minStr = minutes.toString().padLeft(2, '0');
    final String secStr = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minStr:$secStr';
    }
    return '$minStr:$secStr';
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _videoController;
    final bool isReady = ctrl != null && ctrl.value.isInitialized;
    final double videoAspectRatio = (isReady && ctrl.value.aspectRatio > 0)
        ? ctrl.value.aspectRatio
        : 16 / 9;
    final bool controlsVisible = _showControls || _errorMessage != null;

    return CallbackShortcuts(
      bindings: {
        if (_isFullscreen)
          const SingleActivator(LogicalKeyboardKey.escape): () {
            _toggleFullscreen();
          },
        const SingleActivator(LogicalKeyboardKey.space): () {
          _togglePlayPause();
        },
      },
      child: Focus(
        focusNode: _keyboardFocusNode,
        autofocus: true,
        child: PopScope(
          canPop: !_isLandscape && !_isFullscreen,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) {
              _saveCurrentWatchProgress();
              _cancelActiveSearch();
              if (kIsWeb && WebFullscreen.isFullscreen) {
                WebFullscreen.exit();
              }
              _setPortraitMode();
              return;
            }
            if (!didPop && _isFullscreen) {
              _toggleFullscreen();
              return;
            }
            if (!didPop && _isLandscape) {
              _setPortraitMode().then((_) {
                if (mounted) setState(() {});
              });
            }
          },
          child: Scaffold(
            backgroundColor: AppColors.background,
            body: LayoutBuilder(
              builder: (context, constraints) {
                final double screenWidth = constraints.maxWidth;
                final double screenHeight = constraints.maxHeight;
                final bool isDesktopCinema =
                    PlatformLayout.isDesktopCinemaLayout(
                      context,
                      width: screenWidth,
                    );
                final bool isDesktopFullscreen =
                    !PlatformLayout.isMobilePlatform && _isFullscreen;
                final bool isDockedDesktopMode =
                    isDesktopCinema && !isDesktopFullscreen;
                final bool isLandscapeNow =
                    _isLandscape ||
                    (PlatformLayout.isMobilePlatform &&
                        screenWidth > screenHeight);
                final double episodePanelHeight =
                    (screenHeight * 0.38).clamp(112.0, 176.0);

                Widget buildVideoStage({
                  required bool dockedDesktop,
                  required bool desktopFullscreen,
                }) {
                  return ColoredBox(
                    color: AppColors.background,
                    child: MouseRegion(
                      onHover: _onMouseHover,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _onTapVideoSurface,
                        onVerticalDragEnd: _onVerticalDragEnd,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // 1. Видео қабаты (Kodik sandboxed iframe/WebView немесе нативті VideoPlayer)
                            Positioned.fill(
                              child: ColoredBox(
                                color: AppColors.background,
                                child: _activeKodikStudio != null
                                    ? KodikEmbedPlayer(
                                        embedUrl: _activeKodikStudio!.embedUrl,
                                        studioName: _activeKodikStudio!.studio,
                                      )
                                    : Center(
                                        child: AspectRatio(
                                          aspectRatio: videoAspectRatio,
                                          child: isReady
                                              ? FittedBox(
                                                  fit: BoxFit.contain,
                                                  child: SizedBox(
                                                    width: ctrl.value.size
                                                                .width >
                                                            0
                                                        ? ctrl.value.size.width
                                                        : 16,
                                                    height: ctrl.value.size
                                                                .height >
                                                            0
                                                        ? ctrl.value.size.height
                                                        : 9,
                                                    child: VideoPlayer(ctrl),
                                                  ),
                                                )
                                              : const ColoredBox(
                                                  color: AppColors.background,
                                                ),
                                        ),
                                      ),
                              ),
                            ),

                            // 1b. Kodik режимінде мобильді/толық экранда артқа және дыбыстама таңдау жолағы
                            if (_activeKodikStudio != null && !dockedDesktop)
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                child: SafeArea(
                                  bottom: false,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.black.withValues(alpha: 0.78),
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        IconButton(
                                          onPressed: () =>
                                              Navigator.of(context).maybePop(),
                                          icon: const Icon(
                                            Icons.arrow_back_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            'Kodik • ${_activeKodikStudio!.studio}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.lato(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: AppLocalizations.t(
                                            'player_audio_lang_label',
                                          ),
                                          onPressed: _openDubSelectorSheet,
                                          icon: const Icon(
                                            Icons.record_voice_over_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),

                            // 2. .vtt Субтитр оверлейі (тек ValueListenableBuilder қайта салады)
                            if (isReady)
                              ValueListenableBuilder<String>(
                                valueListenable: _activeSubtitleNotifier,
                                builder: (context, cueText, _) {
                                  if (cueText.isEmpty) {
                                    return const SizedBox.shrink();
                                  }
                                  return Positioned(
                                    left: 24,
                                    right: 24,
                                    bottom: dockedDesktop
                                        ? 20
                                        : (controlsVisible ? 86 : 28),
                                    child: IgnorePointer(
                                      child: Center(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.background
                                                .withValues(alpha: 0.72),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            cueText,
                                            textAlign: TextAlign.center,
                                            style: GoogleFonts.lato(
                                              color: AppColors.textPrimary,
                                              fontSize: (isLandscapeNow ||
                                                      isDesktopCinema ||
                                                      desktopFullscreen)
                                                  ? 16
                                                  : 13.5,
                                              fontWeight: FontWeight.w600,
                                              height: 1.35,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),

                            // 3. Жүктелу индикаторы + статус мәтіні
                            if (_isLoadingStream)
                              ColoredBox(
                                color: AppColors.background,
                                child: Center(
                                  child: AppLoadingState(
                                    text: _loadingStatusText,
                                  ),
                                ),
                              ),

                            // 4. Аудио немесе Сапаны ауыстыру кезіндегі қысқа жүктелу индикаторы
                            if (_isSwitchingStream)
                              Positioned.fill(
                                child: Container(
                                  color: AppColors.background
                                      .withValues(alpha: 0.55),
                                  child: Center(
                                    child: AppLoadingState(
                                      text: _switchingStatusText,
                                      compact: true,
                                    ),
                                  ),
                                ),
                              ),

                            // 5. Ойыншы басқару элементтері (Kodik iframe режимінде кликтерді бұғаттамау үшін жасырылады)
                            if (_activeKodikStudio == null)
                              Positioned.fill(
                                child: IgnorePointer(
                                  ignoring: !controlsVisible,
                                  child: AnimatedOpacity(
                                    opacity: controlsVisible ? 1.0 : 0.0,
                                    duration: const Duration(milliseconds: 200),
                                    child: Listener(
                                      behavior: HitTestBehavior.translucent,
                                      onPointerDown: (_) =>
                                          _startAutoHideTimer(),
                                      child: _buildControlsOverlay(
                                        isReady,
                                        ctrl,
                                        episodePanelHeight,
                                        dockedDesktop: dockedDesktop,
                                        desktopFullscreen: desktopFullscreen,
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                            // 6. Опенингті өткізу / Келесі серия батырмасы
                            if (isReady && !_isLoadingStream)
                              _buildFloatingActionPrompt(
                                controlsVisible:
                                    dockedDesktop ? false : controlsVisible,
                                episodePanelHeight: episodePanelHeight,
                              ),

                            // 7. Мобильді Landscape режиміндегі эпизодтар панелі
                            if (isLandscapeNow &&
                                !isDesktopCinema &&
                                !desktopFullscreen)
                              _buildLandscapeEpisodePanel(episodePanelHeight),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                // Веб/ПК Толық экран режимі (100vw x 100vh): оң жақ панель жасырылады
                if (isDesktopFullscreen) {
                  return SizedBox.expand(
                    child: buildVideoStage(
                      dockedDesktop: false,
                      desktopFullscreen: true,
                    ),
                  );
                }

                // ПК (width >= 1100): Сол жақта 70% видео + бекітілген басқару панелі, оң жақта 30% панель
                if (isDockedDesktopMode) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 70,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildTopControlBar(
                              docked: true,
                              showFullscreenActions: false,
                            ),
                            Expanded(
                              child: buildVideoStage(
                                dockedDesktop: true,
                                desktopFullscreen: false,
                              ),
                            ),
                            _buildBottomPlaybackBar(
                              isReady: isReady,
                              ctrl: ctrl,
                              episodePanelHeight: episodePanelHeight,
                              docked: true,
                              showBackButton: false,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                      Expanded(
                        flex: 30,
                        child: _buildDesktopCinemaSidebar(context),
                      ),
                    ],
                  );
                }

                return SizedBox.expand(
                  child: buildVideoStage(
                    dockedDesktop: false,
                    desktopFullscreen: false,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _reportWrongVideo() async {
    if (_isSubmittingReport) return;
    final String cleanId = ((_resolvedAnime ?? widget.anime)?.id ?? '').trim();
    if (!ApiService.isValidAnilistId(cleanId)) {
      _showSnack(AppLocalizations.t('player_report_sent'));
      return;
    }
    setState(() {
      _isSubmittingReport = true;
    });
    try {
      await ApiService.reportWrongMapping(
        anilistId: cleanId,
        episode: _currentEpisodeNumber,
        voiceover: _selectedDubName,
      );
      if (!mounted) return;
      _showSnack(AppLocalizations.t('player_report_sent'));
    } finally {
      if (mounted) {
        setState(() {
          _isSubmittingReport = false;
        });
      }
    }
  }

  Widget _buildErrorState() {
    final AppErrorType type = _isBlockedByRegion
        ? AppErrorType.serverUnreachable
        : mapExceptionToErrorType(_errorMessage);
    return AppErrorState(
      type: type,
      messageOverride: _isBlockedByRegion
          ? AppLocalizations.t('player_region_blocked')
          : _errorMessage,
      onRetry: () => _loadEpisodeStream(_currentEpisodeNumber),
    );
  }

  Widget _buildTopControlBar({
    bool docked = false,
    bool showFullscreenActions = false,
  }) {
    final String displayedAnimeTitle =
        (_resolvedAnime ?? widget.anime)?.displayTitle() ?? widget.animeTitle;

    return Container(
      color: docked ? const Color(0xFF0A0A0A) : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: _handleBackPress,
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: AppColors.textPrimary,
              size: 20,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  displayedAnimeTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${AppLocalizations.tp('episode_item_title', {
                        'num': '$_currentEpisodeNumber'
                      })} • $_currentEpisodeTitle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          ListenableBuilder(
            listenable: downloadsState,
            builder: (context, _) {
              final AnimeModel targetAnime = _resolvedAnime ??
                  widget.anime ??
                  AnimeModel(
                    id: widget.animeTitle,
                    title: displayedAnimeTitle,
                    posterUrl: widget.thumbnailUrl,
                    coverUrl: widget.thumbnailUrl,
                    computedEpisodes: _currentEpisodeNumber,
                  );
              final String lookupId = targetAnime.id.trim().isNotEmpty
                  ? targetAnime.id.trim()
                  : targetAnime.displayTitle();
              final dlItem = downloadsState.getItem(
                lookupId,
                _currentEpisodeNumber,
              );
              final bool isDownloaded = dlItem != null && dlItem.isCompleted;
              final bool isDownloading = dlItem != null && !dlItem.isCompleted;

              return IconButton(
                tooltip: AppLocalizations.t('menu_downloads'),
                onPressed: () async {
                  final String resolvedUrl =
                      _streamResult.preferredUrl ??
                          _streamResult.url ??
                          widget.videoUrl;
                  final String voiceName =
                      AudioSourceRegistry.getById(_selectedAudioSourceId)
                              ?.displayName() ??
                          'AniLibria';
                  final bool started =
                      await downloadsState.startOrToggleDownload(
                    anime: targetAnime,
                    episodeNumber: _currentEpisodeNumber,
                    episodeTitle: _currentEpisodeTitle,
                    thumbnailUrl: widget.thumbnailUrl,
                    videoUrl: resolvedUrl,
                    quality: _selectedQuality ?? '1080p',
                    dubbing: voiceName,
                  );
                  if (!mounted) return;
                  _showSnack(
                    started
                        ? AppLocalizations.tp(
                            'episode_download_started_toast',
                            {'num': '$_currentEpisodeNumber'},
                          )
                        : AppLocalizations.tp(
                            'episode_download_removed_toast',
                            {'num': '$_currentEpisodeNumber'},
                          ),
                  );
                },
                icon: isDownloading
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          value: dlItem.progress > 0 ? dlItem.progress : null,
                          color: AppColors.accent,
                          strokeWidth: 2.2,
                        ),
                      )
                    : Icon(
                        isDownloaded
                            ? Icons.download_done_rounded
                            : Icons.download_for_offline_outlined,
                        color: isDownloaded
                            ? AppColors.accent
                            : AppColors.textPrimary,
                        size: 22,
                      ),
              );
            },
          ),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: _openDubSelectorSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: AppColors.accentBtn.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: AppColors.accentBtn.withValues(alpha: 0.7),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.record_voice_over_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 92),
                    child: Text(
                      _selectedDubName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.lato(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: _isSubmittingReport ? null : _reportWrongVideo,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.22),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.flag_outlined,
                    color: Colors.white,
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    AppLocalizations.t('player_wrong_video'),
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          if (!docked || showFullscreenActions)
            IconButton(
              tooltip: AppLocalizations.t('player_cast_tooltip'),
              onPressed: () =>
                  _showSnack(AppLocalizations.t('player_coming_soon')),
              icon: const Icon(
                Icons.cast_rounded,
                color: AppColors.textPrimary,
                size: 22,
              ),
            ),
          IconButton(
            tooltip: AppLocalizations.t('nav_settings'),
            onPressed: _openSettingsBottomSheet,
            icon: const Icon(
              Icons.settings_rounded,
              color: AppColors.textPrimary,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCenterPlayControls(bool isReady) {
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () => _seekRelative(const Duration(seconds: -10)),
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: AppColors.background.withValues(alpha: 0.45),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.textPrimary.withValues(alpha: 0.24),
                  width: 1.2,
                ),
              ),
              child: const Icon(
                Icons.replay_10_rounded,
                color: AppColors.textPrimary,
                size: 24,
              ),
            ),
          ),
          const SizedBox(width: 28),
          ValueListenableBuilder<_PlaybackState>(
            valueListenable: _playbackNotifier,
            builder: (context, pb, _) {
              return GestureDetector(
                onTap: isReady ? _togglePlayPause : null,
                child: Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    color: AppColors.background.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.textPrimary.withValues(alpha: 0.30),
                      width: 1.4,
                    ),
                  ),
                  child: Icon(
                    pb.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: AppColors.textPrimary,
                    size: 36,
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 28),
          GestureDetector(
            onTap: () => _seekRelative(const Duration(seconds: 10)),
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: AppColors.background.withValues(alpha: 0.45),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.textPrimary.withValues(alpha: 0.24),
                  width: 1.2,
                ),
              ),
              child: const Icon(
                Icons.forward_10_rounded,
                color: AppColors.textPrimary,
                size: 24,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomPlaybackBar({
    required bool isReady,
    required VideoPlayerController? ctrl,
    required double episodePanelHeight,
    required bool docked,
    required bool showBackButton,
  }) {
    final bool isExpandedView = _isFullscreen || _isLandscape;

    return Container(
      color: docked ? const Color(0xFF0A0A0A) : Colors.transparent,
      padding: EdgeInsets.fromLTRB(
        10,
        docked ? 4 : 0,
        10,
        docked
            ? 8
            : (_isLandscape && _isEpisodePanelVisible
                ? episodePanelHeight + 4
                : 8),
      ),
      child: ValueListenableBuilder<_PlaybackState>(
        valueListenable: _playbackNotifier,
        builder: (context, pb, _) {
          final Duration duration = pb.duration;
          final Duration position = pb.isDragging
              ? Duration(milliseconds: pb.dragMs.round())
              : pb.position;
          final double maxMs = math.max(1.0, duration.inMilliseconds.toDouble());
          final double currentMs =
              position.inMilliseconds.toDouble().clamp(0.0, maxMs);
          final bool isMuted = pb.volume <= 0.01;

          return Row(
            children: [
              if (showBackButton)
                IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: _handleBackPress,
                  icon: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: AppColors.textPrimary,
                    size: 19,
                  ),
                ),
              IconButton(
                tooltip: pb.isPlaying ? 'Pause' : 'Play',
                onPressed: isReady ? _togglePlayPause : null,
                icon: Icon(
                  pb.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: AppColors.textPrimary,
                  size: 26,
                ),
              ),
              Text(
                _formatDuration(position),
                style: GoogleFonts.lato(
                  color: AppColors.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3.0,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6.5,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14.0,
                    ),
                    activeTrackColor: AppColors.accentBtn,
                    inactiveTrackColor:
                        AppColors.textPrimary.withValues(alpha: 0.30),
                    thumbColor: AppColors.accentBtn,
                    overlayColor:
                        AppColors.accentBtn.withValues(alpha: 0.25),
                  ),
                  child: Slider(
                    min: 0.0,
                    max: maxMs,
                    value: currentMs,
                    onChangeStart: isReady
                        ? (val) {
                            _hideControlsTimer?.cancel();
                            _playbackNotifier.value = pb.copyWith(
                              isDragging: true,
                              dragMs: val,
                            );
                          }
                        : null,
                    onChanged: isReady
                        ? (val) {
                            _playbackNotifier.value = _playbackNotifier.value
                                .copyWith(isDragging: true, dragMs: val);
                          }
                        : null,
                    onChangeEnd: isReady
                        ? (val) async {
                            final target = Duration(milliseconds: val.round());
                            await ctrl?.seekTo(target);
                            _lastKnownPosition = target;
                            _playbackNotifier.value = _playbackNotifier.value
                                .copyWith(
                                  isDragging: false,
                                  position: target,
                                );
                            _saveCurrentWatchProgress();
                            _startAutoHideTimer();
                          }
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _formatDuration(duration),
                style: GoogleFonts.lato(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              IconButton(
                tooltip: isMuted ? 'Unmute' : 'Mute',
                onPressed: isReady ? _toggleMute : null,
                icon: Icon(
                  isMuted
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  color: AppColors.textPrimary,
                  size: 21,
                ),
              ),
              if (_isLandscape &&
                  PlatformLayout.isMobilePlatform &&
                  _episodes.length > 1) ...[
                const SizedBox(width: 2),
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _isEpisodePanelVisible = !_isEpisodePanelVisible;
                    });
                    _startAutoHideTimer();
                  },
                  icon: const Icon(
                    Icons.video_library_outlined,
                    color: AppColors.textPrimary,
                    size: 17,
                  ),
                  label: Text(
                    AppLocalizations.t('title_episodes'),
                    style: GoogleFonts.lato(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              IconButton(
                tooltip: isExpandedView
                    ? AppLocalizations.t('player_portrait_tooltip')
                    : AppLocalizations.t('player_fullscreen_tooltip'),
                onPressed: _toggleFullscreen,
                icon: Icon(
                  isExpandedView
                      ? Icons.fullscreen_exit_rounded
                      : Icons.fullscreen_rounded,
                  color: AppColors.textPrimary,
                  size: 24,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildControlsOverlay(
    bool isReady,
    VideoPlayerController? ctrl,
    double episodePanelHeight, {
    bool dockedDesktop = false,
    bool desktopFullscreen = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.background.withValues(alpha: desktopFullscreen ? 0.35 : 0.70),
            AppColors.background.withValues(alpha: 0.10),
            AppColors.background.withValues(alpha: 0.15),
            AppColors.background.withValues(alpha: 0.80),
          ],
          stops: const [0.0, 0.25, 0.72, 1.0],
        ),
      ),
      child: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Жоғарғы панель (ПК/Web терезе және Толық экранда жасырылады)
            if (!dockedDesktop && !desktopFullscreen)
              _buildTopControlBar(docked: false)
            else
              const SizedBox.shrink(),

            // Fallback Banner (shows when automatic fallback occurred)
            if (_fallbackBannerText != null)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: AppWarningBanner(
                  message: _fallbackBannerText!,
                  margin: EdgeInsets.zero,
                ),
              ),

            // Ортаңғы басқару: -10s / Play-Pause / +10s
            if (isReady && _errorMessage == null && !_isLoadingStream)
              Flexible(child: _buildCenterPlayControls(isReady))
            else if (!_isLoadingStream && _errorMessage != null)
              Flexible(
                child: _buildErrorState(),
              )
            else
              const SizedBox.shrink(),

            // Төменгі басқару панелі (Docked кезінде бөлек астында орналасады)
            if (!dockedDesktop)
              _buildBottomPlaybackBar(
                isReady: isReady,
                ctrl: ctrl,
                episodePanelHeight: episodePanelHeight,
                docked: false,
                showBackButton: desktopFullscreen,
              )
            else
              const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }

  /// ПК (width >= 1100) Кинотеатр орналасуының оң жақ панелі (30% ені):
  /// Озвучка мен Сапа таңдау + Сериялар тізімі
  Widget _buildDesktopCinemaSidebar(BuildContext context) {
    final List<String> qualityKeys = _streamResult.qualities.keys.toList();

    return Container(
      color: const Color(0xFF0A0A0A),
      child: SafeArea(
        left: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Озвучка / Дыбыстама және Сапа таңдау блогы
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.record_voice_over_rounded,
                        color: Color(0xFF910029),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          AppLocalizations.t('player_audio_lang_label'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _availableDubOptions().map((dub) {
                      final bool isSelected = _activeKodikStudio == null &&
                          dub.id == _selectedAudioSourceId;
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: isSelected ? null : () => _switchToDub(dub),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFF910029)
                                : const Color(0xFF141418),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF910029)
                                  : Colors.white.withValues(alpha: 0.12),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                dub.flagEmoji,
                                style: const TextStyle(fontSize: 13),
                              ),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 165),
                                child: Text(
                                  dub.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.lato(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  if (ProfileDrawerOverlay.extraStudiosKodikNotifier.value &&
                      _kodikStudios.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(
                          Icons.layers_outlined,
                          color: Color(0xFF910029),
                          size: 14,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          AppLocalizations.t('player_kodik_studios_header'),
                          style: GoogleFonts.lato(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 130),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _kodikStudios.map((studio) {
                            final bool isSelected =
                                _activeKodikStudio?.id == studio.id;
                            return InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: isSelected
                                  ? null
                                  : () => _switchToKodikStudio(studio),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? const Color(0xFF910029)
                                      : const Color(0xFF141418),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isSelected
                                        ? const Color(0xFF910029)
                                        : Colors.white.withValues(alpha: 0.12),
                                    width: 1,
                                  ),
                                ),
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 165),
                                  child: Text(
                                    studio.studio,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.lato(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ],
                  if (qualityKeys.length > 1) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: qualityKeys.map((q) {
                        final bool isSelected = q == _selectedQuality;
                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _switchQuality(q),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF910029)
                                      .withValues(alpha: 0.25)
                                  : const Color(0xFF141418),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF910029)
                                    : Colors.white.withValues(alpha: 0.10),
                              ),
                            ),
                            child: Text(
                              q,
                              style: GoogleFonts.lato(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),

            Divider(
              height: 1,
              color: Colors.white.withValues(alpha: 0.08),
            ),

            // 2. Сериялар тізімі тақырыбы
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.video_library_rounded,
                    color: Color(0xFF910029),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${AppLocalizations.t('title_episodes')} (${_episodes.length})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 3. Сериялар тізімі (тігінен скроллданатын 16:9 HD карточкалар)
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                physics: const BouncingScrollPhysics(),
                itemCount: _episodes.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final item = _episodes[index];
                  final bool isCurrent = item.number == _currentEpisodeNumber;
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      if (item.number != _currentEpisodeNumber) {
                        _loadEpisodeStream(item.number);
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isCurrent
                            ? const Color(0xFF910029).withValues(alpha: 0.18)
                            : const Color(0xFF141418),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isCurrent
                              ? const Color(0xFF910029)
                              : Colors.white.withValues(alpha: 0.08),
                          width: isCurrent ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 112,
                              height: 63,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (item.thumbnailUrl.isNotEmpty)
                                    CachedNetworkImage(
                                      imageUrl: item.thumbnailUrl,
                                      fit: BoxFit.cover,
                                      memCacheWidth: 320,
                                      errorWidget: (_, __, ___) => Container(
                                        color: const Color(0xFF1A1A22),
                                        child: const Icon(
                                          Icons.play_circle_outline_rounded,
                                          color: Color(0xFF8E8E93),
                                          size: 22,
                                        ),
                                      ),
                                    )
                                  else
                                    Container(
                                      color: const Color(0xFF1A1A22),
                                      child: const Icon(
                                        Icons.play_circle_outline_rounded,
                                        color: Color(0xFF8E8E93),
                                        size: 22,
                                      ),
                                    ),
                                  ColoredBox(
                                    color: Colors.black.withValues(alpha: 0.28),
                                  ),
                                  Center(
                                    child: Icon(
                                      isCurrent
                                          ? Icons.equalizer_rounded
                                          : Icons.play_arrow_rounded,
                                      color: Colors.white,
                                      size: 22,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  AppLocalizations.tp('episode_number', {'num': '${item.number}'}),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.lato(
                                    color: isCurrent
                                        ? const Color(0xFFFF4D79)
                                        : const Color(0xFF8E8E93),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.lato(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: isCurrent
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    height: 1.25,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLandscapeEpisodePanel(double panelHeight) {
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      left: 0,
      right: 0,
      bottom: _isEpisodePanelVisible ? 0 : -(panelHeight + 16),
      height: panelHeight,
      child: GestureDetector(
        onTap: () {},
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: AppColors.surface.withValues(alpha: 0.88),
            border: const Border(
              top: BorderSide(color: AppColors.border, width: 1),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${AppLocalizations.t('title_episodes')} (${_episodes.length})',
                      style: GoogleFonts.lato(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _isEpisodePanelVisible = false;
                        });
                        _startAutoHideTimer();
                      },
                      child: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: AppColors.textSecondary,
                        size: 22,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _episodes.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final item = _episodes[index];
                      final bool isCurrent =
                          item.number == _currentEpisodeNumber;
                      return GestureDetector(
                        onTap: () {
                          if (item.number != _currentEpisodeNumber) {
                            _loadEpisodeStream(item.number);
                          } else {
                            setState(() {
                              _isEpisodePanelVisible = false;
                            });
                          }
                        },
                        child: Container(
                          width: 164,
                          decoration: BoxDecoration(
                            color: isCurrent
                                ? AppColors.accentBtn.withValues(alpha: 0.22)
                                : AppColors.elevatedSurface
                                    .withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isCurrent
                                  ? AppColors.accentBtn
                                  : AppColors.border,
                              width: isCurrent ? 1.8 : 1.0,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Row(
                            children: [
                              AspectRatio(
                                aspectRatio: 1,
                                child: item.thumbnailUrl.isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: item.thumbnailUrl,
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) => Container(
                                          color: AppColors.elevatedSurface,
                                          child: const Icon(
                                            Icons.play_circle_outline_rounded,
                                            color: AppColors.textSecondary,
                                            size: 22,
                                          ),
                                        ),
                                      )
                                    : Container(
                                        color: AppColors.elevatedSurface,
                                        child: const Icon(
                                          Icons.play_circle_outline_rounded,
                                          color: AppColors.textSecondary,
                                          size: 22,
                                        ),
                                      ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        AppLocalizations.tp(
                                          'player_ep_short',
                                          {'num': '${item.number}'},
                                        ),
                                        style: GoogleFonts.lato(
                                          color: isCurrent
                                              ? AppColors.accentBtn
                                              : AppColors.textSecondary,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.lato(
                                          color: AppColors.textPrimary,
                                          fontSize: 11.5,
                                          fontWeight: isCurrent
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
