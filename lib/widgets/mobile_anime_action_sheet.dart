import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../models/anime.dart';

/// Мобильді (`shortestSide < 600`) карточкалардағы `⋮` (3 нүкте) батырмасын басқанда
/// төменнен ашылатын ықшам әрекеттер мәзірі (Crunchyroll / Apple TV+ стилі).
Future<void> showMobileAnimeActionSheet(
  BuildContext context, {
  required Anime anime,
  String? subtitle,
  VoidCallback? onOpenDetail,
  VoidCallback? onWatch,
  VoidCallback? onRemoveFromList,
  String? removeLabel,
  ValueChanged<String>? onNotice,
  bool showToggleSave = true,
  bool showToggleFavorite = true,
}) {
  final colors = AppColors.of(context);
  final bool isDark = colors.isDark;
  final Color sheetBg = isDark ? const Color(0xFF141418) : Colors.white;
  final Color primaryText = colors.primaryText;
  final Color secondaryText = colors.secondaryText;

  void emitNotice(String message) {
    if (onNotice != null) {
      onNotice(message);
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: GoogleFonts.lato(color: primaryText),
          ),
          backgroundColor: colors.card,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1600),
        ),
      );
  }

  final String thumbUrl = ApiService.webSafeImageUrl(
    anime.posterUrl.trim().isNotEmpty
        ? anime.posterUrl.trim()
        : anime.bannerUrl.trim(),
  );

  final String effectiveSubtitle = (subtitle != null && subtitle.trim().isNotEmpty)
      ? subtitle.trim()
      : (anime.isMovie
          ? AppLocalizations.t('format_movie_full')
          : (anime.computedEpisodes > 0
              ? AppLocalizations.formatEpisodes(anime.computedEpisodes)
              : AppLocalizations.t('format_tv')));

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: sheetBg,
    isScrollControlled: true,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      side: BorderSide(color: colors.border, width: 1),
    ),
    builder: (sheetCtx) {
      return SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            savedAnimeNotifier,
            favoriteAnimeIdsNotifier,
          ]),
          builder: (_, __) {
            final bool isSaved = BookmarkManager.isSaved(anime.id);
            final bool isFavorite = BookmarkManager.isFavorite(anime.id);

            return Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Тұтқа
                  Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: secondaryText.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),

                  // Ықшам тақырып жолы (0px тік бұрышты постер + атау)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 42,
                          height: 60,
                          child: ClipRect(
                            child: thumbUrl.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: thumbUrl,
                                    fit: BoxFit.cover,
                                    memCacheWidth: 120,
                                    errorWidget: (_, __, ___) => Container(
                                      color: colors.surface,
                                      alignment: Alignment.center,
                                      child: Icon(
                                        Icons.movie_outlined,
                                        color: secondaryText,
                                        size: 18,
                                      ),
                                    ),
                                  )
                                : Container(
                                    color: colors.surface,
                                    alignment: Alignment.center,
                                    child: Icon(
                                      Icons.movie_outlined,
                                      color: secondaryText,
                                      size: 18,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                anime.displayTitle(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.montserrat(
                                  color: primaryText,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                effectiveSubtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.lato(
                                  color: secondaryText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  Divider(
                    height: 1,
                    color: colors.border,
                  ),
                  const SizedBox(height: 4),

                  if (onWatch != null)
                    _ActionTile(
                      icon: Icons.play_arrow_rounded,
                      iconColor: const Color(0xFF910029),
                      label: AppLocalizations.t('action_watch_now'),
                      textColor: primaryText,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        onWatch();
                      },
                    ),

                  if (onOpenDetail != null)
                    _ActionTile(
                      icon: Icons.info_outline_rounded,
                      iconColor: primaryText,
                      label: AppLocalizations.t('action_open_anime'),
                      textColor: primaryText,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        onOpenDetail();
                      },
                    ),

                  if (showToggleSave)
                    _ActionTile(
                      icon: isSaved
                          ? Icons.bookmark_remove_rounded
                          : Icons.bookmark_add_outlined,
                      iconColor:
                          isSaved ? const Color(0xFF910029) : primaryText,
                      label: isSaved
                          ? AppLocalizations.t('action_remove_saved')
                          : AppLocalizations.t('action_add_saved'),
                      textColor: primaryText,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        BookmarkManager.toggleSave(anime);
                        emitNotice(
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
                    ),

                  if (showToggleFavorite)
                    _ActionTile(
                      icon: isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      iconColor:
                          isFavorite ? const Color(0xFF910029) : primaryText,
                      label: isFavorite
                          ? AppLocalizations.t('action_remove_favorites')
                          : AppLocalizations.t('action_add_favorites'),
                      textColor: primaryText,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        BookmarkManager.toggleFavorite(anime);
                        emitNotice(
                          !isFavorite
                              ? AppLocalizations.tp(
                                  'favorites_added_toast',
                                  {'title': anime.displayTitle()},
                                )
                              : AppLocalizations.tp(
                                  'favorites_removed_toast',
                                  {'title': anime.displayTitle()},
                                ),
                        );
                      },
                    ),

                  _ActionTile(
                    icon: Icons.share_outlined,
                    iconColor: primaryText,
                    label: AppLocalizations.t('action_share'),
                    textColor: primaryText,
                    onTap: () async {
                      Navigator.of(sheetCtx).pop();
                      final String shareUrl =
                          'https://arigato.play/anime/${anime.id}';
                      await Clipboard.setData(ClipboardData(text: shareUrl));
                      emitNotice(AppLocalizations.t('share_link_copied'));
                    },
                  ),

                  if (onRemoveFromList != null)
                    _ActionTile(
                      icon: Icons.delete_outline_rounded,
                      iconColor: const Color(0xFFE53935),
                      label: removeLabel ?? AppLocalizations.t('remove_from_list'),
                      textColor: const Color(0xFFE53935),
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        onRemoveFromList();
                      },
                    ),
                ],
              ),
            );
          },
        ),
      );
    },
  );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.textColor,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final Color textColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -0.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: Icon(icon, color: iconColor, size: 22),
      title: Text(
        label,
        style: GoogleFonts.lato(
          color: textColor,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      onTap: onTap,
    );
  }
}
