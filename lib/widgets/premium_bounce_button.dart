import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

/// Премиум жұмсақ серпіліс (soft-bounce) және мобильді тактильді діріл
/// (`scale: 0.97`, `Curves.easeOutCubic` + mobile `HapticFeedback.lightImpact`).
class PremiumBounceButton extends StatefulWidget {
  const PremiumBounceButton({
    super.key,
    required this.child,
    required this.onTap,
    this.enabled = true,
    this.pressedScale = 0.97,
    this.enableHaptic = true,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool enabled;
  final double pressedScale;
  final bool enableHaptic;

  @override
  State<PremiumBounceButton> createState() => _PremiumBounceButtonState();
}

class _PremiumBounceButtonState extends State<PremiumBounceButton> {
  bool _isPressed = false;

  void _triggerHaptic() {
    if (!widget.enableHaptic || kIsWeb) return;
    HapticFeedback.lightImpact();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return Opacity(
        opacity: 0.5,
        child: widget.child,
      );
    }

    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          _triggerHaptic();
          if (!_isPressed) setState(() => _isPressed = true);
        },
        onTapUp: (_) {
          if (_isPressed) setState(() => _isPressed = false);
          widget.onTap();
        },
        onTapCancel: () {
          if (_isPressed) setState(() => _isPressed = false);
        },
        child: AnimatedScale(
          scale: _isPressed && !reduceMotion ? widget.pressedScale : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: _isPressed && reduceMotion ? 0.85 : 1.0,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Экрандар ашылғанда карточкалар мен тізімдерді 220ms ішінде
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
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      return child;
    }

    return RepaintBoundary(
      child: child
          .animate(delay: delay)
          .fadeIn(duration: 220.ms, curve: Curves.easeOutCubic)
          .slideY(
            begin: 0.03,
            end: 0,
            duration: 220.ms,
            curve: Curves.easeOutCubic,
          ),
    );
  }
}

extension PremiumEntranceExtension on Widget {
  Widget animateEntrance({Duration delay = Duration.zero}) {
    return PremiumEntrance(delay: delay, child: this);
  }
}
