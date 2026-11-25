import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../data/watch_history_state.dart';
import '../utils/platform_layout.dart';
import '../widgets/continue_watching_card.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_detail_screen.dart';
import 'anime_player_screen.dart';
import 'genre_detail_screen.dart';
import 'notifications_screen.dart';

/// Басты бет (Home Screen)
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.onProfileTap,
    this.onNotificationsTap,
    this.onDownloadsTap,
    this.initialTopAnimeFuture,
  });

  final VoidCallback? onProfileTap;
  final VoidCallback? onNotificationsTap;
  final VoidCallback? onDownloadsTap;
  final Future<List<AnimeModel>>? initialTopAnimeFuture;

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
  Timer? _heroTimer;
  int _currentPage = _kInitialHeroPage;
  int _currentHeroPage = 0;
  int _lastHeroCount = 0;

  // 2. Бір GraphQL сұранысымен алынатын жанр қатарлары мен промо-баннерлер
  HomeFeedData? _homeFeedData;
  bool _isHomeFeedLoading = true;
  String? _homeFeedError;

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
    _loadAllData();
  }

  void _loadAllData({bool forceRefresh = false}) {
    if (widget.initialTopAnimeFuture != null) {
      _topAnimeFuture = widget.initialTopAnimeFuture!;
      _moviesFuture = widget.initialTopAnimeFuture!;
      _isHomeFeedLoading = false;
      return;
    }
    if (forceRefresh) {
      AnimeRepository.clearHomeCache();
    }
    _topAnimeFuture = AnimeRepository.fetchTopAnime();
    _moviesFuture = AnimeRepository.fetchAnimeMovies();
    _loadHomeFeed(forceRefresh: forceRefresh);
  }

  Future<void> _loadHomeFeed({bool forceRefresh = false}) async {
    setState(() {
      _isHomeFeedLoading = true;
      _homeFeedError = null;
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
        _homeFeedError = AppLocalizations.t('error_load_data');
        _isHomeFeedLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _heroTimer?.cancel();
    _heroPageController.dispose();
    super.dispose();
  }

  @override
  void reassemble() {
    super.reassemble();
    _loadAllData();
  }

  /// Hero карусельді әр 10 секунд сайын автоматты түрде ауыстыру (auto-scroll: 10 сек, 800ms Cross-Fade)
  void _startHeroTimer(int count) {
    if (count <= 1) return;
    _heroTimer?.cancel();
    _heroTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!_heroPageController.hasClients ||
          _heroPageController.positions.length != 1) {
        return;
      }
      final int currentPage =
          _heroPageController.page?.round() ?? _currentPage;
      _heroPageController.animateToPage(
        currentPage + 1,
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeInOut,
      );
    });
  }

  Future<void> _refreshTopAnime() async {
    setState(() {
      _loadAllData(forceRefresh: true);
    });
    await Future.wait([
      _topAnimeFuture,
      AnimeRepository.fetchHomeFeed(),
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
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, _, __) {
        final theme = Theme.of(context);
        final colors = AppColors.of(context);

        return Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          body: RefreshIndicator(
            color: AppColors.accent,
            backgroundColor: theme.cardColor,
            onRefresh: _refreshTopAnime,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(
                    child: FutureBuilder<List<AnimeModel>>(
                      future: _topAnimeFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const SizedBox(
                            height: 520,
                            child: AppLoadingState(),
                          );
                        }

                        if (snapshot.hasError) {
                          return SizedBox(
                            height: 460,
                            child: AppErrorState(
                              type: mapExceptionToErrorType(snapshot.error),
                              onRetry: _refreshTopAnime,
                            ),
                          );
                        }

                        final List<AnimeModel> animeList = snapshot.data ?? [];
                        if (animeList.isEmpty) {
                          return SizedBox(
                            height: 460,
                            child: AppErrorState(
                              type: AppErrorType.notFound,
                              onRetry: _refreshTopAnime,
                            ),
                          );
                        }

                        // 1. Алғашқы 6 аниме -> Басты Hero Carousel (10 сек авто-ауысу)
                        final List<AnimeModel> heroList =
                            animeList.take(6).toList();

                        if (_lastHeroCount != heroList.length) {
                          _lastHeroCount = heroList.length;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) _startHeroTimer(heroList.length);
                          });
                        }

                        // 2. "Қазір танымал" лентасы
                        final List<AnimeModel> popularList =
                            animeList.skip(6).take(8).toList();

                        // 3. "Жоғары рейтингті туындылар" лентасы
                        final List<AnimeModel> topRatedList =
                            animeList.skip(14).toList();

                        final bool isMobile = Responsive.isMobile(context);
                        final double hPad =
                            Responsive.horizontalPagePadding(context);
                        final double sectionHeight =
                            Responsive.horizontalSectionHeight(context);
                        final double continueHeight = isMobile ? 154.0 : 176.0;

                        final Widget homeContent = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 1. ЕҢ ЖОҒАРҒЫ БАСТЫ HERO БАННЕР (Status Bar артынан басталатын Full Screen Header, 10 сек)
                            _buildHeroCarousel(heroList, colors),

                            // 2. "КӨРУДІ ЖАЛҒАСТЫРУ" БӨЛІМІ (ТЕК нақты қаралған анимелер болса ғана көрінеді)
                            ListenableBuilder(
                              listenable: watchHistoryState,
                              builder: (context, _) {
                                final List<WatchProgressItem> historyItems =
                                    watchHistoryState.items;
                                if (historyItems.isEmpty) {
                                  return const SizedBox.shrink();
                                }
                                final double cardWidth =
                                    Responsive.continueWatchingWidth(context);
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 28),
                                    _buildSectionHeader(
                                      title:
                                          context.tr('title_continue_watching'),
                                      subtitle: context.tr('btn_more'),
                                      colors: colors,
                                    ),
                                    const SizedBox(height: 14),
                                    _DesktopHoverHorizontalCarousel(
                                      height: continueHeight,
                                      horizontalPadding: hPad,
                                      itemCount: historyItems.length,
                                      itemBuilder: (context, index) {
                                        final item = historyItems[index];
                                        return Padding(
                                          padding: EdgeInsets.only(
                                            right:
                                                index == historyItems.length - 1
                                                    ? 0
                                                    : 16,
                                          ),
                                          child: ContinueWatchingCard(
                                            item: item,
                                            width: cardWidth,
                                            height: continueHeight,
                                            onTap: () => _openPlayer(
                                              item.resolveAnimeModel(),
                                              episode: item.episodeNumber,
                                              initialPosition:
                                                  item.positionSeconds,
                                            ),
                                            onRemove: () => watchHistoryState
                                                .removeFromHistory(
                                                    item.animeId),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ).animateEntrance();
                              },
                            ),

                            const SizedBox(height: 28),

                            // 3. "Қазір танымал" каруселі
                            if (popularList.isNotEmpty) ...[
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildSectionHeader(
                                    title: context.tr('title_popular_now'),
                                    subtitle: context.tr('btn_more'),
                                    colors: colors,
                                  ),
                                  const SizedBox(height: 14),
                                  _DesktopHoverHorizontalCarousel(
                                    height: sectionHeight,
                                    horizontalPadding: hPad,
                                    itemCount: popularList.length,
                                    itemBuilder: (context, index) {
                                      final anime = popularList[index];
                                      return Padding(
                                        padding: EdgeInsets.only(
                                          right: index == popularList.length - 1
                                              ? 0
                                              : 16,
                                        ),
                                        child: _buildPopularPosterCard(
                                          anime: anime,
                                          rank: index + 1,
                                          colors: colors,
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ).animateEntrance(
                                delay: const Duration(milliseconds: 40),
                              ),
                              const SizedBox(height: 28),
                            ],

                            // 3.5. "Аниме фильмдер" (Anime movies) каруселі ("Қазір танымал" тізімінің астында)
                            _buildMoviesSection(colors).animateEntrance(
                              delay: const Duration(milliseconds: 80),
                            ),
                            const SizedBox(height: 28),

                            // 4. "Жоғары рейтингті туындылар" каруселі
                            if (topRatedList.isNotEmpty) ...[
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildSectionHeader(
                                    title: context.tr('title_top_rated'),
                                    subtitle: context.tr('btn_more'),
                                    colors: colors,
                                  ),
                                  const SizedBox(height: 14),
                                  _DesktopHoverHorizontalCarousel(
                                    height: sectionHeight,
                                    horizontalPadding: hPad,
                                    itemCount: topRatedList.length,
                                    itemBuilder: (context, index) {
                                      final anime = topRatedList[index];
                                      return Padding(
                                        padding: EdgeInsets.only(
                                          right:
                                              index == topRatedList.length - 1
                                                  ? 0
                                                  : 16,
                                        ),
                                        child: _buildPopularPosterCard(
                                          anime: anime,
                                          rank: null,
                                          colors: colors,
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ).animateEntrance(
                                delay: const Duration(milliseconds: 120),
                              ),
                              const SizedBox(height: 28),
                            ],
                          ],
                        );

                        return Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: isMobile
                                  ? double.infinity
                                  : Responsive.contentMaxWidth,
                            ),
                            child: homeContent,
                          ),
                        );
                      },
                    ),
                  ),

                  // 5. ЖАНРЛЫҚ ҚАТАРЛАР ЖӘНЕ ПРОМО-БАННЕРЛЕР (SliverList.builder арқылы lazy жүктеледі)
                  if (_isHomeFeedLoading)
                    SliverToBoxAdapter(
                      child: _wrapResponsive(_buildGenreFeedShimmer(colors)),
                    )
                  else if (_homeFeedError != null)
                    SliverToBoxAdapter(
                      child: _wrapResponsive(
                        SizedBox(
                          height: 320,
                          child: _buildErrorState(colors, _homeFeedError),
                        ),
                      ),
                    )
                  else if (_homeFeedData != null)
                    SliverList.builder(
                      itemCount: _homeFeedData!.rows
                          .where((r) => r.items.isNotEmpty)
                          .length,
                      itemBuilder: (context, index) {
                        final visibleRows = _homeFeedData!.rows
                            .where((r) => r.items.isNotEmpty)
                            .toList();
                        final row = visibleRows[index];
                        final bool showBannerAfter = (index + 1) % 2 == 0;
                        final int bannerIdx = (index + 1) ~/ 2 - 1;
                        final AnimeModel? spotlightAnime = (showBannerAfter &&
                                bannerIdx >= 0 &&
                                bannerIdx < _homeFeedData!.spotlights.length)
                            ? _homeFeedData!.spotlights[bannerIdx]
                            : null;

                        return _wrapResponsive(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildHomeGenreRow(row, colors),
                              const SizedBox(height: 28),
                              if (spotlightAnime != null) ...[
                                _buildSpotlightBanner(spotlightAnime, colors),
                                const SizedBox(height: 28),
                              ],
                            ],
                          ).animateEntrance(
                            delay: Duration(
                              milliseconds: (index.clamp(0, 3)) * 35,
                            ),
                          ),
                        );
                      },
                    ),

                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: Responsive.isMobile(context) ? 120 : 40,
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

  Widget _wrapResponsive(Widget child) {
    if (Responsive.isMobile(context)) {
      return child;
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: Responsive.contentMaxWidth,
        ),
        child: child,
      ),
    );
  }

  Widget _buildErrorState(AppPalette colors, [String? errorText]) {
    return AppErrorState(
      type: mapExceptionToErrorType(errorText),
      messageOverride: errorText,
      onRetry: _refreshTopAnime,
    );
  }

  /// 1. ЕҢ ЖОҒАРҒЫ БАСТЫ HERO КАРУСЕЛЬ (Netflix стиліндегі 800ms Cross-Fade, статикалық түймелер мен градиент)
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

          // 2. ФОНҒА БІРКЕЛКІ ҰЛАСАТЫН ГРАДИЕНТ
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.20, 0.50, 0.78, 1.0],
                    colors: [
                      colors.bg.withValues(alpha: colors.isDark ? 0.60 : 0.86),
                      Colors.transparent,
                      colors.bg.withValues(alpha: 0.55),
                      colors.bg.withValues(alpha: 0.94),
                      colors.bg,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Планшет/десктопта сол жақтағы мәтін мен түймелер анық оқылуы үшін қосымша горизонталды градиент
          if (!isMobile)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      stops: const [0.0, 0.45, 0.85],
                      colors: [
                        colors.bg.withValues(alpha: 0.92),
                        colors.bg.withValues(alpha: 0.50),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 3. ЖОҒАРҒЫ СТАТИКАЛЫҚ НАВИГАЦИЯ (Тек мобильді және планшетте, ПК >= 1100 кезінде MainShell Top Sticky Navbar шығады)
          if (!Responsive.isDesktop(context))
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: EdgeInsets.only(
                  top: topPadding + 6,
                  left: 18,
                  right: 12,
                  bottom: 10,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'あ',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.tr('nav_home'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          color: colors.primaryText,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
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
                                width: 44,
                                height: 44,
                                child: Center(
                                  child: Badge(
                                    isLabelVisible: ongoingCount > 0,
                                    smallSize: 8,
                                    backgroundColor: AppColors.navPillRed,
                                    child: Icon(
                                      Icons.notifications_none_rounded,
                                      color: colors.primaryText,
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

          // 4. ЖОҒАРҒЫ СТАТИКАЛЫҚ БЕЙДЖДЕР (Телефонда орнында қатып тұрады)
          if (isMobile)
            Positioned(
              top: topPadding + 60,
              left: 20,
              child: _buildHeroScoreBadges(currentAnime),
            ),

          // 5. ТӨМЕНГІ АҚПАРАТ ЖӘНЕ "КӨРУ" ТҮЙМЕСІ (ОРНЫНДА ҚАТЫП ТҰРАДЫ, ЕШҚАШАН СЫРҒЫМАЙДЫ)
          Positioned(
            left: Responsive.horizontalPagePadding(context),
            right: Responsive.horizontalPagePadding(context),
            bottom: isMobile ? 12 : 28,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isMobile ? double.infinity : 540,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isMobile) ...[
                      _buildHeroScoreBadges(currentAnime),
                      const SizedBox(height: 10),
                    ],
                    // Аниме атауы, жанрлары, сипаттамасы (Cross-Dissolve мәтін жаңаруы)
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 350),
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
                            '${currentAnime.id}_$_currentHeroPage'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (currentAnime.genres.isNotEmpty)
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: currentAnime.genres.take(3).map((g) {
                                  final localized =
                                      AppLocalizations.displayGenre(g);
                                  return PremiumBounceButton(
                                    onTap: () => _openGenreDetail(g, localized),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.secondarySurface
                                            .withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: colors.border,
                                          width: 1,
                                        ),
                                      ),
                                      child: Text(
                                        localized,
                                        style: GoogleFonts.lato(
                                          color: colors.secondaryText,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            const SizedBox(height: 10),
                            Builder(
                              builder: (context) {
                                final art = _heroArtworks[currentAnime.id];
                                final logoUrl =
                                    ApiService.webSafeLogoUrl(art?.logoUrl);
                                if (logoUrl.isNotEmpty &&
                                    !_failedHeroLogos.contains(logoUrl)) {
                                  return ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: isMobile ? 74 : 98,
                                      maxWidth: isMobile ? 260 : 390,
                                    ),
                                    child: Image.network(
                                      logoUrl,
                                      height: isMobile ? 74 : 98,
                                      cacheWidth: 640,
                                      fit: BoxFit.contain,
                                      alignment: Alignment.centerLeft,
                                      filterQuality: FilterQuality.medium,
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
                                          maxLines: isMobile ? 2 : 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.montserrat(
                                            color: colors.primaryText,
                                            fontSize: isMobile ? 25 : 28,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.3,
                                            height: 1.18,
                                          ),
                                        );
                                      },
                                    ),
                                  );
                                }
                                return Text(
                                  currentAnime.displayTitle(),
                                  maxLines: isMobile ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.montserrat(
                                    color: colors.primaryText,
                                    fontSize: isMobile ? 25 : 28,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    height: 1.18,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${currentAnime.year} • ${currentAnime.studio} • ${AppLocalizations.formatEpisodes(currentAnime.computedEpisodes)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.lato(
                                color: colors.secondaryText,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            // ПК/Планшетте 3 жолды қысқа сипаттама (TextOverflow.ellipsis)
                            if (!isMobile &&
                                currentAnime.synopsis.trim().isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                currentAnime.synopsis.trim(),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.lato(
                                  color: Colors.white.withValues(alpha: 0.84),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w400,
                                  height: 1.48,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: isMobile ? 14 : 16),

                    // "КӨРУ" (PLAY) ЖӘНЕ "+ ТІЗІМГЕ" ТҮЙМЕЛЕРІ
                    if (isMobile)
                      Row(
                        children: [
                          Expanded(
                            child: PremiumBounceButton(
                              onTap: () => _openPlayer(currentAnime),
                              child: Container(
                                height: 50,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      AppColors.accent,
                                      AppColors.accentMidDark,
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.accentLight
                                        .withValues(alpha: 0.35),
                                    width: 1,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.accent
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
                                      size: 26,
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        context.tr('btn_watch'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.lato(
                                          color: Colors.white,
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.2,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          _buildBookmarkIconButton(currentAnime, size: 50),
                        ],
                      )
                    else
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          PremiumBounceButton(
                            onTap: () => _openPlayer(currentAnime),
                            child: Container(
                              height: 50,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 24),
                              decoration: BoxDecoration(
                                color: const Color(0xFF910029),
                                borderRadius: BorderRadius.circular(14),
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
                                  const SizedBox(width: 8),
                                  Text(
                                    context.tr('btn_watch'),
                                    style: GoogleFonts.lato(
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
                                child: Container(
                                  height: 50,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSaved
                                        ? const Color(0xFF910029)
                                            .withValues(alpha: 0.26)
                                        : const Color(0xFF141418)
                                            .withValues(alpha: 0.88),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isSaved
                                          ? const Color(0xFF910029)
                                          : Colors.white
                                              .withValues(alpha: 0.22),
                                      width: 1.2,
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
                                      const SizedBox(width: 6),
                                      Text(
                                        isSaved ? 'Тізімде' : '+ Тізімге',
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
                    SizedBox(height: isMobile ? 14 : 10),

                    // Карусель индикаторы (Сызықшалар)
                    Row(
                      mainAxisAlignment: isMobile
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: List.generate(heroList.length, (idx) {
                        final bool isSelected = _currentHeroPage == idx;
                        return PremiumBounceButton(
                          onTap: () {
                            if (!_heroPageController.hasClients ||
                                _heroPageController.positions.length != 1) {
                              return;
                            }
                            final int currentRaw =
                                _heroPageController.page?.round() ??
                                    _currentPage;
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
          ),
        ],
      ),
    );
  }

  Widget _buildHeroScoreBadges(AnimeModel currentAnime) {
    final colors = AppColors.of(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: Wrap(
        key: ValueKey<int>(_currentHeroPage),
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: colors.secondarySurface.withValues(alpha: 0.90),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: colors.border,
                width: 1,
              ),
            ),
            child: Text(
              '#${_currentHeroPage + 1} ${AppLocalizations.t('hero_top_anime')}',
              style: GoogleFonts.lato(
                color: colors.primaryText,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 9,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: colors.card.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: colors.border,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.star_rounded,
                  color: AppColors.ratingStar,
                  size: 14,
                ),
                const SizedBox(width: 4),
                Text(
                  currentAnime.rating.toStringAsFixed(2),
                  style: GoogleFonts.lato(
                    color: colors.primaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Жеке Hero артқы фон суреті (Расталған TMDB 4K `backdropUrl`, болмаса AniList `bannerImage` / `posterUrl`)
  Widget _buildHeroBackgroundImage(AnimeModel anime) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final art = _heroArtworks[anime.id];
    final String heroImageUrl = (art != null && art.hasConfirmedTmdbBackdrop)
        ? art.backdropUrl.trim()
        : (anime.coverUrl.trim().isNotEmpty
            ? anime.coverUrl.trim()
            : anime.posterUrl.trim());

    if (heroImageUrl.isEmpty) {
      return const PosterShimmerPlaceholder();
    }

    return CachedNetworkImage(
      imageUrl: heroImageUrl,
      fit: BoxFit.cover,
      memCacheWidth: isMobile ? 1080 : 1920,
      fadeInDuration: const Duration(milliseconds: 260),
      filterQuality: FilterQuality.medium,
      alignment: Alignment.center,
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title: sectionTitle,
          subtitle: context.tr('btn_more'),
          colors: colors,
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: sectionHeight,
          child: FutureBuilder<List<AnimeModel>>(
            future: _moviesFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return _buildGenreLoadingSkeleton(colors);
              }

              final List<AnimeModel> movies = snapshot.data ?? [];
              if (movies.isEmpty) {
                return const SizedBox.shrink();
              }

              return _DesktopHoverHorizontalCarousel(
                height: sectionHeight,
                horizontalPadding: hPad,
                itemCount: movies.length,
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
          ),
        ),
      ],
    );
  }

  /// Жанр қатары (сол жақта локализацияланған атауы, оң жақта "Толығырақ >", көлденең 15 карточкаға дейін)
  Widget _buildHomeGenreRow(
    HomeGenreRow row,
    AppPalette colors,
  ) {
    final double sectionHeight = Responsive.horizontalSectionHeight(context);
    final double hPad = Responsive.horizontalPagePadding(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title: row.title,
          subtitle: context.tr('btn_more'),
          colors: colors,
          onMoreTap: () => _openGenreDetail(row.genreKey, row.title),
        ),
        const SizedBox(height: 14),
        _DesktopHoverHorizontalCarousel(
          height: sectionHeight,
          horizontalPadding: hPad,
          itemCount: row.items.length,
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
        ),
      ],
    );
  }

  /// Әр 2 жанр қатарынан кейін шығатын Промо (Spotlight) Баннер
  Widget _buildSpotlightBanner(AnimeModel anime, AppPalette colors) {
    final bool isMobile = Responsive.isMobile(context);
    final double bannerHeight = isMobile ? 240.0 : 250.0;

    final Widget bannerCard = PremiumBounceButton(
      onTap: () => _openAnimeDetail(anime),
      child: Container(
        height: bannerHeight,
        width: double.infinity,
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CachedNetworkImage(
              imageUrl: anime.coverUrl,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
              placeholder: (context, url) => const PosterShimmerPlaceholder(),
              errorWidget: (context, url, error) => Container(
                color: colors.shimmerBase,
                alignment: Alignment.center,
                child: Icon(
                  Icons.broken_image_outlined,
                  color: colors.secondaryText,
                  size: 32,
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.25, 0.65, 1.0],
                    colors: [
                      Colors.transparent,
                      colors.card.withValues(alpha: 0.35),
                      colors.card.withValues(alpha: 0.88),
                      colors.card,
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color:
                              colors.secondarySurface.withValues(alpha: 0.90),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: colors.border,
                            width: 1,
                          ),
                        ),
                        child: Text(
                          AppLocalizations.t('promo_featured'),
                          style: GoogleFonts.lato(
                            color: colors.primaryText,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.card.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: colors.border,
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              color: AppColors.ratingStar,
                              size: 13,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              anime.rating > 0
                                  ? anime.rating.toStringAsFixed(1)
                                  : 'N/A',
                              style: GoogleFonts.lato(
                                color: colors.primaryText,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    anime.displayTitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.montserrat(
                      color: colors.primaryText,
                      fontSize: isMobile ? 19 : 21,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    anime.synopsis,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.lato(
                      color: colors.secondaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 12),
                  PremiumBounceButton(
                    onTap: () => _openAnimeDetail(anime),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: colors.border,
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            AppLocalizations.t('see_all'),
                            style: GoogleFonts.lato(
                              color: colors.primaryText,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            color: colors.primaryText,
                            size: 12,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (isMobile) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: bannerCard,
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: bannerCard,
        ),
      ),
    );
  }

  Widget _buildGenreFeedShimmer(AppPalette colors) {
    final double sectionHeight = Responsive.horizontalSectionHeight(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(2, (idx) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: ShimmerBox(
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
    final double skeletonWidth =
        isMobile ? 140.0 : Responsive.horizontalPosterWidth(context);

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 4,
      itemBuilder: (context, index) {
        return Padding(
          padding: EdgeInsets.only(right: index == 3 ? 0 : 14),
          child: Container(
            width: skeletonWidth,
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colors.border,
                width: 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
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

  /// 3. "Қазір танымал" постер карточкасы (ПК-да hover scale 1.03 және #910029 жиек анимациясымен)
  Widget _buildPopularPosterCard({
    required AnimeModel anime,
    required int? rank,
    required AppPalette colors,
  }) {
    final double cardWidth = Responsive.horizontalPosterWidth(context);

    return _HoverScalePosterCard(
      width: cardWidth,
      onTap: () => _openAnimeDetail(anime),
      title: anime.displayTitle(),
      subtitle: anime.formatLabel,
      posterUrl: anime.posterUrl,
      rating: anime.rating,
      bottomBadge: rank != null
          ? '${AppLocalizations.t('badge_top')} #$rank'
          : anime.formatLabel,
      colors: colors,
    );
  }

  Widget _buildBookmarkIconButton(AnimeModel anime, {double size = 36}) {
    return ValueListenableBuilder<List<AnimeModel>>(
      valueListenable: savedAnimeNotifier,
      builder: (context, _, __) {
        final bool isSaved = BookmarkManager.isSaved(anime.id);

        return PremiumBounceButton(
          onTap: () {
            BookmarkManager.toggleSave(anime);
            _showNotice(
              !isSaved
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
          child: Builder(
            builder: (context) {
              final palette = AppColors.of(context);
              return Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: palette.secondarySurface.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(size * 0.28),
                  border: Border.all(
                    color: isSaved ? AppColors.accent : palette.border,
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (child, anim) =>
                      ScaleTransition(scale: anim, child: child),
                  child: Icon(
                    isSaved
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    key: ValueKey<bool>(isSaved),
                    color: isSaved ? AppColors.accent : palette.primaryText,
                    size: size * 0.52,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader({
    required String title,
    String? subtitle,
    required AppPalette colors,
    VoidCallback? onMoreTap,
  }) {
    final String resolvedSubtitle = subtitle ?? AppLocalizations.t('btn_more');
    final double hPad = Responsive.horizontalPagePadding(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.montserrat(
                color: colors.primaryText,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
          ),
          const SizedBox(width: 8),
          PremiumBounceButton(
            onTap: onMoreTap ??
                () => _showNotice(
                      AppLocalizations.tp(
                        'opening_section_toast',
                        {'title': title},
                      ),
                    ),
            child: Text(
              resolvedSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.lato(
                color: colors.secondaryText,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// ПК/Планшетте горизонталь қатарлардың үстіне меңзерді апарғанда (hover)
/// сол және оң жақ шетінен `<` және `>` жылжыту батырмаларын көрсететін карусель.
class _DesktopHoverHorizontalCarousel extends StatefulWidget {
  const _DesktopHoverHorizontalCarousel({
    required this.height,
    required this.horizontalPadding,
    required this.itemCount,
    required this.itemBuilder,
  });

  final double height;
  final double horizontalPadding;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<_DesktopHoverHorizontalCarousel> createState() =>
      _DesktopHoverHorizontalCarouselState();
}

class _DesktopHoverHorizontalCarouselState
    extends State<_DesktopHoverHorizontalCarousel> {
  final ScrollController _controller = ScrollController();
  bool _isHovered = false;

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
    final bool isMobile = Responsive.isMobile(context);
    final Widget list = SizedBox(
      height: widget.height,
      child: ListView.builder(
        controller: _controller,
        padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: widget.itemCount,
        itemBuilder: widget.itemBuilder,
      ),
    );

    if (isMobile) {
      return list;
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            list,
            Positioned(
              left: 8,
              child: AnimatedOpacity(
                opacity: _isHovered ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !_isHovered,
                  child: _buildArrowButton(
                    icon: Icons.chevron_left_rounded,
                    onTap: () => _scrollBy(-580),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              child: AnimatedOpacity(
                opacity: _isHovered ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !_isHovered,
                  child: _buildArrowButton(
                    icon: Icons.chevron_right_rounded,
                    onTap: () => _scrollBy(580),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildArrowButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return PremiumBounceButton(
      onTap: onTap,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: const Color(0xFF0A0A0A).withValues(alpha: 0.88),
          shape: BoxShape.circle,
          border: Border.all(
            color: const Color(0xFF910029).withValues(alpha: 0.85),
            width: 1.4,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          color: Colors.white,
          size: 26,
        ),
      ),
    );
  }
}

/// ПК-да карточканың үстіне меңзерді апарғанда (hover) жұмсақ үлкею (`scale: 1.03`)
/// және `#910029` жұқа жиек (border) анимациясын беретін постер карточкасы.
class _HoverScalePosterCard extends StatefulWidget {
  const _HoverScalePosterCard({
    required this.width,
    required this.onTap,
    required this.title,
    required this.subtitle,
    required this.posterUrl,
    required this.rating,
    required this.bottomBadge,
    required this.colors,
  });

  final double width;
  final VoidCallback onTap;
  final String title;
  final String subtitle;
  final String posterUrl;
  final double rating;
  final String bottomBadge;
  final AppPalette colors;

  @override
  State<_HoverScalePosterCard> createState() => _HoverScalePosterCardState();
}

class _HoverScalePosterCardState extends State<_HoverScalePosterCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedScale(
        scale: _isHovered ? 1.03 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: PremiumBounceButton(
          onTap: widget.onTap,
          child: SizedBox(
            width: widget.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: widget.width,
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _isHovered
                            ? const Color(0xFF910029)
                            : colors.border,
                        width: _isHovered ? 1.6 : 1.0,
                      ),
                      boxShadow: _isHovered
                          ? [
                              BoxShadow(
                                color: const Color(0xFF910029)
                                    .withValues(alpha: 0.32),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ]
                          : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CachedNetworkImage(
                            imageUrl: widget.posterUrl,
                            fit: BoxFit.cover,
                            memCacheWidth: 400,
                            fadeInDuration: const Duration(milliseconds: 220),
                            filterQuality: FilterQuality.medium,
                            alignment: Alignment.center,
                            placeholder: (context, url) =>
                                const PosterShimmerPlaceholder(),
                            errorWidget: (context, url, error) => Container(
                              color: colors.shimmerBase,
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.broken_image_outlined,
                                color: colors.secondaryText,
                                size: 32,
                              ),
                            ),
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.35, 0.7, 1.0],
                                colors: [
                                  Colors.black.withValues(alpha: 0.40),
                                  Colors.transparent,
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.78),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.star_rounded,
                                    color: AppColors.ratingStar,
                                    size: 13,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    widget.rating.toStringAsFixed(1),
                                    style: GoogleFonts.lato(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 8,
                            right: 8,
                            bottom: 8,
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.76),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  widget.bottomBadge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.lato(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: _isHovered ? Colors.white : colors.primaryText,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: colors.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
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
