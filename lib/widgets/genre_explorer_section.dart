import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../data/anime_repository.dart';
import '../models/anime_model.dart';
import '../utils/platform_layout.dart';
import 'popular_card.dart';
import 'premium_bounce_button.dart';
import 'shimmer_skeleton.dart';

/// Басты бет — «Жанр бойынша» (8-блок, 1 интерактивті блок):
/// 8 канондық ағылшын жанр табы (`Action`, `Romance`, `Fantasy`, `Adventure`,
/// `Mystery`, `Drama`, `Comedy`, `Sci-Fi`), UI-да аударылған, жадтағы `Map`-та кэштеледі,
/// `AnimatedSwitcher(220ms)` арқылы `2:3` (`0px`) постер қатарын жұмсақ ауыстырады.
class GenreExplorerSection extends StatefulWidget {
  const GenreExplorerSection({
    super.key,
    required this.horizontalPadding,
    required this.sectionHeight,
    required this.initialGenreRows,
    required this.onAnimeTap,
    required this.onViewAllGenre,
  });

  final double horizontalPadding;
  final double sectionHeight;
  final List<HomeGenreRow> initialGenreRows;
  final ValueChanged<AnimeModel> onAnimeTap;
  final ValueChanged<String> onViewAllGenre;

  @override
  State<GenreExplorerSection> createState() => _GenreExplorerSectionState();
}

class _GenreExplorerSectionState extends State<GenreExplorerSection> {
  static const List<String> _genreKeys = [
    'Action',
    'Romance',
    'Fantasy',
    'Adventure',
    'Mystery',
    'Drama',
    'Comedy',
    'Sci-Fi',
  ];

  String _selectedGenre = 'Action';
  final Map<String, List<AnimeModel>> _genreCache = {};
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _seedFromInitialRows();
    if (!_genreCache.containsKey(_selectedGenre)) {
      unawaited(_loadGenre(_selectedGenre));
    }
  }

  @override
  void didUpdateWidget(covariant GenreExplorerSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialGenreRows != widget.initialGenreRows) {
      _seedFromInitialRows();
    }
  }

  void _seedFromInitialRows() {
    for (final row in widget.initialGenreRows) {
      if (row.items.isEmpty) continue;
      final lower = row.genreKey.trim().toLowerCase();
      for (final canonical in _genreKeys) {
        if (canonical.toLowerCase() == lower &&
            !_genreCache.containsKey(canonical)) {
          _genreCache[canonical] = row.items;
        }
      }
    }
  }

  Future<void> _loadGenre(String genreKey) async {
    if (_genreCache.containsKey(genreKey)) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    if (mounted) setState(() => _isLoading = true);
    try {
      final res = await AnimeRepository.fetchAnimeByGenre(genreKey);
      if (!mounted) return;
      setState(() {
        _genreCache[genreKey] = res.items;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _genreCache[genreKey] = const [];
        _isLoading = false;
      });
    }
  }

  void _onSelectGenre(String genreKey) {
    if (_selectedGenre == genreKey) return;
    setState(() {
      _selectedGenre = genreKey;
    });
    unawaited(_loadGenre(genreKey));
  }

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final colors = AppColors.of(context);
    final List<AnimeModel> items = _genreCache[_selectedGenre] ?? const [];
    final double cardW = Responsive.horizontalPosterWidth(context);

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
                  context.tr('home_by_genre'),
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
              const SizedBox(width: 12),
              _GenreViewAllLink(
                label: '${context.tr('view_all')} →',
                onTap: () => widget.onViewAllGenre(_selectedGenre),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Жанр капсула-табтары
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
            itemCount: _genreKeys.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final String key = _genreKeys[index];
              final bool isSelected = key == _selectedGenre;
              return PremiumBounceButton(
                onTap: () => _onSelectGenre(key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF910029)
                        : colors.card,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF910029)
                          : colors.border,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    AppLocalizations.displayGenre(key),
                    style: GoogleFonts.montserrat(
                      color: isSelected ? Colors.white : colors.secondaryText,
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),

        SizedBox(
          height: widget.sectionHeight + 12,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: _isLoading
                ? ListView.separated(
                    key: ValueKey<String>('loading_$_selectedGenre'),
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.horizontalPadding,
                      vertical: 6,
                    ),
                    itemCount: 8,
                    separatorBuilder: (_, __) =>
                        SizedBox(width: isMobile ? 14 : 16),
                    itemBuilder: (_, __) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PosterShimmerPlaceholder(
                          width: cardW,
                          height: cardW * 1.5,
                          borderRadius: BorderRadius.zero,
                        ),
                        const SizedBox(height: 8),
                        ShimmerBox(
                          width: cardW * 0.72,
                          height: 12,
                        ),
                      ],
                    ),
                  )
                : items.isEmpty
                    ? Padding(
                        key: ValueKey<String>('empty_$_selectedGenre'),
                        padding: EdgeInsets.symmetric(
                          horizontal: widget.horizontalPadding,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            context.tr('empty_genre_title'),
                            style: GoogleFonts.lato(
                              color: Colors.white38,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      )
                    : Stack(
                        key: ValueKey<String>('list_$_selectedGenre'),
                        children: [
                          ListView.separated(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            padding: EdgeInsets.symmetric(
                              horizontal: widget.horizontalPadding,
                              vertical: 6,
                            ),
                            itemCount: items.take(16).length,
                            separatorBuilder: (_, __) =>
                                SizedBox(width: isMobile ? 14 : 16),
                            itemBuilder: (context, index) {
                              final anime = items[index];
                              return PopularCard(
                                anime: anime,
                                width: cardW,
                                onTap: () => widget.onAnimeTap(anime),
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
        ),
      ],
    );
  }
}

class _GenreViewAllLink extends StatefulWidget {
  const _GenreViewAllLink({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  State<_GenreViewAllLink> createState() => _GenreViewAllLinkState();
}

class _GenreViewAllLinkState extends State<_GenreViewAllLink> {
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
