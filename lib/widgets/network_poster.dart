import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import 'shimmer_skeleton.dart';

/// Желі суреті: жүктелу/қате кезінде қою-сұр (#121212) контейнер мен белгіше көрсетеді.
class NetworkPoster extends StatelessWidget {
  const NetworkPoster({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.cacheWidth,
  });

  final String url;
  final BoxFit fit;
  final Alignment alignment;
  final int? cacheWidth;

  Widget _buildFallbackPlaceholder(BuildContext context) {
    final palette = AppColors.of(context);
    return Container(
      color: palette.shimmerBase,
      alignment: Alignment.center,
      child: Icon(
        Icons.broken_image_outlined,
        color: palette.secondaryText,
        size: 32,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cleanUrl = url.trim().replaceFirst('http://', 'https://');

    if (cleanUrl.isEmpty) {
      return _buildFallbackPlaceholder(context);
    }

    return Image.network(
      cleanUrl,
      fit: fit,
      alignment: alignment,
      cacheWidth: cacheWidth,
      filterQuality: FilterQuality.high,
      width: double.infinity,
      height: double.infinity,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return const PosterShimmerPlaceholder();
      },
      errorBuilder: (context, error, stackTrace) {
        final proxyUrl =
            'https://wsrv.nl/?url=${Uri.encodeComponent(cleanUrl)}&w=780&output=jpg';
        return Image.network(
          proxyUrl,
          fit: fit,
          alignment: alignment,
          cacheWidth: cacheWidth,
          filterQuality: FilterQuality.high,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, __, ___) => _buildFallbackPlaceholder(context),
        );
      },
    );
  }
}
