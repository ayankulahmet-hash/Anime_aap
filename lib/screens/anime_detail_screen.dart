import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../core/theme/app_theme.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../data/downloads_state.dart';
import '../data/watch_history_state.dart';
import '../services/auth_service.dart';
import '../utils/platform_layout.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_player_screen.dart';
import 'main_shell.dart';
import 'notifications_screen.dart';

/// Аниме туралы толық ақпарат және бөлімдер экраны (Anime Detail Screen)
class AnimeDetailScreen extends StatefulWidget {
  const AnimeDetailScreen({
    super.key,
    this.anime,
    this.id = '',
    this.title = '',
    this.posterUrl = '',
    this.subtitleInfo = '',
    this.rating = 0.0,
  });

  final AnimeModel? anime;
  final String id;
  final String title;
  final String posterUrl;
  final String subtitleInfo;
  final double rating;

  @override
  State<AnimeDetailScreen> createState() => _AnimeDetailScreenState();
}

class _AnimeDetailScreenState extends State<AnimeDetailScreen> {
  static const int _kRangeSize = 100;

  AnimeModel? _loadedAnime;
  List<AnimeSeasonItem> _seasons = [];
  int _selectedSeason = 1;
  int _selectedRangeIndex = 0;

  List<EpisodeData> _episodes = [];
  bool _isLoadingEpisodes = true;

  AnimeArtworkData? _artwork;
  bool _logoLoadFailed = false;
  String? _selectedSeasonBackdropOverride;
  String? _selectedSeasonOverviewOverride;

  // Мобильді (width < 850) Crunchyroll стилі үшін күй айнымалылары
  final ScrollController _mobileScrollController = ScrollController();
  bool _isMobileAppBarCollapsed = false;
  bool _isSynopsisExpanded = false;
  int _mobileTabIndex = 0; // 0: Сериялар, 1: Ұқсастар
  bool _isEpisodesAscending = true;
  List<AnimeModel> _similarAnimes = [];
  bool _isLoadingSimilar = false;

  AnimeModel get _currentAnime {
    if (_loadedAnime != null) {
      return _loadedAnime!;
    }
    if (widget.anime != null) {
      return widget.anime!;
    }
    return AnimeModel(
      id: widget.id,
      title: widget.title,
      posterUrl: widget.posterUrl,
      rating: widget.rating,
    );
  }

  @override
  void initState() {
    super.initState();
    _loadedAnime = widget.anime;
    _mobileScrollController.addListener(_onMobileScroll);
    _initScreenData();
  }

  @override
  void dispose() {
    _mobileScrollController.removeListener(_onMobileScroll);
    _mobileScrollController.dispose();
    super.dispose();
  }

  void _onMobileScroll() {
    if (!_mobileScrollController.hasClients) return;
    final bool collapsed = _mobileScrollController.offset > 190;
    if (collapsed != _isMobileAppBarCollapsed) {
      setState(() {
        _isMobileAppBarCollapsed = collapsed;
      });
    }
  }

  @override
  void didUpdateWidget(covariant AnimeDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldId = oldWidget.anime?.id ?? oldWidget.id;
    final newId = widget.anime?.id ?? widget.id;
    if (oldId != newId || oldWidget.anime != widget.anime) {
      _loadedAnime = widget.anime;
      _isLoadingEpisodes = true;
      _initScreenData();
    }
  }

  Future<void> _initScreenData() async {
    final initial = _currentAnime;
    _logoLoadFailed = false;
    _selectedSeason = 1;
    _selectedRangeIndex = 0;
    _selectedSeasonBackdropOverride = null;
    _selectedSeasonOverviewOverride = null;
    _artwork = ApiService.getCachedArtwork(initial.id);

    // 1. Экранды БІРДЕН ашу: бар AniList деректерімен (атауы, постері, сериялары) 0ms-та көрсетеміз
    _seasons = [
      AnimeSeasonItem(
        id: initial.id,
        title: initial.displayTitle(),
        seasonNumber: 1,
        episodeCount: initial.computedEpisodes > 0 ? initial.computedEpisodes : null,
        posterUrl: initial.posterUrl,
        backdropUrl: initial.coverUrl,
        overview: initial.synopsis,
      ),
    ];
    _buildEpisodeListFromAnime(initial);
    _isLoadingEpisodes = false;

    if (!ApiService.isValidAnilistId(initial.id)) {
      return;
    }

    // 2. Расталған TMDB 4K фон, мөлдір PNG логотип және серия кадрларын артқы планда жүктеу
    unawaited(_loadArtworkForAnime(initial));
    unawaited(_loadSimilarAnimes(initial));

    // 3. Толық аниме деректері мен AniList PREQUEL/SEQUEL маусымдар тізбегін артқы планда жүктеу
    unawaited(_refreshFullAnimeAndSeasonsInBackground(initial));
  }

  Future<void> _refreshFullAnimeAndSeasonsInBackground(
    AnimeModel initial,
  ) async {
    try {
      final fullAnime = await AnimeRepository.fetchAnimeById(initial.id);
      if (!mounted) return;

      final targetAnime = fullAnime ?? initial;
      if (fullAnime != null && _currentAnime.id == initial.id) {
        setState(() {
          _loadedAnime = targetAnime;
          _buildEpisodeListFromAnime(targetAnime);
          _isLoadingEpisodes = false;
        });
        unawaited(_loadArtworkForAnime(targetAnime));
        unawaited(_loadSimilarAnimes(targetAnime));
      }

      // Маусымдар тізімін ТЕК AniList PREQUEL / SEQUEL тізбегі арқылы құру
      final seasonChain = await AnimeRepository.fetchSeasonChain(targetAnime);
      if (!mounted) return;

      int matchedSeasonNumber = 1;
      for (final s in seasonChain) {
        if (s.id == _currentAnime.id) {
          matchedSeasonNumber = s.seasonNumber;
          break;
        }
      }

      setState(() {
        _seasons = seasonChain;
        _selectedSeason = matchedSeasonNumber;
      });
    } catch (_) {}
  }

  Future<void> _loadSimilarAnimes(AnimeModel anime) async {
    if (_isLoadingSimilar) return;
    _isLoadingSimilar = true;
    try {
      List<AnimeModel> list = [];
      if (anime.genres.isNotEmpty) {
        list = await AnimeRepository.fetchAnimeByCategory(
          anime.genres.first,
          1,
          12,
        );
      }
      if (list.isEmpty) {
        list = await AnimeRepository.fetchTrendingAnime(page: 1, perPage: 12);
      }
      final filtered =
          list.where((item) => item.id != anime.id).take(10).toList();
      if (mounted) {
        setState(() {
          _similarAnimes = filtered;
        });
      }
    } catch (_) {
    } finally {
      _isLoadingSimilar = false;
    }
  }

  Future<void> _loadArtworkForAnime(AnimeModel anime) async {
    final String requestedAnimeId = anime.id.trim();
    if (!ApiService.isValidAnilistId(requestedAnimeId)) return;

    final art = await ApiService.fetchAnimeArtwork(
      animeId: requestedAnimeId,
      title: anime.title,
      englishTitle: anime.englishTitle,
      romajiTitle: anime.romajiTitle,
    );
    if (!mounted || art == null || !art.hasAnyVisual) return;
    // Егер пайдаланушы осы арада басқа маусымға (басқа anilistId) ауысып кетсе, ескі сұранысты елемейміз
    if (_currentAnime.id.trim() != requestedAnimeId) return;

    setState(() {
      _artwork = art;
      if (art.hasTmdbPoster || art.hasTmdbBackdrop) {
        final baseAnime = _loadedAnime ?? _currentAnime;
        _loadedAnime = baseAnime.copyWith(
          posterUrl: art.hasTmdbPoster ? art.posterUrl : baseAnime.posterUrl,
          coverUrl: art.hasTmdbBackdrop ? art.backdropUrl : baseAnime.coverUrl,
        );
      }
      _selectedSeasonBackdropOverride = null;
      _buildEpisodeListFromAnime(_currentAnime);
      _isLoadingEpisodes = false;
    });
  }

  AnimeSeasonItem? get _activeSeasonItem {
    for (final s in _seasons) {
      if (s.id == _currentAnime.id) return s;
    }
    for (final s in _seasons) {
      if (s.seasonNumber == _selectedSeason) return s;
    }
    return null;
  }

  /// Таза маусым атауы: `1-маусым`, `2-маусым` (қайталанусыз, бар болса нақты атауымен)
  String get _cleanActiveSeasonLabel {
    final active = _activeSeasonItem;
    final base = '$_selectedSeason-маусым';
    if (active == null) return base;
    final sub = active.cleanSubtitle(_currentAnime.displayTitle());
    if (sub.isNotEmpty && sub.length <= 36) {
      return '$base • $sub';
    }
    return base;
  }

  String get _resolvedSynopsis {
    final base = _currentAnime.synopsis.trim();
    if (base.isNotEmpty) return base;
    final activeOv = (_activeSeasonItem?.overview ?? '').trim();
    if (activeOv.isNotEmpty) return activeOv;
    final overrideOv = (_selectedSeasonOverviewOverride ?? '').trim();
    if (overrideOv.isNotEmpty) return overrideOv;
    return _currentAnime.displayTitle();
  }

  String get _resolvedBackdropUrl {
    final anime = _currentAnime;
    if (_artwork != null &&
        _artwork!.animeId == anime.id.trim() &&
        _artwork!.hasTmdbBackdrop) {
      return _artwork!.backdropUrl.trim();
    }
    final overrideBg = (_selectedSeasonBackdropOverride ?? '').trim();
    if (ApiService.isTmdbImageUrl(overrideBg)) return overrideBg;
    if (ApiService.isTmdbImageUrl(anime.coverUrl)) return anime.coverUrl.trim();
    if (overrideBg.isNotEmpty) return overrideBg;
    if (anime.coverUrl.trim().isNotEmpty) return anime.coverUrl.trim();
    return anime.posterUrl.trim();
  }

  /// Аниме ішкі бетінің 4K фоны
  String _resolvedBackdropUrlFor({required bool isMobile}) {
    return _resolvedBackdropUrl;
  }

  String get _resolvedLogoUrl {
    if (_logoLoadFailed) return '';
    if (_artwork != null && _artwork!.animeId != _currentAnime.id.trim()) {
      return '';
    }
    return ApiService.webSafeLogoUrl(_artwork?.logoUrl);
  }

  double get _resolvedRating {
    final anime = _currentAnime;
    if (anime.rating > 0) return anime.rating;
    if ((_artwork?.rating ?? 0) > 0) return _artwork!.rating;
    return 9.0;
  }

