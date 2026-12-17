import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../core/theme/app_theme.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../data/downloads_state.dart';
import '../data/russian_title_cache.dart';
import '../data/watch_history_state.dart';
import '../utils/platform_layout.dart';
import '../utils/web_url_sync.dart';
import '../widgets/arigato_header.dart';
import '../widgets/inline_anime_player.dart';
import '../widgets/micro_feedback.dart';
import '../widgets/mascot_empty_state.dart';
import '../widgets/popular_card.dart';
import '../widgets/screen_skeletons.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'main_shell.dart';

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
    this.initialEpisode,
  });

  final AnimeModel? anime;
  final String id;
  final String title;
  final String posterUrl;
  final String subtitleInfo;
  final double rating;
  final int? initialEpisode;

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
  List<FranchiseItem> _franchiseItems = [];

  // Мобильді (shortestSide < 600) Crunchyroll стилі үшін күй айнымалылары
  final ScrollController _mobileScrollController = ScrollController();
  bool _isMobileAppBarCollapsed = false;
  bool _isSynopsisExpanded = false;
  int _mobileTabIndex = 0; // 0: Сериялар, 1: Ұқсастар
  bool _isEpisodesAscending = true;
  List<AnimeModel> _similarAnimes = [];
  bool _isLoadingSimilar = false;

  // Кең экран (shortestSide >= 600) скролл күйі және кіріктірілген плеер күйі
  final ScrollController _desktopScrollController = ScrollController();
  final ValueNotifier<bool> _isDesktopScrolledNotifier =
      ValueNotifier<bool>(false);
  final GlobalKey _inlinePlayerSectionKey = GlobalKey();
  final GlobalKey _inlinePlayerWidgetKey = GlobalKey();
  bool _isInlinePlayerOpen = false;
  bool _isPlayerFullscreen = false;
  int _inlinePlayerEpisode = 1;
  int _inlinePlayerInitialPosition = 0;

  void _startInlinePlayback({
    required int episodeNumber,
    int initialPosition = 0,
  }) {
    final int safeEp = episodeNumber < 1 ? 1 : episodeNumber;
    setState(() {
      _isInlinePlayerOpen = true;
      _inlinePlayerEpisode = safeEp;
      _inlinePlayerInitialPosition = initialPosition > 0 ? initialPosition : 0;
    });
    final String activeId = _currentAnime.id.trim();
    if (activeId.isNotEmpty) {
      syncBrowserUrl('/anime/$activeId?ep=$safeEp');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _inlinePlayerSectionKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 460),
          curve: Curves.easeOutCubic,
          alignment: 0.12,
        );
      }
    });
  }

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
    if (widget.initialEpisode != null && widget.initialEpisode! > 0) {
      _inlinePlayerEpisode = widget.initialEpisode!;
      _isInlinePlayerOpen = true;
    }
    final String initId = (widget.anime?.id ?? widget.id).trim();
    if (initId.isNotEmpty) {
      syncBrowserUrl(
        widget.initialEpisode != null && widget.initialEpisode! > 0
            ? '/anime/$initId?ep=${widget.initialEpisode}'
            : '/anime/$initId',
      );
    }
    _mobileScrollController.addListener(_onMobileScroll);
    _desktopScrollController.addListener(_onDesktopScroll);
    RussianTitleCache.changeNotifier.addListener(_onDetailDisplayCacheChanged);
    localeNotifier.addListener(_onDetailLocaleChanged);
    _initScreenData();
  }

  void _onDetailDisplayCacheChanged() {
    if (mounted) setState(() {});
  }

  void _onDetailLocaleChanged() {
    if (!mounted) return;
    _queueDetailLazyKkTranslation(_currentAnime);
    setState(() {});
  }

  void _queueDetailLazyKkTranslation(AnimeModel anime) {
    if (localeNotifier.currentLanguage != 'kk' || anime.id.trim().isEmpty) {
      return;
    }
    final List<Map<String, String>> items = [];
    if ((anime.titleKk ?? '').trim().isEmpty) {
      final srcTitle = (anime.titleRu ?? '').trim().isNotEmpty
          ? anime.titleRu!.trim()
          : anime.displayTitle('en');
      if (srcTitle.isNotEmpty) {
        items.add({
          'key': 'anime:${anime.id}:title',
          'text': srcTitle,
          'sourceLang': (anime.titleRu ?? '').trim().isNotEmpty ? 'ru' : 'en',
        });
      }
    }
    if ((anime.descriptionKk ?? '').trim().isEmpty) {
      final srcDesc = (anime.descriptionRu ?? '').trim().isNotEmpty
          ? anime.descriptionRu!.trim()
          : anime.synopsis.trim();
      if (srcDesc.isNotEmpty) {
        items.add({
          'key': 'anime:${anime.id}:desc',
          'text': srcDesc,
          'sourceLang':
              (anime.descriptionRu ?? '').trim().isNotEmpty ? 'ru' : 'en',
        });
      }
    }
    for (final ep in _episodes.take(15)) {
      final rawEpTitle = ep.title.trim();
      if (rawEpTitle.isNotEmpty && !rawEpTitle.contains('-бөлім')) {
        items.add({
          'key': 'ep:${anime.id}:${ep.number}',
          'text': rawEpTitle,
          'sourceLang': 'ru',
        });
      }
    }
    if (items.isNotEmpty) {
      RussianTitleCache.requestLazyTranslate(targetLang: 'kk', items: items);
    }
  }

  @override
  void dispose() {
    RussianTitleCache.changeNotifier
        .removeListener(_onDetailDisplayCacheChanged);
    localeNotifier.removeListener(_onDetailLocaleChanged);
    _mobileScrollController.removeListener(_onMobileScroll);
    _mobileScrollController.dispose();
    _desktopScrollController.removeListener(_onDesktopScroll);
    _desktopScrollController.dispose();
    _isDesktopScrolledNotifier.dispose();
    super.dispose();
  }

  void _onDesktopScroll() {
    if (!_desktopScrollController.hasClients) return;
    final bool scrolled = _desktopScrollController.offset > 36;
    if (_isDesktopScrolledNotifier.value != scrolled) {
      _isDesktopScrolledNotifier.value = scrolled;
    }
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
    _franchiseItems = List<FranchiseItem>.from(initial.franchiseItems);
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
    _queueDetailLazyKkTranslation(initial);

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
      final fullAnime = await AnimeRepository.fetchAnimeById(
        initial.id,
        mediaType: initial.isMovie ? 'movie' : null,
      );
      if (!mounted) return;

      final targetAnime = fullAnime ?? initial;
      if (fullAnime != null && _currentAnime.id == initial.id) {
        setState(() {
          _loadedAnime = targetAnime;
          if (targetAnime.franchiseItems.isNotEmpty) {
            _franchiseItems = List<FranchiseItem>.from(
              targetAnime.franchiseItems,
            );
            final matched = _franchiseItems
                .where((f) => '${f.anilistId}' == targetAnime.id.trim())
                .firstOrNull;
            if (matched != null && !matched.isMovie && matched.seasonNumber > 0) {
              _selectedSeason = matched.seasonNumber;
            }
          }
          _buildEpisodeListFromAnime(targetAnime);
          _isLoadingEpisodes = false;
        });
        unawaited(_loadArtworkForAnime(targetAnime));
        unawaited(_loadSimilarAnimes(targetAnime));
        _queueDetailLazyKkTranslation(targetAnime);
      }

      // Маусымдар тізімін ТЕК TMDB ресми маусымдарынан құру (жасанды 5-маусым/6-маусым болмайды)
      final seasonChain = await AnimeRepository.fetchSeasonChain(targetAnime);
      if (!mounted) return;

      final int matchedSeasonNumber = seasonChain.any(
        (s) => s.seasonNumber == _selectedSeason,
      )
          ? _selectedSeason
          : (seasonChain.isNotEmpty ? seasonChain.first.seasonNumber : 1);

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
      final Set<String> baseGenres = anime.genres
          .map((g) => g.trim().toLowerCase())
          .where((g) => g.isNotEmpty)
          .toSet();
      final List<String> primaryGenres = anime.genres
          .map((g) => g.trim())
          .where((g) => g.isNotEmpty)
          .take(2)
          .toList();

      final Map<String, AnimeModel> pool = {};
      if (primaryGenres.isNotEmpty) {
        final lists = await Future.wait(
          primaryGenres.map(
            (g) => AnimeRepository.fetchAnimeByCategory(g, 1, 16)
                .catchError((_) => <AnimeModel>[]),
          ),
        );
        for (final batch in lists) {
          for (final item in batch) {
            if (item.id.trim() != anime.id.trim()) {
              pool.putIfAbsent(item.id.trim(), () => item);
            }
          }
        }
      }
      if (pool.isEmpty) {
        final trending =
            await AnimeRepository.fetchTrendingAnime(page: 1, perPage: 16);
        for (final item in trending) {
          if (item.id.trim() != anime.id.trim()) {
            pool.putIfAbsent(item.id.trim(), () => item);
          }
        }
      }

      int genreOverlapCount(AnimeModel candidate) {
        if (baseGenres.isEmpty) return 0;
        int count = 0;
        for (final g in candidate.genres) {
          if (baseGenres.contains(g.trim().toLowerCase())) count++;
        }
        return count;
      }

      final List<AnimeModel> candidates = pool.values.toList();
      final List<AnimeModel> matched = baseGenres.isNotEmpty
          ? candidates.where((c) => genreOverlapCount(c) >= 1).toList()
          : candidates;
      final List<AnimeModel> toSort = matched.isNotEmpty ? matched : candidates;

      toSort.sort((a, b) {
        final int diff = genreOverlapCount(b).compareTo(genreOverlapCount(a));
        if (diff != 0) return diff;
        return b.rating.compareTo(a.rating);
      });

      final filtered = toSort.take(16).toList();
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

  Future<void> _loadArtworkForAnime(
    AnimeModel anime, {
    int? seasonNumber,
  }) async {
    final String requestedAnimeId = anime.id.trim();
    if (!ApiService.isValidAnilistId(requestedAnimeId)) return;
    final int targetSeason = seasonNumber ?? _selectedSeason;

    final art = await ApiService.fetchAnimeArtwork(
      animeId: requestedAnimeId,
      seasonNumber: targetSeason,
      mediaType: anime.isMovie ? 'movie' : null,
      title: anime.title,
      englishTitle: anime.englishTitle,
      romajiTitle: anime.romajiTitle,
    );
    if (!mounted || art == null || !art.hasAnyVisual) return;
    // Егер пайдаланушы осы арада басқа маусымға ауысып кетсе, ескі сұранысты елемейміз
    if (_currentAnime.id.trim() != requestedAnimeId ||
        _selectedSeason != targetSeason) {
      return;
    }

    setState(() {
      _artwork = art;
      if (art.seasons.isNotEmpty) {
        _seasons = art.seasons;
      }
      if (art.hasTmdbPoster || art.hasTmdbBackdrop) {
        final baseAnime = _loadedAnime ?? _currentAnime;
        // AniList coverImage.extraLarge постерін TMDB ортақ постерімен ешқашан үстінен баспаймыз!
        final bool keepExistingAnilistPoster =
            ApiService.isAnilistImageUrl(baseAnime.posterUrl);
        _loadedAnime = baseAnime.copyWith(
          posterUrl: keepExistingAnilistPoster
              ? baseAnime.posterUrl
              : (art.hasTmdbPoster ? art.posterUrl : baseAnime.posterUrl),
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
      if (s.seasonNumber == _selectedSeason) return s;
    }
    for (final s in _seasons) {
      if (s.id == _currentAnime.id) return s;
    }
    return null;
  }

  /// Таза маусым/фильм белгісі: `1-маусым`, `2-маусым` немесе `Фильм • YYYY`
  String get _cleanActiveSeasonLabel {
    final curId = _currentAnime.id.trim();
    if (_franchiseItems.isNotEmpty) {
      final matched = _franchiseItems
          .where((f) => '${f.anilistId}' == curId)
          .firstOrNull;
      if (matched != null) {
        if (matched.isMovie) {
          return matched.year.isNotEmpty
              ? AppLocalizations.tp('movie_with_year', {'year': matched.year})
              : AppLocalizations.t('movie_full_pair');
        }
        return matched.label;
      }
    }
    if (_currentAnime.isMovie) {
      return _currentAnime.year.isNotEmpty
          ? AppLocalizations.tp('movie_with_year', {'year': _currentAnime.year})
          : AppLocalizations.t('movie_full_pair');
    }
    final active = _activeSeasonItem;
    final base = AppLocalizations.tp(
      'season_label_num',
      {'num': '$_selectedSeason'},
    );
    if (active == null) return base;
    final sub = active.cleanSubtitle(_currentAnime.displayTitle());
    if (sub.isNotEmpty && sub.length <= 36) {
      return '$base • $sub';
    }
    return base;
  }

  String get _resolvedSynopsis {
    final String lang = localeNotifier.currentLanguage;
    final String localized = _currentAnime.displayDescription(lang).trim();
    if (lang == 'kk') {
      final String? kkCached =
          RussianTitleCache.getDisplay('kk', 'anime:${_currentAnime.id}:desc');
      if ((_currentAnime.descriptionKk ?? '').trim().isNotEmpty) {
        return _currentAnime.descriptionKk!.trim();
      }
      if (kkCached != null && kkCached.trim().isNotEmpty) {
        return kkCached.trim();
      }
    }
    if (localized.isNotEmpty &&
        (lang == 'ru' || lang == 'kk') &&
        ((_currentAnime.descriptionRu ?? '').trim().isNotEmpty ||
            (_currentAnime.descriptionKk ?? '').trim().isNotEmpty)) {
      return localized;
    }
    final activeOv = (_activeSeasonItem?.overview ?? '').trim();
    if (activeOv.isNotEmpty) return activeOv;
    final overrideOv = (_selectedSeasonOverviewOverride ?? '').trim();
    if (overrideOv.isNotEmpty) return overrideOv;
    if (localized.isNotEmpty) return localized;
    return _currentAnime.displayTitle();
  }

  String get _resolvedBackdropUrl {
    final anime = _currentAnime;
    final overrideBg = (_selectedSeasonBackdropOverride ?? '').trim();
    if (ApiService.isCleanOfficialImageUrl(overrideBg)) {
      return ApiService.webSafeImageUrl(overrideBg);
    }
    if (_artwork != null &&
        _artwork!.animeId == anime.id.trim() &&
        _artwork!.seasonNumber == _selectedSeason &&
        _artwork!.hasTmdbBackdrop) {
      return ApiService.webSafeImageUrl(_artwork!.backdropUrl.trim());
    }
    if (_artwork != null &&
        _artwork!.animeId == anime.id.trim() &&
        _artwork!.hasTmdbBackdrop) {
      return ApiService.webSafeImageUrl(_artwork!.backdropUrl.trim());
    }
    if (ApiService.isCleanOfficialImageUrl(anime.coverUrl)) {
      return ApiService.webSafeImageUrl(anime.coverUrl.trim());
    }
    if (overrideBg.isNotEmpty) return ApiService.webSafeImageUrl(overrideBg);
    if (anime.coverUrl.trim().isNotEmpty) {
      return ApiService.webSafeImageUrl(anime.coverUrl.trim());
    }
    return ApiService.webSafeImageUrl(anime.posterUrl.trim());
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
    if (anime.isMovie) {
      final String movieDur = (anime.duration != null && anime.duration! > 0)
          ? AppLocalizations.formatDuration(anime.duration)
          : AppLocalizations.t('format_movie_full');
      final String movieThumb = _resolvedBackdropUrl.isNotEmpty
          ? _resolvedBackdropUrl
          : anime.posterUrl;
      _episodes = [
        EpisodeData(
          number: 1,
          title: AppLocalizations.t('episode_1_movie'),
          subtitle: movieDur,
          thumbnailUrl: movieThumb,
          progress: 0.0,
        ),
      ];
      return;
    }

    final bool hasMatchingArtwork = _artwork != null &&
        _artwork!.animeId == anime.id.trim() &&
        _artwork!.seasonNumber == _selectedSeason;
    final List<AnimeEpisodeStill> artStills = hasMatchingArtwork
        ? _artwork!.episodeStillItems
        : const [];

    final int totalCount = math.max(
      1,
      artStills.isNotEmpty
          ? artStills.length
          : (_activeSeasonItem?.episodeCount ??
              (anime.computedEpisodes > 0 ? anime.computedEpisodes : 1)),
    );

    final String durationPart = anime.durationLabel.isNotEmpty
        ? anime.durationLabel
        : AppLocalizations.formatDuration(24);

    final List<EpisodeData> generated = List<EpisodeData>.generate(
      totalCount,
      (index) {
        final int epNum = index + 1;
        final AnimeEpisodeStill? artStill =
            artStills.where((s) => s.episodeNumber == epNum).firstOrNull;
        final String rawStillUrl = (artStill?.stillUrl ?? '').trim();

        final String epTitle = (artStill != null && artStill.title.isNotEmpty)
            ? artStill.title
            : AppLocalizations.tp(
                'episode_item_title',
                {'num': '$epNum'},
              );
        // ТЕК ресми TMDB still_path (still_path жоқ болса бос '' -> суретсіз таза нөмірленген блок!)
        final String epThumb =
            ApiService.isTmdbImageUrl(rawStillUrl) ? rawStillUrl : '';

        return EpisodeData(
          number: epNum,
          title: epTitle,
          subtitle: durationPart,
          thumbnailUrl: epThumb,
          progress: 0.0,
        );
      },
    );

    _episodes = generated;
  }

  Future<void> _selectSeason(AnimeSeasonItem season) async {
    final String targetId = season.id.trim().isNotEmpty
        ? season.id.trim()
        : _currentAnime.id.trim();
    if (!ApiService.isValidAnilistId(targetId)) return;
    if (targetId == _currentAnime.id.trim() &&
        season.seasonNumber == _selectedSeason) {
      return;
    }

    final int nextSeasonNum = season.seasonNumber;
    final AnimeArtworkData? cachedSeasonArt = ApiService.getCachedArtwork(
      targetId,
      seasonNumber: nextSeasonNum,
    );

    setState(() {
      _selectedSeason = nextSeasonNum;
      _selectedRangeIndex = 0;
      _selectedSeasonBackdropOverride =
          season.backdropUrl.trim().isNotEmpty ? season.backdropUrl.trim() : null;
      _selectedSeasonOverviewOverride =
          season.overview.trim().isNotEmpty ? season.overview.trim() : null;
      if (cachedSeasonArt != null) {
        _artwork = cachedSeasonArt;
      }
      final baseAnime = _loadedAnime ?? _currentAnime;
      _loadedAnime = baseAnime.copyWith(
        posterUrl: season.posterUrl.trim().isNotEmpty
            ? season.posterUrl.trim()
            : baseAnime.posterUrl,
        coverUrl: season.backdropUrl.trim().isNotEmpty
            ? season.backdropUrl.trim()
            : baseAnime.coverUrl,
        episodes: '${season.episodeCount ?? baseAnime.computedEpisodes}',
        computedEpisodes: season.episodeCount ?? baseAnime.computedEpisodes,
      );
      _buildEpisodeListFromAnime(_currentAnime);
      _isLoadingEpisodes = cachedSeasonArt == null ||
          cachedSeasonArt.episodeStillItems.isEmpty;
    });

    await _loadArtworkForAnime(_currentAnime, seasonNumber: nextSeasonNum);
  }

  Future<void> _selectFranchiseItem(FranchiseItem item) async {
    final String targetId = '${item.anilistId}';
    if (_currentAnime.id.trim() == targetId) return;

    final List<FranchiseItem> preservedFranchise =
        List<FranchiseItem>.from(_franchiseItems);

    setState(() {
      _logoLoadFailed = false;
      _selectedRangeIndex = 0;
      _selectedSeason = item.isMovie ? 1 : math.max(1, item.seasonNumber);
      _selectedSeasonBackdropOverride = null;
      _selectedSeasonOverviewOverride = null;
      _isLoadingEpisodes = true;
      _loadedAnime = _currentAnime.copyWith(
        id: targetId,
        idMal: item.idMal,
        title: item.title,
        englishTitle: item.englishTitle.isNotEmpty ? item.englishTitle : item.title,
        romajiTitle: item.romajiTitle.isNotEmpty ? item.romajiTitle : item.title,
        titleEn: item.englishTitle.isNotEmpty ? item.englishTitle : item.title,
        titleRomaji: item.romajiTitle.isNotEmpty ? item.romajiTitle : item.title,
        format: item.isMovie ? 'MOVIE' : 'TV',
        year: item.year.isNotEmpty ? item.year : _currentAnime.year,
        episodes: '${item.isMovie ? 1 : item.episodesCount}',
        computedEpisodes: item.isMovie ? 1 : item.episodesCount,
        duration: item.duration,
        rating: item.rating ?? _currentAnime.rating,
        franchiseItems: preservedFranchise,
      );
      _buildEpisodeListFromAnime(_currentAnime);
    });

    try {
      final fullAnime = await AnimeRepository.fetchAnimeById(
        targetId,
        mediaType: item.isMovie ? 'movie' : 'tv',
        forceRefresh: true,
      );
      if (!mounted || _currentAnime.id.trim() != targetId) return;

      if (fullAnime != null) {
        final mergedFranchise = fullAnime.franchiseItems.isNotEmpty
            ? fullAnime.franchiseItems
            : preservedFranchise;
        final updatedModel = fullAnime.copyWith(
          franchiseItems: mergedFranchise,
        );
        final seededArt = ApiService.getCachedArtwork(targetId);

        setState(() {
          _franchiseItems = List<FranchiseItem>.from(mergedFranchise);
          _loadedAnime = updatedModel;
          if (seededArt != null) {
            _artwork = seededArt;
          }
          _buildEpisodeListFromAnime(updatedModel);
          _isLoadingEpisodes = false;
        });

        await _loadArtworkForAnime(
          updatedModel,
          seasonNumber: item.isMovie ? 1 : math.max(1, item.seasonNumber),
        );
      } else {
        setState(() => _isLoadingEpisodes = false);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingEpisodes = false);
      }
    }
  }

  void _showSeasonPickerModal(BuildContext context) {
    final bool useFranchiseList = _franchiseItems.isNotEmpty;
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
                    useFranchiseList
                        ? AppLocalizations.t('seasons_and_movies')
                        : AppLocalizations.t('select_season_title'),
                    style: AppTheme.heading(
                      color: sheetTheme.colorScheme.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: useFranchiseList
                      ? ListView.builder(
                          shrinkWrap: true,
                          itemCount: _franchiseItems.length,
                          itemBuilder: (ctx, idx) {
                            final item = _franchiseItems[idx];
                            final bool isSelected =
                                '${item.anilistId}' == _currentAnime.id.trim();
                            final bool isMovie = item.isMovie;
                            final String badgeText = isMovie
                                ? AppLocalizations.t('format_movie')
                                : item.label;
                            final String subText = isMovie
                                ? [
                                    AppLocalizations.t('format_movie_full'),
                                    if (item.duration > 0)
                                      AppLocalizations.formatDuration(
                                        item.duration,
                                      ),
                                    if (item.year.isNotEmpty) item.year,
                                  ].join(' • ')
                                : [
                                    if (item.episodesCount > 0)
                                      AppLocalizations.formatEpisodes(
                                        item.episodesCount,
                                      ),
                                    if (item.year.isNotEmpty) item.year,
                                  ].join(' • ');

                            return PremiumBounceButton(
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                _selectFranchiseItem(item);
                              },
                              child: ListTile(
                                leading: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(0xFF910029)
                                        : (isMovie
                                            ? const Color(0xFF910029)
                                                .withValues(alpha: 0.18)
                                            : sheetColors.secondarySurface),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isSelected || isMovie
                                          ? const Color(0xFF910029)
                                          : sheetColors.border,
                                    ),
                                  ),
                                  child: Text(
                                    badgeText,
                                    style: AppTheme.body(
                                      color: isSelected || isMovie
                                          ? Colors.white
                                          : sheetTheme.colorScheme.onSurface,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  item.title,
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
                                subtitle: subText.isNotEmpty
                                    ? Text(
                                        subText,
                                        style: AppTheme.body(
                                          color: sheetColors.secondaryText,
                                          fontSize: 12,
                                        ),
                                      )
                                    : null,
                                trailing: isSelected
                                    ? const Icon(
                                        Icons.check_circle_rounded,
                                        color: Color(0xFF910029),
                                        size: 20,
                                      )
                                    : null,
                              ),
                            );
                          },
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: seasonsToShow.length,
                          itemBuilder: (ctx, idx) {
                            final item = seasonsToShow[idx];
                            final bool isSelected =
                                item.seasonNumber == _selectedSeason;
                            final String seasonBadge = item.cleanLabel;
                            final String rawTmdbName = item.title.trim();
                            final String primaryTitle = rawTmdbName.isNotEmpty &&
                                    rawTmdbName.toLowerCase() !=
                                        seasonBadge.toLowerCase()
                                ? rawTmdbName
                                : 'Season ${item.seasonNumber}';
                            final String? epSubtitle =
                                (item.episodeCount != null &&
                                        item.episodeCount! > 0)
                                    ? AppLocalizations.formatEpisodes(
                                        item.episodeCount!,
                                      )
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
    // Бөлек AnimePlayerScreen бетіне ЕШҚАШАН өтпей, тікелей кіріктірілген плеерде ойнатамыз!
    _startInlinePlayback(
      episodeNumber: episodeNumber,
      initialPosition: initialPosition,
    );
  }

  Widget _buildInlinePlayerWidget(
    AnimeModel anime, {
    required bool isFullscreen,
    bool showSidePanel = false,
  }) {
    final bool isKk = localeNotifier.currentLanguage == 'kk';
    final List<InlinePlayerEpisodeItem> playerEpisodes = _episodes
        .map(
          (e) => InlinePlayerEpisodeItem(
            number: e.number,
            title: isKk
                ? (RussianTitleCache.getDisplay(
                        'kk', 'ep:${anime.id}:${e.number}') ??
                    e.title)
                : e.title,
            thumbnailUrl: e.thumbnailUrl,
          ),
        )
        .toList();

    final List<InlinePlayerSeasonOption> seasonOptions = _seasons
        .map(
          (s) => InlinePlayerSeasonOption(
            seasonNumber: s.seasonNumber,
            label: AppLocalizations.tp(
              'season_label_num',
              {'num': '${s.seasonNumber}'},
            ),
          ),
        )
        .toList();

    return InlineAnimePlayer(
      key: _inlinePlayerWidgetKey,
      anime: anime,
      episodeNumber: _inlinePlayerEpisode,
      episodeTitle: _resolveEpisodeTitle(_inlinePlayerEpisode, anime),
      totalEpisodes: _episodes.isNotEmpty
          ? _episodes.length
          : anime.computedEpisodes,
      episodes: playerEpisodes,
      seasonOptions: seasonOptions,
      selectedSeasonNumber: _selectedSeason,
      onSeasonChanged: (seasonNum) {
        final matched = _seasons
            .where((s) => s.seasonNumber == seasonNum)
            .cast<AnimeSeasonItem?>()
            .firstWhere((s) => s != null, orElse: () => null);
        if (matched != null) {
          unawaited(_selectSeason(matched));
        }
      },
      showSidePanel: showSidePanel,
      initialPositionSeconds: _inlinePlayerInitialPosition,
      isFullscreen: isFullscreen,
      onFullscreenChanged: (enterFs) {
        if (!mounted) return;
        setState(() => _isPlayerFullscreen = enterFs);
      },
      onEpisodeChanged: (nextEp) {
        setState(() {
          _inlinePlayerEpisode = nextEp;
          _inlinePlayerInitialPosition = 0;
        });
        final String activeId = _currentAnime.id.trim();
        if (activeId.isNotEmpty) {
          syncBrowserUrl('/anime/$activeId?ep=$nextEp');
        }
      },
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

  bool _shareCopied = false;
  Timer? _shareCopiedTimer;

  void _showNotice(String message) {
    // Routine actions use in-place micro-animations (bookmark ripple, inline ✓)
    // instead of bottom SnackBars.
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isPlayerFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isPlayerFullscreen && mounted) {
          setState(() => _isPlayerFullscreen = false);
        }
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([themeController, localeNotifier]),
        builder: (context, _) {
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

            // Ескерту: Толық экран (100vw x 100vh) InlineAnimePlayer ішінде OverlayEntry
            // арқылы дәл сол VideoPlayerController-ді үзбей жаяды — сондықтан бұл жерде
            // Scaffold ауыстырмаймыз және InlineAnimePlayer-ді ешқашан қайта құрмаймыз!

            // 1. Планшет / Ноутбук / ПК (shortestSide >= 600):
            // Бірыңғай мөлдір жоғарғы панель + SingleChildScrollView ішінде ConstrainedBox(minHeight: screenHeight) Hero
            if (isWideScreen) {
              final double screenHeight = constraints.maxHeight > 0
                  ? constraints.maxHeight
                  : MediaQuery.sizeOf(context).height;

              return Scaffold(
                backgroundColor: const Color(0xFF000000),
                body: Stack(
                  children: [
                    SingleChildScrollView(
                      controller: _desktopScrollController,
                      physics: const BouncingScrollPhysics(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1) Толық экранды 4K Hero + оң жақ бағанда барлық сериялар (1..N)
                          _buildEnjovieHeroSection(
                            context,
                            screenWidth: screenWidth,
                            screenHeight: screenHeight,
                          ),

                          // 2) Hero астына кіріктірілген Плеер:
                          // width >= 850 кезінде 2 бағанды Row (сол жақта ~65% Плеер, оң жақта ~35% #0D0D11 «Бөлімдер мен дыбыстама» панелі)
                          KeyedSubtree(
                            key: _inlinePlayerSectionKey,
                            child: _isInlinePlayerOpen
                                ? Align(
                                    alignment: Alignment.topCenter,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: Responsive.contentMaxWidth,
                                      ),
                                      child: Padding(
                                        padding: EdgeInsets.fromLTRB(
                                          hPad,
                                          36,
                                          hPad,
                                          44,
                                        ),
                                        child: _buildInlinePlayerWidget(
                                          anime,
                                          isFullscreen: _isPlayerFullscreen,
                                          showSidePanel: screenWidth >= 850,
                                        ),
                                      ),
                                    ),
                                  )
                                : const SizedBox(height: 24),
                          ),

                          // 3) Төменгі ұсыныстар: Басты беттегідей 0px тік бұрышты көлденең 2 сырғымалы қатар
                          //    1-қатар: Жалғасы және байланысты бөлімдер (SEQUEL / PREQUEL / SIDE_STORY / MOVIE)
                          //    2-қатар: Осы жанрдағы ұқсас анимелер
                          _buildDesktopDiscoveryRows(
                            context,
                            anime: anime,
                            horizontalPadding: hPad,
                          ),

                          const SizedBox(height: 56),
                        ],
                      ),
                    ),

                    // Жоғарғы бірыңғай навигация панелі (қызыл сызықсыз, ← артқа батырмасынсыз, логотип өз орнында!)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _isDesktopScrolledNotifier,
                        builder: (context, isScrolled, _) {
                          return ArigatoWebTopNavbar(
                            activeSection: ArigatoNavSection.none,
                            isFrosted: isScrolled,
                            replaceRouteOnSearchSelect: true,
                          );
                        },
                      ),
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
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // МОБИЛЬДІ НҰСҚА (width < 850): CRUNCHYROLL СТИЛІНДЕГІ ВЕРТИКАЛЬДЫ ДИЗАЙН
  // (#000000 OLED фоны және #910029 акценттік түсімен)
  // ═══════════════════════════════════════════════════════════════════════════

  void _shareAnime(AnimeModel anime) {
    final String path = _inlinePlayerEpisode > 1 || _isInlinePlayerOpen
        ? '/anime/${anime.id}?ep=$_inlinePlayerEpisode'
        : '/anime/${anime.id}';
    final String shareUrl = buildShareUrl(path);
    final String shareText = '${anime.displayTitle()} — $shareUrl';
    Clipboard.setData(ClipboardData(text: shareText));
    _shareCopiedTimer?.cancel();
    if (mounted) {
      setState(() => _shareCopied = true);
    }
    _shareCopiedTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) {
        setState(() => _shareCopied = false);
      }
    });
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
                    isSaved
                        ? AppLocalizations.t('remove_from_list')
                        : AppLocalizations.t('add_to_my_list_full'),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final st in const [
                        (key: 'watching', labelKey: 'status_watching'),
                        (key: 'planned', labelKey: 'status_planned'),
                        (key: 'completed', labelKey: 'status_completed'),
                        (key: 'dropped', labelKey: 'status_dropped'),
                      ])
                        GestureDetector(
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            BookmarkManager.setWatchStatus(anime, st.key);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: BookmarkManager.getWatchStatus(anime.id) ==
                                      st.key
                                  ? const Color(0xFF910029)
                                  : Colors.white10,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              AppLocalizations.t(st.labelKey),
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.share_outlined,
                    color: Colors.white,
                  ),
                  title: Text(
                    AppLocalizations.t('action_share'),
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
                    AppLocalizations.t('action_watch_episode'),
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
                    isDownloaded
                        ? AppLocalizations.t('action_delete_download')
                        : AppLocalizations.t('action_download_episode'),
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
                    AppLocalizations.t('action_share'),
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
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: _shareCopied
                            ? const Icon(
                                Icons.check_rounded,
                                key: ValueKey('share_ok'),
                                color: Color(0xFF22C55E),
                                size: 20,
                              )
                            : const Icon(
                                Icons.share_outlined,
                                key: ValueKey('share_idle'),
                                color: Colors.white,
                                size: 20,
                              ),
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

              // 2. Жоғарғы Hero-бөлім (Орталанған) + Кіріктірілген Плеер (100% ені) + Қойындылар (Tabs)
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildMobileCenteredHeroSection(context, anime),
                    KeyedSubtree(
                      key: _inlinePlayerSectionKey,
                      child: _isInlinePlayerOpen
                          ? Padding(
                              padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
                              child: _buildInlinePlayerWidget(
                                anime,
                                isFullscreen: _isPlayerFullscreen,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(height: 18),
                    _buildMobileTabsBar(context),
                    if (_mobileTabIndex == 0 &&
                        (!anime.isMovie || _franchiseItems.length > 1)) ...[
                      const SizedBox(height: 14),
                      _buildMobileSeasonAndSortRow(context),
                      if (!anime.isMovie &&
                          anime.status?.toUpperCase() == 'RELEASING')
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
                                    : AppLocalizations.formatDuration(120),
                                thumbnailUrl: _resolvedBackdropUrl,
                              ),
                      ),
                    ),
                  )
                else if (_isLoadingEpisodes)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                      child: EpisodesPanelSkeleton(compact: true),
                    ),
                  )
                else if (orderedEpisodes.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 110),
                      child: MascotEmptyState(
                        assetPath: 'assets/images/empty_error.webp',
                        fallbackIcon: Icons.wifi_off_rounded,
                        title: AppLocalizations.t('error_load_data'),
                        actionLabel: AppLocalizations.t('retry'),
                        onAction: _initScreenData,
                      ),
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
                    memCacheWidth: 780,
                    fadeInDuration: const Duration(milliseconds: 200),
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
                          filterQuality: FilterQuality.high,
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
    final String? intlSub = anime.internationalSubtitle();
    final String rawDesc = anime.displayDescription().trim();
    final String synopsisText = rawDesc.isNotEmpty ? rawDesc : displayTitle;
    final List<String> genreLabels = anime.genres
        .take(3)
        .map((g) => AppLocalizations.displayGenre(g))
        .where((g) => g.isNotEmpty)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (intlSub != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 2),
            child: Text(
              intlSub,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.lato(
                color: Colors.white54,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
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
                AppLocalizations.t('dub_sub_full'),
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

        const SizedBox(height: 12),

        if (anime.nextAiring != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _NextAiringCountdownPill(nextAiring: anime.nextAiring!),
          ),
          const SizedBox(height: 14),
        ] else
          const SizedBox(height: 4),

        // 3. Екі шағын әрекет батырмасы қатар (ортада): + Тізіміме (Сақтау) және Бөлісу
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 8,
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
                            isSaved
                                ? AppLocalizations.t('in_my_list')
                                : AppLocalizations.t('add_to_my_list_plus'),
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
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: _shareCopied
                            ? const Icon(
                                Icons.check_rounded,
                                key: ValueKey('share_btn_ok'),
                                color: Color(0xFF22C55E),
                                size: 16,
                              )
                            : const Icon(
                                Icons.share_outlined,
                                key: ValueKey('share_btn_idle'),
                                color: Colors.white,
                                size: 16,
                              ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _shareCopied
                            ? AppLocalizations.t('copied_short')
                            : AppLocalizations.t('action_share'),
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
                      _isSynopsisExpanded
                          ? AppLocalizations.t('collapse_label')
                          : AppLocalizations.t('see_all'),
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
          _buildMobileTabItem(
            index: 0,
            label: AppLocalizations.t('episodes_label'),
          ),
          const SizedBox(width: 24),
          _buildMobileTabItem(
            index: 1,
            label: AppLocalizations.t('tab_similar'),
          ),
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
                        AppLocalizations.tp('season_episodes_label', {
                          'season': '$_selectedSeason',
                          'eps': AppLocalizations.formatEpisodes(
                            _episodes.length,
                          ),
                        }),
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
                    ? const Color(0xFF910029).withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.zero,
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
                  // Сол жақта 16:9 өлшемді TMDB HD кадры (қатаң 0px / BorderRadius.zero)
                  ClipRect(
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
                              fadeInDuration: const Duration(milliseconds: 200),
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
                            Flexible(
                              child: Text(
                                AppLocalizations.t('dub_sub_full'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.lato(
                                  color: const Color(0xFF8E8E93),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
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

                  // Қолмен «қаралды (✓)» белгісін қою / алу батырмасы
                  IconButton(
                    tooltip: AppLocalizations.t('episode_watched'),
                    splashRadius: 18,
                    onPressed: () {
                      watchHistoryState.toggleEpisodeWatched(
                        animeId: anime.id,
                        episodeNumber: episode.number,
                        title: anime.displayTitle(),
                        posterUrl: anime.posterUrl,
                        anime: anime,
                      );
                    },
                    icon: Icon(
                      isWatched
                          ? Icons.check_circle_rounded
                          : Icons.check_circle_outline_rounded,
                      color: isWatched
                          ? const Color(0xFF22C55E)
                          : const Color(0xFF8E8E93),
                      size: 20,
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
                    tooltip: AppLocalizations.t('menu_tooltip'),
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
          padding: EdgeInsets.symmetric(vertical: 16),
          child: PosterGridSkeleton(
            isDesktop: false,
            shrinkWrap: true,
            itemCount: 4,
          ),
        ),
      );
    }
    if (_similarAnimes.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 120),
          child: Center(
            child: Text(
              AppLocalizations.t('similar_anime_empty'),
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
          mainAxisSpacing: 20,
          crossAxisSpacing: 14,
          childAspectRatio: 0.54,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final item = _similarAnimes[index];
            return PopularCard(
              key: ValueKey<String>('mob_sim_${item.id}'),
              anime: item,
              width: double.infinity,
              posterBorderRadius: 10.0,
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
              onNotice: _showNotice,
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
                              ? AppLocalizations.tp(
                                  'btn_continue_ep_short',
                                  {'num': '$targetEpisode'},
                                )
                              : (anime.isMovie
                                  ? AppLocalizations.t('btn_watch_movie')
                                  : AppLocalizations.tp(
                                      'btn_watch_ep_short',
                                      {'num': '$targetEpisode'},
                                    ));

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
                            child: AnimatedBookmarkIcon(
                              isSaved: isSaved,
                              size: 23,
                              savedColor: const Color(0xFF910029),
                              unsavedColor: Colors.white,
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
  // ҮЛКЕН ЭКРАНДАР (ПК / НОУТБУК / ПЛАНШЕТ, shortestSide >= 600):
  // ENJOVIE СТИЛІНДЕГІ КИНЕМАТОГРАФИЯЛЫҚ 4K HERO + МӨЛДІР NAVBAR + 3 СЕРИЯ КАРТОЧКАСЫ
  // ═══════════════════════════════════════════════════════════════════════════

  /// 1. Толық экранды Enjovie Hero-бөлім:
  /// Тұрақты биіктікпен қыспай, `ConstrainedBox(minHeight: screenHeight)` арқылы салынады,
  /// сондықтан қысқа экран биіктігінде де `TMDB Rating`, `▶ Көру` және `+ Тізімге` батырмалары ешқашан қиылмайды.
  Widget _buildEnjovieHeroSection(
    BuildContext context, {
    required double screenWidth,
    required double screenHeight,
  }) {
    final anime = _currentAnime;
    final String backdropUrl = _resolvedBackdropUrl;
    final String logoUrl = _resolvedLogoUrl;
    final double ratingVal = _resolvedRating;
    final List<AnimeEpisodeStill> stills = _resolvedEpisodeStills;
    final double topSafe = MediaQuery.of(context).padding.top;
    final double hPad = math.max(36.0, screenWidth * 0.055);
    final double rightCardsWidth = screenWidth >= 1200 ? 236.0 : 210.0;

    final String seasonText = _cleanActiveSeasonLabel;
    final String synopsisText = _resolvedSynopsis;

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: double.infinity,
        minHeight: screenHeight,
      ),
      child: Stack(
        children: [
          // 1. Толық биіктіктегі TMDB 4K backdropUrl (маусым ауысқанда 300ms fade анимациясымен)
          Positioned.fill(
            child: AnimatedSwitcher(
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
                      memCacheWidth: 1280,
                      fadeInDuration: const Duration(milliseconds: 200),
                      filterQuality: FilterQuality.medium,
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
          ),

          // 2. Сол жақтан оңға қарай жұмсақ қара градиент (#000000 -> transparent)
          const Positioned.fill(
            child: IgnorePointer(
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
          ),

          // 3. Жоғары (Navbar үшін) және төменнен жоғары қарай жұмсақ қара градиент
          const Positioned.fill(
            child: IgnorePointer(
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
          ),

          // 4. Негізгі Hero контенті (ConstrainedBox(minHeight: screenHeight) — қысқа экранда да қиылмайды!)
          ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: double.infinity,
              minHeight: screenHeight,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: Responsive.contentMaxWidth,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    topSafe + 92,
                    hPad,
                    48,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Сол жақ контент блогы (~46% ені)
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
                      const Spacer(flex: 20),

                      // Оң жақта таңдалған маусымның БАРЛЫҚ сериялары (1..N, тігінен сырғытылатын 0px баған)
                      Builder(
                        builder: (context) {
                          final Map<int, AnimeEpisodeStill> stillByEp = {
                            for (final s in stills) s.episodeNumber: s,
                          };
                          final List<AnimeEpisodeStill> allSeasonStills =
                              _episodes.isNotEmpty
                                  ? _episodes.map((ep) {
                                      final matched = stillByEp[ep.number];
                                      final String thumb = (matched != null &&
                                              matched.stillUrl.trim().isNotEmpty)
                                          ? matched.stillUrl.trim()
                                          : ep.thumbnailUrl.trim();
                                      return AnimeEpisodeStill(
                                        episodeNumber: ep.number,
                                        title: ep.title,
                                        stillUrl: thumb,
                                      );
                                    }).toList()
                                  : stills;

                          if (allSeasonStills.isEmpty) {
                            return const SizedBox.shrink();
                          }

                          final double columnMaxH =
                              (screenHeight - topSafe - 148).clamp(320.0, 560.0);

                          return SizedBox(
                            width: rightCardsWidth,
                            height: columnMaxH,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(
                                    AppLocalizations.tp(
                                      'detail_episodes_column_title',
                                      {'count': '${allSeasonStills.length}'},
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.montserrat(
                                      color: Colors.white.withValues(alpha: 0.90),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: ListView.separated(
                                    key: ValueKey<String>(
                                      'hero_ep_list_${anime.id}_$_selectedSeason',
                                    ),
                                    physics: const BouncingScrollPhysics(),
                                    itemCount: allSeasonStills.length,
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(height: 12),
                                    itemBuilder: (context, index) {
                                      final item = allSeasonStills[index];
                                      final bool isCurrentEp =
                                          _isInlinePlayerOpen &&
                                              _inlinePlayerEpisode ==
                                                  item.episodeNumber;
                                      return _EnjovieHeroStillCard(
                                        still: item,
                                        isSelected: isCurrentEp,
                                        onTap: () => _startInlinePlayback(
                                          episodeNumber: item.episodeNumber,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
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
                if (_franchiseItems.length > 1 || _seasons.length > 1) ...[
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
              filterQuality: FilterQuality.high,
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

        if (anime.internationalSubtitle() != null) ...[
          const SizedBox(height: 6),
          Text(
            anime.internationalSubtitle()!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.lato(
              color: Colors.white54,
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.2,
            ),
          ),
        ],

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

        // Рейтинг блогы + келесі серия кері санақ капсуласы (онгоинг болса)
        Wrap(
          spacing: 20,
          runSpacing: 14,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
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
                          AppLocalizations.t('rating_label'),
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
            if (anime.nextAiring != null)
              _NextAiringCountdownPill(nextAiring: anime.nextAiring!),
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
                final String watchLabel = history != null
                    ? AppLocalizations.t('btn_continue')
                    : AppLocalizations.t('btn_watch');

                return PremiumBounceButton(
                  onTap: () => _startInlinePlayback(
                    episodeNumber: targetEpisode,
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
                          isSaved
                              ? AppLocalizations.t('in_list')
                              : AppLocalizations.t('add_to_list_short'),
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

  /// 5. Төменгі бөлік (Басты беттегідей 0px тік бұрышты 2 сырғымалы қатар):
  ///    1) «Жалғасы және байланысты бөлімдер» (SEQUEL, PREQUEL, SIDE_STORY, MOVIE)
  ///    2) «Осы жанрдағы ұқсас анимелер»
  Widget _buildDesktopDiscoveryRows(
    BuildContext context, {
    required AnimeModel anime,
    required double horizontalPadding,
  }) {
    final String currentId = anime.id.trim();
    final List<FranchiseItem> relatedFranchise = _franchiseItems
        .where((f) => '${f.anilistId}' != currentId)
        .toList();

    final List<AnimeModel> sequelCards = <AnimeModel>[];
    final Map<String, String> sequelSubtitles = <String, String>{};
    for (final f in relatedFranchise) {
      final model = f.toAnimeModel(fallbackGenres: anime.genres);
      sequelCards.add(model);
      final String relLabel;
      if (f.isMovie) {
        relLabel = f.year.isNotEmpty
            ? '${AppLocalizations.t('relation_movie')} • ${f.year}'
            : AppLocalizations.t('relation_movie');
      } else if (f.isSideStory) {
        relLabel = AppLocalizations.t('relation_side_story');
      } else if (f.seasonNumber > _selectedSeason) {
        relLabel =
            '${AppLocalizations.t('relation_sequel')} • ${AppLocalizations.formatEpisodes(f.episodesCount)}';
      } else if (f.seasonNumber > 0 && f.seasonNumber < _selectedSeason) {
        relLabel =
            '${AppLocalizations.t('relation_prequel')} • ${AppLocalizations.formatEpisodes(f.episodesCount)}';
      } else {
        relLabel = f.label.isNotEmpty
            ? f.label
            : AppLocalizations.formatEpisodes(f.episodesCount);
      }
      sequelSubtitles[model.id] = relLabel;
    }

    void openAnimeItem(AnimeModel item) {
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
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: Responsive.contentMaxWidth,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1-қатар: Жалғасы және байланысты бөлімдер (болмаса жасырылады)
              if (sequelCards.isNotEmpty) ...[
                _DetailHorizontalPosterRow(
                  title: AppLocalizations.t('sequels_title'),
                  items: sequelCards,
                  subtitlesById: sequelSubtitles,
                  onItemTap: openAnimeItem,
                  onNotice: _showNotice,
                ),
                const SizedBox(height: 36),
              ],

              // 2-қатар: Осы жанрдағы ұқсас анимелер
              if (_isLoadingSimilar && _similarAnimes.isEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.t('similar_anime_title'),
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: PosterGridSkeleton(
                        isDesktop: true,
                        shrinkWrap: true,
                        itemCount: 5,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                )
              else if (_similarAnimes.isNotEmpty)
                _DetailHorizontalPosterRow(
                  title: AppLocalizations.t('similar_anime_title'),
                  items: _similarAnimes,
                  onItemTap: openAnimeItem,
                  onNotice: _showNotice,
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
                          memCacheWidth: 420,
                          fadeInDuration: const Duration(milliseconds: 200),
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
                          color: const Color(0xFF121218),
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                episode.number.toString().padLeft(2, '0'),
                                style: GoogleFonts.montserrat(
                                  color: Colors.white.withValues(alpha: 0.22),
                                  fontSize: 34,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                AppLocalizations.tp('episode_number', {'num': '${episode.number}'}),
                                style: GoogleFonts.lato(
                                  color: Colors.white.withValues(alpha: 0.45),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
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
                            AppLocalizations.tp('episode_badge_upper', {'num': '${episode.number}'}),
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
                                    AppLocalizations.t('dub_sub_full'),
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

/// Оң жақтағы 16:9 Enjovie серия карточкасы:
/// - TMDB stillUrl кадры, BorderRadius.circular(12), жұқа көлеңке
/// - Дәл ортасында жартылай мөлдір дөңгелек Play (▶) иконкасы
/// - Hover кезінде scale: 1.04 және #910029 жиекпен жанады
class _EnjovieHeroStillCard extends StatefulWidget {
  const _EnjovieHeroStillCard({
    required this.still,
    required this.onTap,
    this.isSelected = false,
  });

  final AnimeEpisodeStill still;
  final VoidCallback onTap;
  final bool isSelected;

  @override
  State<_EnjovieHeroStillCard> createState() => _EnjovieHeroStillCardState();
}

class _EnjovieHeroStillCardState extends State<_EnjovieHeroStillCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final still = widget.still;
    final bool highlight = _isHovered || widget.isSelected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedScale(
        scale: _isHovered ? 1.03 : 1.0,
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
                borderRadius: BorderRadius.zero,
                border: Border.all(
                  color: highlight
                      ? const Color(0xFF910029)
                      : Colors.white.withValues(alpha: 0.20),
                  width: highlight ? 2.0 : 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: highlight
                        ? const Color(0xFF910029).withValues(alpha: 0.42)
                        : Colors.black.withValues(alpha: 0.55),
                    blurRadius: highlight ? 18 : 12,
                    offset: const Offset(0, 5),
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
                      memCacheWidth: 420,
                      fadeInDuration: const Duration(milliseconds: 200),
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
                        AppLocalizations.tp('episode_number', {'num': '${still.episodeNumber}'}),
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

/// Басты беттегідей 0px тік бұрышты портреттік постерлерден тұратын
/// көлденең сырғымалы қатар (сол/оң батырмаларымен).
class _DetailHorizontalPosterRow extends StatefulWidget {
  const _DetailHorizontalPosterRow({
    required this.title,
    required this.items,
    required this.onItemTap,
    required this.onNotice,
    this.subtitlesById = const {},
  });

  final String title;
  final List<AnimeModel> items;
  final ValueChanged<AnimeModel> onItemTap;
  final ValueChanged<String> onNotice;
  final Map<String, String> subtitlesById;

  @override
  State<_DetailHorizontalPosterRow> createState() =>
      _DetailHorizontalPosterRowState();
}

class _DetailHorizontalPosterRowState
    extends State<_DetailHorizontalPosterRow> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            const SizedBox(width: 12),
            _buildArrowBtn(
              icon: Icons.chevron_left_rounded,
              onTap: () => _scrollBy(-620),
            ),
            const SizedBox(width: 8),
            _buildArrowBtn(
              icon: Icons.chevron_right_rounded,
              onTap: () => _scrollBy(620),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 342,
          child: ListView.separated(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: widget.items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 16),
            itemBuilder: (context, index) {
              final item = widget.items[index];
              return PopularCard(
                anime: item,
                width: 185,
                posterBorderRadius: 10.0,
                subtitleOverride: widget.subtitlesById[item.id],
                onTap: () => widget.onItemTap(item),
                onWatchNow: () => widget.onItemTap(item),
                onNotice: widget.onNotice,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildArrowBtn({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: const Color(0xFF141418),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        alignment: Alignment.center,
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }
}

/// Келесі серияның шығу уақытын әр минут сайын тірі жаңартып көрсететін ықшам капсула.
/// Бүкіл деталь бетін қайта салмай, тек өз ішінде ғана жаңарады.
class _NextAiringCountdownPill extends StatefulWidget {
  const _NextAiringCountdownPill({required this.nextAiring});

  final NextAiringInfo nextAiring;

  @override
  State<_NextAiringCountdownPill> createState() =>
      _NextAiringCountdownPillState();
}

class _NextAiringCountdownPillState extends State<_NextAiringCountdownPill> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatCountdown() {
    final Duration diff = widget.nextAiring.remaining;
    final int ep = widget.nextAiring.episode;
    if (diff.inSeconds <= 60) {
      return AppLocalizations.tp('next_ep_soon', {'ep': '$ep'});
    }
    final int days = diff.inDays;
    final int hours = diff.inHours % 24;
    final int minutes = diff.inMinutes % 60;
    final List<String> parts = [];
    if (days > 0) parts.add('$days ${AppLocalizations.t('unit_day_short')}');
    if (hours > 0 || days > 0) {
      parts.add('$hours ${AppLocalizations.t('unit_hour_short')}');
    }
    parts.add('$minutes ${AppLocalizations.t('unit_min')}');
    return AppLocalizations.tp('next_ep_in', {
      'ep': '$ep',
      'time': parts.join(' '),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF910029).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: const Color(0xFF910029),
          width: 1.25,
        ),
      ),
      child: Text(
        _formatCountdown(),
        style: GoogleFonts.montserrat(
          color: Colors.white,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.15,
        ),
      ),
    );
  }
}
