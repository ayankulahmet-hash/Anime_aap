import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../utils/platform_layout.dart';
import 'premium_bounce_button.dart';

/// Бөлім тақырыбы ("Қазір танымал", "Жоғары рейтингті" т.б.).
/// - Кең экрандарда (`width >= 600`): «Толығырақ» орнында ықшам `<` және `>` сырғыту батырмалары (`#910029` hover).
/// - Телефонда (`width < 600`): мобильді «Толығырақ» сілтемесі өзгеріссіз сақталады.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.onSeeAll,
    this.onScrollBack,
    this.onScrollForward,
    this.horizontalPadding,
    this.subtitle,
  });

  final String title;
  final VoidCallback? onSeeAll;
  final VoidCallback? onScrollBack;
  final VoidCallback? onScrollForward;
  final double? horizontalPadding;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final palette = AppColors.of(context);
    final double hPad =
        horizontalPadding ?? Responsive.horizontalPagePadding(context);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.montserrat(
                color: palette.primaryText,
                fontSize: isMobile ? 18 : 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
          ),
          const SizedBox(width: 12),
          if (!isMobile && (onScrollBack != null || onScrollForward != null))
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _HeaderScrollArrowButton(
                  icon: Icons.chevron_left_rounded,
                  tooltip: AppLocalizations.t('back'),
                  onTap: onScrollBack,
                ),
                const SizedBox(width: 8),
                _HeaderScrollArrowButton(
                  icon: Icons.chevron_right_rounded,
                  tooltip: AppLocalizations.t('forward'),
                  onTap: onScrollForward,
                ),
              ],
            )
          else if (isMobile && onSeeAll != null)
            PremiumBounceButton(
              onTap: onSeeAll!,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      subtitle ?? AppLocalizations.t('all'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.lato(
                        color: palette.secondaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: palette.secondaryText,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeaderScrollArrowButton extends StatefulWidget {
  const _HeaderScrollArrowButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  State<_HeaderScrollArrowButton> createState() =>
      _HeaderScrollArrowButtonState();
}

class _HeaderScrollArrowButtonState extends State<_HeaderScrollArrowButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor:
            enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _isHovered && enabled
                  ? const Color(0xFF910029)
                  : const Color(0xFF16161C).withValues(alpha: 0.90),
              shape: BoxShape.circle,
              border: Border.all(
                color: _isHovered && enabled
                    ? const Color(0xFF910029)
                    : Colors.white.withValues(alpha: 0.16),
                width: 1.1,
              ),
              boxShadow: _isHovered && enabled
                  ? [
                      BoxShadow(
                        color: const Color(0xFF910029).withValues(alpha: 0.45),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              color: Colors.white.withValues(alpha: enabled ? 0.95 : 0.35),
              size: 21,
            ),
          ),
        ),
      ),
    );
  }
}
