import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import 'shimmer_skeleton.dart';

/// Желі суреті: `w342`/`w500` TMDB өлшемі, міндетті `memCacheWidth` (<= 420px),
/// `FilterQuality.medium`, 200ms fade-in және дискілік кэштеу (`CachedNetworkImage`).
class NetworkPoster extends StatelessWidget {
  const NetworkPoster({
    super.key,
    required this.url,
    this.title,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.cacheWidth,
  });

  final String url;
  final String? title;
  final BoxFit fit;
  final Alignment alignment;
  final int? cacheWidth;

  Widget _buildFallbackPlaceholder(BuildContext context) {
    final palette = AppColors.of(context);
    final String cleanTitle = (title ?? '').trim();
    final String initial = cleanTitle.isNotEmpty
        ? cleanTitle.characters.first.toUpperCase()
        : 'あ';
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.shimmerBase,
            const Color(0xFF141016),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: const Color(0xFF910029).withValues(alpha: 0.18),
          shape: BoxShape.circle,
          border: Border.all(
            color: const Color(0xFF910029).withValues(alpha: 0.45),
            width: 1,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: TextStyle(
            color: palette.primaryText.withValues(alpha: 0.82),
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rawClean = url.trim().replaceFirst('http://', 'https://');
    if (rawClean.isEmpty) {
      return _buildFallbackPlaceholder(context);
    }

    final String targetSize =
        (cacheWidth != null && cacheWidth! > 380) ? 'w500' : 'w342';
    final String optimizedUrl = ApiService.isTmdbImageUrl(rawClean)
        ? ApiService.tmdbSizedImageUrl(rawClean, size: targetSize)
        : ApiService.webSafeImageUrl(rawClean);
    final String effectiveUrl = optimizedUrl.isNotEmpty ? optimizedUrl : rawClean;

    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final double logicalW =
            constraints.maxWidth.isFinite && constraints.maxWidth > 0
                ? constraints.maxWidth
                : 185.0;
        final int resolvedCacheWidth = (cacheWidth ?? (logicalW * dpr).round())
            .clamp(160, 420);

        return CachedNetworkImage(
          imageUrl: effectiveUrl,
          fit: fit,
          alignment: alignment,
          memCacheWidth: resolvedCacheWidth,
          fadeInDuration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 220),
          fadeInCurve: Curves.easeOutCubic,
          filterQuality: FilterQuality.medium,
          width: double.infinity,
          height: double.infinity,
          placeholder: (_, __) => const PosterShimmerPlaceholder(),
          errorWidget: (_, __, ___) {
            // Вебте CORS бұғаттаса (мысалы, s4.anilist.co) — /api/image-proxy арқылы 1 реттік резерв
            if (kIsWeb && !effectiveUrl.contains('/api/image-proxy')) {
              final String proxyFallback = ApiService.proxiedImageUrl(rawClean);
              if (proxyFallback.isNotEmpty) {
                return CachedNetworkImage(
                  imageUrl: proxyFallback,
                  fit: fit,
                  alignment: alignment,
                  memCacheWidth: resolvedCacheWidth,
                  fadeInDuration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  filterQuality: FilterQuality.medium,
                  width: double.infinity,
                  height: double.infinity,
                  placeholder: (_, __) => const PosterShimmerPlaceholder(),
                  errorWidget: (_, __, ___) => _buildFallbackPlaceholder(context),
                );
              }
            }
            return _buildFallbackPlaceholder(context);
          },
        );
      },
    );
  }
}
