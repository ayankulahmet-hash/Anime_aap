import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import 'premium_bounce_button.dart';

/// Толық дөңгелек жанр чипі.
class GenreChip extends StatelessWidget {
  const GenreChip({
    super.key,
    required this.label,
    this.backgroundColor,
    this.onTap,
  });

  final String label;
  final Color? backgroundColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor ?? palette.secondarySurface,
        borderRadius: AppDimens.chipRadius,
        border: Border.all(
          color: palette.border,
          width: 1,
        ),
      ),
      child: Text(
        label,
        style: GoogleFonts.lato(
          color: palette.secondaryText,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
    if (onTap == null) return chip;
    return PremiumBounceButton(onTap: onTap!, child: chip);
  }
}
