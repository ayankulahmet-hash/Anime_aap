import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/theme/app_colors.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// IN-PLACE MICRO-FEEDBACK SYSTEM + TOP-CENTER COMPACT ALERT PILL
/// 1. ArigatoTopNotice: slim top-center capsule ONLY for critical errors/warnings
/// 2. AnimatedBookmarkIcon: spring scale + cherry-red ripple ring on Save
/// 3. AnimatedFavoriteHeart: pulse + subtle radial burst on Favorite
/// 4. InPlaceConfirmCheck: compact inline ✓ that fades out cleanly
/// 5. PlayerCenterFeedbackBadge: 0.55s center-video HUD icon (play/pause/±10s/mute)
/// ═══════════════════════════════════════════════════════════════════════════

/// Slim top-center floating capsule strictly for important errors & warnings
/// (network loss, server error, wrong password, account banned, AI limit).
/// Never overlaps the bottom navigation capsule or the floating AI button.
class ArigatoTopNotice {
  ArigatoTopNotice._();

  static OverlayEntry? _activeEntry;

  static void dismiss() {
    final entry = _activeEntry;
    _activeEntry = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }

  static void show(
    BuildContext context, {
    required String message,
    bool isError = true,
    Duration duration = const Duration(milliseconds: 2600),
  }) {
    final clean = message.trim();
    if (clean.isEmpty) return;

    final OverlayState? overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    dismiss();

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayCtx) => _TopNoticeCapsule(
        message: clean,
        isError: isError,
        duration: duration,
        onDismiss: () {
          if (_activeEntry == entry) {
            dismiss();
          } else if (entry.mounted) {
            entry.remove();
          }
        },
      ),
    );

    _activeEntry = entry;
    overlay.insert(entry);
  }
}

class _TopNoticeCapsule extends StatefulWidget {
  const _TopNoticeCapsule({
    required this.message,
    required this.isError,
    required this.duration,
    required this.onDismiss,
  });

  final String message;
  final bool isError;
  final Duration duration;
  final VoidCallback onDismiss;

  @override
  State<_TopNoticeCapsule> createState() => _TopNoticeCapsuleState();
}

class _TopNoticeCapsuleState extends State<_TopNoticeCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  Timer? _autoDismissTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.35),
      end: Offset.zero,
    ).animate(curved);
    _controller.forward();
    _autoDismissTimer = Timer(widget.duration, () {
      if (mounted) {
        widget.onDismiss();
      }
    });
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final colors = AppColors.of(context);
    final double topSafe = MediaQuery.paddingOf(context).top;
    final Color accentColor =
        widget.isError ? const Color(0xFF910029) : const Color(0xFFFFB300);

    final Widget pill = Material(
      color: Colors.transparent,
      child: GestureDetector(
        onTap: widget.onDismiss,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF18181E) : Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: accentColor.withValues(alpha: isDark ? 0.65 : 0.45),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.14),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.isError
                    ? Icons.error_outline_rounded
                    : Icons.info_outline_rounded,
                color: accentColor,
                size: 18,
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  widget.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: colors.primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.close_rounded,
                color: colors.secondaryText,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );

    return Positioned(
      top: topSafe + 14,
      left: 16,
      right: 16,
      child: Align(
        alignment: Alignment.topCenter,
        child: reduceMotion
            ? pill
            : FadeTransition(
                opacity: _opacity,
                child: SlideTransition(position: _slide, child: pill),
              ),
      ),
    );
  }
}

/// Bookmark icon with spring bounce + subtle cherry-red expanding ripple ring
/// whenever [isSaved] transitions to true. Handles rapid taps smoothly.
class AnimatedBookmarkIcon extends StatefulWidget {
  const AnimatedBookmarkIcon({
    super.key,
    required this.isSaved,
    this.size = 22,
    this.savedColor = const Color(0xFF910029),
    this.unsavedColor,
  });

  final bool isSaved;
  final double size;
  final Color savedColor;
  final Color? unsavedColor;

  @override
  State<AnimatedBookmarkIcon> createState() => _AnimatedBookmarkIconState();
}

