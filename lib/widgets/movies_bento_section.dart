import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../models/anime_model.dart';
import 'shimmer_skeleton.dart';

/// Басты бет — «Аниме фильмдер • Кешкі кино» (Bento-тор):
/// - `width >= 850`: 2 бағанды Bento-тор (`maxWidth: 1440`, 0px бұрыш).
///   Сыртқы жақтау, градиент және мәтін төрт шетке толық жабысады;
///   hover кезінде тек ішкі сурет жұмсақ үлкейіп, жақтауы қызыл түспен жанады.
/// - `width < 850`: 16:9 көлденең сырғымалы қатар.
class MoviesBentoSection extends StatelessWidget {
  const MoviesBentoSection({
    super.key,
    required this.movies,
    required this.horizontalPadding,
    required this.onAnimeTap,
    required this.onViewAll,
  });

  final List<AnimeModel> movies;
  final double horizontalPadding;
  final ValueChanged<AnimeModel> onAnimeTap;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    if (movies.isEmpty) return const SizedBox.shrink();

    final double screenW = MediaQuery.sizeOf(context).width;
    final bool isWide = screenW >= 850;
    final colors = AppColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('home_movies_bento'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.montserrat(
                    color: colors.primaryText,
                    fontSize: isWide ? 22 : 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _HoverableViewAllLink(
                label: '${context.tr('view_all')} →',
                onTap: onViewAll,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (isWide && movies.length >= 2)
          _buildDesktopBento(context)
        else
          _buildMobileHorizontalRow(context),
      ],
    );
  }

