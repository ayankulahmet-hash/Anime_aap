import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../core/theme/app_colors.dart';

/// Постер суреттері жүктелгенде сұр жәшіктің орнына көмір-қара OLED
/// қабаттарында (`#121215` -> `#23232B`) жұмсақ жылтырайтын shimmer плейсхолдері.
class PosterShimmerPlaceholder extends StatelessWidget {
  const PosterShimmerPlaceholder({
    super.key,
    this.borderRadius,
    this.width,
    this.height,
  });

  final BorderRadiusGeometry? borderRadius;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final box = Container(
      width: width ?? double.infinity,
      height: height ?? double.infinity,
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: borderRadius ?? BorderRadius.zero,
      ),
    );

    if (reduceMotion) {
      return box;
    }

    return box
        .animate(onPlay: (controller) => controller.repeat())
        .shimmer(
          duration: 1200.ms,
          color: palette.shimmerHighlight.withValues(alpha: 0.72),
          angle: 0.35,
        );
  }
}

/// Тізімдер мен скелетон блоктарына арналған әмбебап shimmer жолағы.
class ShimmerBox extends StatelessWidget {
  const ShimmerBox({
    super.key,
    this.width,
    this.height,
    this.borderRadius,
  });

  final double? width;
  final double? height;
  final BorderRadiusGeometry? borderRadius;

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: palette.secondarySurface,
        borderRadius: borderRadius ?? BorderRadius.circular(6),
      ),
    );

    if (reduceMotion) {
      return box;
    }

    return box
        .animate(onPlay: (controller) => controller.repeat())
        .shimmer(
          duration: 1200.ms,
          color: palette.shimmerHighlight.withValues(alpha: 0.75),
          angle: 0.35,
        );
  }
}

