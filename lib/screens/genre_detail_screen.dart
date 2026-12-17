import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../core/theme/app_theme.dart';
import '../data/anime_repository.dart';
import '../models/anime_model.dart';
import '../utils/platform_layout.dart';
import '../widgets/arigato_header.dart';
import '../widgets/category_overlay.dart';
import '../widgets/popular_card.dart';
import '../widgets/screen_skeletons.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_detail_screen.dart';
import 'anime_player_screen.dart';

/// Жанр бойынша толық тізім экраны (Genre / Category Detail Screen):
/// - Кең экран (`shortestSide >= 600`): Бірыңғай 70px `ArigatoWebTopNavbar`,
///   жоғарыда ортада үлкен жанр стикері + жанр атауы + ұраны, астында ірілеу (`maxCrossAxisExtent: 235`)
///   тік 90° (`BorderRadius.zero`) `PopularCard` торы.
/// - Мобильді (`shortestSide < 600`): мобильді нұсқа өзгеріссіз сақталады.
class GenreDetailScreen extends StatefulWidget {
  const GenreDetailScreen({
    super.key,
    required this.genre,
    required this.title,
  });

  /// API-ге жіберілетін ағылшынша жанр атауы (мысалы, "Action", "Sports")
  final String genre;

  /// Экран тақырыбына шығатын қазақша атауы (мысалы, "Экшен", "Спорт")
  final String title;

  @override
  State<GenreDetailScreen> createState() => _GenreDetailScreenState();
}