  Widget _buildDesktopBento(BuildContext context) {
    final AnimeModel featured = movies.first;
    final List<AnimeModel> gridMovies = movies.skip(1).take(4).toList();
    const double bentoHeight = 440.0;
    const double gap = 16.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: SizedBox(
            height: bentoHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Сол жақ (~52%): Басты фильм карточкасы
                Expanded(
                  flex: 52,
                  child: _FeaturedMovieTile(
                    anime: featured,
                    onTap: () => onAnimeTap(featured),
                  ),
                ),
                const SizedBox(width: gap),

                // Оң жақ (~48%): 2x2 тор (қалған 4 аниме фильм)
                Expanded(
                  flex: 48,
                  child: Column(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              child: _SmallMovieTile(
                                anime: gridMovies[0],
                                onTap: () => onAnimeTap(gridMovies[0]),
                              ),
                            ),
                            if (gridMovies.length > 1) ...[
                              const SizedBox(width: gap),
                              Expanded(
                                child: _SmallMovieTile(
                                  anime: gridMovies[1],
                                  onTap: () => onAnimeTap(gridMovies[1]),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (gridMovies.length > 2) ...[
                        const SizedBox(height: gap),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: _SmallMovieTile(
                                  anime: gridMovies[2],
                                  onTap: () => onAnimeTap(gridMovies[2]),
                                ),
                              ),
                              if (gridMovies.length > 3) ...[
                                const SizedBox(width: gap),
                                Expanded(
                                  child: _SmallMovieTile(
                                    anime: gridMovies[3],
                                    onTap: () => onAnimeTap(gridMovies[3]),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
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

  Widget _buildMobileHorizontalRow(BuildContext context) {
    final double cardW = (MediaQuery.sizeOf(context).width * 0.72)
        .clamp(230.0, 300.0);
    final double imgH = cardW * 9 / 16;
    final int memCacheW = (cardW * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(320, 640);

    return SizedBox(
      height: imgH + 62,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: 4,
        ),
        itemCount: movies.take(12).length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final anime = movies[index];
          final String imgUrl = ApiService.webSafeImageUrl(
            anime.coverUrl.trim().isNotEmpty
                ? anime.coverUrl.trim()
                : anime.posterUrl.trim(),
          );
          return GestureDetector(
            onTap: () => onAnimeTap(anime),
            child: SizedBox(
              width: cardW,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: cardW,
                    height: imgH,
                    decoration: BoxDecoration(
                      color: const Color(0xFF141418),
                      borderRadius: BorderRadius.zero,
                      border: Border.all(color: Colors.white10),
                    ),
                    clipBehavior: Clip.hardEdge,
                    child: imgUrl.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: imgUrl,
                            fit: BoxFit.cover,
                            alignment: Alignment.center,
                            memCacheWidth: memCacheW,
                            filterQuality: FilterQuality.medium,
                            fadeInDuration: const Duration(milliseconds: 200),
                            placeholder: (_, __) =>
                                const PosterShimmerPlaceholder(),
                            errorWidget: (_, __, ___) =>
                                const ColoredBox(color: Color(0xFF141418)),
                          )
                        : const ColoredBox(color: Color(0xFF141418)),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    anime.displayTitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.montserrat(
                      color: AppColors.of(context).primaryText,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (anime.rating > 0) ...[
                        const Icon(
                          Icons.star_rounded,
                          color: Color(0xFFF5C518),
                          size: 13,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          anime.rating.toStringAsFixed(1),
                          style: GoogleFonts.lato(
                            color: AppColors.of(context).secondaryText,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        anime.year,
                        style: GoogleFonts.lato(
                          color: AppColors.of(context)
                              .secondaryText
                              .withValues(alpha: 0.72),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FeaturedMovieTile extends StatefulWidget {
  const _FeaturedMovieTile({
    required this.anime,
    required this.onTap,
  });

  final AnimeModel anime;
  final VoidCallback onTap;

  @override
  State<_FeaturedMovieTile> createState() => _FeaturedMovieTileState();
}

class _FeaturedMovieTileState extends State<_FeaturedMovieTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final anime = widget.anime;
    final String imgUrl = ApiService.webSafeImageUrl(
      anime.coverUrl.trim().isNotEmpty
          ? anime.coverUrl.trim()
          : anime.posterUrl.trim(),
    );
    final String desc = anime.displayDescription().trim();

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: ClipRect(
          child: ColoredBox(
            color: const Color(0xFF0E0E12),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 1. Тек ішкі сурет жұмсақ үлкейеді — сыртқы жақтау мен градиенттен еш ажырамайды
                if (imgUrl.isNotEmpty)
                  Positioned.fill(
                    child: ClipRect(
                      child: AnimatedScale(
                        scale: _hovered ? 1.04 : 1.0,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: CachedNetworkImage(
                          imageUrl: imgUrl,
                          fit: BoxFit.cover,
                          alignment: Alignment.center,
                          memCacheWidth: 960,
                          filterQuality: FilterQuality.medium,
                          fadeInDuration: const Duration(milliseconds: 200),
                          placeholder: (_, __) =>
                              const PosterShimmerPlaceholder(),
                          errorWidget: (_, __, ___) =>
                              const ColoredBox(color: Color(0xFF141418)),
                        ),
                      ),
                    ),
                  ),

                // 2. Төменгі тар аймақтағы жұмсақ қара градиент (суреттің негізгі бөлігін ашық қалдырады)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.34),
                          Colors.black.withValues(alpha: 0.84),
                        ],
                        stops: const [0.46, 0.74, 1.0],
                      ),
                    ),
                  ),
                ),

                // 3. Мәтін және 48px капсула батырма
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 24,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        anime.displayTitle(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (anime.rating > 0) ...[
                            const Icon(
                              Icons.star_rounded,
                              color: Color(0xFFF5C518),
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              anime.rating.toStringAsFixed(1),
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          if (anime.year.isNotEmpty)
                            Text(
                              anime.year,
                              style: GoogleFonts.lato(
                                color: Colors.white70,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      if (desc.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          desc,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.lato(
                            color: Colors.white70,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 26),
                        decoration: BoxDecoration(
                          color: const Color(0xFF910029),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 22,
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
                    ],
                  ),
                ),

                // 4. Ең үстіңгі қабаттағы қатаң шекара жиегі (hover кезінде қызыл жанады)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: _hovered
                              ? const Color(0xFF910029)
                              : Colors.white12,
                          width: _hovered ? 1.6 : 1.0,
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
    );
  }
}

class _SmallMovieTile extends StatefulWidget {
  const _SmallMovieTile({
    required this.anime,
    required this.onTap,
  });

  final AnimeModel anime;
  final VoidCallback onTap;

  @override
  State<_SmallMovieTile> createState() => _SmallMovieTileState();
}

class _SmallMovieTileState extends State<_SmallMovieTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final anime = widget.anime;
    final String imgUrl = ApiService.webSafeImageUrl(
      anime.coverUrl.trim().isNotEmpty
          ? anime.coverUrl.trim()
          : anime.posterUrl.trim(),
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: ClipRect(
          child: ColoredBox(
            color: const Color(0xFF141418),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (imgUrl.isNotEmpty)
                  Positioned.fill(
                    child: ClipRect(
                      child: AnimatedScale(
                        scale: _hovered ? 1.04 : 1.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: CachedNetworkImage(
                          imageUrl: imgUrl,
                          fit: BoxFit.cover,
                          alignment: Alignment.center,
                          memCacheWidth: 540,
                          filterQuality: FilterQuality.medium,
                          fadeInDuration: const Duration(milliseconds: 200),
                          placeholder: (_, __) =>
                              const PosterShimmerPlaceholder(),
                          errorWidget: (_, __, ___) =>
                              const ColoredBox(color: Color(0xFF141418)),
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.78),
                        ],
                        stops: const [0.58, 1.0],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 10,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        anime.displayTitle(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      if (anime.rating > 0)
                        Row(
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              color: Color(0xFFF5C518),
                              size: 13,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              anime.rating.toStringAsFixed(1),
                              style: GoogleFonts.lato(
                                color: Colors.white70,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: _hovered
                              ? const Color(0xFF910029)
                              : Colors.white12,
                          width: _hovered ? 1.6 : 1.0,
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
    );
  }
}

class _HoverableViewAllLink extends StatefulWidget {
  const _HoverableViewAllLink({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  State<_HoverableViewAllLink> createState() => _HoverableViewAllLinkState();
}

class _HoverableViewAllLinkState extends State<_HoverableViewAllLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 160),
            style: GoogleFonts.montserrat(
              color: _hovered
                  ? const Color(0xFFD91E4B)
                  : AppColors.of(context).secondaryText,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
            child: Text(widget.label),
          ),
        ),
      ),
    );
  }
}
