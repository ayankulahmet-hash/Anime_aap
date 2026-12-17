import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Single shared shimmer clock for the entire app.
/// Uses ONE ref-counted [Ticker] driving a [ValueNotifier<double>] (0.0 -> 1.0)
/// so 1 or 100 skeletons share the exact same lightweight 60/120Hz rhythm and
/// stop ticking completely when no skeleton is mounted.
class ArigatoShimmerClock {
  ArigatoShimmerClock._();
  static final ArigatoShimmerClock instance = ArigatoShimmerClock._();

  static const int _periodMicros = 1400000; // 1.4s sweep

  final ValueNotifier<double> progress = ValueNotifier<double>(0.0);
  Ticker? _ticker;
  int _refCount = 0;

  void retain() {
    _refCount++;
    if (_refCount == 1) {
      _ticker ??= Ticker(_onTick);
      if (!_ticker!.isActive) {
        _ticker!.start();
      }
    }
  }

  void release() {
    if (_refCount > 0) _refCount--;
    if (_refCount == 0 && _ticker != null) {
      _ticker!.stop();
      _ticker!.dispose();
      _ticker = null;
    }
  }

  void _onTick(Duration elapsed) {
    final double phase =
        (elapsed.inMicroseconds % _periodMicros) / _periodMicros;
    progress.value = phase;
  }
}

class _SlidingGradientTransform extends GradientTransform {
  const _SlidingGradientTransform(this.slidePercent);

  final double slidePercent;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    return Matrix4.translationValues(bounds.width * slidePercent, 0.0, 0.0);
  }
}

/// Base GPU-friendly shimmer surface (zero saveLayer, RepaintBoundary isolated,
/// shared ticker, theme-aware Dark/Light colors, reduce-motion compliant).
class _SharedShimmerSurface extends StatefulWidget {
  const _SharedShimmerSurface({
    required this.borderRadius,
    this.width,
    this.height,
    this.border,
  });

  final BorderRadiusGeometry borderRadius;
  final double? width;
  final double? height;
  final BoxBorder? border;

  @override
  State<_SharedShimmerSurface> createState() => _SharedShimmerSurfaceState();
}

class _SharedShimmerSurfaceState extends State<_SharedShimmerSurface> {
  bool _retained = false;

  void _syncClock(bool animate) {
    if (animate && !_retained) {
      ArigatoShimmerClock.instance.retain();
      _retained = true;
    } else if (!animate && _retained) {
      ArigatoShimmerClock.instance.release();
      _retained = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncClock(!reduceMotion);
  }

  @override
  void dispose() {
    _syncClock(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    final Color baseColor =
        isDark ? const Color(0xFF141419) : const Color(0xFFE5E7EE);
    final Color highlightColor =
        isDark ? const Color(0xFF252530) : const Color(0xFFF7F8FC);

    if (reduceMotion) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: baseColor,
            borderRadius: widget.borderRadius,
            border: widget.border,
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: ValueListenableBuilder<double>(
        valueListenable: ArigatoShimmerClock.instance.progress,
        builder: (context, t, _) {
          // Sweep smoothly from -1.4 to +1.4 across the element width
          final double slide = -1.4 + (t * 2.8);
          return SizedBox(
            width: widget.width,
            height: widget.height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: widget.borderRadius,
                border: widget.border,
                gradient: LinearGradient(
                  begin: const Alignment(-1.0, -0.2),
                  end: const Alignment(1.0, 0.2),
                  colors: <Color>[
                    baseColor,
                    baseColor,
                    highlightColor,
                    baseColor,
                    baseColor,
                  ],
                  stops: const <double>[0.0, 0.30, 0.50, 0.70, 1.0],
                  transform: _SlidingGradientTransform(slide),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Постерлер мен баннерлер үшін тік бұрышты (`BorderRadius.zero`) shimmer плейсхолдері.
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
    return _SharedShimmerSurface(
      width: width ?? double.infinity,
      height: height ?? double.infinity,
      borderRadius: borderRadius ?? BorderRadius.zero,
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
    this.border,
  });

  final double? width;
  final double? height;
  final BorderRadiusGeometry? borderRadius;
  final BoxBorder? border;

  @override
  Widget build(BuildContext context) {
    return _SharedShimmerSurface(
      width: width,
      height: height,
      borderRadius: borderRadius ?? BorderRadius.circular(6),
      border: border,
    );
  }
}

/// Қаңқадан нақты контентке жұмсақ ауысу (220ms easeOutCubic, reduce-motion сақтайды).
class SkeletonCrossfade extends StatelessWidget {
  const SkeletonCrossfade({
    super.key,
    required this.isLoading,
    required this.skeleton,
    required this.child,
    this.duration = const Duration(milliseconds: 220),
  });

  final bool isLoading;
  final Widget skeleton;
  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      return isLoading ? skeleton : child;
    }

    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topLeft,
          children: <Widget>[
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      child: KeyedSubtree(
        key: ValueKey<bool>(isLoading),
        child: isLoading ? skeleton : child,
      ),
    );
  }
}