  List<AnimeEpisodeStill> get _resolvedEpisodeStills {
    final bool matchesAnime =
        _artwork != null && _artwork!.animeId == _currentAnime.id.trim();
    final items = matchesAnime ? _artwork!.episodeStillItems : const <AnimeEpisodeStill>[];
    if (items.isNotEmpty) return items.take(3).toList();
    final rawUrls = matchesAnime ? _artwork!.episodeStills : const <String>[];
    if (rawUrls.isNotEmpty) {
      return List<AnimeEpisodeStill>.generate(
        rawUrls.take(3).length,
        (i) => AnimeEpisodeStill(
          episodeNumber: i + 1,
          title: _resolveEpisodeTitle(i + 1, _currentAnime),
          stillUrl: rawUrls[i],
          voteAverage: _resolvedRating,
        ),
      );
    }
    final fallbackBg = _resolvedBackdropUrl;
    if (fallbackBg.isEmpty) return const [];
    final count = math.min(3, math.max(1, _episodes.length));
    return List<AnimeEpisodeStill>.generate(
      count,
      (i) => AnimeEpisodeStill(
        episodeNumber: i + 1,
        title: _episodes.length > i
            ? _episodes[i].title
            : AppLocalizations.tp('episode_item_title', {'num': '${i + 1}'}),
        stillUrl: _episodes.length > i && _episodes[i].thumbnailUrl.isNotEmpty
            ? _episodes[i].thumbnailUrl
            : fallbackBg,
        voteAverage: _resolvedRating,
      ),
    );
  }

  void _buildEpisodeListFromAnime(AnimeModel anime) {
    final bool hasMatchingArtwork =
        _artwork != null && _artwork!.animeId == anime.id.trim();
    final List<AnimeEpisodeStill> artStills = hasMatchingArtwork
        ? _artwork!.episodeStillItems
        : const [];
    final List<String> artStillUrls =
        hasMatchingArtwork ? _artwork!.episodeStills : const [];

    final int totalCount = math.max(
      1,
      anime.computedEpisodes > 0
          ? anime.computedEpisodes
          : (_activeSeasonItem?.episodeCount ?? 1),
    );

    final Map<int, StreamingEpisodeInfo> streamingByEp = {};
    for (final item in anime.streamingEpisodes) {
      if (item.episodeNumber != null && item.episodeNumber! > 0) {
        streamingByEp.putIfAbsent(item.episodeNumber!, () => item);
      }
    }

    final String durationPart = anime.durationLabel.isNotEmpty
        ? anime.durationLabel
        : AppLocalizations.formatDuration(24);
    final String defaultThumb = _resolvedBackdropUrl;

    final List<EpisodeData> generated = List<EpisodeData>.generate(
      totalCount,
      (index) {
        final int epNum = index + 1;
        final StreamingEpisodeInfo? matched = streamingByEp[epNum];
        final AnimeEpisodeStill? artStill =
            artStills.where((s) => s.episodeNumber == epNum).firstOrNull;
        final String? rawStillUrl = artStill?.stillUrl ??
            (epNum - 1 < artStillUrls.length ? artStillUrls[epNum - 1] : null);

        final String epTitle =
            (matched != null && matched.title.isNotEmpty)
                ? matched.title
                : ((artStill != null && artStill.title.isNotEmpty)
                    ? artStill.title
                    : AppLocalizations.tp(
                        'episode_item_title',
                        {'num': '$epNum'},
                      ));
        final String epThumb =
            (rawStillUrl != null && ApiService.isTmdbImageUrl(rawStillUrl))
                ? rawStillUrl
                : (ApiService.isTmdbImageUrl(defaultThumb)
                    ? defaultThumb
                    : ((matched != null && matched.thumbnail.trim().isNotEmpty)
                        ? matched.thumbnail.trim()
                        : defaultThumb));

        return EpisodeData(
          number: epNum,
          title: epTitle,
          subtitle: '$durationPart • ${anime.dubbing}',
          thumbnailUrl: epThumb,
          progress: 0.0,
        );
      },
    );

    _episodes = generated;
  }

  Future<void> _selectSeason(AnimeSeasonItem season) async {
    final String targetId = season.id.trim();
    if (!ApiService.isValidAnilistId(targetId)) return;
    if (targetId == _currentAnime.id.trim() &&
        season.seasonNumber == _selectedSeason) {
      return;
    }

    final int nextSeasonNum = season.seasonNumber;
    final AnimeArtworkData? cachedSeasonArt =
        ApiService.getCachedArtwork(targetId);

    setState(() {
      _selectedSeason = nextSeasonNum;
      _selectedRangeIndex = 0;
      _logoLoadFailed = false;
      _selectedSeasonBackdropOverride =
          season.backdropUrl.trim().isNotEmpty ? season.backdropUrl.trim() : null;
      _selectedSeasonOverviewOverride =
          season.overview.trim().isNotEmpty ? season.overview.trim() : null;
      _artwork = cachedSeasonArt;
      _isLoadingEpisodes = true;
    });

    final AnimeModel? fetched = await AnimeRepository.fetchAnimeById(targetId);
    if (!mounted || _selectedSeason != nextSeasonNum) return;

    final AnimeModel nextAnime = fetched ??
        AnimeModel(
          id: targetId,
          title: season.title,
          posterUrl: season.posterUrl.isNotEmpty
              ? season.posterUrl
              : _currentAnime.posterUrl,
          coverUrl: season.backdropUrl.isNotEmpty
              ? season.backdropUrl
              : _currentAnime.coverUrl,
          synopsis: season.overview,
          episodesCount: season.episodeCount ?? 1,
          computedEpisodes: season.episodeCount ?? 1,
        );

    setState(() {
      _loadedAnime = nextAnime;
      _logoLoadFailed = false;
      _buildEpisodeListFromAnime(nextAnime);
      _isLoadingEpisodes = false;
    });
    unawaited(_loadArtworkForAnime(nextAnime));
    unawaited(_loadSimilarAnimes(nextAnime));
  }