class _AnimatedBookmarkIconState extends State<AnimatedBookmarkIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedBookmarkIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isSaved != widget.isSaved) {
      if (!kIsWeb) {
        HapticFeedback.lightImpact();
      }
      if (!MediaQuery.disableAnimationsOf(context)) {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color defaultUnsaved =
        widget.unsavedColor ?? AppColors.of(context).primaryText;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    final Widget icon = Icon(
      widget.isSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
      color: widget.isSaved ? widget.savedColor : defaultUnsaved,
      size: widget.size,
    );

    if (reduceMotion) return icon;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final double t = _controller.value;
        // Spring pop on save, gentle dip on unsave
        final double scale = t == 0
            ? 1.0
            : widget.isSaved
                ? 1.0 + math.sin(t * math.pi) * 0.24
                : 1.0 - math.sin(t * math.pi) * 0.12;
        final double ringOpacity =
            (widget.isSaved && t > 0 && t < 1) ? (1.0 - t) * 0.55 : 0.0;
        final double ringSize = widget.size * (0.9 + t * 0.95);

        return SizedBox(
          width: widget.size + 6,
          height: widget.size + 6,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (ringOpacity > 0.01)
                Container(
                  width: ringSize,
                  height: ringSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: widget.savedColor.withValues(alpha: ringOpacity),
                      width: 1.8,
                    ),
                  ),
                ),
              Transform.scale(scale: scale, child: child),
            ],
          ),
        );
      },
      child: icon,
    );
  }
}

/// Favorite heart icon with subtle heartbeat pulse + cherry-red ring burst.
class AnimatedFavoriteHeart extends StatefulWidget {
  const AnimatedFavoriteHeart({
    super.key,
    required this.isFavorite,
    this.size = 22,
    this.activeColor = const Color(0xFF910029),
    this.inactiveColor,
  });

  final bool isFavorite;
  final double size;
  final Color activeColor;
  final Color? inactiveColor;

  @override
  State<AnimatedFavoriteHeart> createState() => _AnimatedFavoriteHeartState();
}

class _AnimatedFavoriteHeartState extends State<AnimatedFavoriteHeart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedFavoriteHeart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isFavorite != widget.isFavorite) {
      if (!kIsWeb) {
        HapticFeedback.lightImpact();
      }
      if (!MediaQuery.disableAnimationsOf(context)) {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color defaultInactive =
        widget.inactiveColor ?? AppColors.of(context).primaryText;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    final Widget icon = Icon(
      widget.isFavorite
          ? Icons.favorite_rounded
          : Icons.favorite_border_rounded,
      color: widget.isFavorite ? widget.activeColor : defaultInactive,
      size: widget.size,
    );

    if (reduceMotion) return icon;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final double t = _controller.value;
        final double scale = t == 0
            ? 1.0
            : widget.isFavorite
                ? 1.0 + math.sin(t * math.pi) * 0.28
                : 1.0 - math.sin(t * math.pi) * 0.12;
        final double ringOpacity =
            (widget.isFavorite && t > 0 && t < 1) ? (1.0 - t) * 0.55 : 0.0;
        final double ringSize = widget.size * (0.85 + t * 1.05);

        return SizedBox(
          width: widget.size + 6,
          height: widget.size + 6,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (ringOpacity > 0.01)
                Container(
                  width: ringSize,
                  height: ringSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: widget.activeColor.withValues(alpha: ringOpacity),
                      width: 1.8,
                    ),
                  ),
                ),
              Transform.scale(scale: scale, child: child),
            ],
          ),
        );
      },
      child: icon,
    );
  }
}

/// Compact inline ✓ confirmation badge that smoothly appears and fades out
/// next to switches, profile saves, or status toggles without shifting layout.
class InPlaceConfirmCheck extends StatelessWidget {
  const InPlaceConfirmCheck({
    super.key,
    required this.visible,
    this.color = const Color(0xFF22C55E),
    this.size = 17,
  });

  final bool visible;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedOpacity(
      opacity: visible ? 1.0 : 0.0,
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: AnimatedScale(
        scale: visible ? 1.0 : 0.65,
        duration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        child: Icon(
          Icons.check_circle_rounded,
          color: color,
          size: size,
        ),
      ),
    );
  }
}
