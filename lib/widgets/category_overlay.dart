import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../data/anime_repository.dart';

/// Жанр карточкасының бірыңғай метадеректері (Mega-Menu және Категория беті үшін ортақ).
class ArigatoGenreInfo {
  const ArigatoGenreInfo({
    required this.apiValue,
    String? labelKey,
    String? fallbackLabel,
    required String taglineKey,
    required this.icon,
    required this.color,
  })  : _labelKey = labelKey,
        _fallbackLabel = fallbackLabel,
        _taglineKey = taglineKey;

  final String apiValue;
  final String? _labelKey;
  final String? _fallbackLabel;
  final String _taglineKey;
  final IconData icon;
  final Color color;

  String get label {
    if (_labelKey != null) return AppLocalizations.t(_labelKey);
    if (_fallbackLabel != null && _fallbackLabel.isNotEmpty) {
      return _fallbackLabel;
    }
    return AppLocalizations.displayGenre(apiValue);
  }

  String get tagline => AppLocalizations.t(_taglineKey);

  static const List<ArigatoGenreInfo> all = [
    ArigatoGenreInfo(
      apiValue: 'Action',
      taglineKey: 'genre_tagline_action',
      icon: Icons.local_fire_department_rounded,
      color: Color(0xFFFF5722),
    ),
    ArigatoGenreInfo(
      apiValue: 'Romance',
      taglineKey: 'genre_tagline_romance',
      icon: Icons.favorite_rounded,
      color: Color(0xFFEC4899),
    ),
    ArigatoGenreInfo(
      apiValue: 'Fantasy',
      taglineKey: 'genre_tagline_fantasy',
      icon: Icons.auto_awesome_rounded,
      color: Color(0xFFA855F7),
    ),
    ArigatoGenreInfo(
      apiValue: 'Comedy',
      taglineKey: 'genre_tagline_comedy',
      icon: Icons.sentiment_very_satisfied_rounded,
      color: Color(0xFFF59E0B),
    ),
    ArigatoGenreInfo(
      apiValue: 'Drama',
      taglineKey: 'genre_tagline_drama',
      icon: Icons.theater_comedy_rounded,
      color: Color(0xFF6366F1),
    ),
    ArigatoGenreInfo(
      apiValue: 'Mystery',
      taglineKey: 'genre_tagline_mystery',
      icon: Icons.policy_rounded,
      color: Color(0xFF14B8A6),
    ),
    ArigatoGenreInfo(
      apiValue: 'Sci-Fi',
      taglineKey: 'genre_tagline_scifi',
      icon: Icons.rocket_launch_rounded,
      color: Color(0xFF0EA5E9),
    ),
    ArigatoGenreInfo(
      apiValue: 'Adventure',
      taglineKey: 'genre_tagline_adventure',
      icon: Icons.explore_rounded,
      color: Color(0xFF10B981),
    ),
    ArigatoGenreInfo(
      apiValue: 'Thriller',
      labelKey: 'genre_mystery_thriller',
      taglineKey: 'genre_tagline_thriller',
      icon: Icons.visibility_rounded,
      color: Color(0xFFEF4444),
    ),
    ArigatoGenreInfo(
      apiValue: 'Sports',
      taglineKey: 'genre_tagline_sports',
      icon: Icons.sports_soccer_rounded,
      color: Color(0xFF22C55E),
    ),
    ArigatoGenreInfo(
      apiValue: 'Slice of Life',
      taglineKey: 'genre_tagline_default',
      icon: Icons.wb_sunny_rounded,
      color: Color(0xFFF97316),
    ),
    ArigatoGenreInfo(
      apiValue: 'Supernatural',
      taglineKey: 'genre_tagline_default',
      icon: Icons.auto_fix_high_rounded,
      color: Color(0xFF8B5CF6),
    ),
    ArigatoGenreInfo(
      apiValue: 'Horror',
      taglineKey: 'genre_tagline_default',
      icon: Icons.nights_stay_rounded,
      color: Color(0xFFDC2626),
    ),
    ArigatoGenreInfo(
      apiValue: 'Psychological',
      taglineKey: 'genre_tagline_default',
      icon: Icons.psychology_rounded,
      color: Color(0xFF7C3AED),
    ),
    ArigatoGenreInfo(
      apiValue: 'Mecha',
      taglineKey: 'genre_tagline_default',
      icon: Icons.smart_toy_rounded,
      color: Color(0xFF06B6D4),
    ),
    ArigatoGenreInfo(
      apiValue: 'Music',
      taglineKey: 'genre_tagline_default',
      icon: Icons.music_note_rounded,
      color: Color(0xFFE11D48),
    ),
  ];

