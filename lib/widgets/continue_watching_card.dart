import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../data/watch_history_state.dart';
import '../utils/platform_layout.dart';
import 'mobile_anime_action_sheet.dart';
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
      case 'original_sub':
      case 'japanese_original':
      case 'consumet_sub':
      case 'jp_sub':
      case 'ru_sub':
        return AppLocalizations.t('audio_opt_japanese_original');
      case 'english_dub':
      case 'consumet_dub':
      case 'en_dub':
        return 'English Dub';
      case 'anilibria_ru':
      case 'anilibria':
      default:
        return 'AniLibria';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final anime = item.anime;
    final String rawThumb = (anime != null && anime.bannerUrl.isNotEmpty)
        ? anime.bannerUrl
        : item.posterUrl;
    final String cardImageUrl = ApiService.webSafeImageUrl(rawThumb.trim());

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

    // Телефон нұсқасы (shortestSide < 600): 0px тік бұрышты 16:9 кадр + жіңішке #910029 прогресс + астында атау, серия және ⋮ мәзірі
    if (isMobile) {
      final String mobileMeta = remainingMinLabel.trim().isNotEmpty
          ? '$episodeShort • $remainingMinLabel'
          : voiceoverLabel;
      return SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: onTap,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (cardImageUrl.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: cardImageUrl,
                          fit: BoxFit.cover,
                          memCacheWidth: 560,
                          fadeInDuration: const Duration(milliseconds: 200),
                          filterQuality: FilterQuality.high,
                          placeholder: (_, __) =>
                              const PosterShimmerPlaceholder(),
                          errorWidget: (_, __, ___) => _buildProxyOrFallback(
                            rawThumb: rawThumb,
                            currentUrl: cardImageUrl,
                            colors: colors,
                            memCacheWidth: 560,
                          ),
                        )
                      else
                        _buildImageFallback(colors),
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.55, 1.0],
                              colors: [
                                Colors.black.withValues(alpha: 0.12),
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.55),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Center(
                        child: ClipOval(
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.48),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.45),
                                  width: 1.1,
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
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: SizedBox(
                          height: 3.5,
                          child: LinearProgressIndicator(
                            value: item.progress.clamp(0.04, 1.0),
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.24),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFF910029),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onTap,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.displayTitle(),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.lato(
                              color: colors.primaryText,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            mobileMeta,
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
                      anime: item.resolveAnimeModel(),
                      subtitle: mobileMeta,
                      onWatch: onTap,
                      onRemoveFromList: onRemove,
                      removeLabel: AppLocalizations.t('action_remove_history'),
                    ),
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 28,
                      height: 32,
                      child: Center(
                        child: Icon(
                          Icons.more_vert_rounded,
                          size: 18,
                          color: colors.secondaryText,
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

  Widget _buildProxyOrFallback({
    required String rawThumb,
    required String currentUrl,
    required AppPalette colors,
    required int memCacheWidth,
  }) {
    if (kIsWeb && !currentUrl.contains('/api/image-proxy')) {
      final String proxyUrl = ApiService.proxiedImageUrl(rawThumb);
      if (proxyUrl.isNotEmpty) {
        return CachedNetworkImage(
          imageUrl: proxyUrl,
          fit: BoxFit.cover,
          memCacheWidth: memCacheWidth,
          fadeInDuration: const Duration(milliseconds: 180),
          filterQuality: FilterQuality.medium,
          placeholder: (_, __) => const PosterShimmerPlaceholder(),
          errorWidget: (_, __, ___) => _buildImageFallback(colors),
        );
      }
    }
    return _buildImageFallback(colors);
  }

  Widget _buildImageFallback(AppPalette colors) {
    final String display = item.displayTitle().trim();
    final String initial =
        display.isNotEmpty ? display[0].toUpperCase() : 'A';
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF1A1016),
            colors.surface,
          ],
        ),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFF910029).withValues(alpha: 0.22),
              shape: BoxShape.circle,
              border: Border.all(
                color: const Color(0xFF910029).withValues(alpha: 0.65),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: GoogleFonts.montserrat(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (display.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              display,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: GoogleFonts.lato(
                color: Colors.white70,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