  void _showSeasonPickerModal(BuildContext context) {
    final List<AnimeSeasonItem> seasonsToShow = _seasons.isNotEmpty
        ? _seasons
        : [
            AnimeSeasonItem(
              id: _currentAnime.id,
              title: _currentAnime.title,
              seasonNumber: 1,
            ),
          ];

    final theme = Theme.of(context);
    final colors = AppColors.of(context);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: theme.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: colors.border, width: 1),
      ),
      builder: (sheetContext) {
        final sheetTheme = Theme.of(sheetContext);
        final sheetColors = AppColors.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    AppLocalizations.t('select_season_title'),
                    style: AppTheme.heading(
                      color: sheetTheme.colorScheme.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: seasonsToShow.length,
                    itemBuilder: (ctx, idx) {
                      final item = seasonsToShow[idx];
                      final bool isSelected =
                          item.seasonNumber == _selectedSeason;
                      final String seasonBadge = item.cleanLabel;
                      final String cleanSub =
                          item.cleanSubtitle(_currentAnime.displayTitle());
                      final String primaryTitle =
                          cleanSub.isNotEmpty ? cleanSub : seasonBadge;
                      final String? epSubtitle =
                          (item.episodeCount != null && item.episodeCount! > 0)
                              ? '${item.episodeCount} серия'
                              : null;

                      return PremiumBounceButton(
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          _selectSeason(item);
                        },
                        child: ListTile(
                          leading: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.accentBtn
                                  : sheetColors.secondarySurface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.accentBtn
                                    : sheetColors.border,
                              ),
                            ),
                            child: Text(
                              seasonBadge,
                              style: AppTheme.body(
                                color: isSelected
                                    ? Colors.white
                                    : sheetTheme.colorScheme.onSurface,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          title: Text(
                            primaryTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.heading(
                              color: sheetTheme.colorScheme.onSurface,
                              fontSize: 14,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          subtitle: epSubtitle != null
                              ? Text(
                                  epSubtitle,
                                  style: AppTheme.body(
                                    color: sheetColors.secondaryText,
                                    fontSize: 12,
                                  ),
                                )
                              : null,
                          trailing: isSelected
                              ? const Icon(
                                  Icons.check_circle_rounded,
                                  color: AppColors.accentBtn,
                                  size: 20,
                                )
                              : null,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openPlayer({
    required int episodeNumber,
    required String episodeTitle,
    String? thumbnailUrl,
    String? videoUrl,
    int initialPosition = 0,
  }) {
    final anime = _currentAnime;
    final List<PlayerEpisodeItem> playerEpisodes = _episodes
        .map(
          (e) => PlayerEpisodeItem(
            number: e.number,
            title: e.title,
            thumbnailUrl: e.thumbnailUrl,
          ),
        )
        .toList();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimePlayerScreen(
          anime: anime,
          animeTitle: anime.displayTitle(),
          originalTitle: anime.originalTitle,
          russianTitle: anime.targetRussianTitle,
          episodeNumber: episodeNumber,
          initialPosition: initialPosition,
          episodeTitle: episodeTitle,
          thumbnailUrl: thumbnailUrl ?? anime.bannerUrl,
          videoUrl: videoUrl ?? '',
          episodes: playerEpisodes,
        ),
      ),
    );
  }

  String _resolveEpisodeTitle(int episodeNumber, AnimeModel anime) {
    final matched = _episodes
        .where((e) => e.number == episodeNumber)
        .cast<EpisodeData?>()
        .firstWhere((e) => e != null, orElse: () => null);
    if (matched != null && matched.title.isNotEmpty) {
      return matched.title;
    }
    return AppLocalizations.tp('episode_item_title', {'num': '$episodeNumber'});
  }

  void _showNotice(String message) {
    final theme = Theme.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: AppTheme.body(color: theme.colorScheme.onSurface),
          ),
          backgroundColor: theme.cardColor,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1400),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, _, __) {
        final anime = _currentAnime;
        final bool isLongSeries = _episodes.length > _kRangeSize;
        final int totalRanges =
            (_episodes.length / _kRangeSize).ceil().clamp(1, 999);
        final int safeRangeIdx =
            _selectedRangeIndex.clamp(0, totalRanges - 1);
        final int rangeStart = safeRangeIdx * _kRangeSize;
        final int rangeEnd =
            math.min(rangeStart + _kRangeSize, _episodes.length);
        final List<EpisodeData> visibleEpisodes = isLongSeries
            ? _episodes.sublist(rangeStart, rangeEnd)
            : _episodes;

        return LayoutBuilder(
          builder: (context, constraints) {
            final double screenWidth = constraints.maxWidth > 0
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            final bool isWideScreen = PlatformLayout.isDesktopLayout(
              context,
              width: screenWidth,
            );
            final double hPad = math.max(32.0, screenWidth * 0.05);

            // 1. ПК / Ноутбук / Планшет (width >= 850): Enjovie стиліндегі кинематографиялық дизайн
            if (isWideScreen) {
              return Scaffold(
                backgroundColor: const Color(0xFF000000),
                body: CustomScrollView(
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    // 1) Толық экранды Enjovie 4K Hero + Мөлдір Навигация + Оң жақ 3 серия карточкасы
                    SliverToBoxAdapter(
                      child: _buildEnjovieHeroSection(
                        context,
                        screenWidth: screenWidth,
                      ),
                    ),

                    // 2) Төменгі бөлік: Барлық сериялар торы (4-сериядан бастап барлығын таңдау)
                    SliverToBoxAdapter(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: Responsive.contentMaxWidth,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!anime.isMovie) ...[
                                const SizedBox(height: 36),
                                Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: math.max(0, hPad - 20),
                                  ),
                                  child: _buildSeasonHeaderRow(context),
                                ),
                                if (anime.status?.toUpperCase() == 'RELEASING')
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: hPad,
                                      vertical: 8,
                                    ),
                                    child: AppWarningBanner(
                                      message: AppLocalizations.t(
                                        'warning_releasing_episodes',
                                      ),
                                      margin: EdgeInsets.zero,
                                    ),
                                  ),
                                if (isLongSeries && !_isLoadingEpisodes) ...[
                                  const SizedBox(height: 12),
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: math.max(0, hPad - 20),
                                    ),
                                    child: _buildEpisodeRangeSelector(
                                      totalRanges,
                                      safeRangeIdx,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 20),
                              ] else ...[
                                const SizedBox(height: 32),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),

                    if (!anime.isMovie)
                      if (_isLoadingEpisodes)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 36),
                            child: AppLoadingState(compact: true),
                          ),
                        )
                      else
                        SliverToBoxAdapter(
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: Responsive.contentMaxWidth,
                              ),
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  hPad,
                                  0,
                                  hPad,
                                  48,
                                ),
                                child: GridView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: visibleEpisodes.length,
                                  gridDelegate:
                                      const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 340,
                                    mainAxisExtent: 236,
                                    crossAxisSpacing: 20,
                                    mainAxisSpacing: 20,
                                  ),
                                  itemBuilder: (context, index) {
                                    return _buildReactiveDesktopEpisodeGridCard(
                                      visibleEpisodes[index],
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),

                    // 3) Ұқсас анимелер бөлімі (Similar Animes Grid)
                    if (_similarAnimes.isNotEmpty || _isLoadingSimilar)
                      SliverToBoxAdapter(
                        child: _buildDesktopSimilarAnimesSection(
                          context,
                          horizontalPadding: hPad,
                        ),
                      ),

                    const SliverToBoxAdapter(
                      child: SizedBox(height: 56),
                    ),
                  ],
                ),
              );
            }

            // 2. Сотка / Мобильді нұсқа (width < 850): Crunchyroll стиліндегі вертикальды дизайн (#000000 OLED + #910029 акцент)
            return _buildMobileCrunchyrollLayout(
              context: context,
              anime: anime,
              isLongSeries: isLongSeries,
              totalRanges: totalRanges,
              safeRangeIdx: safeRangeIdx,
              visibleEpisodes: visibleEpisodes,
            );
          },
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // МОБИЛЬДІ НҰСҚА (width < 850): CRUNCHYROLL СТИЛІНДЕГІ ВЕРТИКАЛЬДЫ ДИЗАЙН
  // (#000000 OLED фоны және #910029 акценттік түсімен)
  // ═══════════════════════════════════════════════════════════════════════════

  void _shareAnime(AnimeModel anime) {
    final String shareText =
        '${anime.displayTitle()} — Arigato Play қосымшасынан көріңіз!';
    Clipboard.setData(ClipboardData(text: shareText));
    _showNotice('Сілтеме көшірілді: ${anime.displayTitle()}');
  }

  void _showMobileMoreSheet(BuildContext context, AnimeModel anime) {
    final bool isSaved = BookmarkManager.isSaved(anime.id);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF141418),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                ListTile(
                  leading: Icon(
                    isSaved
                        ? Icons.bookmark_remove_rounded
                        : Icons.bookmark_add_outlined,
                    color: Colors.white,
                  ),
                  title: Text(
                    isSaved ? 'Тізімнен өшіру' : '+ Тізіміме қосу',
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    BookmarkManager.toggleSave(anime);
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.share_outlined,
                    color: Colors.white,
                  ),
                  title: Text(
                    'Бөлісу',
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _shareAnime(anime);
                  },
                ),
                if (_seasons.length > 1)
                  ListTile(
                    leading: const Icon(
                      Icons.layers_outlined,
                      color: Colors.white,
                    ),
                    title: Text(
                      AppLocalizations.t('select_season_title'),
                      style: GoogleFonts.lato(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      _showSeasonPickerModal(context);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showMobileEpisodeMenuSheet(
    BuildContext context,
    AnimeModel anime,
    EpisodeData episode,
  ) {
    final dlItem = downloadsState.getItem(anime.id, episode.number);
    final bool isDownloaded = dlItem != null && dlItem.isCompleted;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF141418),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                  child: Text(
                    '${episode.number}. ${episode.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.play_circle_outline_rounded,
                    color: Color(0xFF910029),
                  ),
                  title: Text(
                    'Осы серияны көру',
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _openPlayer(
                      episodeNumber: episode.number,
                      episodeTitle: episode.title,
                      thumbnailUrl: episode.thumbnailUrl,
                      videoUrl: episode.videoUrl,
                    );
                  },
                ),
                ListTile(
                  leading: Icon(
                    isDownloaded
                        ? Icons.delete_outline_rounded
                        : Icons.download_for_offline_outlined,
                    color: Colors.white,
                  ),
                  title: Text(
                    isDownloaded ? 'Жүктелгенді өшіру' : 'Серияны жүктеп алу',
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    final bool started =
                        await downloadsState.startOrToggleDownload(
                      anime: anime,
                      episodeNumber: episode.number,
                      episodeTitle: episode.title,
                      thumbnailUrl: episode.thumbnailUrl,
                      videoUrl: episode.videoUrl,
                    );
                    if (!mounted) return;
                    _showNotice(
                      started
                          ? AppLocalizations.tp(
                              'episode_download_started_toast',
                              {'num': '${episode.number}'},
                            )
                          : AppLocalizations.tp(
                              'episode_download_removed_toast',
                              {'num': '${episode.number}'},
                            ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.share_outlined,
                    color: Colors.white,
                  ),
                  title: Text(
                    'Бөлісу',
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _shareAnime(anime);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMobileCrunchyrollLayout({
    required BuildContext context,
    required AnimeModel anime,
    required bool isLongSeries,
    required int totalRanges,
    required int safeRangeIdx,
    required List<EpisodeData> visibleEpisodes,
  }) {
    final List<EpisodeData> orderedEpisodes = _isEpisodesAscending
        ? visibleEpisodes
        : visibleEpisodes.reversed.toList();

    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Stack(
        children: [
          CustomScrollView(
            controller: _mobileScrollController,
            physics: const BouncingScrollPhysics(),
            slivers: [
              // 1. Скролл кезінде жиналатын AppBar (SliverAppBar) + Hero баннер мен мөлдір PNG logoUrl
              SliverAppBar(
                pinned: true,
                floating: false,
                expandedHeight: 300,
                elevation: 0,
                scrolledUnderElevation: 0,
                backgroundColor: const Color(0xFF000000),
                leadingWidth: 52,
                leading: Center(
                  child: PremiumBounceButton(
                    onTap: () => Navigator.of(context).maybePop(),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: _isMobileAppBarCollapsed
                            ? Colors.transparent
                            : Colors.black.withValues(alpha: 0.52),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                ),
                centerTitle: true,
                title: AnimatedOpacity(
                  duration: const Duration(milliseconds: 220),
                  opacity: _isMobileAppBarCollapsed ? 1.0 : 0.0,
                  child: Text(
                    anime.displayTitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                actions: [
                  PremiumBounceButton(
                    onTap: () => _shareAnime(anime),
                    child: Container(
                      width: 38,
                      height: 38,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: _isMobileAppBarCollapsed
                            ? Colors.transparent
                            : Colors.black.withValues(alpha: 0.52),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.share_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                  PremiumBounceButton(
                    onTap: () => _showMobileMoreSheet(context, anime),
                    child: Container(
                      width: 38,
                      height: 38,
                      margin: const EdgeInsets.only(right: 12),
                      decoration: BoxDecoration(
                        color: _isMobileAppBarCollapsed
                            ? Colors.transparent
                            : Colors.black.withValues(alpha: 0.52),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.more_vert_rounded,
                        color: Colors.white,
                        size: 21,
                      ),
                    ),
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  collapseMode: CollapseMode.pin,
                  background: _buildMobileHeroBannerBackground(anime),
                ),
              ),

              // 2. Жоғарғы Hero-бөлім (Орталанған) + Қойындылар (Tabs) + Сезон таңдау
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildMobileCenteredHeroSection(context, anime),
                    const SizedBox(height: 18),
                    _buildMobileTabsBar(context),
                    if (_mobileTabIndex == 0 && !anime.isMovie) ...[
                      const SizedBox(height: 14),
                      _buildMobileSeasonAndSortRow(context),
                      if (anime.status?.toUpperCase() == 'RELEASING')
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: AppWarningBanner(
                            message: AppLocalizations.t(
                              'warning_releasing_episodes',
                            ),
                            margin: EdgeInsets.zero,
                          ),
                        ),
                      if (isLongSeries && !_isLoadingEpisodes) ...[
                        const SizedBox(height: 10),
                        _buildEpisodeRangeSelector(totalRanges, safeRangeIdx),
                      ],
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),

              // 3. Таңдалған қойынды мазмұны: "Сериялар" немесе "Ұқсастар"
              if (_mobileTabIndex == 0)
                if (anime.isMovie)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
                      child: _buildMobileHorizontalEpisodeCard(
                        context: context,
                        anime: anime,
                        episode: _episodes.isNotEmpty
                            ? _episodes.first
                            : EpisodeData(
                                number: 1,
                                title: anime.displayTitle(),
                                subtitle: anime.durationLabel.isNotEmpty
                                    ? anime.durationLabel
                                    : '120 мин',
                                thumbnailUrl: _resolvedBackdropUrl,
                              ),
                      ),
                    ),
                  )
                else if (_isLoadingEpisodes)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: AppLoadingState(compact: true),
                    ),
                  )
                else
                  SliverPadding(
                    // Төменгі бекітілген батырманың астында қалып қоймауы үшін bottom padding (~110px)
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _buildMobileHorizontalEpisodeCard(
                          context: context,
                          anime: anime,
                          episode: orderedEpisodes[index],
                        ),
                        childCount: orderedEpisodes.length,
                      ),
                    ),
                  )
              else
                _buildMobileSimilarAnimesSliver(context),
            ],
          ),

          // 4. Төменде бекітілген батырма (Sticky Bottom Bar + SafeArea)
          _buildMobileCrunchyStickyBottomBar(context, anime),
        ],
      ),
    );
  }

  /// SliverAppBar ішіндегі TMDB / Fanart `backdropUrl` баннері және орталанған мөлдір PNG `logoUrl`
  Widget _buildMobileHeroBannerBackground(AnimeModel anime) {
    final String backdropUrl = _resolvedBackdropUrlFor(isMobile: true);
    final String logoUrl = _resolvedLogoUrl;
    final String displayTitle = anime.displayTitle();

    return Container(
      width: double.infinity,
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            layoutBuilder: (currentChild, previousChildren) => Stack(
              fit: StackFit.expand,
              children: [
                ...previousChildren,
                if (currentChild != null) currentChild,
              ],
            ),
            child: backdropUrl.isNotEmpty
                ? CachedNetworkImage(
                    key: ValueKey<String>(backdropUrl),
                    imageUrl: backdropUrl,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    memCacheWidth: 1080,
                    fadeInDuration: const Duration(milliseconds: 280),
                    filterQuality: FilterQuality.medium,
                    placeholder: (context, url) =>
                        const PosterShimmerPlaceholder(),
                    errorWidget: (context, url, error) => Container(
                      color: const Color(0xFF0D0D12),
                    ),
                  )
                : Container(
                    key: const ValueKey<String>('mobile_empty_bg'),
                    color: const Color(0xFF0D0D12),
                  ),
          ),

          // Төменгі жиегі #000000 қара фонға жұмсақ градиентпен сіңеді
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.30, 0.68, 0.92, 1.0],
                colors: [
                  Color(0x66000000),
                  Color(0x11000000),
                  Color(0xB3000000),
                  Color(0xF2000000),
                  Color(0xFF000000),
                ],
              ),
            ),
          ),

          // Ортада Fanart.tv-ден келген мөлдір PNG logoUrl (биіктігі ~65-85px, BoxFit.contain, жұмсақ fade-in)
          Positioned(
            left: 24,
            right: 24,
            bottom: 12,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: logoUrl.isNotEmpty
                    ? ConstrainedBox(
                        key: ValueKey<String>(logoUrl),
                        constraints: const BoxConstraints(
                          maxHeight: 78,
                          maxWidth: 290,
                        ),
                        child: Image.network(
                          logoUrl,
                          height: 78,
                          cacheWidth: 600,
                          fit: BoxFit.contain,
                          alignment: Alignment.center,
                          filterQuality: FilterQuality.medium,
                          frameBuilder: (ctx, child, frame, wasSync) {
                            if (wasSync) return child;
                            return AnimatedOpacity(
                              opacity: frame == null ? 0.0 : 1.0,
                              duration: const Duration(milliseconds: 260),
                              child: child,
                            );
                          },
                          errorBuilder: (_, __, ___) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted && !_logoLoadFailed) {
                                setState(() {
                                  _logoLoadFailed = true;
                                });
                              }
                            });
                            return Text(
                              displayTitle,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                height: 1.2,
                              ),
                            );
                          },
                        ),
                      )
                    : Text(
                        displayTitle,
                        key: ValueKey<String>('title_$displayTitle'),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          height: 1.2,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Мобильді Жоғарғы Hero-бөлім (Орталанған):
  /// - Орталанған мета-деректер: `14+`, `Озвучка | Субтитр`, жанрлар және жұлдызшалы рейтинг (`★ 8.7`).
  /// - Екі шағын әрекет батырмасы қатар (ортада): `+ Тізіміме` (Сақтау) және `Бөлісу`.
  /// - Сипаттама (3 жолмен шектелген, астында `#910029` түсті `Толығырақ` батырмасы).
  Widget _buildMobileCenteredHeroSection(
    BuildContext context,
    AnimeModel anime,
  ) {
    final double ratingVal = _resolvedRating;
    final String displayTitle = anime.displayTitle();
    final String synopsisText = anime.synopsis.trim().isNotEmpty
        ? anime.synopsis.trim()
        : displayTitle;
    final List<String> genreLabels = anime.genres
        .take(3)
        .map((g) => AppLocalizations.displayGenre(g))
        .where((g) => g.isNotEmpty)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 8),

        // 2. Орталанған мета-деректер: Жас шектеуі (14+), Озвучка | Субтитр, жанрлар және жұлдызшалы рейтинг (★ 8.7)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A1F),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                    width: 1,
                  ),
                ),
                child: Text(
                  '14+',
                  style: GoogleFonts.lato(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '•',
                style: GoogleFonts.lato(
                  color: const Color(0xFF8E8E93),
                  fontSize: 12,
                ),
              ),
              Text(
                'Озвучка | Субтитр',
                style: GoogleFonts.lato(
                  color: const Color(0xFFB0B0B8),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (genreLabels.isNotEmpty) ...[
                Text(
                  '•',
                  style: GoogleFonts.lato(
                    color: const Color(0xFF8E8E93),
                    fontSize: 12,
                  ),
                ),
                Text(
                  genreLabels.join(', '),
                  style: GoogleFonts.lato(
                    color: const Color(0xFFB0B0B8),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              Text(
                '•',
                style: GoogleFonts.lato(
                  color: const Color(0xFF8E8E93),
                  fontSize: 12,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.star_rounded,
                    color: AppColors.ratingStar,
                    size: 15,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    ratingVal.toStringAsFixed(1),
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // 3. Екі шағын әрекет батырмасы қатар (ортада): + Тізіміме (Сақтау) және Бөлісу
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ValueListenableBuilder<List<AnimeModel>>(
                valueListenable: savedAnimeNotifier,
                builder: (context, _, __) {
                  final bool isSaved = BookmarkManager.isSaved(anime.id);
                  return PremiumBounceButton(
                    onTap: () {
                      if (!isSaved) {
                        BookmarkManager.save(anime);
                        AppSuccessSnackBar.show(
                          context,
                          message: AppLocalizations.t('saved_added_snackbar'),
                          actionLabel:
                              AppLocalizations.t('saved_view_list_action'),
                          onAction: () {
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst);
                            MainShell.switchToTab(1);
                          },
                        );
                      } else {
                        BookmarkManager.remove(anime.id);
                        AppSuccessSnackBar.show(
                          context,
                          message: AppLocalizations.t('saved_removed_snackbar'),
                          actionLabel: AppLocalizations.t('action_undo'),
                          onAction: () => BookmarkManager.save(anime),
                        );
                      }
                    },
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: isSaved
                            ? const Color(0xFF910029).withValues(alpha: 0.22)
                            : const Color(0xFF141418),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSaved
                              ? const Color(0xFF910029)
                              : Colors.white.withValues(alpha: 0.14),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isSaved ? Icons.check_rounded : Icons.add_rounded,
                            color: isSaved
                                ? const Color(0xFFFF4D79)
                                : Colors.white,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isSaved ? 'Тізімімде' : '+ Тізіміме',
                            style: GoogleFonts.lato(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 12),
              PremiumBounceButton(
                onTap: () => _shareAnime(anime),
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141418),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.share_outlined,
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Бөлісу',
                        style: GoogleFonts.lato(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // 4. Сипаттама (3 жолмен шектелген, астында #910029 түсті «Толығырақ» батырмасын басқанда толық ашылады)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AnimatedCrossFade(
                duration: const Duration(milliseconds: 220),
                crossFadeState: _isSynopsisExpanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                firstChild: Text(
                  synopsisText,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: const Color(0xFFC8C8D0),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    height: 1.5,
                  ),
                ),
                secondChild: Text(
                  synopsisText,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.lato(
                    color: const Color(0xFFC8C8D0),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    height: 1.5,
                  ),
                ),
              ),
              if (synopsisText.length > 110) ...[
                const SizedBox(height: 6),
                PremiumBounceButton(
                  onTap: () {
                    setState(() {
                      _isSynopsisExpanded = !_isSynopsisExpanded;
                    });
                  },
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: Text(
                      _isSynopsisExpanded ? 'Жиыру' : 'Толығырақ',
                      style: GoogleFonts.lato(
                        color: const Color(0xFF910029),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Қойындылар: `Сериялар` | `Ұқсастар` (белсенді қойынды астында `#910029` сызығымен)
  Widget _buildMobileTabsBar(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Colors.white.withValues(alpha: 0.10),
            width: 1,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _buildMobileTabItem(index: 0, label: 'Сериялар'),
          const SizedBox(width: 24),
          _buildMobileTabItem(index: 1, label: 'Ұқсастар'),
        ],
      ),
    );
  }

  Widget _buildMobileTabItem({required int index, required String label}) {
    final bool isActive = _mobileTabIndex == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_mobileTabIndex != index) {
          setState(() {
            _mobileTabIndex = index;
          });
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Text(
              label,
              style: GoogleFonts.montserrat(
                color: isActive ? Colors.white : const Color(0xFF8E8E93),
                fontSize: 14.5,
                fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 3,
            width: isActive ? 74 : 0,
            decoration: BoxDecoration(
              color: const Color(0xFF910029),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }

  /// Сезон таңдағыш (`1-сезон`, серия санымен) және оң жақта сұрыптау иконкасы
  Widget _buildMobileSeasonAndSortRow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: PremiumBounceButton(
              onTap: () => _showSeasonPickerModal(context),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.arrow_drop_down_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 2),
                    Flexible(
                      child: Text(
                        '$_selectedSeason-маусым (${_episodes.length} серия)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.lato(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          PremiumBounceButton(
            onTap: () {
              setState(() {
                _isEpisodesAscending = !_isEpisodesAscending;
              });
            },
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFF141418),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12),
                  width: 1,
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                _isEpisodesAscending
                    ? Icons.sort_rounded
                    : Icons.swap_vert_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Сериялар тізімі (Горизонтальды карточкалар):
  /// - Сол жақта 16:9 өлшемді TMDB HD кадры (`stillUrl`, бұрыштары сәл дөңгеленген,
  ///   ішінде ұзақтығы `24 мин` немесе көрілген прогресс жолағы)
  /// - Оң жақта серия нөмірі мен атауы (`1. Серия атауы`) және оң жақ шетінде мәзір иконкасы.
  /// - Карточканы басқанда бірден плеер (`AnimePlayerScreen`) ашылады.
  Widget _buildMobileHorizontalEpisodeCard({
    required BuildContext context,
    required AnimeModel anime,
    required EpisodeData episode,
  }) {
    final String durationBadge = anime.durationLabel.isNotEmpty
        ? anime.durationLabel
        : AppLocalizations.formatDuration(24);

    return ListenableBuilder(
      listenable: Listenable.merge([watchHistoryState, downloadsState]),
      builder: (context, _) {
        final WatchProgressItem? history =
            watchHistoryState.getProgress(anime.id);
        final bool isWatched =
            history?.watchedEpisodes.contains(episode.number) ?? false;
        final bool isCurrentStopped =
            history != null && history.episodeNumber == episode.number;
        final double epProgress = isCurrentStopped
            ? history.progress.clamp(0.0, 1.0)
            : (isWatched ? 1.0 : 0.0);
        final int resumePos = (isCurrentStopped && !history.isEpisodeCompleted)
            ? history.positionSeconds
            : 0;

        final String rawTitle = episode.title.trim();
        final String formattedTitle =
            rawTitle.startsWith('${episode.number}.')
                ? rawTitle
                : '${episode.number}. $rawTitle';

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: PremiumBounceButton(
            onTap: () => _openPlayer(
              episodeNumber: episode.number,
              episodeTitle: episode.title,
              thumbnailUrl: episode.thumbnailUrl,
              videoUrl: episode.videoUrl,
              initialPosition: resumePos,
            ),
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: isCurrentStopped
                    ? const Color(0xFF161015)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: isCurrentStopped
                    ? Border.all(
                        color: const Color(0xFF910029).withValues(alpha: 0.45),
                        width: 1,
                      )
                    : null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Сол жақта 16:9 өлшемді TMDB HD кадры (stillUrl)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 144,
                      height: 81,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (episode.thumbnailUrl.trim().isNotEmpty)
                            CachedNetworkImage(
                              imageUrl: episode.thumbnailUrl.trim(),
                              fit: BoxFit.cover,
                              memCacheWidth: 420,
                              fadeInDuration: const Duration(milliseconds: 220),
                              filterQuality: FilterQuality.medium,
                              placeholder: (context, url) =>
                                  const PosterShimmerPlaceholder(),
                              errorWidget: (context, url, error) => Container(
                                color: const Color(0xFF141418),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.movie_outlined,
                                  color: Color(0xFF8E8E93),
                                  size: 22,
                                ),
                              ),
                            )
                          else
                            Container(
                              color: const Color(0xFF141418),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.movie_outlined,
                                color: Color(0xFF8E8E93),
                                size: 22,
                              ),
                            ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(
                                alpha: isWatched && !isCurrentStopped
                                    ? 0.45
                                    : 0.22,
                              ),
                            ),
                          ),
                          // Ортадағы шағын Play белгісі
                          Center(
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 18,
                              ),
                            ),
                          ),
                          // Оң жақ төменде ұзақтығы: 24 мин
                          Positioned(
                            right: 6,
                            bottom: epProgress > 0 ? 7 : 5,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                durationBadge,
                                style: GoogleFonts.lato(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          // Көрілген прогресс жолағы
                          if (epProgress > 0)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: SizedBox(
                                height: 3.5,
                                child: LinearProgressIndicator(
                                  value: epProgress,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.24),
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    Color(0xFF910029),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(width: 12),

                  // Оң жақта серия нөмірі мен атауы (1. Серия атауы)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          formattedTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.lato(
                            color: isCurrentStopped
                                ? const Color(0xFFFF4D79)
                                : Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            height: 1.28,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Text(
                              'Озвучка | Субтитр',
                              style: GoogleFonts.lato(
                                color: const Color(0xFF8E8E93),
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (isWatched) ...[
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.check_circle_rounded,
                                color: Color(0xFF910029),
                                size: 14,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Оң жақ шетінде мәзір иконкасы
                  IconButton(
                    onPressed: () =>
                        _showMobileEpisodeMenuSheet(context, anime, episode),
                    icon: const Icon(
                      Icons.more_vert_rounded,
                      color: Color(0xFF8E8E93),
                      size: 20,
                    ),
                    splashRadius: 20,
                    tooltip: 'Мәзір',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// «Ұқсастар» қойындысының мазмұны
  Widget _buildMobileSimilarAnimesSliver(BuildContext context) {
    if (_isLoadingSimilar && _similarAnimes.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 36),
          child: AppLoadingState(compact: true),
        ),
      );
    }
    if (_similarAnimes.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 120),
          child: Center(
            child: Text(
              'Ұқсас анимелер табылмады',
              style: GoogleFonts.lato(
                color: const Color(0xFF8E8E93),
                fontSize: 14,
              ),
            ),
          ),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 14,
          crossAxisSpacing: 12,
          childAspectRatio: 0.62,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final item = _similarAnimes[index];
            return PremiumBounceButton(
              onTap: () {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => AnimeDetailScreen(
                      anime: item,
                      id: item.id,
                      title: item.displayTitle(),
                      posterUrl: item.posterUrl,
                      rating: item.rating,
                    ),
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CachedNetworkImage(
                            imageUrl: item.posterUrl,
                            fit: BoxFit.cover,
                            memCacheWidth: 400,
                            fadeInDuration: const Duration(milliseconds: 220),
                            placeholder: (context, url) =>
                                const PosterShimmerPlaceholder(),
                            errorWidget: (context, url, error) => Container(
                              color: const Color(0xFF141418),
                            ),
                          ),
                          Positioned(
                            top: 8,
                            right: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.75),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.star_rounded,
                                    color: AppColors.ratingStar,
                                    size: 12,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    item.rating.toStringAsFixed(1),
                                    style: GoogleFonts.lato(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.displayTitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Озвучка | Субтитр',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.lato(
                      color: const Color(0xFF8E8E93),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            );
          },
          childCount: _similarAnimes.length,
        ),
      ),
    );
  }

  /// Төменде бекітілген батырма (Sticky Bottom Bar + SafeArea):
  /// - Сол жақта кең `#910029` түсті `▶ Көру (1-серия)` (немесе `Жалғастыру`) батырмасы
  /// - Оң жағында шағын бетбелгі (Bookmark) иконкасы.
  Widget _buildMobileCrunchyStickyBottomBar(
    BuildContext context,
    AnimeModel anime,
  ) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF000000).withValues(alpha: 0.92),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.10),
                  width: 1,
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: ListenableBuilder(
                        listenable: watchHistoryState,
                        builder: (context, _) {
                          final WatchProgressItem? history =
                              watchHistoryState.getProgress(anime.id);
                          final int targetEpisode = history != null
                              ? history.episodeNumber
                              : (_episodes.isNotEmpty
                                  ? _episodes.first.number
                                  : 1);
                          final int targetPosition =
                              history?.positionSeconds ?? 0;

                          final String label = history != null
                              ? 'Жалғастыру ($targetEpisode-серия)'
                              : (anime.isMovie
                                  ? 'Фильмді көру'
                                  : 'Көру ($targetEpisode-серия)');

                          return PremiumBounceButton(
                            onTap: () => _openPlayer(
                              episodeNumber: targetEpisode,
                              episodeTitle: _resolveEpisodeTitle(
                                targetEpisode,
                                anime,
                              ),
                              thumbnailUrl: _resolvedBackdropUrl,
                              videoUrl: anime.videoUrl,
                              initialPosition: targetPosition,
                            ),
                            child: Container(
                              height: 50,
                              decoration: BoxDecoration(
                                color: const Color(0xFF910029),
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF910029)
                                        .withValues(alpha: 0.42),
                                    blurRadius: 14,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.montserrat(
                                        color: Colors.white,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.2,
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
                    const SizedBox(width: 10),
                    ValueListenableBuilder<List<AnimeModel>>(
                      valueListenable: savedAnimeNotifier,
                      builder: (context, _, __) {
                        final bool isSaved = BookmarkManager.isSaved(anime.id);
                        return PremiumBounceButton(
                          onTap: () {
                            if (!isSaved) {
                              BookmarkManager.save(anime);
                              AppSuccessSnackBar.show(
                                context,
                                message:
                                    AppLocalizations.t('saved_added_snackbar'),
                                actionLabel: AppLocalizations.t(
                                    'saved_view_list_action'),
                                onAction: () {
                                  Navigator.of(context)
                                      .popUntil((route) => route.isFirst);
                                  MainShell.switchToTab(1);
                                },
                              );
                            } else {
                              BookmarkManager.remove(anime.id);
                              AppSuccessSnackBar.show(
                                context,
                                message: AppLocalizations.t(
                                    'saved_removed_snackbar'),
                                actionLabel: AppLocalizations.t('action_undo'),
                                onAction: () => BookmarkManager.save(anime),
                              );
                            }
                          },
                          child: Container(
                            width: 50,
                            height: 50,
                            decoration: BoxDecoration(
                              color: const Color(0xFF141418),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSaved
                                    ? const Color(0xFF910029)
                                    : Colors.white.withValues(alpha: 0.16),
                                width: 1.2,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              isSaved
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              color: isSaved
                                  ? const Color(0xFF910029)
                                  : Colors.white,
                              size: 23,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ҮЛКЕН ЭКРАНДАР (ПК / НОУТБУК / ПЛАНШЕТ, width >= 850):
  // ENJOVIE СТИЛІНДЕГІ КИНЕМАТОГРАФИЯЛЫҚ 4K HERO + МӨЛДІР NAVBAR + 3 СЕРИЯ КАРТОЧКАСЫ
  // ═══════════════════════════════════════════════════════════════════════════

  void _navigateToMainTab(int tabIndex) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    MainShell.switchToTab(tabIndex);
  }

  /// 1. Толық экранды Enjovie Hero-бөлім (толық биіктіктегі 4K фон + мөлдір Navbar +
  ///    сол жақ ~45% контент + оң жақ 3 тік 16:9 серия карточкасы)
  Widget _buildEnjovieHeroSection(
    BuildContext context, {
    required double screenWidth,
  }) {
    final anime = _currentAnime;
    final String backdropUrl = _resolvedBackdropUrl;
    final String logoUrl = _resolvedLogoUrl;
    final double ratingVal = _resolvedRating;
    final List<AnimeEpisodeStill> stills = _resolvedEpisodeStills;
    final double viewportHeight = MediaQuery.sizeOf(context).height;
    final double topSafe = MediaQuery.of(context).padding.top;
    final double heroHeight = math.max(640.0, viewportHeight);
    final double hPad = math.max(36.0, screenWidth * 0.055);
    final double rightCardsWidth = screenWidth >= 1200 ? 236.0 : 210.0;

    final String seasonText = _cleanActiveSeasonLabel;
    final String synopsisText = _resolvedSynopsis;

    return SizedBox(
      width: double.infinity,
      height: heroHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Толық биіктіктегі TMDB 4K backdropUrl (маусым ауысқанда 300ms fade анимациясымен)
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            switchInCurve: Curves.easeInOut,
            switchOutCurve: Curves.easeInOut,
            layoutBuilder: (currentChild, previousChildren) => Stack(
              fit: StackFit.expand,
              children: [
                ...previousChildren,
                if (currentChild != null) currentChild,
              ],
            ),
            child: backdropUrl.isNotEmpty
                ? CachedNetworkImage(
                    key: ValueKey<String>(backdropUrl),
                    imageUrl: backdropUrl,
                    fit: BoxFit.cover,
                    memCacheWidth: 1920,
                    fadeInDuration: const Duration(milliseconds: 220),
                    filterQuality: FilterQuality.high,
                    alignment: Alignment.topCenter,
                    placeholder: (context, url) =>
                        const PosterShimmerPlaceholder(),
                    errorWidget: (context, url, error) => Container(
                      color: const Color(0xFF0A0A0D),
                    ),
                  )
                : Container(
                    key: const ValueKey<String>('empty_hero_bg'),
                    color: const Color(0xFF0A0A0D),
                  ),
          ),

          // 2. Сол жақтан оңға қарай жұмсақ қара градиент (#000000 -> transparent)
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  stops: [0.0, 0.34, 0.62, 1.0],
                  colors: [
                    Color(0xF0000000),
                    Color(0xC2000000),
                    Color(0x3D000000),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // 3. Жоғары (Navbar үшін) және төменнен жоғары қарай жұмсақ қара градиент
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.0, 0.22, 0.64, 0.90, 1.0],
                  colors: [
                    Color(0xB8000000),
                    Colors.transparent,
                    Colors.transparent,
                    Color(0xCC000000),
                    Color(0xFF000000),
                  ],
                ),
              ),
            ),
          ),

          // 4. Жоғарғы мөлдір навигация панелі (фонның үстінде)
          Positioned(
            top: topSafe + 12,
            left: 0,
            right: 0,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: Responsive.contentMaxWidth,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  child: _buildEnjovieTopNavbar(context),
                ),
              ),
            ),
          ),

          // 5. Негізгі Hero контенті: Сол жақ (~45%) ақпарат + Оң жақ тігінен 3 серия карточкасы
          Positioned.fill(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: Responsive.contentMaxWidth,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    topSafe + 86,
                    hPad,
                    48,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Сол жақ контент блогы (~45% ені)
                      Expanded(
                        flex: 46,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _buildEnjovieLeftContent(
                            context: context,
                            anime: anime,
                            seasonText: seasonText,
                            logoUrl: logoUrl,
                            ratingVal: ratingVal,
                            synopsisText: synopsisText,
                          ),
                        ),
                      ),

                      // Ортада 4K фон анық көрініп тұратын бос кеңістік
                      const Spacer(flex: 24),

                      // Оң жақта тігінен орналасқан 3 шағын 16:9 серия карточкасы (маусым ауысқанда AnimatedSwitcher)
                      if (stills.isNotEmpty)
                        SizedBox(
                          width: rightCardsWidth,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 280),
                            child: Column(
                              key: ValueKey<String>(
                                '${anime.id}_${_selectedSeason}_${stills.first.stillUrl}',
                              ),
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (int i = 0; i < math.min(3, stills.length); i++) ...[
                                  if (i > 0) const SizedBox(height: 14),
                                  _EnjovieHeroStillCard(
                                    still: stills[i],
                                    onTap: () => _openPlayer(
                                      episodeNumber: stills[i].episodeNumber,
                                      episodeTitle: stills[i].title.isNotEmpty
                                          ? stills[i].title
                                          : _resolveEpisodeTitle(
                                              stills[i].episodeNumber,
                                              anime,
                                            ),
                                      thumbnailUrl: stills[i].stillUrl,
                                    ),
                                  ),
                                ],
                              ],
                            ),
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
    );
  }

  /// 2. Жоғарғы мөлдір навигация панелі (Сол жақ: ARIGATO + #910029 нүкте;
  ///    Орта: Басты бет / Анимелер (белсенді) / Сақталғандар;
  ///    Оң жақ: Іздеу + Қоңырау + Профиль аватары)
  Widget _buildEnjovieTopNavbar(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          // Сол жақ: Артқа қайту + #910029 акцент нүктесі бар ARIGATO бренд логотипі
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PremiumBounceButton(
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.36),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.16),
                      width: 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              PremiumBounceButton(
                onTap: () => _navigateToMainTab(0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: const Color(0xFF910029),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF910029).withValues(alpha: 0.65),
                            blurRadius: 10,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'ARIGATO',
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.8,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Ортада: Көлденең мәзір сілтемелері
          Expanded(
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _EnjovieNavLink(
                    label: 'Басты бет',
                    isActive: false,
                    onTap: () => _navigateToMainTab(0),
                  ),
                  const SizedBox(width: 28),
                  _EnjovieNavLink(
                    label: 'Анимелер',
                    isActive: true,
                    onTap: () {},
                  ),
                  const SizedBox(width: 28),
                  _EnjovieNavLink(
                    label: 'Сақталғандар',
                    isActive: false,
                    onTap: () => _navigateToMainTab(1),
                  ),
                ],
              ),
            ),
          ),

          // Оң жақта: Іздеу иконкасы, Қоңырау иконкасы және дөңгелек Профиль аватары
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PremiumBounceButton(
                onTap: () => _navigateToMainTab(2),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(
                    Icons.search_rounded,
                    color: Colors.white,
                    size: 23,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ValueListenableBuilder<List<AnimeModel>>(
                valueListenable: savedAnimeNotifier,
                builder: (context, saved, _) {
                  final int ongoingCount = saved.where((a) {
                    final s = (a.status ?? '').toUpperCase();
                    return s == 'RELEASING' || s.contains('ONGOING');
                  }).length;

                  return PremiumBounceButton(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const NotificationsScreen(),
                        ),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Badge(
                        isLabelVisible: ongoingCount > 0,
                        smallSize: 8,
                        backgroundColor: const Color(0xFF910029),
                        child: const Icon(
                          Icons.notifications_none_rounded,
                          color: Colors.white,
                          size: 23,
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 12),
              ValueListenableBuilder<AuthUser?>(
                valueListenable: authService.currentUser,
                builder: (context, user, _) {
                  final String avatarUrl = (user?.avatarUrl ?? '').trim();
                  final String userName = (user?.username ?? 'A').trim();
                  final String initial =
                      userName.isNotEmpty ? userName[0].toUpperCase() : 'A';

                  return PremiumBounceButton(
                    onTap: () => _navigateToMainTab(3),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFF910029),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                          width: 1.5,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      child: avatarUrl.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: avatarUrl,
                              fit: BoxFit.cover,
                              width: 36,
                              height: 36,
                              errorWidget: (_, __, ___) => Text(
                                initial,
                                style: GoogleFonts.montserrat(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          : Text(
                              initial,
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 3. Сол жақ контент блогы (Сезон капсуласы, PNG logoUrl / ірі атау, 3-4 жолдық сипаттама,
  ///    Сары жұлдызша + TMDB Rating + X.X/10, pill «▶ Көру» және «+ Тізімге» батырмалары)
  Widget _buildEnjovieLeftContent({
    required BuildContext context,
    required AnimeModel anime,
    required String seasonText,
    required String logoUrl,
    required double ratingVal,
    required String synopsisText,
  }) {
    final String displayTitle = anime.displayTitle();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Сезон белгісі: жұқа ақшыл жиегі бар шағын мөлдір капсула
        PremiumBounceButton(
          onTap: () => _showSeasonPickerModal(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.38),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.45),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  seasonText,
                  style: GoogleFonts.lato(
                    color: Colors.white.withValues(alpha: 0.92),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                if (_seasons.length > 1) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Colors.white.withValues(alpha: 0.85),
                    size: 16,
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 18),

        // Атауы / Логотип: Fanart/TMDB мөлдір PNG logoUrl (~70-95px) немесе ірі ақ бас әріппен атауы
        if (logoUrl.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: 70,
              maxHeight: 95,
              maxWidth: 440,
            ),
            child: Image.network(
              logoUrl,
              height: 86,
              cacheWidth: 680,
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
              filterQuality: FilterQuality.medium,
              frameBuilder: (ctx, child, frame, wasSync) {
                if (wasSync) return child;
                return AnimatedOpacity(
                  opacity: frame == null ? 0.0 : 1.0,
                  duration: const Duration(milliseconds: 260),
                  child: child,
                );
              },
              errorBuilder: (_, __, ___) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && !_logoLoadFailed) {
                    setState(() {
                      _logoLoadFailed = true;
                    });
                  }
                });
                return _buildEnjovieFallbackTitle(displayTitle);
              },
            ),
          )
        else
          _buildEnjovieFallbackTitle(displayTitle),

        const SizedBox(height: 18),

        // Сипаттама: 3–4 жолдық ақшыл-сұр сипаттама
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Text(
            synopsisText,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.lato(
              color: const Color(0xFFDCDCE2),
              fontSize: 15,
              fontWeight: FontWeight.w400,
              height: 1.56,
            ),
          ),
        ),

        const SizedBox(height: 24),

        // Рейтинг блогы: Ірі сары жұлдызша (#F5C518), қасында TMDB Rating және ірі ақ сан (8.7/10)
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Icon(
              Icons.star_rounded,
              color: Color(0xFFF5C518),
              size: 48,
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5C518),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'TMDB',
                        style: GoogleFonts.montserrat(
                          color: Colors.black,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      'Rating',
                      style: GoogleFonts.lato(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${ratingVal.toStringAsFixed(1)}/10',
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ],
        ),

        const SizedBox(height: 28),

        // Батырмалар (қатар): #910029 pill «▶ Көру» және Colors.black54 pill «+ Тізімге»
        Wrap(
          spacing: 14,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ListenableBuilder(
              listenable: watchHistoryState,
              builder: (context, _) {
                final WatchProgressItem? history =
                    watchHistoryState.getProgress(anime.id);
                final int targetEpisode = history != null
                    ? history.episodeNumber
                    : (_episodes.isNotEmpty ? _episodes.first.number : 1);
                final int targetPosition = history?.positionSeconds ?? 0;
                final String watchLabel = history != null ? 'Жалғастыру' : 'Көру';

                return PremiumBounceButton(
                  onTap: () => _openPlayer(
                    episodeNumber: targetEpisode,
                    episodeTitle: _resolveEpisodeTitle(targetEpisode, anime),
                    thumbnailUrl: _resolvedBackdropUrl,
                    videoUrl: anime.videoUrl,
                    initialPosition: targetPosition,
                  ),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    decoration: BoxDecoration(
                      color: const Color(0xFF910029),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF910029).withValues(alpha: 0.48),
                          blurRadius: 18,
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
                          size: 24,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          watchLabel,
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
                );
              },
            ),
            ValueListenableBuilder<List<AnimeModel>>(
              valueListenable: savedAnimeNotifier,
              builder: (context, _, __) {
                final bool isSaved = BookmarkManager.isSaved(anime.id);
                return PremiumBounceButton(
                  onTap: () {
                    if (!isSaved) {
                      BookmarkManager.save(anime);
                      AppSuccessSnackBar.show(
                        context,
                        message: AppLocalizations.t('saved_added_snackbar'),
                        actionLabel:
                            AppLocalizations.t('saved_view_list_action'),
                        onAction: () => _navigateToMainTab(1),
                      );
                    } else {
                      BookmarkManager.remove(anime.id);
                      AppSuccessSnackBar.show(
                        context,
                        message: AppLocalizations.t('saved_removed_snackbar'),
                        actionLabel: AppLocalizations.t('action_undo'),
                        onAction: () => BookmarkManager.save(anime),
                      );
                    }
                  },
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    decoration: BoxDecoration(
                      color: isSaved
                          ? const Color(0xFF910029).withValues(alpha: 0.28)
                          : Colors.black54,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: isSaved
                            ? const Color(0xFF910029)
                            : Colors.white.withValues(alpha: 0.34),
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isSaved ? Icons.check_rounded : Icons.add_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          isSaved ? 'Тізімде' : 'Тізімге',
                          style: GoogleFonts.lato(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEnjovieFallbackTitle(String title) {
    return Text(
      title.toUpperCase(),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.montserrat(
        color: Colors.white,
        fontSize: 44,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.5,
        height: 1.08,
      ),
    );
  }

  /// 5. Төменгі бөлік (Ұқсас анимелер торы — үлкен экрандар үшін)
  Widget _buildDesktopSimilarAnimesSection(
    BuildContext context, {
    required double horizontalPadding,
  }) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: Responsive.contentMaxWidth,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ұқсас анимелер',
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 18),
              if (_isLoadingSimilar && _similarAnimes.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: AppLoadingState(compact: true),
                )
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _similarAnimes.length,
                  gridDelegate:
                      const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 210,
                    childAspectRatio: 0.64,
                    crossAxisSpacing: 18,
                    mainAxisSpacing: 20,
                  ),
                  itemBuilder: (context, index) {
                    final item = _similarAnimes[index];
                    return _EnjovieSimilarAnimeCard(
                      anime: item,
                      onTap: () {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            builder: (_) => AnimeDetailScreen(
                              anime: item,
                              id: item.id,
                              title: item.displayTitle(),
                              posterUrl: item.posterUrl,
                              rating: item.rating,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 100 бөлімнен асатын ұзақ анимелер үшін диапазон таңдағыш (1-100, 101-200, ...)
  Widget _buildEpisodeRangeSelector(int totalRanges, int activeRangeIndex) {
    return SizedBox(
      height: 34,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: totalRanges,
        itemBuilder: (context, index) {
          final int startEp = index * _kRangeSize + 1;
          final int endEp =
              math.min((index + 1) * _kRangeSize, _episodes.length);
          final bool isSelected = index == activeRangeIndex;

          return Padding(
            padding: EdgeInsets.only(right: index == totalRanges - 1 ? 0 : 8),
            child: PremiumBounceButton(
              onTap: () {
                setState(() {
                  _selectedRangeIndex = index;
                });
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.accentBtn
                      : AppColors.of(context).secondarySurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.accentBtn
                        : AppColors.of(context).border,
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  '$startEp-$endEp',
                  style: AppTheme.body(
                    color: isSelected
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurface,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// ПК / Планшетке арналған 3–4 бағанды HD серия карточкасы (16:9 `stillUrl`, hover scale 1.03 + #910029 border)
  Widget _buildReactiveDesktopEpisodeGridCard(EpisodeData episode) {
    final anime = _currentAnime;
    final String durationBadge = anime.durationLabel.isNotEmpty
        ? anime.durationLabel
        : AppLocalizations.formatDuration(24);

    return ListenableBuilder(
      listenable: Listenable.merge([watchHistoryState, downloadsState]),
      builder: (context, _) {
        final WatchProgressItem? history =
            watchHistoryState.getProgress(anime.id);
        final bool isWatched =
            history?.watchedEpisodes.contains(episode.number) ?? false;
        final bool isCurrentStopped =
            history != null && history.episodeNumber == episode.number;
        final double epProgress = isCurrentStopped
            ? history.progress.clamp(0.0, 1.0)
            : (isWatched ? 1.0 : 0.0);
        final int resumePos = (isCurrentStopped && !history.isEpisodeCompleted)
            ? history.positionSeconds
            : 0;

        final DownloadedEpisodeItem? dlItem =
            downloadsState.getItem(anime.id, episode.number);
        final bool isDownloaded = dlItem != null && dlItem.isCompleted;
        final bool isDownloading = dlItem != null && !dlItem.isCompleted;
        final double dlProgress = dlItem?.progress ?? 0.0;

        return _DesktopHoverEpisodeGridCard(
          episode: episode,
          durationBadge: durationBadge,
          isWatched: isWatched,
          isCurrentStopped: isCurrentStopped,
          progress: epProgress,
          isDownloaded: isDownloaded,
          isDownloading: isDownloading,
          downloadProgress: dlProgress,
          onTap: () => _openPlayer(
            episodeNumber: episode.number,
            episodeTitle: episode.title,
            thumbnailUrl: episode.thumbnailUrl,
            videoUrl: episode.videoUrl,
            initialPosition: resumePos,
          ),
          onDownloadTap: () async {
            final bool started = await downloadsState.startOrToggleDownload(
              anime: anime,
              episodeNumber: episode.number,
              episodeTitle: episode.title,
              thumbnailUrl: episode.thumbnailUrl,
              videoUrl: episode.videoUrl,
            );
            if (!mounted) return;
            _showNotice(
              started
                  ? AppLocalizations.tp(
                      'episode_download_started_toast',
                      {'num': '${episode.number}'},
                    )
                  : AppLocalizations.tp(
                      'episode_download_removed_toast',
                      {'num': '${episode.number}'},
                    ),
            );
          },
        );
      },
    );
  }

  Widget _buildSeasonHeaderRow(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    if (!Responsive.isMobile(context)) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                '${context.tr('title_episodes')} (${_episodes.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.heading(
                  color: theme.colorScheme.onSurface,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            PremiumBounceButton(
              onTap: () => _showSeasonPickerModal(context),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: colors.secondarySurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: colors.border,
                    width: 1,
                  ),
                ),
                child: Text(
                  '$_selectedSeason-маусым ▼',
                  style: AppTheme.body(
                    color: theme.colorScheme.onSurface,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              '${context.tr('title_episodes')} (${_episodes.length})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.heading(
                color: theme.colorScheme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          PremiumBounceButton(
            onTap: () => _showSeasonPickerModal(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: colors.secondarySurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.border,
                  width: 1,
                ),
              ),
              child: Text(
                '${AppLocalizations.tp('season_label_num', {'num': '$_selectedSeason'})} ▼',
                style: AppTheme.body(
                  color: theme.colorScheme.onSurface,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Бөлім карточкасы (Arigato Card Style)
class EpisodeListItem extends StatelessWidget {
  const EpisodeListItem({
    super.key,
    required this.episode,
    required this.onTap,
    required this.onDownloadTap,
    this.isDownloaded = false,
    this.isDownloading = false,
    this.downloadProgress = 0.0,
    this.isWatched = false,
    this.isCurrentStopped = false,
    this.progressOverride,
  });

  final EpisodeData episode;
  final VoidCallback onTap;
  final VoidCallback onDownloadTap;
  final bool isDownloaded;
  final bool isDownloading;
  final double downloadProgress;
  final bool isWatched;
  final bool isCurrentStopped;
  final double? progressOverride;

  @override
  Widget build(BuildContext context) {
    final double effectiveProgress =
        (progressOverride ?? episode.progress).clamp(0.0, 1.0);
    final bool showProgressBar = isCurrentStopped || effectiveProgress > 0.0;
    final String thumbUrl = episode.thumbnailUrl.trim();

    return PremiumBounceButton(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isCurrentStopped
                ? AppColors.accent.withValues(alpha: 0.45)
                : AppColors.border,
            width: 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Opacity(
                    opacity: isWatched && !isCurrentStopped ? 0.58 : 1.0,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 120,
                        height: 70,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (thumbUrl.isNotEmpty)
                              CachedNetworkImage(
                                imageUrl: thumbUrl,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.high,
                                placeholder: (context, url) =>
                                    const PosterShimmerPlaceholder(),
                                errorWidget: (context, url, error) => Container(
                                  color: AppColors.shimmerBase,
                                  alignment: Alignment.center,
                                  child: const Icon(
                                    Icons.broken_image_outlined,
                                    color: AppColors.textSecondary,
                                    size: 22,
                                  ),
                                ),
                              )
                            else
                              Container(
                                color: AppColors.of(context).shimmerBase,
                                alignment: Alignment.center,
                                child: Icon(
                                  Icons.movie_outlined,
                                  color: AppColors.of(context).secondaryText,
                                  size: 22,
                                ),
                              ),
                            ColoredBox(
                              color: Colors.black.withValues(alpha: 0.32),
                            ),
                            Center(
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: const Padding(
                                  padding: EdgeInsets.only(left: 1.5),
                                  child: Icon(
                                    Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Opacity(
                      opacity: isWatched && !isCurrentStopped ? 0.62 : 1.0,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            AppLocalizations.tp(
                              'episode_item_title',
                              {'num': '${episode.number}'},
                            ),
                            style: AppTheme.body(
                              color: isCurrentStopped
                                  ? AppColors.accent
                                  : AppColors.of(context).secondaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            episode.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.cardTitle(
                              color: Theme.of(context).colorScheme.onSurface,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            episode.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(
                              color: AppColors.of(context).secondaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (isWatched)
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: Tooltip(
                        message: AppLocalizations.t('episode_watched'),
                        child: const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.accent,
                          size: 20,
                        ),
                      ),
                    ),
                  PremiumBounceButton(
                    onTap: onDownloadTap,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: isDownloading
                          ? SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                value: downloadProgress > 0
                                    ? downloadProgress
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
                                  : AppColors.textSecondary,
                              size: 22,
                            ),
                    ),
                  ),
                ],
              ),
            ),
            if (showProgressBar)
              SizedBox(
                height: 3,
                width: double.infinity,
                child: LinearProgressIndicator(
                  value: effectiveProgress > 0.0 ? effectiveProgress : 0.02,
                  backgroundColor: AppColors.shimmerHighlight,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.accent,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DesktopHoverEpisodeGridCard extends StatefulWidget {
  const _DesktopHoverEpisodeGridCard({
    required this.episode,
    required this.durationBadge,
    required this.isWatched,
    required this.isCurrentStopped,
    required this.progress,
    required this.isDownloaded,
    required this.isDownloading,
    required this.downloadProgress,
    required this.onTap,
    required this.onDownloadTap,
  });

  final EpisodeData episode;
  final String durationBadge;
  final bool isWatched;
  final bool isCurrentStopped;
  final double progress;
  final bool isDownloaded;
  final bool isDownloading;
  final double downloadProgress;
  final VoidCallback onTap;
  final VoidCallback onDownloadTap;

  @override
  State<_DesktopHoverEpisodeGridCard> createState() =>
      _DesktopHoverEpisodeGridCardState();
}

class _DesktopHoverEpisodeGridCardState
    extends State<_DesktopHoverEpisodeGridCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final episode = widget.episode;
    final String rawTitle = episode.title.trim();
    final String formattedTitle = rawTitle.startsWith('${episode.number}.')
        ? rawTitle
        : '${episode.number}. $rawTitle';

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedScale(
        scale: _isHovered ? 1.03 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: PremiumBounceButton(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              color: const Color(0xFF101014),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _isHovered || widget.isCurrentStopped
                    ? const Color(0xFF910029)
                    : Colors.white.withValues(alpha: 0.08),
                width: _isHovered || widget.isCurrentStopped ? 1.6 : 1.0,
              ),
              boxShadow: _isHovered
                  ? [
                      BoxShadow(
                        color: const Color(0xFF910029).withValues(alpha: 0.28),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 16:9 HD stillUrl кадры
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (episode.thumbnailUrl.trim().isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: episode.thumbnailUrl.trim(),
                          fit: BoxFit.cover,
                          memCacheWidth: 520,
                          fadeInDuration: const Duration(milliseconds: 220),
                          filterQuality: FilterQuality.medium,
                          placeholder: (context, url) =>
                              const PosterShimmerPlaceholder(),
                          errorWidget: (context, url, error) => Container(
                            color: const Color(0xFF18181F),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.movie_outlined,
                              color: Color(0xFF8E8E93),
                              size: 28,
                            ),
                          ),
                        )
                      else
                        Container(
                          color: const Color(0xFF18181F),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.movie_outlined,
                            color: Color(0xFF8E8E93),
                            size: 28,
                          ),
                        ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.0, 0.55, 1.0],
                            colors: [
                              Color(0x22000000),
                              Color(0x33000000),
                              Color(0xCC000000),
                            ],
                          ),
                        ),
                      ),
                      // Жоғарғы сол жақ: Бөлім нөмірі бейджі
                      Positioned(
                        top: 10,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF910029),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${episode.number}-БӨЛІМ',
                            style: GoogleFonts.lato(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
                      // Ортадағы Play батырмасы
                      Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: _isHovered ? 44 : 38,
                          height: _isHovered ? 44 : 38,
                          decoration: BoxDecoration(
                            color: _isHovered
                                ? const Color(0xFF910029)
                                : Colors.black.withValues(alpha: 0.62),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                              width: 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                      // Оң жақ төменде ұзақтығы: 24 мин
                      Positioned(
                        right: 10,
                        bottom: widget.progress > 0 ? 10 : 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            widget.durationBadge,
                            style: GoogleFonts.lato(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      if (widget.progress > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: SizedBox(
                            height: 3.5,
                            child: LinearProgressIndicator(
                              value: widget.progress,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.24),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                Color(0xFF910029),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // Төменгі ақпарат бөлігі
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              formattedTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.lato(
                                color: widget.isCurrentStopped
                                    ? const Color(0xFFFF4D79)
                                    : Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    'Озвучка | Субтитр',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.lato(
                                      color: const Color(0xFF8E8E93),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (widget.isWatched) ...[
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    color: Color(0xFF910029),
                                    size: 15,
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: widget.onDownloadTap,
                        splashRadius: 18,
                        icon: widget.isDownloading
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  value: widget.downloadProgress > 0
                                      ? widget.downloadProgress
                                      : null,
                                  color: const Color(0xFF910029),
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                widget.isDownloaded
                                    ? Icons.download_done_rounded
                                    : Icons.download_for_offline_outlined,
                                color: widget.isDownloaded
                                    ? const Color(0xFF910029)
                                    : const Color(0xFF8E8E93),
                                size: 20,
                              ),
                      ),
                    ],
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

class EpisodeData {
  const EpisodeData({
    required this.number,
    required this.title,
    required this.subtitle,
    required this.thumbnailUrl,
    this.progress = 0.0,
    this.videoUrl = AnimeModel.defaultVideoUrl,
  });

  final int number;
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final double progress;
  final String videoUrl;
}

/// Enjovie жоғарғы мөлдір навигация сілтемесі (белсенді бөлім астында #910029 сызық)
class _EnjovieNavLink extends StatefulWidget {
  const _EnjovieNavLink({
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  final String label;
  final bool isActive;
  final VoidCallback onTap;

  @override
  State<_EnjovieNavLink> createState() => _EnjovieNavLinkState();
}

class _EnjovieNavLinkState extends State<_EnjovieNavLink> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final bool highlight = widget.isActive || _isHovered;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 160),
                style: GoogleFonts.lato(
                  color: highlight
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.72),
                  fontSize: 14.5,
                  fontWeight:
                      widget.isActive ? FontWeight.w800 : FontWeight.w600,
                  letterSpacing: 0.2,
                ),
                child: Text(widget.label),
              ),
              const SizedBox(height: 5),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 2.5,
                width: widget.isActive ? 28 : (_isHovered ? 16 : 0),
                decoration: BoxDecoration(
                  color: const Color(0xFF910029),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Оң жақтағы 16:9 Enjovie серия карточкасы:
/// - TMDB stillUrl кадры, BorderRadius.circular(12), жұқа көлеңке
/// - Дәл ортасында жартылай мөлдір дөңгелек Play (▶) иконкасы
/// - Hover кезінде scale: 1.04 және #910029 жиекпен жанады
class _EnjovieHeroStillCard extends StatefulWidget {
  const _EnjovieHeroStillCard({
    required this.still,
    required this.onTap,
  });

  final AnimeEpisodeStill still;
  final VoidCallback onTap;

  @override
  State<_EnjovieHeroStillCard> createState() => _EnjovieHeroStillCardState();
}

class _EnjovieHeroStillCardState extends State<_EnjovieHeroStillCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final still = widget.still;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedScale(
        scale: _isHovered ? 1.04 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: PremiumBounceButton(
          onTap: widget.onTap,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              decoration: BoxDecoration(
                color: const Color(0xFF141418),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isHovered
                      ? const Color(0xFF910029)
                      : Colors.white.withValues(alpha: 0.20),
                  width: _isHovered ? 2.0 : 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _isHovered
                        ? const Color(0xFF910029).withValues(alpha: 0.42)
                        : Colors.black.withValues(alpha: 0.55),
                    blurRadius: _isHovered ? 20 : 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (still.stillUrl.trim().isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: still.stillUrl.trim(),
                      fit: BoxFit.cover,
                      memCacheWidth: 480,
                      fadeInDuration: const Duration(milliseconds: 220),
                      filterQuality: FilterQuality.medium,
                      placeholder: (context, url) =>
                          const PosterShimmerPlaceholder(),
                      errorWidget: (context, url, error) => Container(
                        color: const Color(0xFF1A1A20),
                      ),
                    )
                  else
                    Container(color: const Color(0xFF1A1A20)),

                  // Жұмсақ қараңғылату
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.14),
                          Colors.black.withValues(alpha: 0.42),
                        ],
                      ),
                    ),
                  ),

                  // Дәл ортадағы жартылай мөлдір дөңгелек Play (▶) иконкасы
                  Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: _isHovered ? 46 : 42,
                      height: _isHovered ? 46 : 42,
                      decoration: BoxDecoration(
                        color: _isHovered
                            ? const Color(0xFF910029).withValues(alpha: 0.90)
                            : Colors.black.withValues(alpha: 0.48),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(
                            alpha: _isHovered ? 0.95 : 0.78,
                          ),
                          width: 1.6,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  ),

                  // Төменгі сол жақта шағын серия белгісі
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${still.episodeNumber}-серия',
                        style: GoogleFonts.lato(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Төменгі бөліктегі ұқсас аниме карточкасы (ПК / Ноутбук / Планшет hover эффектісімен)
class _EnjovieSimilarAnimeCard extends StatefulWidget {
  const _EnjovieSimilarAnimeCard({
    required this.anime,
    required this.onTap,
  });

  final AnimeModel anime;
  final VoidCallback onTap;

  @override
  State<_EnjovieSimilarAnimeCard> createState() =>
      _EnjovieSimilarAnimeCardState();
}

class _EnjovieSimilarAnimeCardState extends State<_EnjovieSimilarAnimeCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.anime;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedScale(
        scale: _isHovered ? 1.04 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: PremiumBounceButton(
          onTap: widget.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141418),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _isHovered
                          ? const Color(0xFF910029)
                          : Colors.white.withValues(alpha: 0.10),
                      width: _isHovered ? 1.8 : 1.0,
                    ),
                    boxShadow: _isHovered
                        ? [
                            BoxShadow(
                              color: const Color(0xFF910029)
                                  .withValues(alpha: 0.30),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : null,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (item.posterUrl.trim().isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: item.posterUrl.trim(),
                          fit: BoxFit.cover,
                          memCacheWidth: 400,
                          fadeInDuration: const Duration(milliseconds: 220),
                          placeholder: (context, url) =>
                              const PosterShimmerPlaceholder(),
                          errorWidget: (context, url, error) => Container(
                            color: const Color(0xFF141418),
                          ),
                        )
                      else
                        Container(color: const Color(0xFF141418)),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.star_rounded,
                                color: Color(0xFFF5C518),
                                size: 12,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                item.rating.toStringAsFixed(1),
                                style: GoogleFonts.lato(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                item.displayTitle(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.lato(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                item.genre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.lato(
                  color: const Color(0xFF8E8E93),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
