import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../data/downloads_state.dart';
import '../models/anime.dart';
import '../screens/anime_player_screen.dart';
import '../utils/platform_layout.dart';
import 'mobile_anime_action_sheet.dart';
import 'premium_bounce_button.dart';
import 'shimmer_skeleton.dart';

enum _PosterCardMenuAction {
  watchNow,
  save,
  statusWatching,
  statusPlanned,
  statusCompleted,
  statusDropped,
  share,
  download,
}

/// "Танымал" және барлық көлденең қатарлардағы постер карточкасы.
/// - `width >= 600` (Планшет / Ноутбук / ПК / 4K):
///   * Барлық карточкалар қатаң бірдей өлшемде (`width: 185`, `aspectRatio: 2 / 3`, `BorderRadius.zero`).
///   * Таза постер (артық бейдж/жазу жоқ), hover кезінде `scale: 1.03` + жұқа `#910029` жиек.
///   * Астындағы ақпарат блогы (`Row`): сол жақта 1 қатарлы атау (`...` кесіледі) + 2-ші жолда серия саны (`#A0A0A0`, `12px`),
///     оң жақта 3 нүкте мәзірі (`Қазір көру`, `Сақтау`, `Бөлісу`, `Жүктеу`).
/// - `width < 600` (Телефон): мобильді нұсқа өзгеріссіз сақталады.
class PopularCard extends StatefulWidget {
  const PopularCard({
    super.key,
    required this.anime,
    this.onTap,
    this.onWatchNow,
    this.onNotice,
    this.subtitleOverride,
    this.width = 185,
    this.posterBorderRadius = 0.0,
  });

  final Anime anime;
  final VoidCallback? onTap;
  final VoidCallback? onWatchNow;
  final ValueChanged<String>? onNotice;
  final String? subtitleOverride;
  final double width;
  final double posterBorderRadius;

  @override
  State<PopularCard> createState() => _PopularCardState();
}

class _PopularCardState extends State<PopularCard> {
  bool _isHovered = false;
  bool _isMenuHovered = false;

  String _formatEpisodeMeta(Anime anime) {
    final String fmt = (anime.format ?? '').trim().toUpperCase();
    if (fmt == 'MOVIE') {
      return AppLocalizations.t('format_movie_full');
    }
    final int eps = anime.computedEpisodes;
    if (eps > 0) {
      return AppLocalizations.formatEpisodes(eps);
    }
    return AppLocalizations.t('episodes_label');
  }

  void _emitNotice(String message) {
    if (widget.onNotice != null) {
      widget.onNotice!(message);
    }
  }

