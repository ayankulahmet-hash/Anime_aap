import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/theme/app_colors.dart';
import '../utils/platform_layout.dart';
import 'premium_bounce_button.dart';

/// Барлық 5 бос/қате күйге (Көру тарихы, Интернет/Қате, Хабарламалар, Сақталғандар, Іздеу)
/// арналған ортақ адаптивті анимациялық чиби-маскот виджеті (Мобильді + Планшет/ПК + Popover).
///
/// Ескерту: `SliverFillRemaining(hasScrollBody: false)` ішінде intrinsic өлшемдермен
/// 100% үйлесімді болуы үшін `LayoutBuilder` және ішкі `SingleChildScrollView`
/// қолданылмайды — өлшем `MediaQuery.sizeOf(context)` арқылы есептеледі.
class MascotEmptyState extends StatelessWidget {
  const MascotEmptyState({
    super.key,
    required this.assetPath,
    required this.title,
    this.subtitle,
    this.hintText,
    this.actionLabel,
    this.onAction,
    this.fallbackIcon = Icons.auto_awesome_rounded,
    this.compactPopover = false,
  });

  final String assetPath;
  final String title;
  final String? subtitle;
  final String? hintText;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData fallbackIcon;

  /// `380px` Popover терезелерінде ықшам (`220px`) көрсетілуі үшін
  final bool compactPopover;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final bool isDark = colors.isDark;
    final double screenW = MediaQuery.sizeOf(context).width;
    final bool isNarrowPopover = compactPopover || screenW <= 400;

    final double mascotWidth;
    if (isNarrowPopover) {
      final double maxSafeW = screenW > 48 ? screenW - 48 : 220.0;
      mascotWidth = 220.0.clamp(160.0, maxSafeW < 160.0 ? 160.0 : maxSafeW);
    } else if (isMobile) {
      mascotWidth = (screenW * 0.65).clamp(235.0, 250.0);
    } else {
      mascotWidth = (screenW * 0.28).clamp(300.0, 330.0);
    }

    final String safeAsset = assetPath.trim();
    final String safeTitle = title.trim();
    final String safeSubtitle = (subtitle ?? '').trim();
    final String safeHint = (hintText ?? '').trim();
    final String safeActionLabel = (actionLabel ?? '').trim();
    final VoidCallback? actionCallback = onAction;

    final Widget fallbackBadge = Center(
      child: Container(
        width: isNarrowPopover ? 58 : 72,
        height: isNarrowPopover ? 58 : 72,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.12),
          ),
        ),
        alignment: Alignment.center,
        child: Icon(
          fallbackIcon,
          color: const Color(0xFF910029),
          size: isNarrowPopover ? 28 : 34,
        ),
      ),
    );

    final Widget gifFrame = Container(
      width: mascotWidth,
      color: const Color(0xFF000000),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: safeAsset.isNotEmpty
            ? Image.asset(
                safeAsset,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => fallbackBadge,
              )
            : fallbackBadge,
      ),
    );

    // Қараңғы режимде (Dark) ешқандай жақтаусыз тікелей #000000 фонмен бірігеді;
    // Жарық режимде (Light) ClipRRect(18) ішіндегі жинақы #000000 карточка ретінде көрінеді.
    final Widget mascotVisual = (isDark || isNarrowPopover)
        ? gifFrame
        : Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: gifFrame,
            ),
          );

    final Widget content = Padding(
      padding: EdgeInsets.fromLTRB(
        isNarrowPopover ? 18 : 24,
        isNarrowPopover ? 16 : 24,
        isNarrowPopover ? 18 : 24,
        isNarrowPopover ? 18 : (isMobile ? 112 : 44),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          mascotVisual,
          SizedBox(height: isNarrowPopover ? 10 : 16),
          Text(
            safeTitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.montserrat(
              color: isNarrowPopover ? Colors.white : colors.primaryText,
              fontSize: isNarrowPopover ? 15.5 : (isMobile ? 18 : 20),
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
          if (safeSubtitle.isNotEmpty) ...[
            SizedBox(height: isNarrowPopover ? 5 : 8),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isNarrowPopover ? 320 : 420,
              ),
              child: Text(
                safeSubtitle,
                textAlign: TextAlign.center,
                style: GoogleFonts.lato(
                  color: isNarrowPopover
                      ? const Color(0xFFA0A0A0)
                      : colors.secondaryText,
                  fontSize: isNarrowPopover ? 12.5 : 14,
                  height: 1.45,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          if (safeHint.isNotEmpty) ...[
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isNarrowPopover ? 320 : 400,
              ),
              child: Text(
                safeHint,
                textAlign: TextAlign.center,
                style: GoogleFonts.lato(
                  color: (isNarrowPopover
                          ? const Color(0xFFA0A0A0)
                          : colors.secondaryText)
                      .withValues(alpha: 0.8),
                  fontSize: 12.5,
                  height: 1.4,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
          if (safeActionLabel.isNotEmpty && actionCallback != null) ...[
            SizedBox(height: isNarrowPopover ? 16 : 24),
            Center(
              child: ConstrainedBox(
                constraints: isNarrowPopover
                    ? const BoxConstraints(minWidth: 140, maxWidth: 240)
                    : const BoxConstraints(minWidth: 180, maxWidth: 260),
                child: PremiumBounceButton(
                  onTap: actionCallback,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: isNarrowPopover ? 22 : 28,
                      vertical: isNarrowPopover ? 11 : 14,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF910029),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF910029).withValues(alpha: 0.42),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            safeActionLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: isNarrowPopover ? 13 : 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (isNarrowPopover) {
      return Center(child: content);
    }

    return SafeArea(
      top: false,
      bottom: isMobile,
      child: Center(child: content),
    );
  }
}
