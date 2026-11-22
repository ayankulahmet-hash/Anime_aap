import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

/// Премиум жұмсақ серпіліс (soft-bounce) және тактильді діріл (haptic feedback)
/// беретін интерактивті орауыш виджет (`scale: 0.96`, `Curves.easeOutBack` + `HapticFeedback.lightImpact`).
class PremiumBounceButton extends StatefulWidget {
  const PremiumBounceButton({
    super.key,
    required this.child,
    required this.onTap,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool enabled;

  @override
  State<PremiumBounceButton> createState() => _PremiumBounceButtonState();
}

class _PremiumBounceButtonState extends State<PremiumBounceButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return Opacity(
        opacity: 0.5,
        child: widget.child,
      );
    }

    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        HapticFeedback.lightImpact();
        setState(() => _isPressed = true);
      },
      onTapUp: (_) {
        setState(() => _isPressed = false);
        widget.onTap();
      },
      onTapCancel: () {
        setState(() => _isPressed = false);
      },
      child: AnimatedScale(
        scale: _isPressed && !reduceMotion ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: _isPressed && reduceMotion ? 0.85 : 1.0,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Экрандар ашылғанда карточкалар мен тізімдерді 250ms ішінде
/// жұмсақ сырғытып (`fade + slideY`) шығаратын анимация орауышы.
class PremiumEntrance extends StatelessWidget {
  const PremiumEntrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
  });

  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion) {
      return child;
    }

    return child
        .animate(delay: delay)
        .fadeIn(duration: 250.ms, curve: Curves.easeOutCubic)
        .slideY(
          begin: 0.04,
          end: 0,
          duration: 250.ms,
          curve: Curves.easeOutCubic,
        );
  }
}

extension PremiumEntranceExtension on Widget {
  Widget animateEntrance({Duration delay = Duration.zero}) {
    return PremiumEntrance(delay: delay, child: this);
  }
}
