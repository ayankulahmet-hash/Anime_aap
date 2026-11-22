import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/watch_history_state.dart';
import 'premium_bounce_button.dart';
import 'shimmer_skeleton.dart';

/// "Көруді жалғастыру" карточкасы (16:9 Crunchyroll / Netflix стилі).
class ContinueWatchingCard extends StatelessWidget {
  const ContinueWatchingCard({
    super.key,
    required this.item,
    this.onTap,
    this.onRemove,
    this.width = 268,
    this.height,
  });

  final WatchProgressItem item;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final double width;
  final double? height;

  static String _voiceoverBadgeLabel(String? voiceoverId) {
    final normalized = (voiceoverId ?? '').trim().toLowerCase();
    switch (normalized) {
      case 'anilibria_ru':
      case 'anilibria':
        return 'AniLibria';
      case 'animevost_ru':
      case 'animevost':
        return 'AnimeVost';
      case 'kodik_ru':
      case 'kodik':
      case 'dreamcast':
        return 'Kodik';
      case 'consumet_sub':
      case 'ru_sub':
        return 'Subtitles';
      case 'consumet_dub':
      case 'en_dub':
        return 'English Dub';
      case 'japanese_original':
      case 'jp_sub':
        return 'Original JP';
      default:
        return 'AniLibria';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final anime = item.anime;
    final String rawThumb = (anime != null && anime.bannerUrl.isNotEmpty)
        ? anime.bannerUrl
        : item.posterUrl;
    final String cardImageUrl = rawThumb.trim();

    final String episodeShort = AppLocalizations.tp(
      'episode_badge_short',
      {'num': '${item.episodeNumber}'},
    );
    final String voiceoverLabel =
        '$episodeShort • ${_voiceoverBadgeLabel(item.selectedVoiceover)}';
    final int remainingMinutes = item.durationSeconds > 0
        ? math.max(1, (item.remainingSeconds / 60).ceil())
        : 0;
    final String remainingMinLabel = remainingMinutes > 0
        ? AppLocalizations.tp(
            'continue_remaining_min',
            {'min': '$remainingMinutes'},
          )
        : item.formattedRemaining;

    final Widget cardInner = Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
        boxShadow: isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x16000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Толық енді 16:9 постер/кадр суреті
          if (cardImageUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: cardImageUrl,
              fit: BoxFit.cover,
              placeholder: (context, url) => const PosterShimmerPlaceholder(),
              errorWidget: (context, url, error) => _buildImageFallback(colors),
            )
          else
            _buildImageFallback(colors),

          // 2. Төменгі бөлігін анық оқуға арналған қараңғы градиент
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.42, 0.72, 1.0],
                  colors: [
                    Colors.black.withValues(alpha: 0.14),
                    Colors.black.withValues(alpha: 0.30),
                    Colors.black.withValues(alpha: 0.78),
                    Colors.black.withValues(alpha: 0.94),
                  ],
                ),
              ),
            ),
          ),

          // 3. Ортаңғы әйнекті (Glassmorphic) Play түймесі
          Align(
            alignment: const Alignment(0, -0.22),
            child: ClipOval(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.50),
                      width: 1.2,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
              ),
            ),
          ),

          // 4. Төменгі overlay мәтіні (Атауы, серия + озвучка, қалған уақыт)
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.displayTitle(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: AppColors.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              voiceoverLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.lato(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      remainingMinLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.lato(
                        color: const Color(0xFFD5D5DC),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 5. Ең астыңғы шетіндегі #910029 прогресс-жолағы
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SizedBox(
              height: 3.5,
              child: LinearProgressIndicator(
                value: item.progress.clamp(0.04, 1.0),
                backgroundColor: Colors.white.withValues(alpha: 0.22),
                valueColor: const AlwaysStoppedAnimation<Color>(
                  AppColors.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          PremiumBounceButton(
            onTap: onTap ?? () {},
            child: height != null
                ? SizedBox(width: width, height: height, child: cardInner)
                : AspectRatio(aspectRatio: 16 / 9, child: cardInner),
          ),
          if (onRemove != null)
            Positioned(
              top: 8,
              right: 8,
              child: Tooltip(
                message: AppLocalizations.t('watch_history_remove_tooltip'),
                child: PremiumBounceButton(
                  onTap: onRemove!,
                  child: ClipOval(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.56),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.25),
                            width: 1,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildImageFallback(AppPalette colors) {
    return Container(
      color: colors.surface,
      alignment: Alignment.center,
      child: Icon(
        Icons.broken_image_outlined,
        color: colors.secondaryText,
        size: 28,
      ),
    );
  }
}
