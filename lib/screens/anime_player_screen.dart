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
  final Map<String, StreamResult> _availableStreams = {};
  final Map<AudioSourceType, EpisodeStreamResult> _availableSources = {};
  final Set<String> _probedUnavailableSourceIds = {};
  final Map<String, StreamResult> _sourceResults = {};
  String? _fallbackBannerText;
  Timer? _fallbackBannerTimer;

  String? _selectedQuality;
  SubtitleTrackInfo? _selectedSubtitle; // null == Off
  List<_VttCue> _vttCues = const [];
  String _activeSubtitleText = '';

  bool _isLoadingStream = true;
  bool _isSwitchingStream = false;
  String _switchingStatusText = '';
  bool _isBlockedByRegion = false;
  String? _errorMessage;

  bool _showControls = true;
  bool _isLandscape = false;
  bool _isEpisodePanelVisible = false;
  bool _isDraggingSeek = false;
  double _dragSeekMs = 0.0;
  bool _hasHandledEpisodeEnd = false;
  bool _hasSkippedOpening = false;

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

    _setPortraitMode();
    WakelockPlus.enable();
    _initAndLoadEpisode();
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
    _saveCurrentWatchProgress();
    _historySaveTimer?.cancel();
    _historySaveTimer = null;
    _cancelActiveSearch();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      isPlayerRouteActiveNotifier.value = false;
    });
    try {
      if (!kIsWeb) {
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
        ]);
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    } finally {
      _hideControlsTimer?.cancel();
      _videoController?.removeListener(_onVideoListener);
      _videoController?.dispose();
      WakelockPlus.disable();
      super.dispose();
    }
  }

  Future<void> _setPortraitMode() async {
    _isLandscape = false;
    _isEpisodePanelVisible = false;
    if (!kIsWeb) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  Future<void> _setLandscapeMode() async {
    _isLandscape = true;
    if (!kIsWeb) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  Future<void> _toggleOrientation() async {
    if (_isLandscape) {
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
    if (_isLandscape) {
      await _setPortraitMode();
      if (mounted) setState(() {});
      return;
    }
    _saveCurrentWatchProgress();
    _cancelActiveSearch();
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
      _availableStreams.clear();
      _availableSources.clear();
      _probedUnavailableSourceIds.clear();
      _sourceResults.clear();
      _fallbackBannerText = null;
      _vttCues = const [];
      _activeSubtitleText = '';
      _selectedSubtitle = null;
      _isLoadingStream = true;
      _loadingStatusText = AppLocalizations.t('status_searching_anilibria');
      _isBlockedByRegion = false;
      _errorMessage = null;
      _hasHandledEpisodeEnd = false;
      _hasSkippedOpening = false;
      _isEpisodePanelVisible = false;
      _showControls = true;
    });

    bool anyEpisodeMissing = false;
    bool anilibriaWasBlocked = false;

    // 30 секундтық жалпы лимит таймері: уақыт бітсе іздеуді тоқтатып, нәтижені көрсетеді
    _totalSearchTimer = Timer(totalVideoFindTimeout, () {
      if (!mounted || loadToken != _activeLoadToken) return;
      searchToken.cancel(timedOut: true);
      if (_isLoadingStream) {
        setState(() {
          _isBlockedByRegion = anilibriaWasBlocked;
          _isLoadingStream = false;
          _errorMessage = anilibriaWasBlocked
              ? AppLocalizations.t('player_region_blocked')
              : (anyEpisodeMissing
                  ? AppLocalizations.t('player_episode_unavailable')
                  : AppLocalizations.t('player_anime_unavailable'));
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
    final List<String> synonyms = anime?.synonyms ?? const [];

    if (anime != null &&
        anime.computedEpisodes > 0 &&
        episodeNumber > anime.computedEpisodes) {
      anyEpisodeMissing = true;
    }

    try {
      // 1. Пайдаланушының осы аниме үшін (WatchHistoryState / PreferredAudioStorage) таңдаулы дыбыстамасын анықтау
      final String? historyVoiceover = animeId.isNotEmpty
          ? watchHistoryState.getProgress(animeId)?.selectedVoiceover
          : null;
      final String? perAnimePref = animeId.isNotEmpty
          ? await PreferredAudioStorage.getPreferredAudioForAnime(animeId)
          : null;
      final String? globalPref =
          await PreferredAudioStorage.getGlobalPreferredAudio();
      final String preferredSourceId = historyVoiceover ??
          perAnimePref ??
          globalPref ??
          (AudioSourceRegistry.sources.isNotEmpty
              ? AudioSourceRegistry.sources.first.id
              : 'anilibria_ru');

      // 1.5. ЕҢ БІРІНШІ ЖҰМЫС ІСТЕЙТІН СІЛТЕМЕНІ БІРДЕН ОЙНАТУ (барлық озвучкаларды күтпей!),
      // ал қалған озвучкаларды артқы планда жүктеп тізімге қосамыз.
      final AnimeModel targetLookupAnime = anime ??
          AnimeModel(
            id: animeId.isNotEmpty ? animeId : widget.animeTitle,
            title: primaryTitle,
            englishTitle: englishTitle,
            romajiTitle: romajiTitle,
            titleRu: widget.russianTitle,
            posterUrl: widget.thumbnailUrl,
            coverUrl: widget.thumbnailUrl,
          );

      void applyBackgroundDubs(List<DubTrackOption> allDubs) {
        if (!mounted ||
            loadToken != _activeLoadToken ||
            searchToken.isCancelled ||
            allDubs.isEmpty) {
          return;
        }
        setState(() {
          _availableDubs = allDubs;
          for (final dub in allDubs) {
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
      }

      final DubTrackOption? firstFastDub =
          await VideoRepository.fetchFirstPlayableDubFast(
        targetLookupAnime,
        episodeNumber,
        preferredSourceId: preferredSourceId,
        cancelToken: searchToken,
        onAllDubsReady: applyBackgroundDubs,
      );

      if (!mounted ||
          loadToken != _activeLoadToken ||
          searchToken.isCancelled) {
        return;
      }

      if (firstFastDub != null && firstFastDub.hasStream) {
        if (_availableDubs.isEmpty) {
          _availableDubs = [firstFastDub];
        }
        final StreamResult chosenResult = firstFastDub.toStreamResult();
        _availableStreams[firstFastDub.id] = chosenResult;
        _sourceResults[firstFastDub.id] = chosenResult;

        final String? initialQuality = chosenResult.preferredQuality;
        final String? initialUrl = chosenResult.preferredUrl;

        if (initialUrl != null && initialUrl.isNotEmpty) {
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

          if (_videoController != null &&
              _videoController!.value.isInitialized) {
            _showSnack(
              AppLocalizations.tp(
                'player_playing_source',
                {'source': firstFastDub.name},
              ),
            );
            // Қалған қосымша озвучкаларды да артқы планда тексеру
            unawaited(
              _probeRemainingSourcesInBackground(
                loadToken: loadToken,
                searchToken: searchToken,
                anime: targetLookupAnime,
                episodeNumber: episodeNumber,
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
          return;
        }
      }

      // 2. Іздеу кезегін құру: алдымен таңдаулы көз, содан соң қалғандары басымдық ретімен (тек іске асырылғандары)
      final List<AudioSource> prioritySources = [];
      final AudioSource? prefSource =
          AudioSourceRegistry.getById(preferredSourceId);
      if (prefSource != null && prefSource.isImplemented) {
        prioritySources.add(prefSource);
      }
      for (final s in AudioSourceRegistry.sources) {
        if (s.isImplemented && !prioritySources.any((p) => p.id == s.id)) {
          prioritySources.add(s);
        }
      }

      AudioSource? chosenAudioSource;
      StreamResult? chosenResult;

      // 3. Кезегімен іздеу (10с таймаут әр сұранысқа, 30с жалпы лимит)
      for (int i = 0; i < prioritySources.length; i++) {
        if (searchToken.isCancelled || loadToken != _activeLoadToken) return;
        final AudioSource currentSource = prioritySources[i];

        if (mounted && loadToken == _activeLoadToken) {
          setState(() {
            _loadingStatusText = currentSource.id == 'anilibria_ru'
                ? AppLocalizations.t('status_searching_anilibria')
                : AppLocalizations.t('status_checking_other_source');
          });
        }

        StreamResult? res;
        if (anime != null) {
          res = await currentSource.fetchStream(
            anime,
            episodeNumber,
            cancelToken: searchToken,
          );
        } else {
          final sourceType = AudioSourceType.fromId(currentSource.id) ??
              AudioSourceType.anilibriaRussian;
          res = await VideoRepository.fetchStreamFromSource(
            sourceType: sourceType,
            animeId: animeId,
            episode: episodeNumber,
            primaryTitle: primaryTitle,
            englishTitle: englishTitle,
            romajiTitle: romajiTitle,
            synonyms: synonyms,
            russianTitle: widget.russianTitle,
            cancelToken: searchToken,
          );
        }

        if (!mounted ||
            loadToken != _activeLoadToken ||
            searchToken.isCancelled) {
          return;
        }

        if (res != null) {
          _sourceResults[currentSource.id] = res;
          if (res.isEpisodeMissing) {
            anyEpisodeMissing = true;
            _probedUnavailableSourceIds.add(currentSource.id);
          }
          if (res.isBlockedByRegion) {
            if (currentSource.id == 'anilibria_ru') {
              anilibriaWasBlocked = true;
            }
            _probedUnavailableSourceIds.add(currentSource.id);
          }
          if (res.hasStream && !res.isBlockedByRegion) {
            _availableStreams[currentSource.id] = res;
            final legacyType = AudioSourceType.fromId(currentSource.id);
            if (legacyType != null) {
              _availableSources[legacyType] = EpisodeStreamResult(
                sourceId: currentSource.id,
                sourceType: legacyType,
                qualities: res.qualities,
                audioSources: res.audioSources,
                subtitles: res.subtitles,
                headers: res.headers,
                isBlockedByRegion: res.isBlockedByRegion,
                hasHardcodedSubtitles: res.hasHardcodedSubtitles,
                isAnimeFound: res.isAnimeFound,
                isEpisodeMissing: res.isEpisodeMissing,
                isServerUnreachable: res.isServerUnreachable,
              );
            }
            chosenAudioSource = currentSource;
            chosenResult = res;
            break;
          } else {
            _probedUnavailableSourceIds.add(currentSource.id);
          }
        } else {
          _probedUnavailableSourceIds.add(currentSource.id);
        }
      }

      if (!mounted || loadToken != _activeLoadToken) return;

      final String fallbackUnavailableMessage = anilibriaWasBlocked
          ? AppLocalizations.t('player_region_blocked')
          : (anyEpisodeMissing
              ? AppLocalizations.t('player_episode_unavailable')
              : AppLocalizations.t('player_anime_unavailable'));

      if (chosenResult == null ||
          !chosenResult.hasStream ||
          chosenAudioSource == null) {
        _totalSearchTimer?.cancel();
        setState(() {
          _isBlockedByRegion = anilibriaWasBlocked;
          _isLoadingStream = false;
          _errorMessage = fallbackUnavailableMessage;
          _showControls = true;
        });
        return;
      }

      final String? initialQuality = chosenResult.preferredQuality;
      final String? initialUrl = chosenResult.preferredUrl;

      if (initialUrl == null || initialUrl.isEmpty) {
        _totalSearchTimer?.cancel();
        setState(() {
          _isLoadingStream = false;
          _errorMessage = fallbackUnavailableMessage;
          _showControls = true;
        });
        return;
      }

      // 4. Егер бастапқы таңдалған дыбыстама табылмаса, келесі көзге ауысқанда плашка (banner) көрсету
      if (chosenAudioSource.id != preferredSourceId) {
        final String curName = chosenAudioSource.displayName();
        _fallbackBannerText = AppLocalizations.t('warning_fallback_audio')
            .replaceAll('{audio}', curName);
        _fallbackBannerTimer?.cancel();
        _fallbackBannerTimer = Timer(const Duration(seconds: 6), () {
          if (mounted) {
            setState(() {
              _fallbackBannerText = null;
            });
          }
        });
      } else {
        _fallbackBannerText = null;
      }

      _streamResult = chosenResult;
      _selectedAudioSourceId = chosenAudioSource.id;
      _selectedAudioSource = AudioSourceType.fromId(chosenAudioSource.id) ??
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
            {'source': chosenAudioSource.displayName()},
          ),
        );

        // Қалған аудио көздерді фонда тексеріп, нақты барларын ғана мәзірге қосу
        _probeRemainingSourcesInBackground(
          loadToken: loadToken,
          searchToken: searchToken,
          anime: anime,
          episodeNumber: episodeNumber,
        );
      }
    } catch (_) {
      _totalSearchTimer?.cancel();
      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isLoadingStream = false;
        _errorMessage = anyEpisodeMissing
            ? AppLocalizations.t('player_episode_unavailable')
            : AppLocalizations.t('player_anime_unavailable');
        _showControls = true;
      });
    } finally {
      if (loadToken == _activeLoadToken) {
        _totalSearchTimer?.cancel();
        if (mounted && _isLoadingStream && _videoController == null) {
          setState(() {
            _isLoadingStream = false;
            _errorMessage ??= anyEpisodeMissing
                ? AppLocalizations.t('player_episode_unavailable')
                : AppLocalizations.t('player_anime_unavailable');
            _showControls = true;
          });
        }
      }
    }
  }

  Future<void> _probeRemainingSourcesInBackground({
    required int loadToken,
    required VideoSearchToken searchToken,
    required AnimeModel? anime,
    required int episodeNumber,
  }) async {
    if (anime == null || searchToken.isCancelled) return;

    final sourcesToProbe = AudioSourceRegistry.sources.where((source) {
      if (!source.isImplemented) return false;
      if (_availableStreams.containsKey(source.id) ||
          _probedUnavailableSourceIds.contains(source.id)) {
        return false;
      }
      return true;
    }).toList();

    if (sourcesToProbe.isEmpty) return;

    final futures = sourcesToProbe.map((source) async {
      if (searchToken.isCancelled || loadToken != _activeLoadToken) return;
      try {
        final res = await source.fetchStream(
          anime,
          episodeNumber,
          cancelToken: searchToken,
        );
        if (!mounted ||
            loadToken != _activeLoadToken ||
            searchToken.isCancelled) {
          return;
        }
        if (res != null) {
          _sourceResults[source.id] = res;
        }
        if (res != null && res.hasStream && !res.isBlockedByRegion) {
          setState(() {
            _availableStreams[source.id] = res;
            final legacyType = AudioSourceType.fromId(source.id);
            if (legacyType != null) {
              _availableSources[legacyType] = EpisodeStreamResult(
                sourceId: source.id,
                sourceType: legacyType,
                url: res.preferredUrl ?? res.url,
                qualities: res.qualities,
                audioSources: res.audioSources,
                subtitles: res.subtitles,
                headers: res.headers,
                isBlockedByRegion: res.isBlockedByRegion,
                hasHardcodedSubtitles: res.hasHardcodedSubtitles,
                isAnimeFound: res.isAnimeFound,
                isEpisodeMissing: res.isEpisodeMissing,
                isServerUnreachable: res.isServerUnreachable,
              );
            }
          });
        } else {
          _probedUnavailableSourceIds.add(source.id);
        }
      } catch (e) {
        _probedUnavailableSourceIds.add(source.id);
        debugPrint('[Player] background probe for ${source.id} error: $e');
      }
    });

    await Future.wait(futures);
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
    final Duration effectiveTimeout =
        remaining < sourceRequestTimeout ? remaining : sourceRequestTimeout;

    final controller = VideoPlayerController.networkUrl(
      Uri.parse(url),
      httpHeaders: headers,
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
      _saveCurrentWatchProgress();

      if (autoPlay) {
        await controller.play();
        await WakelockPlus.enable();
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
    if (dub.id == _selectedAudioSourceId && dub.name == _selectedDubName) {
      return;
    }

    final currentController = _videoController;
    final Duration previousPosition =
        (currentController != null && currentController.value.isInitialized)
            ? currentController.value.position
            : _lastKnownPosition;
    final bool wasPlaying = currentController?.value.isPlaying ?? true;

    final StreamResult targetStream = dub.toStreamResult();
    final String? targetQuality =
        targetStream.pickClosestQuality(_selectedQuality);
    final String targetUrl = (targetQuality != null
            ? targetStream.qualities[targetQuality]
            : null) ??
        targetStream.preferredUrl ??
        dub.videoUrl;

    if (targetUrl.isEmpty) {
      _showSnack('${dub.name}: ағын табылмады');
      return;
    }

    final int loadToken = ++_activeLoadToken;

    setState(() {
      _selectedAudioSourceId = dub.id;
      _selectedDubName = dub.name;
      _selectedAudioSource =
          AudioSourceType.fromId(dub.id) ?? AudioSourceType.anilibriaRussian;
      _streamResult = targetStream;
      _selectedQuality = targetQuality;
      _isSwitchingStream = true;
      _switchingStatusText = AppLocalizations.tp(
        'player_switching_to',
        {'target': dub.name},
      );
      _vttCues = const [];
      _activeSubtitleText = '';
    });

    final AnimeModel? anime = _resolvedAnime ?? widget.anime;
    final String animeId = (anime?.id ?? widget.animeTitle).trim();
    if (animeId.isNotEmpty) {
      PreferredAudioStorage.setPreferredAudioForAnime(animeId, dub.id);
      PreferredAudioStorage.setGlobalPreferredAudio(dub.id);
      watchHistoryState.updateVoiceoverPreference(
        animeId,
        voiceover: dub.id,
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
        dubId: dub.id,
        dubName: dub.name,
        language: dub.language,
      ),
    );

    final validSubs = targetStream.validVttSubtitles;
    _selectedSubtitle = validSubs.isNotEmpty ? validSubs.first : null;
    if (_selectedSubtitle != null) {
      _loadVttSubtitles(_selectedSubtitle!, targetStream.headers);
    }

    final newController = VideoPlayerController.networkUrl(
      Uri.parse(targetUrl),
      httpHeaders: targetStream.headers,
    );
    try {
      await newController.initialize().timeout(sourceRequestTimeout);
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

      await currentController?.dispose();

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
        _isSwitchingStream = false;
      });
      _showSnack('${dub.name} жүктелмеді, алдыңғы ағын сақталды');
    }
  }

  Future<void> _switchAudioSource(dynamic target) async {
    if (target is DubTrackOption) {
      await _switchToDub(target);
      return;
    }

    if (target is AudioSource) {
      final matchingDub =
          _availableDubs.where((d) => d.id == target.id).firstOrNull;
      if (matchingDub != null) {
        await _switchToDub(matchingDub);
        return;
      }
    }

    AudioSource? targetSource;
    if (target is AudioSource) {
      targetSource = target;
    } else if (target is AudioSourceType) {
      targetSource = AudioSourceRegistry.getById(target.sourceId);
    } else if (target is String) {
      targetSource = AudioSourceRegistry.getById(target);
    }
    if (targetSource == null) return;
    if (targetSource.id == _selectedAudioSourceId) return;

    final currentController = _videoController;
    final Duration previousPosition =
        (currentController != null && currentController.value.isInitialized)
            ? currentController.value.position
            : _lastKnownPosition;
    final bool wasPlaying = currentController?.value.isPlaying ?? true;

    StreamResult? targetStream = _availableStreams[targetSource.id];

    // Егер stream әлі жоқ болса, 6 секундтық шектеумен сұрап көреміз
    if (targetStream == null || !targetStream.hasStream) {
      final anime = _resolvedAnime ?? widget.anime;
      if (anime != null) {
        setState(() {
          _isSwitchingStream = true;
          _switchingStatusText = AppLocalizations.tp(
            'player_switching_to',
            {'target': targetSource!.displayName()},
          );
        });
        final searchToken =
            VideoSearchToken(totalTimeout: externalSourceTimeout);
        final fetched = await targetSource
            .fetchStream(
              anime,
              _currentEpisodeNumber,
              cancelToken: searchToken,
            )
            .timeout(externalSourceTimeout, onTimeout: () => null);
        if (fetched != null &&
            fetched.hasStream &&
            !fetched.isBlockedByRegion) {
          targetStream = fetched;
          _availableStreams[targetSource.id] = fetched;
        } else {
          _probedUnavailableSourceIds.add(targetSource.id);
        }
      }
    }

    if (!mounted) return;

    // Тек ағын мүлде болмаған жағдайда ғана резервтік AniLibria-ға ауысамыз
    if (targetStream == null || !targetStream.hasStream) {
      await _fallbackToWorkingAniLibria(
        requestedSource: targetSource,
        previousPosition: previousPosition,
        wasPlaying: wasPlaying,
      );
      return;
    }

    final String? targetQuality =
        targetStream.pickClosestQuality(_selectedQuality);
    final String? targetUrl = (targetQuality != null
            ? targetStream.qualities[targetQuality]
            : null) ??
        targetStream.preferredUrl ??
        targetStream.url;
    if (targetUrl == null || targetUrl.isEmpty) {
      await _fallbackToWorkingAniLibria(
        requestedSource: targetSource,
        previousPosition: previousPosition,
        wasPlaying: wasPlaying,
      );
      return;
    }

    final int loadToken = ++_activeLoadToken;

    setState(() {
      _selectedAudioSourceId = targetSource!.id;
      _selectedAudioSource = AudioSourceType.fromId(targetSource.id) ??
          AudioSourceType.anilibriaRussian;
      _streamResult = targetStream!;
      _selectedQuality = targetQuality;
      _isSwitchingStream = true;
      _switchingStatusText = AppLocalizations.tp(
        'player_switching_to',
        {'target': targetSource.displayName()},
      );
      _vttCues = const [];
      _activeSubtitleText = '';
    });

    // Осы аниме үшін таңдауды сақтау
    final String animeId = (_resolvedAnime ?? widget.anime)?.id ?? '';
    if (animeId.isNotEmpty) {
      PreferredAudioStorage.setPreferredAudioForAnime(animeId, targetSource.id);
      watchHistoryState.updateVoiceoverPreference(
        animeId,
        voiceover: targetSource.id,
        language: targetSource.language,
      );
      _saveCurrentWatchProgress();
    }

    final validSubs = targetStream.validVttSubtitles;
    _selectedSubtitle = validSubs.isNotEmpty ? validSubs.first : null;
    if (_selectedSubtitle != null) {
      _loadVttSubtitles(_selectedSubtitle!, targetStream.headers);
    }

    final newController = VideoPlayerController.networkUrl(
      Uri.parse(targetUrl),
      httpHeaders: targetStream.headers,
    );
    try {
      await newController.initialize().timeout(sourceRequestTimeout);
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

      await currentController?.dispose();

      if (!mounted || loadToken != _activeLoadToken) return;
      setState(() {
        _isSwitchingStream = false;
      });
      _showSnack(
        AppLocalizations.tp(
          'player_playing_source',
          {'source': targetSource.displayName()},
        ),
      );
      _startAutoHideTimer();
    } catch (e) {
      debugPrint(
        '[DIAG][Player] Failed to load stream on switchAudioSource("${targetSource.displayName()}"): $e',
      );
      await newController.dispose();
      _availableStreams.remove(targetSource.id);
      _probedUnavailableSourceIds.add(targetSource.id);

      await _fallbackToWorkingAniLibria(
        requestedSource: targetSource,
        previousPosition: previousPosition,
        wasPlaying: wasPlaying,
      );
    }
  }

  Future<void> _fallbackToWorkingAniLibria({
    required AudioSource requestedSource,
    StreamResult? fallbackCandidate,
    required Duration previousPosition,
    required bool wasPlaying,
  }) async {
    final String anilibriaName = VideoRepository.anilibriaSource.displayName();
    final String notice = AppLocalizations.tp('player_fallback_banner', {
      'preferred': requestedSource.displayName(),
      'current': anilibriaName,
    });

    _fallbackBannerTimer?.cancel();
    _fallbackBannerText = notice;
    _fallbackBannerTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) {
        setState(() {
          _fallbackBannerText = null;
        });
      }
    });

    // Егер қазіргі контроллер де AniLibria болса, қара экрансыз тоқтаған секундтан жалғастырамыз
    final currentController = _videoController;
    if (_selectedAudioSourceId == 'anilibria_ru' &&
        currentController != null &&
        currentController.value.isInitialized) {
      if (wasPlaying && !currentController.value.isPlaying) {
        await currentController.play();
      }
      if (mounted) {
        setState(() {
          _isSwitchingStream = false;
        });
        _showSnack(notice);
        _startAutoHideTimer();
      }
      return;
    }

    StreamResult? anilibriaStream =
        _availableStreams['anilibria_ru'] ?? fallbackCandidate;
    if (anilibriaStream == null || !anilibriaStream.hasStream) {
      final anime = _resolvedAnime ?? widget.anime;
      if (anime != null) {
        anilibriaStream = await VideoRepository.anilibriaSource
            .fetchStream(
              anime,
              _currentEpisodeNumber,
              cancelToken:
                  VideoSearchToken(totalTimeout: externalSourceTimeout),
            )
            .timeout(externalSourceTimeout, onTimeout: () => null);
      }
    }

    if (anilibriaStream != null &&
        anilibriaStream.hasStream &&
        !anilibriaStream.isBlockedByRegion) {
      _availableStreams['anilibria_ru'] = anilibriaStream;
      final String? fbQuality =
          anilibriaStream.pickClosestQuality(_selectedQuality);
      final String? fbUrl =
          (fbQuality != null ? anilibriaStream.qualities[fbQuality] : null) ??
              anilibriaStream.preferredUrl ??
              anilibriaStream.url;
      if (fbUrl != null && fbUrl.isNotEmpty) {
        final int loadToken = ++_activeLoadToken;
        final fbController = VideoPlayerController.networkUrl(
          Uri.parse(fbUrl),
          httpHeaders: anilibriaStream.headers,
        );
        try {
          await fbController.initialize().timeout(sourceRequestTimeout);
          if (!mounted || loadToken != _activeLoadToken) {
            await fbController.dispose();
            return;
          }
          if (previousPosition > Duration.zero) {
            final dur = fbController.value.duration;
            final safeSeek = (dur > Duration.zero && previousPosition >= dur)
                ? Duration.zero
                : previousPosition;
            if (safeSeek > Duration.zero) {
              await fbController.seekTo(safeSeek);
            }
          }
          currentController?.removeListener(_onVideoListener);
          fbController.addListener(_onVideoListener);
          _videoController = fbController;
          _lastKnownPosition = fbController.value.position;
          _lastKnownDuration = fbController.value.duration;

          if (wasPlaying) {
            await fbController.play();
          } else {
            await fbController.pause();
          }
          await currentController?.dispose();

          if (!mounted || loadToken != _activeLoadToken) return;
          setState(() {
            _selectedAudioSourceId = 'anilibria_ru';
            _selectedAudioSource = AudioSourceType.anilibriaRussian;
            _streamResult = anilibriaStream!;
            _selectedQuality = fbQuality;
            _isSwitchingStream = false;
          });
          _showSnack(notice);
          _startAutoHideTimer();
          return;
        } catch (_) {
          await fbController.dispose();
        }
      }
    }

    // Қосалқы сақтық: егер бұрынғы контроллер тірі болса, соны қалдырамыз (қара экран болмауы үшін)
    if (mounted) {
      setState(() {
        _isSwitchingStream = false;
        _isLoadingStream = false;
        if (currentController == null ||
            !currentController.value.isInitialized) {
          _errorMessage = AppLocalizations.t('player_anime_unavailable');
          _showControls = true;
        }
      });
      _showSnack(AppLocalizations.t('player_audio_unavailable_for_episode'));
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

    final newController = VideoPlayerController.networkUrl(
      Uri.parse(targetUrl),
      httpHeaders: _streamResult.headers,
    );
    try {
      await newController.initialize().timeout(sourceRequestTimeout);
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
      _activeSubtitleText = '';
    });

    try {
      final res = await http
          .get(Uri.parse(track.url), headers: headers)
          .timeout(consumetRequestTimeout);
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
    if (nextCue != _activeSubtitleText) {
      _activeSubtitleText = nextCue;
    }

    final bool isEnded = value.duration > Duration.zero &&
        value.position >= value.duration - const Duration(milliseconds: 300) &&
        !value.isPlaying;

    if (isEnded && !_hasHandledEpisodeEnd) {
      _hasHandledEpisodeEnd = true;
      _saveCurrentWatchProgress();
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

    if (!_isDraggingSeek) {
      setState(() {});
    }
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
    _saveCurrentWatchProgress();
    if (!mounted) return;
    setState(() {
      _showControls = true;
    });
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

  bool get _isOpeningActive {
    if (_hasSkippedOpening) return false;
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized || !ctrl.value.isPlaying) {
      return false;
    }
    final int posSec = ctrl.value.position.inSeconds;
    final int durSec = ctrl.value.duration.inSeconds;
    if (durSec <= 0) return false;

    final int start = _streamResult.opStart ?? 30;
    final int end = _streamResult.opEnd ?? 180;

    if (end > start && posSec >= start && posSec <= end) {
      return true;
    }
    return false;
  }

  Future<void> _skipOpening() async {
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final Duration maxDur = ctrl.value.duration;
    final Duration rawTarget =
        ctrl.value.position + const Duration(seconds: 85);
    final Duration target =
        (maxDur > Duration.zero && rawTarget > maxDur) ? maxDur : rawTarget;
    await ctrl.seekTo(target);
    _lastKnownPosition = target;
    _saveCurrentWatchProgress();
    if (!mounted) return;
    setState(() {
      _hasSkippedOpening = true;
    });
  }

  bool get _isEndingActive {
    if (!_hasNextEpisode) return false;
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized) return false;
    final duration = ctrl.value.duration;
    final position = ctrl.value.position;
    if (duration <= Duration.zero) return false;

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
    final bool showSkip = _isOpeningActive;
    final bool showNext = !showSkip && _isEndingActive;
    final bool anyVisible = showSkip || showNext;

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
      child: AnimatedSlide(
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
                AppLocalizations.t('player_skip_opening_85'),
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
                AppLocalizations.tp(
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

    // Тек осы эпизод үшін нақты дерек қайтарған аудио көздерді ретімен тізу
    final List<AudioSourceType> availableAudioTypes = [
      for (final type in AudioSourceType.values)
        if (_availableSources.containsKey(type) &&
            _availableSources[type]!.hasStream)
          type,
    ];
    if (availableAudioTypes.isEmpty && _streamResult.hasStream) {
      availableAudioTypes.add(_selectedAudioSource);
    }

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
                            setState(() {
                              _selectedSubtitle = null;
                              _vttCues = const [];
                              _activeSubtitleText = '';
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

  /// Барлық қолжетімді озвучкалар тізімі (тек AniLibria-мен шектелмейді)
  Widget _buildVoiceoverListColumn(BuildContext sheetContext) {
    final sheetTheme = Theme.of(sheetContext);
    final sheetColors = AppColors.of(sheetContext);

    if (_availableDubs.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _availableDubs.map((dub) {
          final bool isSelected =
              dub.id == _selectedAudioSourceId && dub.name == _selectedDubName;
          final qKeys = dub.qualities.keys.toList();
          final String badge = dub.isCustom
              ? 'Custom • ${dub.language.toUpperCase()} • ${qKeys.take(2).join(', ')}'
              : (qKeys.isNotEmpty
                  ? '${dub.language.toUpperCase()} • ${qKeys.take(3).join(', ')}'
                  : '${dub.language.toUpperCase()} • ${dub.kind}');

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
                              color: dub.isDirectSource
                                  ? AppColors.accentBtn
                                  : sheetColors.secondaryText,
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
        }).toList(),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: AudioSourceRegistry.sources.map((source) {
        final bool isSelected = source.id == _selectedAudioSourceId;
        final StreamResult? stream =
            _availableStreams[source.id] ?? (isSelected ? _streamResult : null);
        final bool hasStream =
            source.isImplemented && stream != null && stream.hasStream;
        final String statusBadge = hasStream && stream.qualities.isNotEmpty
            ? stream.qualities.keys.take(3).join(', ')
            : '${source.language.toUpperCase()} • ${source.kind.name}';

        return Padding(
          padding: const EdgeInsets.only(bottom: 8.0),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: source.isImplemented && !isSelected
                ? () {
                    Navigator.of(sheetContext).pop();
                    _switchAudioSource(source);
                  }
                : null,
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
                    source.flagEmoji,
                    style: const TextStyle(fontSize: 16),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          source.displayName(),
                          style: GoogleFonts.lato(
                            color: sheetTheme.colorScheme.onSurface,
                            fontSize: 13,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          statusBadge,
                          style: GoogleFonts.lato(
                            color: hasStream
                                ? AppColors.accentBtn
                                : sheetColors.secondaryText,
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
      }).toList(),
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

    return PopScope(
      canPop: !_isLandscape,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _saveCurrentWatchProgress();
          _cancelActiveSearch();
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
            final bool isDesktopCinema = screenWidth >= 1100;
            final double episodePanelHeight =
                (screenHeight * 0.38).clamp(112.0, 176.0);

            final Widget videoStage = ColoredBox(
              color: AppColors.background,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _onTapVideoSurface,
                onVerticalDragEnd: _onVerticalDragEnd,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1. Center + AspectRatio арқылы толық экранды видео (BoxFit.contain)
                    Positioned.fill(
                      child: ColoredBox(
                        color: AppColors.background,
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: videoAspectRatio,
                            child: isReady
                                ? FittedBox(
                                    fit: BoxFit.contain,
                                    child: SizedBox(
                                      width: ctrl.value.size.width > 0
                                          ? ctrl.value.size.width
                                          : 16,
                                      height: ctrl.value.size.height > 0
                                          ? ctrl.value.size.height
                                          : 9,
                                      child: VideoPlayer(ctrl),
                                    ),
                                  )
                                : const ColoredBox(color: AppColors.background),
                          ),
                        ),
                      ),
                    ),

                    // 2. .vtt Субтитр оверлейі (Видеоның төменгі бөлігінде)
                    if (isReady && _activeSubtitleText.isNotEmpty)
                      Positioned(
                        left: 24,
                        right: 24,
                        bottom: controlsVisible ? 86 : 28,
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
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _activeSubtitleText,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.lato(
                                  color: AppColors.textPrimary,
                                  fontSize:
                                      (_isLandscape || isDesktopCinema) ? 16 : 13.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ),
                        ),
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
                          color: AppColors.background.withValues(alpha: 0.55),
                          child: Center(
                            child: AppLoadingState(
                              text: _switchingStatusText,
                              compact: true,
                            ),
                          ),
                        ),
                      ),

                    // 5. Ойыншы басқару элементтері (Controls Overlay)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: !controlsVisible,
                        child: AnimatedOpacity(
                          opacity: controlsVisible ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 200),
                          child: Listener(
                            behavior: HitTestBehavior.translucent,
                            onPointerDown: (_) => _startAutoHideTimer(),
                            child: _buildControlsOverlay(
                              isReady,
                              ctrl,
                              episodePanelHeight,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 6. Опенингті өткізу (Skip Opening) / Келесі серия (Next Episode)
                    if (isReady && !_isLoadingStream)
                      _buildFloatingActionPrompt(
                        controlsVisible: controlsVisible,
                        episodePanelHeight: episodePanelHeight,
                      ),

                    // 7. Landscape режиміндегі көлденең эпизодтар панелі (тек мобильді/планшетте)
                    if (_isLandscape && !isDesktopCinema)
                      _buildLandscapeEpisodePanel(episodePanelHeight),
                  ],
                ),
              ),
            );

            // ПК (width >= 1100): Кинотеатр орналасуы — сол жақта (70%) 16:9 видео плеер, оң жақта (30%) сериялар мен озвучка таңдау панелі
            if (isDesktopCinema) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 70,
                    child: videoStage,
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

            return SizedBox.expand(child: videoStage);
          },
        ),
      ),
    );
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

  Widget _buildControlsOverlay(
    bool isReady,
    VideoPlayerController? ctrl,
    double episodePanelHeight,
  ) {
    final Duration position = (isReady && ctrl != null)
        ? (_isDraggingSeek
            ? Duration(milliseconds: _dragSeekMs.round())
            : ctrl.value.position)
        : Duration.zero;
    final Duration duration =
        (isReady && ctrl != null) ? ctrl.value.duration : Duration.zero;
    final double maxMs = math.max(1.0, duration.inMilliseconds.toDouble());
    final double currentMs =
        position.inMilliseconds.toDouble().clamp(0.0, maxMs);
    final bool isPlaying = isReady && ctrl != null && ctrl.value.isPlaying;
    final String displayedAnimeTitle =
        (_resolvedAnime ?? widget.anime)?.displayTitle() ?? widget.animeTitle;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.background.withValues(alpha: 0.70),
            AppColors.background.withValues(alpha: 0.15),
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
            // Жоғарғы панель: Back + Атауы + Cast + Settings
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  IconButton(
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
                      final bool isDownloaded =
                          dlItem != null && dlItem.isCompleted;
                      final bool isDownloading =
                          dlItem != null && !dlItem.isCompleted;

                      return IconButton(
                        tooltip: AppLocalizations.t('menu_downloads'),
                        onPressed: () async {
                          final String resolvedUrl =
                              _streamResult.preferredUrl ??
                                  _streamResult.url ??
                                  widget.videoUrl;
                          final String voiceName = AudioSourceRegistry.getById(
                                      _selectedAudioSourceId)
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
                                  value: dlItem.progress > 0
                                      ? dlItem.progress
                                      : null,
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
            ),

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
              Flexible(
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onTap: () =>
                            _seekRelative(const Duration(seconds: -10)),
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: AppColors.background.withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  AppColors.textPrimary.withValues(alpha: 0.24),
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
                      GestureDetector(
                        onTap: _togglePlayPause,
                        child: Container(
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(
                            color: AppColors.background.withValues(alpha: 0.55),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  AppColors.textPrimary.withValues(alpha: 0.30),
                              width: 1.4,
                            ),
                          ),
                          child: Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: AppColors.textPrimary,
                            size: 36,
                          ),
                        ),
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
                              color:
                                  AppColors.textPrimary.withValues(alpha: 0.24),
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
                ),
              )
            else if (!_isLoadingStream && _errorMessage != null)
              Flexible(
                child: _buildErrorState(),
              )
            else
              const SizedBox.shrink(),

            // Төменгі панель: Current time + Seek bar + Total time + Rotate/Fullscreen түймесі
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                12,
                _isLandscape && _isEpisodePanelVisible
                    ? episodePanelHeight + 4
                    : 8,
              ),
              child: Row(
                children: [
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
                                setState(() {
                                  _isDraggingSeek = true;
                                  _dragSeekMs = val;
                                });
                              }
                            : null,
                        onChanged: isReady
                            ? (val) {
                                setState(() {
                                  _dragSeekMs = val;
                                });
                              }
                            : null,
                        onChangeEnd: isReady
                            ? (val) async {
                                final target =
                                    Duration(milliseconds: val.round());
                                await ctrl?.seekTo(target);
                                _lastKnownPosition = target;
                                _saveCurrentWatchProgress();
                                if (!mounted) return;
                                setState(() {
                                  _isDraggingSeek = false;
                                });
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
                  if (_isLandscape && _episodes.length > 1) ...[
                    const SizedBox(width: 4),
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
                    tooltip: _isLandscape
                        ? AppLocalizations.t('player_portrait_tooltip')
                        : AppLocalizations.t('player_fullscreen_tooltip'),
                    onPressed: _toggleOrientation,
                    icon: Icon(
                      _isLandscape
                          ? Icons.fullscreen_exit_rounded
                          : Icons.screen_rotation_rounded,
                      color: AppColors.textPrimary,
                      size: 24,
                    ),
                  ),
                ],
              ),
            ),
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
                  if (_availableDubs.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _availableDubs.map((dub) {
                        final bool isSelected =
                            dub.id == _selectedAudioSourceId &&
                            dub.name == _selectedDubName;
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
                                      const BoxConstraints(maxWidth: 140),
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
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: AudioSourceRegistry.sources.map((source) {
                        final bool isSelected =
                            source.id == _selectedAudioSourceId;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: source.isImplemented && !isSelected
                              ? () => _switchAudioSource(source)
                              : null,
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
                                  source.flagEmoji,
                                  style: const TextStyle(fontSize: 13),
                                ),
                                const SizedBox(width: 6),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 140),
                                  child: Text(
                                    source.displayName(),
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
                                  '${item.number}-серия',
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