class _GenreDetailScreenState extends State<GenreDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<bool> _isScrolledNotifier = ValueNotifier<bool>(false);

  final List<AnimeModel> _items = [];
  int _currentPage = 1;
  bool _hasNextPage = true;
  bool _isInitialLoading = true;
  bool _isLoadingMore = false;
  String? _initialError;
  String? _loadMoreError;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadInitialPage();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _isScrolledNotifier.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final bool scrolled = position.pixels > 24;
    if (_isScrolledNotifier.value != scrolled) {
      _isScrolledNotifier.value = scrolled;
    }
    if (position.pixels >= position.maxScrollExtent - 320) {
      if (!_isInitialLoading &&
          !_isLoadingMore &&
          _hasNextPage &&
          _loadMoreError == null) {
        _loadNextPage();
      }
    }
  }

  Future<void> _loadInitialPage({bool forceRefresh = false}) async {
    setState(() {
      _isInitialLoading = true;
      _initialError = null;
      _loadMoreError = null;
      _currentPage = 1;
    });

    try {
      final canonicalGenre =
          AnimeRepository.normalizeGenreToCanonical(widget.genre);
      final result = await AnimeRepository.fetchAnimeByGenre(
        canonicalGenre,
        page: 1,
        perPage: 30,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(result.items);
        _currentPage = 1;
        _hasNextPage = result.hasNextPage;
        _isInitialLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _initialError = AppLocalizations.t('error_load_data');
        _isInitialLoading = false;
      });
    }
  }

  Future<void> _loadNextPage() async {
    if (_isInitialLoading || _isLoadingMore || !_hasNextPage) return;

    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });

    final int nextPage = _currentPage + 1;
    try {
      final canonicalGenre =
          AnimeRepository.normalizeGenreToCanonical(widget.genre);
      final result = await AnimeRepository.fetchAnimeByGenre(
        canonicalGenre,
        page: nextPage,
        perPage: 30,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(result.items);
        _currentPage = nextPage;
        _hasNextPage = result.hasNextPage;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadMoreError = AppLocalizations.t('error_load_data');
        _isLoadingMore = false;
      });
    }
  }

  void _openAnimeDetail(AnimeModel anime) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimeDetailScreen(
          anime: anime,
          id: anime.id,
          title: anime.displayTitle(),
          posterUrl: anime.imageUrl,
          subtitleInfo:
              '${anime.year} • ${anime.genre} • ${AppLocalizations.formatEpisodes(anime.computedEpisodes)}',
          rating: anime.rating,
        ),
      ),
    );
  }

  void _openAnimePlayer(AnimeModel anime) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimePlayerScreen(
          anime: anime,
          animeTitle: anime.displayTitle(),
          originalTitle: anime.originalTitle,
          russianTitle: anime.targetRussianTitle,
          episodeNumber: 1,
          episodeTitle: AppLocalizations.tp('episode_item_title', {'num': '1'}),
          thumbnailUrl: anime.bannerUrl,
        ),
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
        final bool isMobile = PlatformLayout.isMobileLayout(context);

        if (!isMobile) {
          return _buildWideCategoryPage(context, colors);
        }

        // Мобильді нұсқа (shortestSide < 600) — өзгеріссіз сақталған
        Widget bodyContent;
        if (_isInitialLoading) {
          bodyContent = _buildShimmerGrid(colors);
        } else if (_initialError != null && _items.isEmpty) {
          bodyContent = _buildErrorState(colors, _initialError);
        } else if (_items.isEmpty) {
          bodyContent = _buildEmptyState(colors);
        } else {
          bodyContent = RefreshIndicator(
            color: AppColors.accent,
            backgroundColor: theme.cardColor,
            onRefresh: () => _loadInitialPage(forceRefresh: true),
            child: CustomScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: Responsive.gridMaxExtent(context),
                      childAspectRatio: 2 / 3,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 20,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final anime = _items[index];
                        return _buildMobileAnimeGridCard(
                          anime: anime,
                          colors: colors,
                          keyIndex: index,
                        );
                      },
                      childCount: _items.length,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _buildFooter(colors, true),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          appBar: AppBar(
            backgroundColor: colors.appBar,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(
                height: 1,
                thickness: 1,
                color: colors.navDivider,
              ),
            ),
            leading: PremiumBounceButton(
              onTap: () => Navigator.of(context).pop(),
              child: Center(
                child: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: colors.primaryText,
                  size: 20,
                ),
              ),
            ),
            title: Text(
              AppLocalizations.displayGenre(widget.genre),
              style: AppTheme.heading(
                color: colors.primaryText,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          body: bodyContent,
        );
      },
    );
  }

  /// Кең экранды Категория беті (`shortestSide >= 600`):
  /// Ортада үлкен жанр стикері + атауы + ұраны, астында ірі (`maxCrossAxisExtent: 235`) тік `0px` постер торы.
  Widget _buildWideCategoryPage(BuildContext context, AppPalette colors) {
    final ArigatoGenreInfo genreInfo = ArigatoGenreInfo.resolve(
      widget.genre,
      fallbackTitle: widget.title,
    );

    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Stack(
        children: [
          RefreshIndicator(
            color: AppColors.accent,
            backgroundColor: colors.card,
            onRefresh: () => _loadInitialPage(forceRefresh: true),
            child: CustomScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                // 1. Жоғарғы орталанған жанр стикері + атауы + ұраны
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(48, 110, 48, 36),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: genreInfo.color.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: genreInfo.color.withValues(alpha: 0.65),
                                  width: 1.4,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        genreInfo.color.withValues(alpha: 0.28),
                                    blurRadius: 18,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                genreInfo.icon,
                                size: 28,
                                color: genreInfo.color,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Flexible(
                              child: Text(
                                genreInfo.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.montserrat(
                                  color: Colors.white,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          genreInfo.tagline,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.lato(
                            color: const Color(0xFFA0A0A0),
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // 2. Ірілеу өлшемді (maxCrossAxisExtent: 235), тік 90° (0px) постерлер торы
                if (_isInitialLoading)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(48, 0, 48, 48),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 235,
                        childAspectRatio: 0.56,
                        crossAxisSpacing: 18,
                        mainAxisSpacing: 26,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (_, __) => const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: PosterShimmerPlaceholder()),
                            SizedBox(height: 8),
                            ShimmerBox(height: 14, width: 130),
                            SizedBox(height: 5),
                            ShimmerBox(height: 11, width: 70),
                          ],
                        ),
                        childCount: 12,
                      ),
                    ),
                  )
                else if (_initialError != null && _items.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _buildErrorState(colors, _initialError),
                  )
                else if (_items.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _buildEmptyState(colors),
                  )
                else ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(48, 0, 48, 24),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 235,
                        childAspectRatio: 0.56,
                        crossAxisSpacing: 18,
                        mainAxisSpacing: 26,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final anime = _items[index];
                          return PopularCard(
                            key: ValueKey<String>('genre_${anime.id}_$index'),
                            anime: anime,
                            width: double.infinity,
                            onTap: () => _openAnimeDetail(anime),
                            onWatchNow: () => _openAnimePlayer(anime),
                          );
                        },
                        childCount: _items.length,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _buildFooter(colors, false),
                  ),
                ],
              ],
            ),
          ),

          // 3. Бірыңғай 70px мөлдір жоғарғы панель
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _isScrolledNotifier,
              builder: (context, isScrolled, _) {
                return ArigatoWebTopNavbar(
                  activeSection: ArigatoNavSection.categories,
                  isFrosted: true,
                  onOpenGenre: (selected) {
                    if (AnimeRepository.normalizeGenreToCanonical(
                          selected.apiValue,
                        ).toLowerCase() ==
                        AnimeRepository.normalizeGenreToCanonical(
                          widget.genre,
                        ).toLowerCase()) {
                      return;
                    }
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(
                        builder: (_) => GenreDetailScreen(
                          genre: AnimeRepository.normalizeGenreToCanonical(
                            selected.apiValue,
                          ),
                          title: selected.label,
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(AppPalette colors, bool isMobile) {
    final double bottomPad = isMobile ? 48 : 44;
    if (_isLoadingMore) {
      return Padding(
        padding: EdgeInsets.only(top: 12, bottom: bottomPad),
        child: PosterGridSkeleton(
          isDesktop: !isMobile,
          shrinkWrap: true,
          itemCount: isMobile ? 2 : 5,
          padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 48),
        ),
      );
    }

    if (_loadMoreError != null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _loadMoreError!,
              textAlign: TextAlign.center,
              style: GoogleFonts.lato(
                color: AppColors.danger,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            PremiumBounceButton(
              onTap: _loadNextPage,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  AppLocalizations.t('retry'),
                  style: GoogleFonts.lato(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(height: bottomPad);
  }

  Widget _buildShimmerGrid(AppPalette colors) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 12,
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: Responsive.gridMaxExtent(context),
        childAspectRatio: 2 / 3,
        crossAxisSpacing: 12,
        mainAxisSpacing: 20,
      ),
      itemBuilder: (context, index) {
        return Container(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.border, width: 1),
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
        );
      },
    );
  }

  Widget _buildErrorState(AppPalette colors, String? errorText) {
    return AppErrorState(
      type: mapExceptionToErrorType(errorText),
      messageOverride: errorText,
      onRetry: () => _loadInitialPage(forceRefresh: true),
    );
  }

  Widget _buildEmptyState(AppPalette colors) {
    return AppEmptyState(
      icon: Icons.movie_filter_outlined,
      title: AppLocalizations.t('empty_genre_title'),
      description: AppLocalizations.t('empty_section_subtitle'),
      ctaLabel: AppLocalizations.t('retry'),
      onCta: () => _loadInitialPage(forceRefresh: true),
    );
  }

  Widget _buildMobileAnimeGridCard({
    required AnimeModel anime,
    required AppPalette colors,
    required int keyIndex,
  }) {
    return PremiumEntrance(
      key: ValueKey<String>('${anime.id}_$keyIndex'),
      delay: Duration(milliseconds: (keyIndex % 6) * 28),
      child: PremiumBounceButton(
        onTap: () => _openAnimeDetail(anime),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.shimmerBase,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border, width: 1),
                ),
                clipBehavior: Clip.antiAlias,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CachedNetworkImage(
                        imageUrl: anime.imageUrl,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.high,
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
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.3, 0.65, 1.0],
                              colors: [
                                Colors.black.withValues(alpha: 0.45),
                                Colors.transparent,
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.80),
                              ],
                            ),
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
                                size: 12,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                anime.rating > 0
                                    ? anime.rating.toStringAsFixed(1)
                                    : 'N/A',
                                style: GoogleFonts.lato(
                                  color: Colors.white,
                                  fontSize: 10.5,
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
            ),
            const SizedBox(height: 6),
            Text(
              anime.displayTitle(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.lato(
                color: colors.primaryText,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
