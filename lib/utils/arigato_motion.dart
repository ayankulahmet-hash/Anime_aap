import 'package:flutter/material.dart';

/// Centralized motion constants and transitions for Arigato Play.
/// Respects system "Reduce Motion" (`MediaQuery.disableAnimationsOf`).
abstract final class ArigatoMotion {
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration normal = Duration(milliseconds: 240);
  static const Duration page = Duration(milliseconds: 260);
  static const Curve easeOut = Curves.easeOutCubic;
  static const Curve easeInOut = Curves.easeInOutCubic;

  static Duration resolve(BuildContext context, Duration duration) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
  }
}

/// Crisp, fast (240ms) fade + subtle slide page transition for all routes.
/// Automatically disables motion when user prefers reduced animations.
class ArigatoPageTransitionsBuilder extends PageTransitionsBuilder {
  const ArigatoPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }

    final CurvedAnimation curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.0, 0.025),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// Smooth content crossfade for switching genres, schedule days, voiceovers,
/// or catalog filters without layout jumps.
class ArigatoContentSwitch extends StatelessWidget {
  const ArigatoContentSwitch({
    super.key,
    required this.switchKey,
    required this.child,
    this.duration = ArigatoMotion.fast,
  });

  final Object switchKey;
  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) return child;

    return RepaintBoundary(
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (widget, anim) {
          return FadeTransition(opacity: anim, child: widget);
        },
        child: KeyedSubtree(
          key: ValueKey<Object>(switchKey),
          child: child,
        ),
      ),
    );
  }
}
