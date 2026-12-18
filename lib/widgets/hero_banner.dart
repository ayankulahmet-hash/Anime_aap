import 'dart:async';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../models/anime.dart';
import '../utils/platform_layout.dart';
import 'genre_chip.dart';
import 'micro_feedback.dart';
import 'premium_bounce_button.dart';
import 'shimmer_skeleton.dart';

/// Apple TV+ стиліндегі 4K Hero Banner:
/// - `width >= 600` (Планшет / Ноутбук / ПК): 100% толық енді 4K `backdropUrl`,
///   тек сол жақ (`Colors.black.withOpacity(0.82)` → `transparent`) және төменгі `#000000` градиент,
///   оң жақта артық слайдерсіз кейіпкерлер анық көрінеді; сол жақта PNG `logoUrl`, бір жолдық мета-ақпарат,
///   2–3 жолдық сипаттама, `#910029` `▶ Көру` және әйнек-мөлдір `+ Тізімге` батырмасы.
/// - `width < 600` (Телефон): мобильді нұсқа өзгеріссіз сақталады.
class HeroBanner extends StatefulWidget {
  const HeroBanner({
    super.key,
    required this.anime,
    this.onWatch,
    this.onEpisodeTap,
    this.seasonNumber = 1,
    this.showEpisodeStills = true,
  });

  final Anime anime;
  final VoidCallback? onWatch;
  final void Function(int episodeNumber)? onEpisodeTap;
  final int seasonNumber;
  final bool showEpisodeStills;

  @override
  State<HeroBanner> createState() => _HeroBannerState();
}

class _HeroBannerState extends State<HeroBanner> {
  AnimeArtworkData? _artwork;
  bool _logoLoadError = false;

  @override
  void initState() {
    super.initState();
    _artwork = ApiService.getCachedArtwork(
      widget.anime.id,
      title: widget.anime.title,
    );
    _loadArtwork();
  }

