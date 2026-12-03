import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:video_player/video_player.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../data/video_repository.dart';
import '../data/watch_history_state.dart';
import 'kodik_embed_player.dart';
import 'profile_drawer_overlay.dart';
import 'ui_state_widgets.dart';

/// Үлкен экрандарда (`width >= 600`) `AnimeDetailScreen` бетінің ішінде,
/// Hero-баннердің дәл астына кіріктірілетін орталанған (`maxWidth: 1120`) 16:9 плеер.
/// Тек осы аниме мен серияда НАҚТЫ БАР дыбыстамаларды көрсетеді.
class InlineAnimePlayer extends StatefulWidget {
  const InlineAnimePlayer({
    super.key,
    required this.anime,
    required this.episodeNumber,
    required this.episodeTitle,
    required this.totalEpisodes,
    this.initialPositionSeconds = 0,
    required this.onEpisodeChanged,
    required this.onOpenFullscreen,
  });

  final AnimeModel anime;
  final int episodeNumber;
  final String episodeTitle;
  final int totalEpisodes;
  final int initialPositionSeconds;
  final ValueChanged<int> onEpisodeChanged;
  final void Function(int episodeNumber, int positionSeconds) onOpenFullscreen;

  @override
  State<InlineAnimePlayer> createState() => _InlineAnimePlayerState();
}

class _InlineAnimePlayerState extends State<InlineAnimePlayer> {
  VideoPlayerController? _controller;
  List<DubTrackOption> _tracks = const [];
  List<KodikStudioOption> _kodikStudios = const [];
  DubTrackOption? _selectedTrack;
  KodikStudioOption? _activeKodik;
  String? _selectedQuality;

  bool _isLoading = true;
  bool _isSwitching = false;
  String? _errorMessage;
  bool _isMuted = false;
  int _loadToken = 0;
  VideoSearchToken? _searchToken;
  Timer? _progressTimer;

