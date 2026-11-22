import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';

/// Әзірге дайын емес бөлімдер үшін уақытша экран (бренд иконкасымен).
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({
    super.key,
    required this.title,
    this.subtitle,
  });

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: AppDimens.cardRadius,
              child: Image.asset(
                'assets/images/app_icon.png',
                width: 96,
                height: 96,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              style: GoogleFonts.montserrat(
                color: theme.colorScheme.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle ?? AppLocalizations.t('placeholder_coming_soon'),
              textAlign: TextAlign.center,
              style: GoogleFonts.lato(color: colors.secondaryText, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