  static ArigatoGenreInfo resolve(String rawGenre, {String? fallbackTitle}) {
    final canonical = AnimeRepository.normalizeGenreToCanonical(rawGenre);
    final lower = canonical.trim().toLowerCase();
    for (final g in all) {
      if (g.apiValue.toLowerCase() == lower ||
          g.label.toLowerCase() == lower) {
        return g;
      }
    }
    return ArigatoGenreInfo(
      apiValue: canonical.isNotEmpty ? canonical : rawGenre,
      fallbackLabel: (fallbackTitle != null && fallbackTitle.trim().isNotEmpty)
          ? fallbackTitle.trim()
          : AppLocalizations.displayGenre(
              canonical.isNotEmpty ? canonical : rawGenre,
            ),
      taglineKey: 'genre_tagline_default',
      icon: Icons.auto_awesome_rounded,
      color: const Color(0xFF910029),
    );
  }
}

/// Сол жақ жылдам сілтемелер түрі (Mega-Menu ішіндегі)
enum CategoryQuickFilter {
  allAlphabetical,
  newReleases,
  movies,
  ovaSpecial,
}

/// Жоғарғы панельдегі «Категории ▾» батырмасының дәл астынан ашылатын
/// мөлдір әйнек Mega-Menu (BackdropFilter blur 18 + Colors.black 0.78).
class CategoryMegaMenuPanel extends StatelessWidget {
  const CategoryMegaMenuPanel({
    super.key,
    required this.onSelectGenre,
    required this.onSelectQuickFilter,
    required this.onClose,
  });

  final ValueChanged<ArigatoGenreInfo> onSelectGenre;
  final ValueChanged<CategoryQuickFilter> onSelectQuickFilter;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final double screenW = MediaQuery.sizeOf(context).width;
    final double panelWidth = (screenW - 80).clamp(540.0, 960.0);
    final int genreCols = panelWidth >= 820 ? 3 : 2;