  Future<void> _handleMenuAction(_PosterCardMenuAction action) async {
    final anime = widget.anime;
    switch (action) {
      case _PosterCardMenuAction.watchNow:
        if (widget.onWatchNow != null) {
          widget.onWatchNow!();
        } else if (mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => AnimePlayerScreen(
                anime: anime,
                animeTitle: anime.displayTitle(),
                originalTitle: anime.originalTitle,
                russianTitle: anime.targetRussianTitle,
                episodeNumber: 1,
                episodeTitle: AppLocalizations.tp(
                  'episode_item_title',
                  {'num': '1'},
                ),
                thumbnailUrl: anime.bannerUrl,
              ),
            ),
          );
        }
        break;
      case _PosterCardMenuAction.save:
        final bool wasSaved = BookmarkManager.isSaved(anime.id);
        BookmarkManager.toggleSave(anime);
        _emitNotice(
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
        break;
      case _PosterCardMenuAction.statusWatching:
        BookmarkManager.setWatchStatus(anime, 'watching');
        _emitNotice(AppLocalizations.t('status_watching'));
        break;
      case _PosterCardMenuAction.statusPlanned:
        BookmarkManager.setWatchStatus(anime, 'planned');
        _emitNotice(AppLocalizations.t('status_planned'));
        break;
      case _PosterCardMenuAction.statusCompleted:
        BookmarkManager.setWatchStatus(anime, 'completed');
        _emitNotice(AppLocalizations.t('status_completed'));
        break;
      case _PosterCardMenuAction.statusDropped:
        BookmarkManager.setWatchStatus(anime, 'dropped');
        _emitNotice(AppLocalizations.t('status_dropped'));
        break;
      case _PosterCardMenuAction.share:
        final String shareUrl = 'https://arigato.play/anime/${anime.id}';
        await Clipboard.setData(ClipboardData(text: shareUrl));
        _emitNotice(AppLocalizations.t('share_link_copied'));
        break;
      case _PosterCardMenuAction.download:
        final bool started = await downloadsState.startOrToggleDownload(
          anime: anime,
          episodeNumber: 1,
          episodeTitle: AppLocalizations.tp('episode_item_title', {'num': '1'}),
          thumbnailUrl: anime.bannerUrl,
        );
        _emitNotice(
          started
              ? AppLocalizations.tp(
                  'download_started_title',
                  {'title': anime.displayTitle()},
                )
              : AppLocalizations.tp(
                  'download_removed_title',
                  {'title': anime.displayTitle()},
                ),
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final palette = AppColors.of(context);
    final String posterUrl = ApiService.tmdbSizedImageUrl(
      widget.anime.posterUrl,
      size: 'w342',
    );
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final int cardCacheWidth = widget.width.isFinite
        ? (widget.width * dpr).round().clamp(180, 420)
        : 360;
    final String epLabel = (widget.subtitleOverride != null &&
            widget.subtitleOverride!.trim().isNotEmpty)
        ? widget.subtitleOverride!.trim()
        : _formatEpisodeMeta(widget.anime);

    if (isMobile) {
      return SizedBox(
        width: widget.width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // 1. Тік бұрышты (0px / BorderRadius.zero) 2:3 таза постер (мобильдіде жұмсақ серпіліс)
            PremiumBounceButton(
              onTap: widget.onTap ?? () {},
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: ClipRRect(
                  borderRadius: widget.posterBorderRadius > 0
                      ? BorderRadius.circular(widget.posterBorderRadius)
                      : BorderRadius.zero,
                  child: Container(
                    color: palette.isDark
                        ? const Color(0xFF0E0E12)
                        : palette.shimmerBase,
                    child: posterUrl.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: posterUrl,
                            fit: BoxFit.cover,
                            memCacheWidth: cardCacheWidth,
                            fadeInDuration: const Duration(milliseconds: 200),
                            filterQuality: FilterQuality.medium,
                            alignment: const Alignment(0.0, -0.25),
                            placeholder: (_, __) =>
                                const PosterShimmerPlaceholder(),
                            errorWidget: (_, __, ___) => Container(
                              color: palette.shimmerBase,
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.broken_image_outlined,
                                color: palette.secondaryText,
                                size: 28,
                              ),
                            ),
                          )
                        : const PosterShimmerPlaceholder(),
                  ),
                ),
              ),
            ),

            // 2. Атауы + ⋮ (3 нүкте) мәзірі + серия саны / шығу уақыты
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onTap,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.anime.displayTitle(),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.lato(
                              color: palette.primaryText,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            epLabel,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.lato(
                              color: const Color(0xFF8A8A93),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  InkWell(
                    onTap: () => showMobileAnimeActionSheet(
                      context,
                      anime: widget.anime,
                      subtitle: epLabel,
                      onOpenDetail: widget.onTap,
                      onWatch: widget.onWatchNow,
                      onNotice: _emitNotice,
                    ),
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 28,
                      height: 32,
                      child: Center(
                        child: Icon(
                          Icons.more_vert_rounded,
                          size: 18,
                          color: palette.secondaryText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: SizedBox(
        width: widget.width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // 1. Тік 90° (BorderRadius.zero) біркелкі 2:3 таза постер
            // Сыртқы жақтау мен жазу өз орнында қалады, тек ішіндегі сурет жұмсақ үлкейеді
            GestureDetector(
              onTap: widget.onTap,
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E0E12),
                    borderRadius: widget.posterBorderRadius > 0
                        ? BorderRadius.circular(widget.posterBorderRadius)
                        : BorderRadius.zero,
                    border: Border.all(
                      color:
                          _isHovered ? const Color(0xFF910029) : Colors.white10,
                      width: _isHovered ? 1.5 : 1.0,
                    ),
                  ),
                  clipBehavior: Clip.hardEdge,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (posterUrl.isNotEmpty)
                        AnimatedScale(
                          scale: _isHovered ? 1.04 : 1.0,
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          child: CachedNetworkImage(
                            imageUrl: posterUrl,
                            fit: BoxFit.cover,
                            memCacheWidth: cardCacheWidth,
                            fadeInDuration: const Duration(milliseconds: 200),
                            filterQuality: FilterQuality.medium,
                            alignment: const Alignment(0.0, -0.25),
                            placeholder: (_, __) =>
                                const PosterShimmerPlaceholder(),
                            errorWidget: (_, __, ___) => Container(
                              color: palette.shimmerBase,
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.broken_image_outlined,
                                color: palette.secondaryText,
                                size: 30,
                              ),
                            ),
                          ),
                        )
                      else
                        const PosterShimmerPlaceholder(),

                      // ПК hover: нәзік қараңғыландыру + ортадағы ойнату иконкасы + жоғарғы рейтинг белгісі
                      IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: _isHovered ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 180),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ColoredBox(
                                color: Colors.black.withValues(alpha: 0.28),
                              ),
                              if (widget.anime.rating > 0)
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.black.withValues(alpha: 0.76),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: Colors.white24,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.star_rounded,
                                          color: Color(0xFFF5C518),
                                          size: 12,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          widget.anime.rating
                                              .toStringAsFixed(1),
                                          style: GoogleFonts.montserrat(
                                            color: Colors.white,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              Center(
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.62),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white38,
                                      width: 1,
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
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // 2. Постер астындағы ақпарат блогы: сол жақта 1 жол атау + серия саны, оң жақта 3 нүкте мәзірі
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onTap,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.anime.displayTitle(),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.lato(
                              color: palette.primaryText,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            epLabel,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.lato(
                              color: palette.secondaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  ValueListenableBuilder<List<AnimeModel>>(
                    valueListenable: savedAnimeNotifier,
                    builder: (context, _, __) {
                      final bool isSaved =
                          BookmarkManager.isSaved(widget.anime.id);
                      return MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onEnter: (_) => setState(() => _isMenuHovered = true),
                        onExit: (_) => setState(() => _isMenuHovered = false),
                        child: PopupMenuButton<_PosterCardMenuAction>(
                          tooltip: AppLocalizations.t('actions_tooltip'),
                          padding: EdgeInsets.zero,
                          position: PopupMenuPosition.under,
                          color: const Color(0xFF16161C),
                          elevation: 14,
                          surfaceTintColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.14),
                              width: 1,
                            ),
                          ),
                          onSelected: _handleMenuAction,
                          itemBuilder: (context) => [
                            _buildMenuItem(
                              value: _PosterCardMenuAction.watchNow,
                              icon: Icons.play_arrow_rounded,
                              label: AppLocalizations.t('action_watch_now'),
                              accentIcon: true,
                            ),
                            _buildMenuItem(
                              value: _PosterCardMenuAction.save,
                              icon: isSaved
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              label: isSaved
                                  ? AppLocalizations.t('in_list_remove')
                                  : AppLocalizations.t('btn_save'),
                              accentIcon: isSaved,
                            ),
                            const PopupMenuDivider(height: 8),
                            _buildMenuItem(
                              value: _PosterCardMenuAction.statusWatching,
                              icon: Icons.play_circle_outline_rounded,
                              label: AppLocalizations.t('status_watching'),
                              accentIcon: BookmarkManager.getWatchStatus(
                                      widget.anime.id) ==
                                  'watching',
                            ),
                            _buildMenuItem(
                              value: _PosterCardMenuAction.statusPlanned,
                              icon: Icons.schedule_rounded,
                              label: AppLocalizations.t('status_planned'),
                              accentIcon: BookmarkManager.getWatchStatus(
                                      widget.anime.id) ==
                                  'planned',
                            ),
                            _buildMenuItem(
                              value: _PosterCardMenuAction.statusCompleted,
                              icon: Icons.check_circle_outline_rounded,
                              label: AppLocalizations.t('status_completed'),
                              accentIcon: BookmarkManager.getWatchStatus(
                                      widget.anime.id) ==
                                  'completed',
                            ),
                            _buildMenuItem(
                              value: _PosterCardMenuAction.statusDropped,
                              icon: Icons.cancel_outlined,
                              label: AppLocalizations.t('status_dropped'),
                              accentIcon: BookmarkManager.getWatchStatus(
                                      widget.anime.id) ==
                                  'dropped',
                            ),
                            const PopupMenuDivider(height: 8),
                            _buildMenuItem(
                              value: _PosterCardMenuAction.share,
                              icon: Icons.share_rounded,
                              label: AppLocalizations.t('action_share'),
                            ),
                            _buildMenuItem(
                              value: _PosterCardMenuAction.download,
                              icon: Icons.download_rounded,
                              label: AppLocalizations.t('action_download'),
                            ),
                          ],
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 26,
                            height: 30,
                            decoration: BoxDecoration(
                              color: _isMenuHovered
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.more_vert_rounded,
                              size: 18,
                              color: _isMenuHovered
                                  ? palette.primaryText
                                  : palette.secondaryText,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<_PosterCardMenuAction> _buildMenuItem({
    required _PosterCardMenuAction value,
    required IconData icon,
    required String label,
    bool accentIcon = false,
  }) {
    return PopupMenuItem<_PosterCardMenuAction>(
      value: value,
      height: 40,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 19,
            color: accentIcon
                ? const Color(0xFF910029)
                : Colors.white.withValues(alpha: 0.88),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: GoogleFonts.lato(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
