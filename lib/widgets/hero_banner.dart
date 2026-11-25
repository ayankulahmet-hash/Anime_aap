import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../models/anime.dart';
import '../utils/platform_layout.dart';
import 'genre_chip.dart';
import 'premium_bounce_button.dart';
import 'shimmer_skeleton.dart';

/// Netflix / Enjovie стиліндегі 4K Hero Banner:
/// - `/api/animes/:id/artwork` арқылы 4K `backdropUrl`, Fanart.tv мөлдір PNG `logoUrl`,
///   `rating` (`9.0/10`) және 3 HD серия кадрын (`episodeStills`) автоматты жүктейді.
/// - Артқы фонда `backdropUrl` сол жақтан қара градиентпен (`#000000` -> `transparent`) ашылады.
/// - Сол жақта: Сезон белгісі, мөлдір PNG `logoUrl` (`Image.network`, биіктігі 70-110px, `BoxFit.contain`),
///   сипаттама, жұлдызшалы рейтинг (`9.0/10`), `#910029` түсті «Көру» және «+ Тізімге қосу» батырмалары.
/// - Оң жақта (кең экранда) / төменде (мобильді экранда): `episodeStills` ішіндегі 3 HD серия кадры.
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
    if (_artwork != null && _artwork!.hasTmdbBackdrop) {
      return _artwork!.backdropUrl.trim();
    }
    if (ApiService.isTmdbImageUrl(widget.anime.coverUrl)) {
      return widget.anime.coverUrl.trim();
    }
    if (widget.anime.coverUrl.trim().isNotEmpty) {
      return widget.anime.coverUrl.trim();
    }
    return widget.anime.posterUrl.trim();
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

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final List<AnimeEpisodeStill> stills =
        widget.showEpisodeStills ? _resolvedStills : const [];
    final String backdropUrl = _resolvedBackdropUrl(isMobile: isMobile);
    final String logoUrl = _resolvedLogoUrl;
    final double ratingVal = _resolvedRating;
    final String seasonText = AppLocalizations.tp(
      'season_label_num',
      {'num': '${widget.seasonNumber}'},
    );
    final String synopsisText = widget.anime.synopsis.trim().isNotEmpty
        ? widget.anime.synopsis.trim()
        : widget.anime.displayTitle();

    return Padding(
      padding: AppDimens.horizontal,
      child: ClipRRect(
        borderRadius: AppDimens.cardRadius,
        child: Container(
          width: double.infinity,
          constraints: BoxConstraints(
            minHeight: isMobile ? (stills.isNotEmpty ? 430 : 290) : 390,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFF000000),
          ),
          child: Stack(
            children: [
              // 1. 4K / w1280 Backdrop Background
              Positioned.fill(
                child: backdropUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: backdropUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: isMobile ? 1080 : 1920,
                        fadeInDuration: const Duration(milliseconds: 260),
                        filterQuality: FilterQuality.medium,
                        alignment: Alignment.topCenter,
                        placeholder: (context, url) =>
                            const PosterShimmerPlaceholder(),
                        errorWidget: (context, url, error) => Container(
                          color: const Color(0xFF0A0A0D),
                        ),
                      )
                    : Container(color: const Color(0xFF0A0A0D)),
              ),

              // 2. Сол жақтан қара градиент (#000000 -> transparent)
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

              // 3. Төменгі градиент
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
                        Color(0xF5000000),
                      ],
                    ),
                  ),
                ),
              ),

              // 4. Негізгі контент (Кең экранда: Сол жақ ақпарат + Оң жақ 3 HD серия кадры; Мобильдіде: жоғары-төмен)
              Padding(
                padding: EdgeInsets.all(isMobile ? 18 : 28),
                child: isMobile
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildLeftContent(
                            context: context,
                            isMobile: true,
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
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            flex: 62,
                            child: _buildLeftContent(
                              context: context,
                              isMobile: false,
                              seasonText: seasonText,
                              logoUrl: logoUrl,
                              ratingVal: ratingVal,
                              synopsisText: synopsisText,
                            ),
                          ),
                          if (stills.isNotEmpty) ...[
                            const SizedBox(width: 24),
                            SizedBox(
                              width: 250,
                              child: _buildVerticalEpisodeStillsColumn(stills),
                            ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeftContent({
    required BuildContext context,
    required bool isMobile,
    required String seasonText,
    required String logoUrl,
    required double ratingVal,
    required String synopsisText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Сезон белгісі + Жұлдызшалы рейтинг (9.0/10)
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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

        // Fanart.tv мөлдір PNG logoUrl (Image.network, биіктігі ~70–110px, BoxFit.contain)
        if (logoUrl.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: isMobile ? 76 : 102,
              maxWidth: isMobile ? 270 : 380,
            ),
            child: Image.network(
              logoUrl,
              height: isMobile ? 76 : 102,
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
                return _buildFallbackTitle(isMobile);
              },
            ),
          )
        else
          _buildFallbackTitle(isMobile),

        const SizedBox(height: 12),

        // Сипаттама
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Text(
            synopsisText,
            maxLines: isMobile ? 3 : 3,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.lato(
              color: Colors.white.withValues(alpha: 0.84),
              fontSize: isMobile ? 13 : 14,
              fontWeight: FontWeight.w400,
              height: 1.48,
            ),
          ),
        ),
        const SizedBox(height: 16),

        // #910029 түсті «Көру» және «+ Тізімге қосу» батырмалары
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            PremiumBounceButton(
              onTap: widget.onWatch ?? () {},
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF910029),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF910029).withValues(alpha: 0.45),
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
                      style: GoogleFonts.lato(
                        color: Colors.white,
                        fontSize: 14.5,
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
                final bool isSaved = BookmarkManager.isSaved(widget.anime.id);
                return PremiumBounceButton(
                  onTap: () => BookmarkManager.toggleSave(widget.anime),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isSaved
                          ? const Color(0xFF910029).withValues(alpha: 0.28)
                          : Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSaved
                            ? const Color(0xFF910029)
                            : Colors.white.withValues(alpha: 0.22),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isSaved ? Icons.check_rounded : Icons.add_rounded,
                          size: 20,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isSaved ? 'Тізімде' : '+ Тізімге қосу',
                          style: GoogleFonts.lato(
                            color: Colors.white,
                            fontSize: 14,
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

  Widget _buildFallbackTitle(bool isMobile) {
    return Text(
      widget.anime.displayTitle(),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.montserrat(
        color: Colors.white,
        fontSize: isMobile ? 24 : 30,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
        height: 1.15,
      ),
    );
  }

  /// Кең экранда (веб/планшет) оң жақта тігінен тұратын 3 HD серия кадры
  Widget _buildVerticalEpisodeStillsColumn(List<AnimeEpisodeStill> stills) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < stills.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _buildStillCard(stills[i], height: 92),
        ],
      ],
    );
  }

  /// Мобильді экранда төменде ыңғайлы орналасатын 3 HD серия кадры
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
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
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
                          '${item.episodeNumber}-БӨЛІМ',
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
