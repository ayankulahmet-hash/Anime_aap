import 'dart:async';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../data/watch_history_state.dart';
import '../utils/platform_layout.dart';
import '../widgets/category_overlay.dart';
import '../widgets/continue_watching_card.dart';
import '../widgets/mascot_empty_state.dart';
import '../widgets/popular_card.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/section_header.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_detail_screen.dart';
import 'anime_player_screen.dart';
import 'genre_detail_screen.dart';
import 'main_shell.dart';
import 'notifications_screen.dart';

/// Басты бет (Home Screen)
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.onProfileTap,
    this.onNotificationsTap,
    this.onDownloadsTap,
    this.initialTopAnimeFuture,
    this.onScrolledChanged,
  });

  final VoidCallback? onProfileTap;
  final VoidCallback? onNotificationsTap;
  final VoidCallback? onDownloadsTap;
  final Future<List<AnimeModel>>? initialTopAnimeFuture;
  final ValueChanged<bool>? onScrolledChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<AnimeModel>> _topAnimeFuture;
  late Future<List<AnimeModel>> _moviesFuture;

  // 1. Авто-скролл Hero Banner үшін PageController және Timer (10 секундтық интервал, 800ms Cross-Fade)
  static const int _kInitialHeroPage = 6000;
  late final PageController _heroPageController =
      PageController(initialPage: _kInitialHeroPage);
  final ScrollController _homeScrollController = ScrollController();
  bool _isHomeScrolled = false;
  Timer? _heroTimer;
  int _currentPage = _kInitialHeroPage;
  int _currentHeroPage = 0;
  int _lastHeroCount = 0;

  // 2. Бір GraphQL сұранысымен алынатын жанр қатарлары мен промо-баннерлер
  HomeFeedData? _homeFeedData;
  bool _isHomeFeedLoading = true;

  // 2.5. Мобильді нұсқадағы «Жаңа сериялар» (Новый) қатары
  List<NewReleaseItem> _mobileNewReleases = const [];

  // 3. TMDB + Fanart.tv 4K фондар мен мөлдір PNG логотиптер кэші
  final Map<String, AnimeArtworkData> _heroArtworks = {};
  final Set<String> _failedHeroLogos = {};

  void _ensureHeroArtworkLoaded(List<AnimeModel> heroList) {
    for (final anime in heroList) {
      final id = anime.id.trim();
      if (id.isEmpty || _heroArtworks.containsKey(id)) continue;
      final effectiveTitle = anime.title.trim().isNotEmpty
          ? anime.title.trim()
          : (anime.englishTitle.trim().isNotEmpty
              ? anime.englishTitle.trim()
              : anime.romajiTitle.trim());
      final cached = ApiService.getCachedArtwork(id, title: effectiveTitle);
      if (cached != null &&
          cached.hasStrictTmdbPosterAndBackdrop &&
          cached.logoUrl.isNotEmpty) {
        _heroArtworks[id] = cached;
        continue;
      }
      unawaited(
        ApiService.fetchAnimeArtwork(
          animeId: id,
          title: effectiveTitle,
          englishTitle: anime.englishTitle,
          romajiTitle: anime.romajiTitle,
          russianTitle: anime.titleRu,
        ).then((art) {
          if (mounted && art != null && art.hasStrictTmdbPosterAndBackdrop) {
            setState(() {
              _heroArtworks[id] = art;
            });
          }
        }),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _homeScrollController.addListener(_onHomeScroll);
    _loadAllData();
  }

  void _onHomeScroll() {
    if (!_homeScrollController.hasClients) return;
    final bool scrolled = _homeScrollController.offset > 36;
    if (scrolled != _isHomeScrolled) {
      _isHomeScrolled = scrolled;
      widget.onScrolledChanged?.call(scrolled);
    }
  }

  void _loadAllData({bool forceRefresh = false}) {
    final initialFuture = widget.initialTopAnimeFuture;
    if (initialFuture != null) {
      _topAnimeFuture = initialFuture;
      _moviesFuture = initialFuture;
      _isHomeFeedLoading = false;
      return;
    }
    if (forceRefresh) {
      AnimeRepository.clearHomeCache();
    }
    _topAnimeFuture = AnimeRepository.fetchTopAnime();
    _moviesFuture = AnimeRepository.fetchAnimeMovies();
    _loadHomeFeed(forceRefresh: forceRefresh);
    unawaited(_loadMobileNewReleases(forceRefresh: forceRefresh));
  }

  Future<void> _loadMobileNewReleases({bool forceRefresh = false}) async {
    try {
      final list =
          await ApiService.fetchNewReleases(forceRefresh: forceRefresh);
      if (!mounted) return;
      if (list.isNotEmpty) {
        setState(() {
          _mobileNewReleases = list.take(16).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _loadHomeFeed({bool forceRefresh = false}) async {
    setState(() {
      _isHomeFeedLoading = true;
    });
    try {
      final data = await AnimeRepository.fetchHomeFeed(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _homeFeedData = data;
        _isHomeFeedLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isHomeFeedLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _heroTimer?.cancel();
    _homeScrollController.removeListener(_onHomeScroll);
    _homeScrollController.dispose();
    _heroPageController.dispose();
    super.dispose();
  }

  @override
  void reassemble() {
    super.reassemble();
    _loadAllData();
  }

  /// Hero карусельді әр 10 секунд сайын автоматты түрде ауыстыру (auto-scroll: 10 сек)
  void _startHeroTimer(int count) {
    if (count <= 1) return;
    _heroTimer?.cancel();
    _heroTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      if (_heroPageController.hasClients &&
          _heroPageController.positions.length == 1) {
        final int currentPage =
            _heroPageController.page?.round() ?? _currentPage;
        _heroPageController.animateToPage(
          currentPage + 1,
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeInOut,
        );
      } else {
        setState(() {
          _currentHeroPage = (_currentHeroPage + 1) % count;
        });
      }
    });
  }

  /// Беттегі барлық сұраныстарды (Hero, Қазір танымал, Новый, Фильмдер, Үздік рейтинг) бір уақытта қайта жүктеу
  Future<void> _retryAll() async {
    setState(() {
      _loadAllData(forceRefresh: true);
    });
    await Future.wait([
      _topAnimeFuture.catchError((_) => <AnimeModel>[]),
      _moviesFuture.catchError((_) => <AnimeModel>[]),
      AnimeRepository.fetchHomeFeed(forceRefresh: true)
          .then((_) {})
          .catchError((_) {}),
      _loadMobileNewReleases(forceRefresh: true),
    ]);
  }

  void _openGenreDetail(String genreKey, String kazakhTitle) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GenreDetailScreen(
          genre: genreKey,
          title: AppLocalizations.displayGenre(genreKey),
        ),
      ),
    );
  }

  void _openAnimeDetail(AnimeModel anime) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimeDetailScreen(
          anime: anime,
          id: anime.id,
          title: anime.displayTitle(),
          posterUrl: anime.posterUrl,
          subtitleInfo:
              '${anime.year} • ${anime.genre} • ${AppLocalizations.formatEpisodes(anime.computedEpisodes)}',
          rating: anime.rating,
        ),
      ),
    );
  }

  void _openPlayer(
    AnimeModel anime, {
    int? episode,
    int? initialPosition,
  }) {
    final existing = watchHistoryState.getProgress(anime.id);
    final int targetEpisode = episode ?? existing?.episodeNumber ?? 1;
    final int targetPosition = initialPosition ??
        ((episode == null || episode == existing?.episodeNumber)
            ? (existing?.positionSeconds ?? 0)
            : 0);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimePlayerScreen(
          anime: anime,
          animeTitle: anime.displayTitle(),
          originalTitle: anime.originalTitle,
          russianTitle: anime.targetRussianTitle,
          episodeNumber: targetEpisode,
          initialPosition: targetPosition,
          episodeTitle: AppLocalizations.tp(
            'episode_item_title',
            {'num': '$targetEpisode'},
          ),
          thumbnailUrl: anime.bannerUrl,
        ),
      ),
    );
  }

  void _showNotice(String message) {
    final colors = AppColors.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: GoogleFonts.lato(color: colors.primaryText),
          ),
          backgroundColor: colors.card,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1400),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([themeController, localeNotifier]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = AppColors.of(context);
        final bool isMobile = PlatformLayout.isMobileLayout(context);

        return Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          body: RefreshIndicator(
            color: AppColors.accent,
            backgroundColor: theme.cardColor,
            onRefresh: _retryAll,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: FutureBuilder<List<AnimeModel>>(
                future: _topAnimeFuture,
                builder: (context, snapshot) {
                  final bool isWaiting =
                      snapshot.connectionState == ConnectionState.waiting;
                  final List<AnimeModel> animeList = snapshot.data ?? [];
                  final bool hasPrimaryError =
                      !isWaiting && (snapshot.hasError || animeList.isEmpty);

                  if (isWaiting) {
                    return CustomScrollView(
                      controller: _homeScrollController,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      slivers: const [
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: AppLoadingState(),
                        ),
                      ],
                    );
                  }

                  // Сервермен байланыс болмаған немесе негізгі деректер бос болған кезде:
                  // Бүкіл экран ортасында ТЕК БІР ҒАНА MascotEmptyState (қабаттасқан екінші қате блогы болмайды!)
                  if (hasPrimaryError) {
                    final AppErrorType errorType = snapshot.hasError
                        ? mapExceptionToErrorType(snapshot.error)
                        : AppErrorType.network;
                    return CustomScrollView(
                      controller: _homeScrollController,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      slivers: [
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: EdgeInsets.only(
                              top: isMobile ? 40 : 72,
                              bottom: isMobile ? 104 : 32,
                            ),
                            child: _buildErrorState(
                              colors,
                              getLocalizedErrorMessage(errorType),
                            ),
                          ),
                        ),
                      ],
                    );
                  }

                  final HomeFeedData? feed = _homeFeedData;
                  // 1. Hero (5 таңдаулы хит — 4K обой + PNG логотип)
                  final List<AnimeModel> heroList =
                      (feed != null && feed.hero.isNotEmpty)
                          ? feed.hero
                          : animeList.take(5).toList();

                  if (_lastHeroCount != heroList.length) {
                    _lastHeroCount = heroList.length;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _startHeroTimer(heroList.length);
                    });
                  }

                  // 2. "Қазір танымал" лентасы (15–17 бірегей франшиза, қайталанусыз)
                  final List<AnimeModel> popularList =
                      (feed != null && feed.popular.isNotEmpty)
                          ? feed.popular
                          : animeList.skip(heroList.length).take(16).toList();

                  // 3. "Жоғары рейтингті туындылар" лентасы (15–17 бірегей франшиза)
                  final List<AnimeModel> topRatedList =
                      (feed != null && feed.topRated.isNotEmpty)
                          ? feed.topRated
                          : animeList
                              .skip(heroList.length + popularList.length)
                              .toList();

                  final double hPad = Responsive.horizontalPagePadding(context);
                  final double sectionHeight =
                      Responsive.horizontalSectionHeight(context);
                  final double continueHeight = isMobile ? 226.0 : 176.0;

                  // Көруді жалғастыру виджеті (мобильді мен десктопқа ортақ, бірақ орналасу орны бөлек)
                  Widget buildContinueWatchingSection({
                    double topSpacing = 28,
                    double bottomSpacing = 0,
                  }) {
                    return ListenableBuilder(
                      listenable: watchHistoryState,
                      builder: (context, _) {
                        final List<WatchProgressItem> historyItems =
                            watchHistoryState.items;
                        if (historyItems.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        final double cardWidth =
                            Responsive.continueWatchingWidth(context);
                        return Padding(
                          padding: EdgeInsets.only(
                            top: topSpacing,
                            bottom: bottomSpacing,
                          ),
                          child: _HorizontalCarouselSection(
                            title: context.tr('title_continue_watching'),
                            subtitle: context.tr('all'),
                            height: continueHeight,
                            horizontalPadding: hPad,
                            itemCount: historyItems.length,
                            onMobileSeeAll: () => _showNotice(
                              AppLocalizations.tp(
                                'opening_section_toast',
                                {
                                  'title':
                                      context.tr('title_continue_watching'),
                                },
                              ),
                            ),
                            itemBuilder: (context, index) {
                              final item = historyItems[index];
                              return Padding(
                                padding: EdgeInsets.only(
                                  right:
                                      index == historyItems.length - 1 ? 0 : 16,
                                ),
                                child: ContinueWatchingCard(
                                  item: item,
                                  width: cardWidth,
                                  height: isMobile ? null : continueHeight,
                                  onTap: () => _openPlayer(
                                    item.resolveAnimeModel(),
                                    episode: item.episodeNumber,
                                    initialPosition: item.positionSeconds,
                                  ),
                                  onRemove: () => watchHistoryState
                                      .removeFromHistory(item.animeId),
                                ),
                              );
                            },
                          ),
                        ).animateEntrance();
                      },
                    );
                  }

                  // Басты беттегі нақты жанр қатарларын (_homeFeedData.rows ішінен) бөліп алу
                  HomeGenreRow? findGenreRow(String key) {
                    final rows = _homeFeedData?.rows;
                    if (rows == null) return null;
                    final target = key.toLowerCase();
                    for (final row in rows) {
                      if (row.genreKey.toLowerCase() == target &&
                          row.items.isNotEmpty) {
                        return row;
                      }
                    }
                    return null;
                  }

                  final HomeGenreRow? romanceRow = findGenreRow('romance');
                  final HomeGenreRow? adventureRow = findGenreRow('adventure');
                  final HomeGenreRow? fantasyRow = findGenreRow('fantasy');
                  final HomeGenreRow? actionRow = findGenreRow('action');

                  // 1-ші және 2-ші «Дәу баннер» (Spotlight Promo #1 & #2) таңдау:
                  // Бір-бірін және Hero-баннердің бірінші слайдын ЕШҚАШАН қайталамайды.
                  final String firstHeroId =
                      heroList.isNotEmpty ? heroList.first.id.trim() : '';
                  final List<AnimeModel> spotlightPool = [
                    ...?_homeFeedData?.spotlights,
                    ...popularList,
                    ...topRatedList,
                    ...heroList.skip(1),
                  ];
                  final List<AnimeModel> pickedSpotlights = [];
                  final Set<String> usedSpotlightIds = {
                    if (firstHeroId.isNotEmpty) firstHeroId,
                  };
                  for (final candidate in spotlightPool) {
                    final cid = candidate.id.trim();
                    if (cid.isEmpty || usedSpotlightIds.contains(cid)) continue;
                    usedSpotlightIds.add(cid);
                    pickedSpotlights.add(candidate);
                    if (pickedSpotlights.length >= 2) break;
                  }
                  final AnimeModel? spotlight1 =
                      pickedSpotlights.isNotEmpty ? pickedSpotlights[0] : null;
                  final AnimeModel? spotlight2 =
                      pickedSpotlights.length > 1 ? pickedSpotlights[1] : null;

                  // Мобильді + ПК ортақ нақты реттілік:
                  // 1) Жоғарғы Hero-баннер
                  // 2) Танымал анимелер
                  // 3) Аниме фильмдер
                  // 4) Көруді жалғастыру (тарих бар болса)
                  // 5) Романтика
                  // 6) Жаңа сериялар
                  // 7) [1-ДӘУ БАННЕР — Spotlight Promo #1] («Шытырман оқиға» алдында!)
                  // 8) Шытырман оқиға
                  // 9) Фэнтези
                  // 10) [2-ДӘУ БАННЕР — Spotlight Promo #2]
                  // 11) Экшн -> Үздік рейтинг (қалған жанрлар төменде, ең соңында дәу баннер болмайды)
                  final Widget homeContent = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. ЖОҒАРҒЫ HERO-БАННЕР (+ Үлкен экранда 2. Танымал анимелер төменгі 35–40% аймағында)
                      if (isMobile) ...[
                        _buildHeroCarousel(heroList, colors),
                        const SizedBox(height: 20),

                        // 2. Танымал анимелер (Мобильді 1-сырғымалы қатар)
                        if (popularList.isNotEmpty) ...[
                          _HorizontalCarouselSection(
                            title: context.tr('title_popular_anime'),
                            subtitle: context.tr('all'),
                            height: sectionHeight,
                            horizontalPadding: hPad,
                            itemCount: popularList.length,
                            onMobileSeeAll: () => MainShell.switchToTab(2),
                            itemBuilder: (context, index) {
                              final anime = popularList[index];
                              return Padding(
                                padding: EdgeInsets.only(
                                  right: index == popularList.length - 1
                                      ? 0
                                      : 14,
                                ),
                                child: _buildPopularPosterCard(
                                  anime: anime,
                                  rank: index + 1,
                                  colors: colors,
                                ),
                              );
                            },
                          ).animateEntrance(
                            delay: const Duration(milliseconds: 40),
                          ),
                          const SizedBox(height: 28),
                        ],
                      ] else ...[
                        _buildDesktop4kHeroSection(
                          heroList,
                          popularList,
                          colors,
                        ),
                        const SizedBox(height: 24),
                      ],

                      // 3. Аниме фильмдер (2-сырғымалы қатар)
                      _buildMoviesSection(colors).animateEntrance(
                        delay: const Duration(milliseconds: 60),
                      ),
                      const SizedBox(height: 28),

                      // 4. Көруді жалғастыру (тек қаралған тарих бар болса ғана көрінеді)
                      buildContinueWatchingSection(
                        topSpacing: 0,
                        bottomSpacing: 28,
                      ),

                      // 5. Романтика (Көруді жалғастырудан кейінгі 1-сырғымалы қатар)
                      if (romanceRow != null) ...[
                        _buildHomeGenreRow(romanceRow, colors).animateEntrance(
                          delay: const Duration(milliseconds: 80),
                        ),
                        const SizedBox(height: 28),
                      ],

                      // 6. Жаңа сериялар (Көруді жалғастырудан кейінгі 2-сырғымалы қатар)
                      if (_mobileNewReleases.isNotEmpty) ...[
                        _HorizontalCarouselSection(
                          title: context.tr('title_new_episodes'),
                          subtitle: context.tr('all'),
                          height: sectionHeight,
                          horizontalPadding: hPad,
                          itemCount: _mobileNewReleases.length,
                          onMobileSeeAll: () => MainShell.openPopularWithPreset(
                            CategoryQuickFilter.newReleases,
                          ),
                          itemBuilder: (context, index) {
                            final rel = _mobileNewReleases[index];
                            final anime = rel.toAnimeModel();
                            return Padding(
                              padding: EdgeInsets.only(
                                right: index == _mobileNewReleases.length - 1
                                    ? 0
                                    : (isMobile ? 14 : 16),
                              ),
                              child: _buildPopularPosterCard(
                                anime: anime,
                                rank: null,
                                colors: colors,
                                subtitleOverride:
                                    AppLocalizations.formatRelativeTime(
                                  rel.airingAt,
                                ),
                              ),
                            );
                          },
                        ).animateEntrance(
                          delay: const Duration(milliseconds: 90),
                        ),
                        const SizedBox(height: 28),
                      ],

                      // 7. [1-ДӘУ БАННЕР — Spotlight Promo #1] («Шытырман оқиға» бөлімінің АЛДЫНДА!)
                      if (spotlight1 != null) ...[
                        _buildSpotlightBanner(
                          spotlight1,
                          colors,
                          key: const ValueKey<String>('home_spotlight_1'),
                        ).animateEntrance(
                          delay: const Duration(milliseconds: 100),
                        ),
                        const SizedBox(height: 28),
                      ],

                      // 8. Шытырман оқиға (келесі 1-сырғымалы қатар)
                      if (adventureRow != null) ...[
                        _buildHomeGenreRow(adventureRow, colors)
                            .animateEntrance(
                          delay: const Duration(milliseconds: 110),
                        ),
                        const SizedBox(height: 28),
                      ],

                      // 9. Фэнтези (келесі 2-сырғымалы қатар)
                      if (fantasyRow != null) ...[
                        _buildHomeGenreRow(fantasyRow, colors).animateEntrance(
                          delay: const Duration(milliseconds: 120),
                        ),
                        const SizedBox(height: 28),
                      ],

                      // 10. [2-ДӘУ БАННЕР — Spotlight Promo #2] (әр 2 сырғымалы жолдан кейін!)
                      if (spotlight2 != null) ...[
                        _buildSpotlightBanner(
                          spotlight2,
                          colors,
                          key: const ValueKey<String>('home_spotlight_2'),
                        ).animateEntrance(
                          delay: const Duration(milliseconds: 130),
                        ),
                        const SizedBox(height: 28),
                      ],

                      // 11. Экшн және Үздік рейтинг (бет соңы сырғымалы қатарлармен аяқталады)
                      if (actionRow != null) ...[
                        _buildHomeGenreRow(actionRow, colors).animateEntrance(
                          delay: const Duration(milliseconds: 140),
                        ),
                        const SizedBox(height: 28),
                      ],
                      if (topRatedList.isNotEmpty) ...[
                        _HorizontalCarouselSection(
                          title: context.tr('title_top_rated_short'),
                          subtitle: context.tr('all'),
                          height: sectionHeight,
                          horizontalPadding: hPad,
                          itemCount: topRatedList.length,
                          onMobileSeeAll: () => MainShell.switchToTab(2),
                          itemBuilder: (context, index) {
                            final anime = topRatedList[index];
                            return Padding(
                              padding: EdgeInsets.only(
                                right: index == topRatedList.length - 1
                                    ? 0
                                    : (isMobile ? 14 : 16),
                              ),
                              child: _buildPopularPosterCard(
                                anime: anime,
                                rank: null,
                                colors: colors,
                              ),
                            );
                          },
                        ).animateEntrance(
                          delay: const Duration(milliseconds: 150),
                        ),
                        const SizedBox(height: 28),
                      ],
                    ],
                  );

                  return CustomScrollView(
                    controller: _homeScrollController,
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    slivers: [
                      SliverToBoxAdapter(
                        child: SizedBox(
                          width: double.infinity,
                          child: homeContent,
                        ),
                      ),

                      // Қалған жанр қатарлары (Драма, Комедия, Ғылыми фантастика — соңында артық дәу баннерсіз!)
                      if (_isHomeFeedLoading)
                        SliverToBoxAdapter(
                          child:
                              _wrapResponsive(_buildGenreFeedShimmer(colors)),
                        )
                      else if (_homeFeedData != null)
                        Builder(
                          builder: (context) {
                            final feedData = _homeFeedData;
                            if (feedData == null) {
                              return const SliverToBoxAdapter(
                                child: SizedBox.shrink(),
                              );
                            }
                            const placedGenres = <String>{
                              'romance',
                              'adventure',
                              'fantasy',
                              'action',
                            };
                            final visibleRows = feedData.rows
                                .where((r) =>
                                    r.items.isNotEmpty &&
                                    !placedGenres
                                        .contains(r.genreKey.toLowerCase()))
                                .toList();
                            return SliverList.builder(
                              itemCount: visibleRows.length,
                              itemBuilder: (context, index) {
                                final row = visibleRows[index];
                                return _wrapResponsive(
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _buildHomeGenreRow(row, colors),
                                      const SizedBox(height: 28),
                                    ],
                                  ).animateEntrance(
                                    delay: Duration(
                                      milliseconds: (index.clamp(0, 3)) * 35,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),

                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: Responsive.isMobile(context) ? 120 : 40,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _wrapResponsive(Widget child) {
    // Үлкен экранда да сыртқы тар maxWidth шектеуінсіз 100% толық енімен көрсетіледі
    return SizedBox(
      width: double.infinity,
      child: child,
    );
  }

  Widget _buildErrorState(AppPalette colors, [String? errorText]) {
    final String rawErr = (errorText ?? '').trim();
    final String message = rawErr.isNotEmpty
        ? rawErr
        : getLocalizedErrorMessage(AppErrorType.network);
    return MascotEmptyState(
      assetPath: 'assets/images/empty_error.gif',
      fallbackIcon: Icons.wifi_off_rounded,
      title: message,
      actionLabel: AppLocalizations.t('retry'),
      onAction: _retryAll,
    );
  }

  String _inferAgeRating(AnimeModel anime) {
    final lowerGenres = anime.genres.map((g) => g.toLowerCase()).toSet();
    if (lowerGenres.contains('horror') ||
        lowerGenres.contains('psychological') ||
        lowerGenres.contains('thriller')) {
      return '18+';
    }
    if (lowerGenres.contains('action') ||
        lowerGenres.contains('drama') ||
        lowerGenres.contains('mystery') ||
        lowerGenres.contains('supernatural') ||
        lowerGenres.contains('sci-fi')) {
      return '16+';
    }
    return '12+';
  }

  /// 1B. Планшет / Ноутбук / ПК / 4K (`width >= 600`): Apple TV+ стиліндегі толық экранды 4K Hero
  /// - Толық енді 4K `backdropUrl` (`top: 0`, ~90vh / minHeight: 680px, `BoxFit.cover`)
  /// - Тек сол жақ (`Colors.black.withOpacity(0.82)` → `transparent`) және төменгі `#000000` градиент
  /// - Оң жақтағы ескі слайдер алынған — кейіпкерлер анық көрінеді
  /// - Төменгі жиекте «Қазір танымал» 1-ші қатары дәл 4K обойдың үстіне кіріктірілген
  Widget _buildDesktop4kHeroSection(
    List<AnimeModel> heroList,
    List<AnimeModel> popularList,
    AppPalette colors,
  ) {
    if (heroList.isEmpty) return const SizedBox.shrink();
    _ensureHeroArtworkLoaded(heroList);

    final int safeIndex = _currentHeroPage.clamp(0, heroList.length - 1);
    final AnimeModel currentAnime = heroList[safeIndex];
    final AnimeArtworkData? art = _heroArtworks[currentAnime.id] ??
        ApiService.getCachedArtwork(currentAnime.id);
    final String rawBg = (art != null && art.hasConfirmedTmdbBackdrop)
        ? art.backdropUrl.trim()
        : (currentAnime.coverUrl.trim().isNotEmpty
            ? currentAnime.coverUrl.trim()
            : currentAnime.posterUrl.trim());
    final String backdropUrl = ApiService.webSafeImageUrl(rawBg);
    final String logoUrl = ApiService.webSafeLogoUrl(art?.logoUrl);

    const double hPad = 48.0;
    final double screenHeight = MediaQuery.sizeOf(context).height;
    // 4K Hero-фон биіктігі (~760–820px): жоғарғы 62% таза әрі ашық,
    // ал «Қазір танымал» қатары тек ең төменгі 35–38% аймағына кіріктіріледі.
    final double backdropHeight = (screenHeight * 0.85).clamp(760.0, 820.0);
    final double heroClearZoneHeight = backdropHeight * 0.62;
    final double sectionHeight = Responsive.horizontalSectionHeight(context);

    final List<String> metaParts = [
      if (currentAnime.year.trim().isNotEmpty) currentAnime.year.trim(),
      _inferAgeRating(currentAnime),
      AppLocalizations.formatEpisodes(currentAnime.computedEpisodes),
      if (currentAnime.genres.isNotEmpty)
        currentAnime.genres
            .take(3)
            .map(AppLocalizations.displayGenre)
            .join(', '),
    ];

    return SizedBox(
      width: double.infinity,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 1. Толық енді 4K Backdrop (top: 0, биіктігі 760–820px) + градиент қабаттары
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: backdropHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 520),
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
                          memCacheWidth: 1920,
                          fadeInDuration: const Duration(milliseconds: 240),
                          filterQuality: FilterQuality.high,
                          placeholder: (_, __) =>
                              const PosterShimmerPlaceholder(),
                          errorWidget: (_, __, ___) =>
                              Container(color: const Color(0xFF0A0A0D)),
                        )
                      : Container(
                          key: const ValueKey<String>('desktop_hero_empty'),
                          color: const Color(0xFF0A0A0D),
                        ),
                ),

                // Сол жақтан қара градиент (0.82 -> transparent) — оң жақ кейіпкерлер толық анық
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: const [0.0, 0.34, 0.60, 1.0],
                        colors: [
                          Colors.black.withValues(alpha: 0.82),
                          Colors.black.withValues(alpha: 0.50),
                          Colors.black.withValues(alpha: 0.12),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),

                // Жоғарғы 62% таза ашық қалып, тек төменгі 35–40% бөлікте #000000 фонға жұмсақ сіңетін градиент
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.16, 0.56, 0.72, 0.88, 1.0],
                        colors: [
                          Colors.black.withValues(alpha: 0.42),
                          Colors.transparent,
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.58),
                          Colors.black.withValues(alpha: 0.90),
                          const Color(0xFF000000),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Сол жақ Hero контенті (жоғарғы 62% аймақта) + төменгі 35–40% аймақтан басталатын «Қазір танымал»
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Жоғарғы 62% аймақ: сол жақта Hero логотипі/атауы, мета, сипаттама, батырмалар
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: heroClearZoneHeight),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(hPad, 96, hPad, 24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Fanart.tv мөлдір PNG logoUrl немесе ірі таза ақ атау (40–48px, w800)
                          GestureDetector(
                            onTap: () => _openAnimeDetail(currentAnime),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 300),
                                child: Align(
                                  key: ValueKey<String>(
                                    '${currentAnime.id}_$logoUrl',
                                  ),
                                  alignment: Alignment.centerLeft,
                                  child: (logoUrl.isNotEmpty &&
                                          !_failedHeroLogos.contains(logoUrl))
                                      ? ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxHeight: 96,
                                            maxWidth: 420,
                                          ),
                                          child: Image.network(
                                            logoUrl,
                                            height: 88,
                                            cacheWidth: 720,
                                            fit: BoxFit.contain,
                                            alignment: Alignment.centerLeft,
                                            errorBuilder: (_, __, ___) {
                                              WidgetsBinding.instance
                                                  .addPostFrameCallback((_) {
                                                if (mounted) {
                                                  setState(() {
                                                    _failedHeroLogos
                                                        .add(logoUrl);
                                                  });
                                                }
                                              });
                                              return _buildAppleTvHeroTitle(
                                                currentAnime,
                                              );
                                            },
                                          ),
                                        )
                                      : _buildAppleTvHeroTitle(currentAnime),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Бір жолдық мета-ақпарат: Жылы | Жас шектеуі | Серия саны | Жанрлар + ★ Рейтинг
                          Wrap(
                            spacing: 12,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                metaParts.join('  |  '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.lato(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.1,
                                ),
                              ),
                              if (currentAnime.rating > 0)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.star_rounded,
                                      color: Color(0xFFF5C518),
                                      size: 16,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      currentAnime.rating.toStringAsFixed(1),
                                      style: GoogleFonts.montserrat(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // 2–3 жолдық қысқаша сипаттама (maxWidth: 520)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: Text(
                              currentAnime.synopsis.trim().isNotEmpty
                                  ? currentAnime.synopsis.trim()
                                  : currentAnime.displayTitle(),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.lato(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 14.5,
                                height: 1.5,
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),

                          // Қатар тұрған 2 батырма: #910029 ▶ Көру + әйнек-мөлдір + Тізімге
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              PremiumBounceButton(
                                onTap: () => _openPlayer(currentAnime),
                                child: Container(
                                  height: 46,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF910029),
                                    borderRadius: BorderRadius.circular(12),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF910029)
                                            .withValues(alpha: 0.45),
                                        blurRadius: 16,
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
                                        context.tr('btn_watch'),
                                        style: GoogleFonts.montserrat(
                                          color: Colors.white,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              ValueListenableBuilder<List<AnimeModel>>(
                                valueListenable: savedAnimeNotifier,
                                builder: (context, _, __) {
                                  final bool isSaved =
                                      BookmarkManager.isSaved(currentAnime.id);
                                  return PremiumBounceButton(
                                    onTap: () {
                                      BookmarkManager.toggleSave(currentAnime);
                                      _showNotice(
                                        !isSaved
                                            ? AppLocalizations.tp(
                                                'saved_added_toast',
                                                {
                                                  'title': currentAnime
                                                      .displayTitle()
                                                },
                                              )
                                            : AppLocalizations.tp(
                                                'saved_removed_toast',
                                                {
                                                  'title': currentAnime
                                                      .displayTitle()
                                                },
                                              ),
                                      );
                                    },
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: BackdropFilter(
                                        filter: ImageFilter.blur(
                                          sigmaX: 14,
                                          sigmaY: 14,
                                        ),
                                        child: Container(
                                          height: 46,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 20,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isSaved
                                                ? const Color(0xFF910029)
                                                    .withValues(alpha: 0.30)
                                                : Colors.white
                                                    .withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                              color: isSaved
                                                  ? const Color(0xFF910029)
                                                  : Colors.white
                                                      .withValues(alpha: 0.28),
                                              width: 1.1,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                isSaved
                                                    ? Icons.check_rounded
                                                    : Icons.add_rounded,
                                                color: Colors.white,
                                                size: 20,
                                              ),
                                              const SizedBox(width: 7),
                                              Text(
                                                isSaved
                                                    ? AppLocalizations.t(
                                                        'in_list')
                                                    : AppLocalizations.t(
                                                        'add_to_list_short'),
                                                style: GoogleFonts.lato(
                                                  color: Colors.white,
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w700,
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
                            ],
                          ),

                          // Жинақы слайд индикаторлары
                          if (heroList.length > 1) ...[
                            const SizedBox(height: 18),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(
                                heroList.length > 5 ? 5 : heroList.length,
                                (idx) {
                                  final bool isActive = idx == safeIndex;
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: GestureDetector(
                                        onTap: () {
                                          setState(() {
                                            _currentHeroPage = idx;
                                          });
                                        },
                                        child: AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 240),
                                          height: 3.5,
                                          width: isActive ? 28 : 12,
                                          decoration: BoxDecoration(
                                            color: isActive
                                                ? const Color(0xFF910029)
                                                : Colors.white
                                                    .withValues(alpha: 0.36),
                                            borderRadius:
                                                BorderRadius.circular(2),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // 4K обойдың төменгі 35–40% аймағына кіріктірілген 1-ші қатар («Танымал анимелер»)
              if (popularList.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _HorizontalCarouselSection(
                    title: context.tr('title_popular_anime'),
                    subtitle: context.tr('btn_more'),
                    height: sectionHeight,
                    horizontalPadding: hPad,
                    itemCount: popularList.length,
                    itemBuilder: (context, index) {
                      final anime = popularList[index];
                      return Padding(
                        padding: EdgeInsets.only(
                          right: index == popularList.length - 1 ? 0 : 16,
                        ),
                        child: _buildPopularPosterCard(
                          anime: anime,
                          rank: index + 1,
                          colors: colors,
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAppleTvHeroTitle(AnimeModel anime) {
    return Text(
      anime.displayTitle(),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.montserrat(
        color: Colors.white,
        fontSize: 44,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        height: 1.08,
      ),
    );
  }

  /// 1. ЕҢ ЖОҒАРҒЫ БАСТЫ HERO КАРУСЕЛЬ (Мобильді нұсқа — өзгеріссіз!)
  Widget _buildHeroCarousel(List<AnimeModel> heroList, AppPalette colors) {
    if (heroList.isEmpty) return const SizedBox.shrink();
    _ensureHeroArtworkLoaded(heroList);

    final bool isMobile = Responsive.isMobile(context);
    final double topPadding = MediaQuery.of(context).padding.top;
    final double bannerHeight =
        Responsive.heroBannerHeight(context, topPadding);
    final AnimeModel currentAnime =
        heroList[_currentHeroPage.clamp(0, heroList.length - 1)];

    return SizedBox(
      height: bannerHeight,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. АРТҚЫ ФОН КАРУСЕЛІ (ТЕК суреттер — 800ms Cross-Fade эффектісімен ақырын сөніп-жанады)
          PageView.builder(
            key: const PageStorageKey<String>('home_hero_page_view'),
            controller: _heroPageController,
            onPageChanged: (idx) {
              setState(() {
                _currentPage = idx;
                _currentHeroPage = idx % heroList.length;
              });
            },
            itemBuilder: (context, index) {
              final anime = heroList[index % heroList.length];
              return AnimatedBuilder(
                animation: _heroPageController,
                builder: (context, child) {
                  double page = _currentPage.toDouble();
                  if (_heroPageController.hasClients &&
                      _heroPageController.positions.length == 1 &&
                      _heroPageController.position.haveDimensions) {
                    page = _heroPageController.page ?? _currentPage.toDouble();
                  }

                  // 800ms Cross-Fade: суреттер сырғымай, орнында ақырын сөніп келесісі жанады
                  final double diff = (page - index).abs();
                  final double opacity = (1.0 - diff).clamp(0.0, 1.0);

                  return LayoutBuilder(
                    builder: (context, constraints) {
                      // Сырғуды тоқтатып, дәл Netflix сияқты орнында Cross-Fade жасау үшін offset-ті нөлдейміз
                      final double offset =
                          (page - index) * constraints.maxWidth;
                      return Transform.translate(
                        offset: Offset(offset, 0),
                        child: Opacity(
                          opacity: opacity,
                          child: child,
                        ),
                      );
                    },
                  );
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _openAnimeDetail(anime),
                  child: _buildHeroBackgroundImage(anime),
                ),
              );
            },
          ),

          // 2. ФОНҒА БІРКЕЛКІ ҰЛАСАТЫН ГРАДИЕНТ (Жоғарыда жұмсақ қара көлеңке + төменде #000000 / colors.bg-ге сіңу)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.22, 0.50, 0.78, 1.0],
                    colors: [
                      Colors.black.withValues(alpha: 0.70),
                      Colors.transparent,
                      colors.bg.withValues(alpha: 0.45),
                      colors.bg.withValues(alpha: 0.92),
                      colors.bg,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 3. МОБИЛЬДІ ЖОҒАРҒЫ ПАНЕЛЬ (Бөлу сызығынсыз, Hero үстінде қалқымалы: сол жақта ARIGATO, оң жақта Іздеу + Қоңырау)
          if (isMobile)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: EdgeInsets.only(
                  top: topPadding + 8,
                  left: 18,
                  right: 10,
                  bottom: 12,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.65),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    Image.asset(
                      'assets/images/app_icon.png',
                      width: 28,
                      height: 28,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'あ',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'ARIGATO',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.6,
                        ),
                      ),
                    ),
                    // Іздеу иконкасы
                    Semantics(
                      button: true,
                      label: AppLocalizations.t('nav_search'),
                      child: Tooltip(
                        message: AppLocalizations.t('nav_search'),
                        child: PremiumBounceButton(
                          onTap: () => MainShell.switchToTab(2),
                          child: const SizedBox(
                            width: 42,
                            height: 42,
                            child: Center(
                              child: Icon(
                                Icons.search_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Қоңырау иконкасы
                    ValueListenableBuilder<List<AnimeModel>>(
                      valueListenable: savedAnimeNotifier,
                      builder: (context, saved, _) {
                        final int ongoingCount = saved.where((a) {
                          final s = (a.status ?? '').toUpperCase();
                          return s == 'RELEASING' || s.contains('ONGOING');
                        }).length;

                        return Semantics(
                          button: true,
                          label: AppLocalizations.t('nav_notifications'),
                          child: Tooltip(
                            message: AppLocalizations.t('nav_notifications'),
                            child: PremiumBounceButton(
                              onTap: () {
                                if (widget.onNotificationsTap != null) {
                                  widget.onNotificationsTap!();
                                } else {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const NotificationsScreen(),
                                    ),
                                  );
                                }
                              },
                              child: SizedBox(
                                width: 42,
                                height: 42,
                                child: Center(
                                  child: Badge(
                                    isLabelVisible: ongoingCount > 0,
                                    smallSize: 8,
                                    backgroundColor: AppColors.navPillRed,
                                    child: const Icon(
                                      Icons.notifications_none_rounded,
                                      color: Colors.white,
                                      size: 24,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),

          // 4. ТӨМЕНГІ АҚПАРАТ ЖӘНЕ "▶ КӨРУ" / "+ ТІЗІМГЕ" БАТЫРМАЛАРЫ
          Positioned(
            left: Responsive.horizontalPagePadding(context),
            right: Responsive.horizontalPagePadding(context),
            bottom: 12,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 360),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      final curved = CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      );
                      return FadeTransition(
                        opacity: curved,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0.0, 0.08),
                            end: Offset.zero,
                          ).animate(curved),
                          child: child,
                        ),
                      );
                    },
                    layoutBuilder: (currentChild, previousChildren) {
                      return Stack(
                        alignment: Alignment.bottomLeft,
                        children: <Widget>[
                          ...previousChildren,
                          if (currentChild != null) currentChild,
                        ],
                      );
                    },
                    child: SizedBox(
                      width: double.infinity,
                      key: ValueKey<String>(
                        '${currentAnime.id}_$_currentHeroPage',
                      ),
                      child: AnimatedOpacity(
                        opacity: 1.0,
                        duration: const Duration(milliseconds: 300),
                        child: AnimatedSlide(
                          offset: Offset.zero,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutCubic,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Builder(
                                builder: (context) {
                                  final art = _heroArtworks[currentAnime.id];
                                  final logoUrl =
                                      ApiService.webSafeLogoUrl(art?.logoUrl);
                                  if (logoUrl.isNotEmpty &&
                                      !_failedHeroLogos.contains(logoUrl)) {
                                    return ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxHeight: 64,
                                        maxWidth: 250,
                                      ),
                                      child: Image.network(
                                        logoUrl,
                                        height: 64,
                                        cacheWidth: 640,
                                        fit: BoxFit.contain,
                                        alignment: Alignment.centerLeft,
                                        filterQuality: FilterQuality.high,
                                        errorBuilder: (_, __, ___) {
                                          WidgetsBinding.instance
                                              .addPostFrameCallback((_) {
                                            if (mounted) {
                                              setState(() {
                                                _failedHeroLogos.add(logoUrl);
                                              });
                                            }
                                          });
                                          return Text(
                                            currentAnime.displayTitle(),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.montserrat(
                                              color: colors.primaryText,
                                              fontSize: 24,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: -0.3,
                                              height: 1.15,
                                            ),
                                          );
                                        },
                                      ),
                                    );
                                  }
                                  return Text(
                                    currentAnime.displayTitle(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.montserrat(
                                      color: colors.primaryText,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                      height: 1.15,
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 6),
                              if (currentAnime.synopsis.trim().isNotEmpty)
                                Text(
                                  currentAnime.synopsis.trim(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.lato(
                                    color: colors.isDark
                                        ? Colors.white.withValues(alpha: 0.82)
                                        : colors.secondaryText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w400,
                                    height: 1.4,
                                  ),
                                )
                              else
                                Text(
                                  '${currentAnime.year} • ${AppLocalizations.formatEpisodes(currentAnime.computedEpisodes)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.lato(
                                    color: colors.secondaryText,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Толық капсулалық «▶ Көру» (Expanded, #910029) және 48×48 дөңгелек Bookmark батырмасы
                  Row(
                    children: [
                      Expanded(
                        child: PremiumBounceButton(
                          onTap: () => _openPlayer(currentAnime),
                          child: Container(
                            height: 48,
                            decoration: BoxDecoration(
                              color: const Color(0xFF910029),
                              borderRadius: BorderRadius.circular(999),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF910029)
                                      .withValues(alpha: 0.45),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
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
                                    context.tr('btn_watch'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.montserrat(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.1,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      ValueListenableBuilder<List<AnimeModel>>(
                        valueListenable: savedAnimeNotifier,
                        builder: (context, _, __) {
                          final bool isSaved =
                              BookmarkManager.isSaved(currentAnime.id);
                          return Semantics(
                            button: true,
                            label: isSaved
                                ? AppLocalizations.t('btn_saved')
                                : AppLocalizations.t('btn_save'),
                            child: Tooltip(
                              message: isSaved
                                  ? AppLocalizations.t('btn_saved')
                                  : AppLocalizations.t('btn_save'),
                              child: PremiumBounceButton(
                                onTap: () {
                                  BookmarkManager.toggleSave(currentAnime);
                                  _showNotice(
                                    !isSaved
                                        ? AppLocalizations.tp(
                                            'saved_added_toast',
                                            {
                                              'title':
                                                  currentAnime.displayTitle()
                                            },
                                          )
                                        : AppLocalizations.tp(
                                            'saved_removed_toast',
                                            {
                                              'title':
                                                  currentAnime.displayTitle()
                                            },
                                          ),
                                  );
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF141418),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: isSaved
                                          ? const Color(0xFF910029)
                                          : Colors.white24,
                                      width: 1.0,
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
                                    size: 22,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Карусель индикаторы (Сызықшалар)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(heroList.length, (idx) {
                      final bool isSelected = _currentHeroPage == idx;
                      return PremiumBounceButton(
                        onTap: () {
                          if (!_heroPageController.hasClients ||
                              _heroPageController.positions.length != 1) {
                            return;
                          }
                          final int currentRaw =
                              _heroPageController.page?.round() ?? _currentPage;
                          final int currentMod = currentRaw % heroList.length;
                          final int target = currentRaw + (idx - currentMod);
                          _heroPageController.animateToPage(
                            target,
                            duration: const Duration(milliseconds: 800),
                            curve: Curves.easeInOut,
                          );
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          height: 3.5,
                          width: isSelected ? 24 : 12,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.accent
                                : colors.primaryText.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Жеке Hero артқы фон суреті:
  /// - Телефонда (`width < 600`): тік/портреттік жоғары сапалы постер (`posterUrl`) + `Alignment(0.0, -0.25)`
  /// - Үлкен экранда (`width >= 600`): кең форматты 16:9 `backdropUrl` / `coverUrl` + `Alignment.centerRight`
  Widget _buildHeroBackgroundImage(AnimeModel anime) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final art = _heroArtworks[anime.id];
    final String rawUrl;
    if (isMobile) {
      rawUrl = anime.posterUrl.trim().isNotEmpty
          ? anime.posterUrl.trim()
          : (art != null && art.posterUrl.trim().isNotEmpty
              ? art.posterUrl.trim()
              : anime.coverUrl.trim());
    } else {
      rawUrl = (art != null && art.hasConfirmedTmdbBackdrop)
          ? art.backdropUrl.trim()
          : (anime.coverUrl.trim().isNotEmpty
              ? anime.coverUrl.trim()
              : anime.posterUrl.trim());
    }
    final String heroImageUrl = ApiService.webSafeImageUrl(rawUrl);

    if (heroImageUrl.isEmpty) {
      return const PosterShimmerPlaceholder();
    }

    return CachedNetworkImage(
      imageUrl: heroImageUrl,
      fit: BoxFit.cover,
      memCacheWidth: isMobile ? 1080 : 1920,
      fadeInDuration: const Duration(milliseconds: 260),
      filterQuality: FilterQuality.high,
      alignment: isMobile ? const Alignment(0.0, -0.25) : Alignment.centerRight,
      width: double.infinity,
      height: double.infinity,
      placeholder: (context, url) => const PosterShimmerPlaceholder(),
      errorWidget: (context, url, error) => Container(
        color: AppColors.shimmerBase,
        alignment: Alignment.center,
        child: const Icon(
          Icons.broken_image_outlined,
          color: AppColors.textSecondary,
          size: 36,
        ),
      ),
    );
  }

  /// "Аниме фильмдер" (Anime movies) көлденең лентасы
  Widget _buildMoviesSection(AppPalette colors) {
    final String sectionTitle = AppLocalizations.t('title_anime_movies');
    final double sectionHeight = Responsive.horizontalSectionHeight(context);
    final double hPad = Responsive.horizontalPagePadding(context);

    return FutureBuilder<List<AnimeModel>>(
      future: _moviesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: sectionTitle,
                subtitle: context.tr('btn_more'),
                horizontalPadding: hPad,
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: sectionHeight,
                child: _buildGenreLoadingSkeleton(colors),
              ),
            ],
          );
        }

        final List<AnimeModel> movies = snapshot.data ?? [];
        if (movies.isEmpty) {
          return const SizedBox.shrink();
        }

        return _HorizontalCarouselSection(
          title: sectionTitle,
          subtitle: context.tr('btn_more'),
          height: sectionHeight,
          horizontalPadding: hPad,
          itemCount: movies.length,
          onMobileSeeAll: () => _showNotice(
            AppLocalizations.tp(
              'opening_section_toast',
              {'title': sectionTitle},
            ),
          ),
          itemBuilder: (context, index) {
            final anime = movies[index];
            return Padding(
              padding: EdgeInsets.only(
                right: index == movies.length - 1 ? 0 : 16,
              ),
              child: _buildPopularPosterCard(
                anime: anime,
                rank: null,
                colors: colors,
              ),
            );
          },
        );
      },
    );
  }

  /// Жанр қатары (кең экранда тақырып оң жағында `<` `>` батырмалары, мобильдіде «Толығырақ»)
  Widget _buildHomeGenreRow(
    HomeGenreRow row,
    AppPalette colors,
  ) {
    final double sectionHeight = Responsive.horizontalSectionHeight(context);
    final double hPad = Responsive.horizontalPagePadding(context);

    return _HorizontalCarouselSection(
      title: AppLocalizations.displayGenre(row.genreKey),
      subtitle: context.tr('all'),
      height: sectionHeight,
      horizontalPadding: hPad,
      itemCount: row.items.length,
      onMobileSeeAll: () => _openGenreDetail(row.genreKey, row.title),
      itemBuilder: (context, index) {
        final anime = row.items[index];
        return Padding(
          padding: EdgeInsets.only(
            right: index == row.items.length - 1 ? 0 : 16,
          ),
          child: _buildPopularPosterCard(
            anime: anime,
            rank: null,
            colors: colors,
          ),
        );
      },
    );
  }

  /// Адаптивті «Дәу баннер» (Spotlight Promo):
  /// - Кең экран (`width >= 600`): `maxWidth: 1440`, `#0E0E12` кино-карточка (`0px` тік бұрыш), сол 52% 16:9 сурет + оң 48% PNG логотип/атау, рейтинг, сипаттама, 48px капсула батырмалар
  /// - Телефон (`width < 600`): жоғарыда 16:9 сурет (`0px`), астында атау, рейтинг, сипаттама және `Expanded` 48px `▶ Көру` + `48×48px` сақтау иконкасы
  Widget _buildSpotlightBanner(
    AnimeModel anime,
    AppPalette colors, {
    Key? key,
  }) {
    _ensureHeroArtworkLoaded([anime]);
    final AnimeArtworkData? art =
        _heroArtworks[anime.id] ?? ApiService.getCachedArtwork(anime.id);
    final String rawBg = (art != null && art.hasConfirmedTmdbBackdrop)
        ? art.backdropUrl.trim()
        : (anime.coverUrl.trim().isNotEmpty
            ? anime.coverUrl.trim()
            : (anime.bannerUrl.trim().isNotEmpty
                ? anime.bannerUrl.trim()
                : anime.posterUrl.trim()));
    final String imageUrl = ApiService.webSafeImageUrl(rawBg);
    final String logoUrl = ApiService.webSafeLogoUrl(art?.logoUrl);

    return _HomeSpotlightBlock(
      key: key,
      anime: anime,
      imageUrl: imageUrl,
      logoUrl: logoUrl,
      onOpenDetail: () => _openAnimeDetail(anime),
      onWatchTap: () => _openPlayer(anime, episode: 1, initialPosition: 0),
      onToggleSave: () {
        final bool wasSaved = BookmarkManager.isSaved(anime.id);
        BookmarkManager.toggleSave(anime);
        _showNotice(
          !wasSaved
              ? AppLocalizations.tp(
                  'saved_added_toast',
                  {'title': anime.displayTitle()},
                )
              : AppLocalizations.tp(
                  'saved_removed_toast',
                  {'title': anime.displayTitle()},
                ),
        );
      },
    );
  }

  Widget _buildGenreFeedShimmer(AppPalette colors) {
    final double sectionHeight = Responsive.horizontalSectionHeight(context);
    final double hPad = Responsive.horizontalPagePadding(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(2, (idx) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                child: const ShimmerBox(
                  width: 140,
                  height: 20,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: sectionHeight,
                child: _buildGenreLoadingSkeleton(colors),
              ),
            ],
          ),
        );
      }),
    );
  }

  /// Жанр лентасы жүктеліп жатқандағы Dark/Light стильдегі скелетон плейсхолдері
  Widget _buildGenreLoadingSkeleton(AppPalette colors) {
    final bool isMobile = Responsive.isMobile(context);
    final double hPad = Responsive.horizontalPagePadding(context);
    final double skeletonWidth =
        isMobile ? 140.0 : Responsive.horizontalPosterWidth(context);

    return ListView.builder(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: isMobile ? 4 : 7,
      itemBuilder: (context, index) {
        return Padding(
          padding: EdgeInsets.only(right: index == (isMobile ? 3 : 6) ? 0 : 16),
          child: Container(
            width: skeletonWidth,
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.zero,
              border: Border.all(
                color: colors.border,
                width: 1,
              ),
            ),
            clipBehavior: Clip.hardEdge,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: PosterShimmerPlaceholder(),
                ),
                Padding(
                  padding: EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShimmerBox(height: 12, width: 90),
                      SizedBox(height: 6),
                      ShimmerBox(height: 10, width: 55),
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

  /// 3. Постер карточкасы:
  /// - Барлық экрандарда `PopularCard` (тік 90° `BorderRadius.zero` 2:3 постер, 1 жол атау + серия саны + `⋮` 3 нүкте мәзірі)
  Widget _buildPopularPosterCard({
    required AnimeModel anime,
    required int? rank,
    required AppPalette colors,
    String? subtitleOverride,
  }) {
    final double cardWidth = Responsive.horizontalPosterWidth(context);

    return PopularCard(
      anime: anime,
      width: cardWidth,
      subtitleOverride: subtitleOverride,
      onTap: () => _openAnimeDetail(anime),
      onWatchNow: () => _openPlayer(anime),
      onNotice: _showNotice,
    );
  }
}

/// Тақырыптың оң жағындағы `<` `>` сырғыту батырмаларымен (кең экран) және
/// постер үстін жаппайтын таза көлденең сырғымалы карусель секциясы.
class _HorizontalCarouselSection extends StatefulWidget {
  const _HorizontalCarouselSection({
    required this.title,
    required this.height,
    required this.horizontalPadding,
    required this.itemCount,
    required this.itemBuilder,
    this.subtitle,
    this.onMobileSeeAll,
  });

  final String title;
  final String? subtitle;
  final double height;
  final double horizontalPadding;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final VoidCallback? onMobileSeeAll;

  @override
  State<_HorizontalCarouselSection> createState() =>
      _HorizontalCarouselSectionState();
}

class _HorizontalCarouselSectionState
    extends State<_HorizontalCarouselSection> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final double maxExtent = _controller.position.maxScrollExtent;
    final double target = (_controller.offset + delta).clamp(0.0, maxExtent);
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SectionHeader(
          title: widget.title,
          subtitle: widget.subtitle,
          horizontalPadding: widget.horizontalPadding,
          onSeeAll: isMobile ? widget.onMobileSeeAll : null,
          onScrollBack: !isMobile ? () => _scrollBy(-620) : null,
          onScrollForward: !isMobile ? () => _scrollBy(620) : null,
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: widget.height,
          child: ListView.builder(
            controller: _controller,
            padding: EdgeInsets.symmetric(
              horizontal: widget.horizontalPadding,
              vertical: isMobile ? 0 : 6,
            ),
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: widget.itemCount,
            itemBuilder: widget.itemBuilder,
          ),
        ),
      ],
    );
  }
}

/// Басты беттегі қатарлар арасындағы 2-бағанды Arigato Spotlight («Ұсыныс») блогы:
/// - Кең экран (`shortestSide >= 600`): сол жақта 48% таза 16:9 сурет (`BorderRadius.zero`, hover scale 1.02),
///   оң жақта 52% тақырып, мета-жол, 3–4 жол сипаттама және `#910029` / мөлдір-күңгірт 2 батырма.
/// - Телефон (`shortestSide < 600`): ықшам вертикальды `Column`.
class _HomeSpotlightBlock extends StatefulWidget {
  const _HomeSpotlightBlock({
    super.key,
    required this.anime,
    required this.imageUrl,
    this.logoUrl = '',
    required this.onOpenDetail,
    required this.onWatchTap,
    required this.onToggleSave,
  });

  final AnimeModel anime;
  final String imageUrl;
  final String logoUrl;
  final VoidCallback onOpenDetail;
  final VoidCallback onWatchTap;
  final VoidCallback onToggleSave;

  @override
  State<_HomeSpotlightBlock> createState() => _HomeSpotlightBlockState();
}

class _HomeSpotlightBlockState extends State<_HomeSpotlightBlock> {
  bool _isImageHovered = false;
  bool _isTitleHovered = false;
  bool _logoFailed = false;

  String _formatLabel(AnimeModel anime) {
    final String fmt = (anime.format ?? '').trim().toUpperCase();
    if (anime.isMovie || fmt == 'MOVIE') {
      return AppLocalizations.t('format_movie');
    }
    if (fmt == 'OVA' || fmt == 'ONA' || fmt == 'SPECIAL') {
      return AppLocalizations.t('format_ova');
    }
    return AppLocalizations.t('format_tv');
  }

  String _genreLabel(AnimeModel anime) {
    if (anime.genres.isNotEmpty) {
      return anime.genres.take(2).map(AppLocalizations.displayGenre).join(', ');
    }
    if (anime.genre.trim().isNotEmpty) {
      return AppLocalizations.displayGenre(anime.genre.trim());
    }
    return '';
  }

  Widget _buildSpotlightImage() {
    final Widget imageWidget = widget.imageUrl.isNotEmpty
        ? CachedNetworkImage(
            imageUrl: widget.imageUrl,
            fit: BoxFit.cover,
            memCacheWidth: 1280,
            fadeInDuration: const Duration(milliseconds: 220),
            filterQuality: FilterQuality.high,
            alignment: Alignment.center,
            placeholder: (context, url) => const PosterShimmerPlaceholder(),
            errorWidget: (context, url, error) => Container(
              color: const Color(0xFF101014),
              alignment: Alignment.center,
              child: const Icon(
                Icons.broken_image_outlined,
                color: Color(0xFF8E8E93),
                size: 32,
              ),
            ),
          )
        : Container(
            color: const Color(0xFF101014),
            alignment: Alignment.center,
            child: const Icon(
              Icons.movie_outlined,
              color: Color(0xFF8E8E93),
              size: 32,
            ),
          );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isImageHovered = true),
      onExit: (_) => setState(() => _isImageHovered = false),
      child: GestureDetector(
        onTap: widget.onOpenDetail,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRect(
            child: AnimatedScale(
              scale: _isImageHovered ? 1.02 : 1.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: imageWidget,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetaLine({required bool isMobile}) {
    final anime = widget.anime;
    final String format = _formatLabel(anime);
    final String genre = _genreLabel(anime);
    final List<String> trailingParts = [
      format,
      if (genre.isNotEmpty) genre,
    ];
    final double fontSize = isMobile ? 12.5 : 13.0;

    return Row(
      children: [
        if (anime.rating > 0) ...[
          const Icon(
            Icons.star_rounded,
            color: Color(0xFFFFB800),
            size: 16,
          ),
          const SizedBox(width: 4),
          Text(
            anime.rating.toStringAsFixed(1),
            style: GoogleFonts.lato(
              color: const Color(0xFFE5E5EA),
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            '  •  ',
            style: GoogleFonts.lato(
              color: const Color(0xFFA0A0A0),
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        Expanded(
          child: Text(
            trailingParts.join('  •  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.lato(
              color: const Color(0xFFA0A0A0),
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPrimaryButton({required bool fullWidth}) {
    final String watchLabel = AppLocalizations.t('btn_watch');
    return PremiumBounceButton(
      onTap: widget.onWatchTap,
      child: Container(
        height: 48,
        constraints: fullWidth ? null : const BoxConstraints(minWidth: 172),
        width: fullWidth ? double.infinity : null,
        padding: EdgeInsets.symmetric(horizontal: fullWidth ? 18 : 28),
        decoration: BoxDecoration(
          color: const Color(0xFF910029),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF910029).withValues(alpha: 0.42),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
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
                watchLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBookmarkIconButton() {
    return ValueListenableBuilder<List<AnimeModel>>(
      valueListenable: savedAnimeNotifier,
      builder: (context, _, __) {
        final bool isSaved = BookmarkManager.isSaved(widget.anime.id);
        final String tooltipLabel = isSaved
            ? AppLocalizations.t('btn_saved')
            : AppLocalizations.t('btn_save');
        return Semantics(
          button: true,
          label: tooltipLabel,
          child: Tooltip(
            message: tooltipLabel,
            child: PremiumBounceButton(
              onTap: widget.onToggleSave,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isSaved ? const Color(0xFF910029) : Colors.white24,
                    width: 1.0,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  isSaved
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: isSaved ? const Color(0xFF910029) : Colors.white,
                  size: 22,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildWideTitleOrLogo(double titleFontSize) {
    final String logo = widget.logoUrl.trim();
    if (logo.isNotEmpty && !_logoFailed) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 68, maxWidth: 320),
        child: Image.network(
          logo,
          height: 64,
          cacheWidth: 640,
          fit: BoxFit.contain,
          alignment: Alignment.centerLeft,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_logoFailed) {
                setState(() => _logoFailed = true);
              }
            });
            return _buildWideTextTitle(titleFontSize);
          },
        ),
      );
    }
    return _buildWideTextTitle(titleFontSize);
  }

  Widget _buildWideTextTitle(double titleFontSize) {
    return AnimatedDefaultTextStyle(
      duration: const Duration(milliseconds: 160),
      style: GoogleFonts.montserrat(
        color: _isTitleHovered
            ? Colors.white.withValues(alpha: 0.86)
            : Colors.white,
        fontSize: titleFontSize,
        fontWeight: FontWeight.w800,
        height: 1.18,
        letterSpacing: -0.4,
      ),
      child: Text(
        widget.anime.displayTitle(),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final double screenW = MediaQuery.sizeOf(context).width;
    final palette = AppColors.of(context);
    final anime = widget.anime;
    final String synopsis = anime.synopsis.trim().isNotEmpty
        ? anime.synopsis.trim()
        : anime.displayTitle();

    if (isMobile) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onOpenDetail,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildSpotlightImage(),
              const SizedBox(height: 14),
              Text(
                anime.displayTitle(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.montserrat(
                  color: palette.primaryText,
                  fontSize: 19.5,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 6),
              _buildMetaLine(isMobile: true),
              const SizedBox(height: 10),
              Text(
                synopsis,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.lato(
                  color: palette.isDark
                      ? const Color(0xFFD0D0D0)
                      : palette.secondaryText,
                  fontSize: 13.5,
                  height: 1.45,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: _buildPrimaryButton(fullWidth: true)),
                  const SizedBox(width: 12),
                  _buildBookmarkIconButton(),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // Үлкен экран (`width >= 600` — Ноутбук / Планшет / ПК):
    // `maxWidth: 1440` ішінде 2 бағанды көлденең кино-карточка (`#0E0E12` фон, `0px` тік бұрыш):
    // Сол жағында 52% таза 16:9 `backdropUrl`, оң жағында 48% логотип/атау, рейтинг, сипаттама, 48px капсула батырмалар.
    final double titleFontSize = screenW >= 1100 ? 27.0 : 23.0;
    final double innerPadH = screenW >= 1100 ? 36.0 : 24.0;
    final double innerPadV = screenW >= 1100 ? 28.0 : 20.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Responsive.contentMaxWidth),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpenDetail,
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: palette.isDark ? const Color(0xFF0E0E12) : palette.card,
                borderRadius: BorderRadius.zero,
                border: Border.all(
                  color: palette.isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : palette.border,
                  width: 1,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Сол жақ баған (52%): таза 16:9 `backdropUrl` баннері (`BorderRadius.zero`)
                  Expanded(
                    flex: 52,
                    child: _buildSpotlightImage(),
                  ),
                  // Оң жақ баған (48%): PNG логотип/атау, рейтинг+жанрлар, 3–4 жол сипаттама, 48px капсула батырмалар
                  Expanded(
                    flex: 48,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: innerPadH,
                        vertical: innerPadV,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MouseRegion(
                            cursor: SystemMouseCursors.click,
                            onEnter: (_) =>
                                setState(() => _isTitleHovered = true),
                            onExit: (_) =>
                                setState(() => _isTitleHovered = false),
                            child: GestureDetector(
                              onTap: widget.onOpenDetail,
                              child: _buildWideTitleOrLogo(titleFontSize),
                            ),
                          ),
                          const SizedBox(height: 10),
                          _buildMetaLine(isMobile: false),
                          const SizedBox(height: 14),
                          Text(
                            synopsis,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.lato(
                              color: palette.isDark
                                  ? const Color(0xFFD0D0D0)
                                  : palette.secondaryText,
                              fontSize: 14,
                              height: 1.5,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: _buildPrimaryButton(fullWidth: false),
                              ),
                              const SizedBox(width: 12),
                              _buildBookmarkIconButton(),
                            ],
                          ),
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
    );
  }
}