    return Material(
      color: Colors.transparent,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            width: panelWidth,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.72),
                  blurRadius: 32,
                  offset: const Offset(0, 16),
                ),
              ],
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Сол жақ баған: Жылдам сілтемелер
                  SizedBox(
                    width: panelWidth >= 720 ? 245 : 200,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 10, bottom: 10),
                            child: Text(
                              AppLocalizations.t('cat_section_browse'),
                              style: GoogleFonts.montserrat(
                                color: Colors.white.withValues(alpha: 0.48),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.3,
                              ),
                            ),
                          ),
                          _QuickLinkTile(
                            icon: Icons.sort_by_alpha_rounded,
                            label: AppLocalizations.t('cat_all_az'),
                            onTap: () {
                              onClose();
                              onSelectQuickFilter(
                                CategoryQuickFilter.allAlphabetical,
                              );
                            },
                          ),
                          _QuickLinkTile(
                            icon: Icons.new_releases_rounded,
                            label: AppLocalizations.t('cat_new_releases'),
                            onTap: () {
                              onClose();
                              onSelectQuickFilter(
                                CategoryQuickFilter.newReleases,
                              );
                            },
                          ),
                          _QuickLinkTile(
                            icon: Icons.movie_creation_rounded,
                            label: AppLocalizations.t('cat_movies'),
                            onTap: () {
                              onClose();
                              onSelectQuickFilter(CategoryQuickFilter.movies);
                            },
                          ),
                          _QuickLinkTile(
                            icon: Icons.video_collection_rounded,
                            label: AppLocalizations.t('cat_ova'),
                            onTap: () {
                              onClose();
                              onSelectQuickFilter(
                                CategoryQuickFilter.ovaSpecial,
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Ортадағы жіңішке бөлгіш сызық
                  Container(
                    width: 1,
                    color: Colors.white.withValues(alpha: 0.12),
                  ),

                  // 2. Оң жақ кең баған: ЖАНРЛАР торы (стикер иконка-бейдждерімен)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 6, bottom: 12),
                            child: Text(
                              AppLocalizations.t('cat_section_genres'),
                              style: GoogleFonts.montserrat(
                                color: Colors.white.withValues(alpha: 0.48),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.3,
                              ),
                            ),
                          ),
                          _GenreStickerGrid(
                            genres: ArigatoGenreInfo.all,
                            columns: genreCols,
                            onSelect: (genre) {
                              onClose();
                              onSelectGenre(genre);
                            },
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

class _QuickLinkTile extends StatefulWidget {
  const _QuickLinkTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_QuickLinkTile> createState() => _QuickLinkTileState();
}

class _QuickLinkTileState extends State<_QuickLinkTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: _hovered
                ? const Color(0xFF910029).withValues(alpha: 0.24)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _hovered
                  ? const Color(0xFF910029).withValues(alpha: 0.65)
                  : Colors.transparent,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                widget.icon,
                size: 18,
                color: _hovered
                    ? const Color(0xFFFF4D7E)
                    : Colors.white.withValues(alpha: 0.72),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: _hovered
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.88),
                    fontSize: 13.5,
                    fontWeight: _hovered ? FontWeight.w700 : FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GenreStickerGrid extends StatelessWidget {
  const _GenreStickerGrid({
    required this.genres,
    required this.columns,
    required this.onSelect,
  });

  final List<ArigatoGenreInfo> genres;
  final int columns;
  final ValueChanged<ArigatoGenreInfo> onSelect;

  @override
  Widget build(BuildContext context) {
    final int rowCount = (genres.length / columns).ceil();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(rowCount, (rowIdx) {
        return Padding(
          padding: EdgeInsets.only(bottom: rowIdx == rowCount - 1 ? 0 : 8),
          child: Row(
            children: List.generate(columns, (colIdx) {
              final int itemIdx = rowIdx * columns + colIdx;
              if (itemIdx >= genres.length) {
                return const Expanded(child: SizedBox.shrink());
              }
              final genre = genres[itemIdx];
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: colIdx == columns - 1 ? 0 : 8,
                  ),
                  child: _GenreStickerTile(
                    genre: genre,
                    onTap: () => onSelect(genre),
                  ),
                ),
              );
            }),
          ),
        );
      }),
    );
  }
}

class _GenreStickerTile extends StatefulWidget {
  const _GenreStickerTile({
    required this.genre,
    required this.onTap,
  });

  final ArigatoGenreInfo genre;
  final VoidCallback onTap;

  @override
  State<_GenreStickerTile> createState() => _GenreStickerTileState();
}

class _GenreStickerTileState extends State<_GenreStickerTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final g = widget.genre;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: _hovered
                ? g.color.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _hovered
                  ? g.color.withValues(alpha: 0.72)
                  : Colors.white.withValues(alpha: 0.07),
              width: 1,
            ),
          ),
          child: Row(
            children: [
              // Түрлі-түсті иконка-стикер бейджі
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: g.color.withValues(alpha: _hovered ? 0.30 : 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: g.color.withValues(alpha: 0.55),
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  g.icon,
                  size: 17,
                  color: g.color,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  g.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: _hovered
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.90),
                    fontSize: 13.5,
                    fontWeight: _hovered ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
