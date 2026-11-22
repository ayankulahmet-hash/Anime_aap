import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import 'brand_logo.dart';

/// Жоғарғы панель: сол жақта логотип, оң жақта Жүктеулер және Профиль.
class ArigatoAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ArigatoAppBar({
    super.key,
    this.onDownloadsTap,
    this.onProfileTap,
  });

  final VoidCallback? onDownloadsTap;
  final VoidCallback? onProfileTap;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final iconColor = Theme.of(context).colorScheme.onSurface;
    return AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: palette.appBar,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: AppDimens.screenPadding,
      title: const BrandLogo(),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Divider(height: 1, thickness: 1, color: palette.navDivider),
      ),
      actions: [
        IconButton(
          tooltip: AppLocalizations.t('tooltip_downloads'),
          onPressed: onDownloadsTap,
          icon: Icon(Icons.download_rounded, color: iconColor),
        ),
        IconButton(
          tooltip: AppLocalizations.t('tooltip_profile'),
          onPressed: onProfileTap,
          icon: Icon(Icons.account_circle_outlined, color: iconColor),
        ),
        const SizedBox(width: AppDimens.screenPadding - 8),
      ],
    );
  }
}