  @override
  void didUpdateWidget(covariant HeroBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.anime.id != widget.anime.id ||
        oldWidget.anime.title != widget.anime.title) {
      _logoLoadError = false;
      _artwork = ApiService.getCachedArtwork(
        widget.anime.id,
        title: widget.anime.title,
      );
      _loadArtwork();
    }
  }

  Future<void> _loadArtwork() async {
    final effectiveTitle = widget.anime.title.trim().isNotEmpty
        ? widget.anime.title.trim()
        : (widget.anime.englishTitle.trim().isNotEmpty
            ? widget.anime.englishTitle.trim()
            : widget.anime.romajiTitle.trim());
    final res = await ApiService.fetchAnimeArtwork(
      animeId: widget.anime.id,
      title: effectiveTitle,
      englishTitle: widget.anime.englishTitle,
      romajiTitle: widget.anime.romajiTitle,
      russianTitle: widget.anime.titleRu,
    );
    if (!mounted || res == null) return;
    setState(() {
      _artwork = res;
    });
  }

  String _resolvedBackdropUrl({required bool isMobile}) {
    if (isMobile) {
      // Телефонда (< 600px) тік постер үшін жеңіл w500 қолданылады
      if (widget.anime.posterUrl.trim().isNotEmpty) {
        return ApiService.tmdbSizedImageUrl(
          widget.anime.posterUrl.trim(),
          size: 'w500',
        );
      }
      if (_artwork != null && _artwork!.posterUrl.trim().isNotEmpty) {
        return ApiService.tmdbSizedImageUrl(
          _artwork!.posterUrl.trim(),
          size: 'w500',
        );
      }
      return ApiService.tmdbSizedImageUrl(
        widget.anime.coverUrl.trim(),
        size: 'w780',
      );
    }
    if (_artwork != null && _artwork!.hasTmdbBackdrop) {
      return ApiService.tmdbSizedImageUrl(
        _artwork!.backdropUrl.trim(),
        size: 'w1280',
      );
    }
    if (ApiService.isCleanOfficialImageUrl(widget.anime.coverUrl)) {
      return ApiService.tmdbSizedImageUrl(
        widget.anime.coverUrl.trim(),
        size: 'w1280',
      );
    }
    if (widget.anime.coverUrl.trim().isNotEmpty) {
      return ApiService.tmdbSizedImageUrl(
        widget.anime.coverUrl.trim(),
        size: 'w1280',
      );
    }
    return ApiService.tmdbSizedImageUrl(
      widget.anime.posterUrl.trim(),
      size: 'w500',
    );
  }

  String get _resolvedLogoUrl {
    if (_logoLoadError) return '';
    return ApiService.webSafeLogoUrl(_artwork?.logoUrl);
  }

  double get _resolvedRating {
    if (widget.anime.rating > 0) return widget.anime.rating;
    if ((_artwork?.rating ?? 0) > 0) return _artwork!.rating;
    return 9.0;
  }

  String _inferAgeRating() {
    final lowerGenres = widget.anime.genres.map((g) => g.toLowerCase()).toSet();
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

  List<AnimeEpisodeStill> get _resolvedStills {
    final items = _artwork?.episodeStillItems ?? const [];
    if (items.isNotEmpty) return items.take(3).toList();
    final urls = _artwork?.episodeStills ?? const [];
    if (urls.isNotEmpty) {
      return List<AnimeEpisodeStill>.generate(
        urls.take(3).length,
        (i) => AnimeEpisodeStill(
          episodeNumber: i + 1,
          title: AppLocalizations.tp('episode_item_title', {'num': '${i + 1}'}),
          stillUrl: urls[i],
        ),
      );
    }
    return const [];
  }

  Widget _buildHeroImageWithProxyFallback({
    required String url,
    required int memCacheWidth,
    required Alignment alignment,
  }) {
    final String clean = url.trim().replaceFirst('http://', 'https://');
    if (clean.isEmpty) {
      return Container(color: const Color(0xFF0A0A0D));
    }
    return CachedNetworkImage(
      imageUrl: clean,
      fit: BoxFit.cover,
      memCacheWidth: memCacheWidth,
      fadeInDuration: const Duration(milliseconds: 200),
      filterQuality: FilterQuality.medium,
      alignment: alignment,
      placeholder: (context, _) => const PosterShimmerPlaceholder(),
      errorWidget: (context, _, __) {
        if (kIsWeb && !clean.contains('/api/image-proxy')) {
          final String proxyUrl = ApiService.proxiedImageUrl(clean);
          if (proxyUrl.isNotEmpty) {
            return CachedNetworkImage(
              imageUrl: proxyUrl,
              fit: BoxFit.cover,
              memCacheWidth: memCacheWidth,
              fadeInDuration: const Duration(milliseconds: 180),
              filterQuality: FilterQuality.medium,
              alignment: alignment,
              placeholder: (context, _) => const PosterShimmerPlaceholder(),
              errorWidget: (context, _, __) =>
                  Container(color: const Color(0xFF0A0A0D)),
            );
          }
        }
        return Container(color: const Color(0xFF0A0A0D));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final String backdropUrl = _resolvedBackdropUrl(isMobile: isMobile);
    final String logoUrl = _resolvedLogoUrl;
    final double ratingVal = _resolvedRating;
    final String rawDesc = widget.anime.displayDescription().trim();
    final String synopsisText = rawDesc.isNotEmpty
        ? rawDesc
        : widget.anime.displayTitle();

    if (!isMobile) {
      return _buildWideAppleTvHero(
        context: context,
        backdropUrl: backdropUrl,
        logoUrl: logoUrl,
        ratingVal: ratingVal,
        synopsisText: synopsisText,
      );
    }

    final List<AnimeEpisodeStill> stills =
        widget.showEpisodeStills ? _resolvedStills : const [];
    final String seasonText = AppLocalizations.tp(
      'season_label_num',
      {'num': '${widget.seasonNumber}'},
    );

    final double compactHeroHeight =
        (MediaQuery.sizeOf(context).height * 0.50).clamp(400.0, 460.0);

    return ClipRect(
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(
          minHeight: compactHeroHeight,
        ),
        decoration: const BoxDecoration(
          color: Color(0xFF000000),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: _buildHeroImageWithProxyFallback(
                url: backdropUrl,
                memCacheWidth: (MediaQuery.sizeOf(context).width *
                        MediaQuery.devicePixelRatioOf(context))
                    .round()
                    .clamp(360, 780),
                alignment: const Alignment(0.0, -0.25),
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: [0.0, 0.42, 0.78, 1.0],
                    colors: [
                      Color(0xFF000000),
                      Color(0xDA000000),
                      Color(0x78000000),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.45, 0.85, 1.0],
                    colors: [
                      Color(0x44000000),
                      Colors.transparent,
                      Color(0xCC000000),
                      Color(0xFF000000),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildMobileContent(
                    context: context,
                    seasonText: seasonText,
                    logoUrl: logoUrl,
                    ratingVal: ratingVal,
                    synopsisText: synopsisText,
                  ),
                  if (stills.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _buildMobileEpisodeStillsStrip(stills),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWideAppleTvHero({
    required BuildContext context,
    required String backdropUrl,
    required String logoUrl,
    required double ratingVal,
    required String synopsisText,
  }) {
    final List<String> metaParts = [
      if (widget.anime.year.trim().isNotEmpty) widget.anime.year.trim(),
      _inferAgeRating(),
      AppLocalizations.formatEpisodes(widget.anime.computedEpisodes),
      if (widget.anime.genres.isNotEmpty)
        widget.anime.genres
            .take(3)
            .map(AppLocalizations.displayGenre)
            .join(', '),
    ];

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 760),
      color: const Color(0xFF000000),
      child: Stack(
        children: [
          Positioned.fill(
            child: _buildHeroImageWithProxyFallback(
              url: backdropUrl,
              memCacheWidth: 1280,
              alignment: Alignment.centerRight,
            ),
          ),
          // Сол жақ градиент (0.82 -> transparent) — оң жақтағы кейіпкерлер анық көрінеді
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: const [0.0, 0.34, 0.62, 1.0],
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
          ),
          // Төменгі 35–40% аймақта #000000 фонға жұмсақ сіңетін градиент
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.18, 0.58, 0.78, 0.92, 1.0],
                    colors: [
                      Colors.black.withValues(alpha: 0.42),
                      Colors.transparent,
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.62),
                      Colors.black.withValues(alpha: 0.92),
                      const Color(0xFF000000),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(48, 96, 48, 48),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (logoUrl.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxHeight: 102,
                          maxWidth: 420,
                        ),
                        child: Image.network(
                          logoUrl,
                          height: 92,
                          cacheWidth: 680,
                          fit: BoxFit.contain,
                          alignment: Alignment.centerLeft,
                          filterQuality: FilterQuality.high,
                          errorBuilder: (_, __, ___) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted && !_logoLoadError) {
                                setState(() => _logoLoadError = true);
                              }
                            });
                            return _buildWideFallbackTitle();
                          },
                        ),
                      )
                    else
                      _buildWideFallbackTitle(),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          metaParts.join('  |  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.lato(
                            color: Colors.white.withValues(alpha: 0.86),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.1,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              color: AppColors.ratingStar,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              ratingVal.toStringAsFixed(1),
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
                    const SizedBox(height: 14),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Text(
                        synopsisText,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.lato(
                          color: Colors.white.withValues(alpha: 0.84),
                          fontSize: 14.5,
                          fontWeight: FontWeight.w400,
                          height: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        PremiumBounceButton(
                          onTap: widget.onWatch ?? () {},
                          child: Container(
                            height: 48,
                            padding: const EdgeInsets.symmetric(horizontal: 24),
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
                                  size: 22,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  AppLocalizations.t('btn_watch'),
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
                                BookmarkManager.isSaved(widget.anime.id);
                            return PremiumBounceButton(
                              onTap: () =>
                                  BookmarkManager.toggleSave(widget.anime),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: BackdropFilter(
                                  filter: ImageFilter.blur(
                                    sigmaX: 14,
                                    sigmaY: 14,
                                  ),
                                  child: Container(
                                    height: 48,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSaved
                                          ? const Color(0xFF910029)
                                              .withValues(alpha: 0.30)
                                          : Colors.white
                                              .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(12),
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
                                        AnimatedBookmarkIcon(
                                          isSaved: isSaved,
                                          size: 19,
                                          savedColor: Colors.white,
                                          unsavedColor: Colors.white,
                                        ),
                                        const SizedBox(width: 6),
                                        AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          child: Text(
                                            isSaved
                                                ? '${AppLocalizations.t('saved_short')} ✓'
                                                : AppLocalizations.t(
                                                    'add_to_list_short',
                                                  ),
                                            key: ValueKey<bool>(isSaved),
                                            style: GoogleFonts.lato(
                                              color: Colors.white,
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                            ),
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
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWideFallbackTitle() {
    return Text(
      widget.anime.displayTitle(),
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

  Widget _buildMobileContent({
    required BuildContext context,
    required String seasonText,
    required String logoUrl,
    required double ratingVal,
    required String synopsisText,
  }) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.0, 0.06),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              ),
            ),
            child: child,
          ),
        );
      },
      child: Column(
        key: ValueKey<String>('hero_mobile_content_${widget.anime.id}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF910029),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  seasonText.toUpperCase(),
                  style: GoogleFonts.lato(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(8),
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
                      size: 15,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${ratingVal.toStringAsFixed(1)}/10',
                      style: GoogleFonts.lato(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              for (final g in widget.anime.genres.take(2))
                GenreChip(label: AppLocalizations.displayGenre(g)),
            ],
          ),
          const SizedBox(height: 14),
          if (logoUrl.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(
                maxHeight: 76,
                maxWidth: 270,
              ),
              child: Image.network(
                logoUrl,
                height: 76,
                cacheWidth: 600,
                fit: BoxFit.contain,
                alignment: Alignment.centerLeft,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_logoLoadError) {
                      setState(() => _logoLoadError = true);
                    }
                  });
                  return _buildMobileFallbackTitle();
                },
              ),
            )
          else
            _buildMobileFallbackTitle(),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text(
              synopsisText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.lato(
                color: Colors.white.withValues(alpha: 0.84),
                fontSize: 13,
                fontWeight: FontWeight.w400,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: PremiumBounceButton(
                  onTap: widget.onWatch ?? () {},
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF910029),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF910029).withValues(alpha: 0.45),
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
                          size: 22,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            AppLocalizations.t('btn_watch'),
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
                  final bool isSaved = BookmarkManager.isSaved(widget.anime.id);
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
                        onTap: () => BookmarkManager.toggleSave(widget.anime),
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
                              width: 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: AnimatedBookmarkIcon(
                            isSaved: isSaved,
                            size: 22,
                            savedColor: const Color(0xFF910029),
                            unsavedColor: Colors.white,
                          ),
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

  Widget _buildMobileFallbackTitle() {
    return Text(
      widget.anime.displayTitle(),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.montserrat(
        color: Colors.white,
        fontSize: 24,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
        height: 1.15,
      ),
    );
  }

  Widget _buildMobileEpisodeStillsStrip(List<AnimeEpisodeStill> stills) {
    return SizedBox(
      height: 94,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: stills.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) => SizedBox(
          width: 168,
          child: _buildStillCard(stills[index], height: 94),
        ),
      ),
    );
  }

  Widget _buildStillCard(AnimeEpisodeStill item, {required double height}) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    return PremiumBounceButton(
      onTap: () {
        if (widget.onEpisodeTap != null) {
          widget.onEpisodeTap!(item.episodeNumber);
        } else if (widget.onWatch != null) {
          widget.onWatch!();
        }
      },
      child: Container(
        height: height,
        width: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFF141418),
          borderRadius:
              isMobile ? BorderRadius.zero : BorderRadius.circular(12),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 1,
          ),
        ),
        clipBehavior: isMobile ? Clip.hardEdge : Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CachedNetworkImage(
              imageUrl: item.stillUrl,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
              placeholder: (context, url) => const PosterShimmerPlaceholder(),
              errorWidget: (context, url, error) => Container(
                color: const Color(0xFF1A1A1F),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x22000000),
                    Color(0xCC000000),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF910029),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          AppLocalizations.tp(
                            'episode_badge_upper',
                            {'num': '${item.episodeNumber}'},
                          ),
                          style: GoogleFonts.lato(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.lato(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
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
}