  @override
  void initState() {
    super.initState();
    ProfileDrawerOverlay.extraStudiosKodikNotifier
        .addListener(_onKodikToggleChanged);
    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _persistWatchProgress();
    });
    _loadEpisode(
      widget.episodeNumber,
      initialPositionSeconds: widget.initialPositionSeconds,
    );
  }

  @override
  void didUpdateWidget(covariant InlineAnimePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.anime.id != widget.anime.id ||
        oldWidget.episodeNumber != widget.episodeNumber) {
      _persistWatchProgress();
      _loadEpisode(
        widget.episodeNumber,
        initialPositionSeconds: oldWidget.anime.id != widget.anime.id
            ? widget.initialPositionSeconds
            : 0,
      );
    }
  }

  @override
  void dispose() {
    ProfileDrawerOverlay.extraStudiosKodikNotifier
        .removeListener(_onKodikToggleChanged);
    _persistWatchProgress();
    _progressTimer?.cancel();
    _searchToken?.cancel();
    final ctrl = _controller;
    _controller = null;
    ctrl?.removeListener(_onControllerTick);
    ctrl?.dispose();
    super.dispose();
  }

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

  void _onControllerTick() {
    if (mounted) {
      setState(() {});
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
      selectedVoiceover: _selectedTrack?.id,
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
      _isLoading = true;
      _isSwitching = false;
      _errorMessage = null;
      _activeKodik = null;
      _tracks = const [];
      _kodikStudios = const [];
    });

    await _disposeController();
    if (!mounted || token != _loadToken) return;

    try {
      await ProfileDrawerOverlay.ensureKodikPrefLoaded();
      final bool kodikEnabled =
          ProfileDrawerOverlay.extraStudiosKodikNotifier.value;

      final EpisodeStreamsBundle bundle =
          await VideoRepository.fetchEpisodeStreams(
        widget.anime,
        episodeNumber,
        includeKodik: kodikEnabled,
        cancelToken: searchToken,
      );

      if (!mounted || token != _loadToken) return;

      final List<DubTrackOption> readyTracks =
          bundle.tracks.where((t) => t.hasStream).toList();
      final List<KodikStudioOption> readyKodik =
          kodikEnabled ? bundle.kodikStudios : const [];

      setState(() {
        _tracks = readyTracks;
        _kodikStudios = readyKodik;
      });

      if (kodikEnabled && prevKodikId != null && readyKodik.isNotEmpty) {
        final sameKodik =
            readyKodik.where((k) => k.id == prevKodikId).firstOrNull;
        if (sameKodik != null) {
          await _switchToKodik(sameKodik);
          return;
        }
      }

      if (readyTracks.isEmpty) {
        if (kodikEnabled && readyKodik.isNotEmpty) {
          await _switchToKodik(readyKodik.first);
          return;
        }
        setState(() {
          _isLoading = false;
          _errorMessage = AppLocalizations.t('player_episode_unavailable');
        });
        return;
      }

      final String? savedPref = prevTrackId ??
          await PreferredAudioStorage.getPreferredAudioForAnime(
            widget.anime.id,
          ) ??
          await PreferredAudioStorage.getGlobalPreferredAudio();
      final String? normPref = savedPref != null
          ? (AudioSourceRegistry.getById(savedPref)?.id ?? savedPref)
          : null;

      final DubTrackOption chosen = (normPref != null
              ? readyTracks.where((t) => t.id == normPref).firstOrNull
              : null) ??
          readyTracks.where((t) => t.language == 'ru').firstOrNull ??
          readyTracks.first;

      await _initVideoForTrack(
        chosen,
        token: token,
        startAt: initialPositionSeconds > 0
            ? Duration(seconds: initialPositionSeconds)
            : null,
        autoPlay: true,
      );
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _isLoading = false;
        _errorMessage = AppLocalizations.t('player_episode_unavailable');
      });
    }
  }

  Future<void> _initVideoForTrack(
    DubTrackOption track, {
    required int token,
    Duration? startAt,
    required bool autoPlay,
  }) async {
    final res = track.toStreamResult();
    final String? quality = res.pickClosestQuality(_selectedQuality);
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
      await _disposeController();
      controller.addListener(_onControllerTick);
      _controller = controller;

      if (autoPlay) {
        await controller.play();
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
    } catch (_) {
      await controller.dispose();
      if (!mounted || token != _loadToken) return;
      setState(() {
        _isLoading = false;
        _isSwitching = false;
        _errorMessage = AppLocalizations.t('player_episode_unavailable');
      });
    }
  }

  Future<void> _switchToTrack(DubTrackOption track) async {
    if (_activeKodik == null && _selectedTrack?.id == track.id) return;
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

    PreferredAudioStorage.setPreferredAudioForAnime(widget.anime.id, track.id);
    PreferredAudioStorage.setGlobalPreferredAudio(track.id);

    await _initVideoForTrack(
      track,
      token: token,
      startAt: pos,
      autoPlay: wasPlaying,
    );
  }

  Future<void> _switchToKodik(KodikStudioOption studio) async {
    ++_loadToken;
    await _disposeController();
    if (!mounted) return;
    setState(() {
      _activeKodik = studio;
      _isLoading = false;
      _isSwitching = false;
      _errorMessage = null;
    });
  }

  String _formatTime(Duration d) {
    final int totalSec = d.inSeconds.clamp(0, 359999);
    final int m = totalSec ~/ 60;
    final int s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  void _handleExpandFullscreen() {
    final int pos = (_controller != null && _controller!.value.isInitialized)
        ? _controller!.value.position.inSeconds
        : 0;
    _controller?.pause();
    widget.onOpenFullscreen(widget.episodeNumber, pos);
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

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Тақырып: Серия нөмірі мен атауы
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        color: const Color(0xFF910029),
                        child: Text(
                          AppLocalizations.tp(
                            'episode_number',
                            {'num': '${widget.episodeNumber}'},
                          ),
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.episodeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 2. 16:9 Бейне аймағы (0px тік бұрыш)
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Container(
                    color: const Color(0xFF000000),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_activeKodik != null)
                          KodikEmbedPlayer(
                            embedUrl: _activeKodik!.embedUrl,
                            studioName: _activeKodik!.studio,
                          )
                        else if (isReady)
                          GestureDetector(
                            onTap: () {
                              if (ctrl.value.isPlaying) {
                                ctrl.pause();
                              } else {
                                ctrl.play();
                              }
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
                        if (_isLoading)
                          const ColoredBox(
                            color: Color(0xFF09090C),
                            child: Center(child: AppLoadingState(compact: true)),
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
                          Container(
                            color: Colors.black.withValues(alpha: 0.55),
                            child: const Center(
                              child: AppLoadingState(compact: true),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                // 3. Плеер астындағы жинақы басқару жолағы
                Container(
                  color: const Color(0xFF0E0E12),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 3a. Ойнату / Прогресс / Дыбыс / Толық экран
                      if (_activeKodik == null)
                        Row(
                          children: [
                            IconButton(
                              onPressed: isReady
                                  ? () {
                                      if (ctrl.value.isPlaying) {
                                        ctrl.pause();
                                      } else {
                                        ctrl.play();
                                      }
                                    }
                                  : null,
                              icon: Icon(
                                (isReady && ctrl.value.isPlaying)
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 34,
                                minHeight: 34,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${_formatTime(pos)} / ${_formatTime(dur)}',
                              style: GoogleFonts.lato(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6,
                                  ),
                                  activeTrackColor: const Color(0xFF910029),
                                  inactiveTrackColor: Colors.white24,
                                  thumbColor: const Color(0xFF910029),
                                  overlayShape: SliderComponentShape.noOverlay,
                                ),
                                child: Slider(
                                  value: progress,
                                  onChanged: isReady && dur.inMilliseconds > 0
                                      ? (val) {
                                          final targetMs =
                                              (val * dur.inMilliseconds)
                                                  .round();
                                          ctrl.seekTo(
                                            Duration(milliseconds: targetMs),
                                          );
                                        }
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              onPressed: isReady
                                  ? () {
                                      setState(() => _isMuted = !_isMuted);
                                      ctrl.setVolume(_isMuted ? 0.0 : 1.0);
                                    }
                                  : null,
                              icon: Icon(
                                _isMuted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                color: Colors.white70,
                                size: 20,
                              ),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                            ),
                            const SizedBox(width: 4),
                            TextButton.icon(
                              onPressed: _handleExpandFullscreen,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              icon: const Icon(
                                Icons.fullscreen_rounded,
                                size: 19,
                              ),
                              label: Text(
                                AppLocalizations.t('player_fullscreen_btn'),
                                style: GoogleFonts.lato(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),

                      const SizedBox(height: 10),

                      // 3b. Дыбыстама таңдағыш (тек барлары ғана!) + Алдыңғы / Келесі серия
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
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
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton.icon(
                                onPressed: hasPrev
                                    ? () => widget.onEpisodeChanged(
                                          widget.episodeNumber - 1,
                                        )
                                    : null,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  disabledForegroundColor: Colors.white24,
                                  side: BorderSide(
                                    color: hasPrev
                                        ? Colors.white24
                                        : Colors.white10,
                                  ),
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: BorderRadius.zero,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.skip_previous_rounded,
                                  size: 17,
                                ),
                                label: Text(
                                  AppLocalizations.t('player_prev_episode'),
                                  style: GoogleFonts.lato(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                onPressed: hasNext
                                    ? () => widget.onEpisodeChanged(
                                          widget.episodeNumber + 1,
                                        )
                                    : null,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF910029),
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor: Colors.white10,
                                  disabledForegroundColor: Colors.white24,
                                  elevation: 0,
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: BorderRadius.zero,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.skip_next_rounded,
                                  size: 17,
                                ),
                                label: Text(
                                  AppLocalizations.t(
                                    'player_next_episode_short',
                                  ),
                                  style: GoogleFonts.lato(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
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
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF910029)
              : Colors.white.withValues(alpha: 0.07),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF910029)
                : Colors.white.withValues(alpha: 0.14),
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.lato(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
