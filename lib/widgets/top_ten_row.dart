import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../data/api_service.dart';
import '../models/anime_model.dart';
import '../utils/platform_layout.dart';
import 'shimmer_skeleton.dart';

/// Басты бет — «Аптаның ТОП-10 рейтингі»:
/// Әр цифр постер биіктігінің 80–90%-ына дейін ірі, постердің сол жақ артқы қабатына
/// сәл кіріп (қабаттасып) тұрады; алғашқы 3 орын шие-қызыл, 4–10 орындар ақшыл-күміс контурлы.
class TopTenRow extends StatefulWidget {
  const TopTenRow({
    super.key,
    required this.items,
    required this.horizontalPadding,
    required this.onAnimeTap,
  });

  final List<AnimeModel> items;
  final double horizontalPadding;
  final ValueChanged<AnimeModel> onAnimeTap;

  @override
  State<TopTenRow> createState() => _TopTenRowState();
}

class _TopTenRowState extends State<TopTenRow> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_scrollController.hasClients) return;
    final target = (_scrollController.offset + delta).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final topItems = widget.items.take(10).toList();
    if (topItems.isEmpty) return const SizedBox.shrink();

    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final colors = AppColors.of(context);
    final double posterW = isMobile
        ? 112.0
        : Responsive.horizontalPosterWidth(context).clamp(150.0, 174.0);
    final double posterH = posterW * 1.5;
    // Цифрлар постер биіктігінде орналасады, төменгі жазу + үсті/асты тыныс бөлек
    final double listHeight = posterH + 68.0;
    final int memCacheW = (posterW * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(240, 420);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('home_top_10'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.montserrat(
                    color: colors.primaryText,
                    fontSize: isMobile ? 19 : 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (!isMobile) ...[
                _ScrollCircleArrow(
                  icon: Icons.chevron_left_rounded,
                  onTap: () => _scrollBy(-(posterW * 3.5)),
                ),
                const SizedBox(width: 8),
                _ScrollCircleArrow(
                  icon: Icons.chevron_right_rounded,
                  onTap: () => _scrollBy(posterW * 3.5),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: listHeight,
          child: Stack(
            children: [
              ListView.builder(
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.symmetric(
                  horizontal: widget.horizontalPadding,
                  vertical: 6,
                ),
                itemCount: topItems.length,
                itemBuilder: (context, index) {
                  final anime = topItems[index];
                  final int rank = index + 1;
                  final bool isTopThree = rank <= 3;
                  // Цифрдың постердің сол жағынан шығып тұратын бөлігі (қалған ~25% постер астына кіреді)
                  final double overhangW = rank >= 10
                      ? (isMobile ? 56.0 : 82.0)
                      : (isMobile ? 36.0 : 52.0);
                  final String posterUrl = ApiService.webSafeImageUrl(
                    anime.posterUrl.trim(),
                  );

                  return Padding(
                    padding: EdgeInsets.only(
                      right: index == topItems.length - 1
                          ? 0
                          : (isMobile ? 10 : 14),
                    ),
                    child: _TopTenCard(
                      anime: anime,
                      rank: rank,
                      isTopThree: isTopThree,
                      posterUrl: posterUrl,
                      posterW: posterW,
                      posterH: posterH,
                      overhangW: overhangW,
                      memCacheW: memCacheW,
                      isMobile: isMobile,
                      onTap: () => widget.onAnimeTap(anime),
                    ),
                  );
                },
              ),
              if (!isMobile)
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: 56,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Colors.transparent,
                            Theme.of(context)
                                .scaffoldBackgroundColor
                                .withValues(alpha: 0.90),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopTenCard extends StatefulWidget {
  const _TopTenCard({
    required this.anime,
    required this.rank,
    required this.isTopThree,
    required this.posterUrl,
    required this.posterW,
    required this.posterH,
    required this.overhangW,
    required this.memCacheW,
    required this.isMobile,
    required this.onTap,
  });

  final AnimeModel anime;
  final int rank;
  final bool isTopThree;
  final String posterUrl;
  final double posterW;
  final double posterH;
  final double overhangW;
  final int memCacheW;
  final bool isMobile;
  final VoidCallback onTap;

  @override
  State<_TopTenCard> createState() => _TopTenCardState();
}

class _TopTenCardState extends State<_TopTenCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final Color bgColor = Theme.of(context).scaffoldBackgroundColor;
    final double totalW = widget.posterW + widget.overhangW;
    // Цифр биіктігі постер биіктігінің ~85%-ына тең
    final double digitFontSize = widget.rank >= 10
        ? widget.posterH * 0.72
        : widget.posterH * 0.86;
    final Color strokeColor = widget.isTopThree
        ? const Color(0xFFD91E4B)
        : (colors.isDark ? const Color(0xFFC8CCD4) : const Color(0xFF5A5A66));
    final double strokeWidth = widget.isTopThree
        ? (widget.isMobile ? 2.4 : 3.2)
        : (widget.isMobile ? 2.0 : 2.6);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: SizedBox(
          width: totalW,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: totalW,
                height: widget.posterH,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // 1. Артқы қабаттағы ірі 1–10 цифр (оң жақ шеті постердің артына сәл кіреді)
                    Positioned(
                      left: 0,
                      bottom: 0,
                      top: 0,
                      width: widget.overhangW + (widget.isMobile ? 24 : 34),
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.bottomLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 2, bottom: 2),
                            child: Stack(
                              children: [
                                Text(
                                  '${widget.rank}',
                                  style: GoogleFonts.montserrat(
                                    fontSize: digitFontSize,
                                    fontWeight: FontWeight.w900,
                                    height: 0.86,
                                    letterSpacing: widget.rank >= 10 ? -8 : -4,
                                    foreground: Paint()
                                      ..style = PaintingStyle.stroke
                                      ..strokeWidth = strokeWidth
                                      ..color = strokeColor,
                                  ),
                                ),
                                Text(
                                  '${widget.rank}',
                                  style: GoogleFonts.montserrat(
                                    fontSize: digitFontSize,
                                    fontWeight: FontWeight.w900,
                                    height: 0.86,
                                    letterSpacing: widget.rank >= 10 ? -8 : -4,
                                    color: bgColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 2. Алдыңғы қабаттағы 0px 2:3 постер + сол жақ жиектегі жеңіл қараңғы көлеңке
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: widget.posterW,
                      child: Container(
                        decoration: BoxDecoration(
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.78),
                              blurRadius: 16,
                              offset: const Offset(-8, 0),
                            ),
                          ],
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141418),
                            borderRadius: BorderRadius.zero,
                            border: Border.all(
                              color: _hovered
                                  ? const Color(0xFF910029)
                                  : (widget.isTopThree
                                      ? const Color(0xFF910029)
                                          .withValues(alpha: 0.45)
                                      : Colors.white12),
                              width: _hovered ? 1.5 : 1.0,
                            ),
                          ),
                          clipBehavior: Clip.hardEdge,
                          child: widget.posterUrl.isNotEmpty
                              ? AnimatedScale(
                                  scale: _hovered ? 1.04 : 1.0,
                                  duration: const Duration(milliseconds: 200),
                                  curve: Curves.easeOutCubic,
                                  child: CachedNetworkImage(
                                    imageUrl: widget.posterUrl,
                                    fit: BoxFit.cover,
                                    alignment: const Alignment(0.0, -0.25),
                                    memCacheWidth: widget.memCacheW,
                                    filterQuality: FilterQuality.medium,
                                    fadeInDuration:
                                        const Duration(milliseconds: 200),
                                    placeholder: (_, __) =>
                                        const PosterShimmerPlaceholder(),
                                    errorWidget: (_, __, ___) =>
                                        const ColoredBox(
                                      color: Color(0xFF141418),
                                      child: Center(
                                        child: Icon(
                                          Icons.movie_outlined,
                                          color: Colors.white24,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : const ColoredBox(color: Color(0xFF141418)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: widget.posterW,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.anime.displayTitle(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.montserrat(
                        color: colors.primaryText,
                        fontSize: widget.isMobile ? 12.5 : 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (widget.anime.rating > 0) ...[
                          const Icon(
                            Icons.star_rounded,
                            color: Color(0xFFF5C518),
                            size: 13,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            widget.anime.rating.toStringAsFixed(1),
                            style: GoogleFonts.lato(
                              color: colors.secondaryText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            widget.anime.year,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.lato(
                              color: colors.secondaryText.withValues(alpha: 0.72),
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScrollCircleArrow extends StatelessWidget {
  const _ScrollCircleArrow({
    required this.icon,
    required this.onTap,
  });

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: colors.card,
          shape: BoxShape.circle,
          border: Border.all(color: colors.border),
        ),
        alignment: Alignment.center,
        child: Icon(icon, color: colors.primaryText, size: 20),
      ),
    );
  }
}
