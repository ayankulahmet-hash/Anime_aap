import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import 'premium_bounce_button.dart';

/// Бөлім тақырыбы ("Көруді жалғастыру", "Танымал" т.б.).
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.onSeeAll,
  });

  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final palette = AppColors.of(context);
    return Padding(
      padding: AppDimens.horizontal,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.montserrat(
                color: onSurface,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
          ),
          if (onSeeAll != null)
            PremiumBounceButton(
              onTap: onSeeAll!,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  AppLocalizations.t('btn_more'),
                  style: GoogleFonts.lato(
                    color: palette.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
