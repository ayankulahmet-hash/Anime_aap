import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../theme/theme_controller.dart';
import 'premium_bounce_button.dart';

/// Тақырып ауыстыру батырмасының стилі.
enum ThemeToggleStyle {
  /// Жоғарғы панельге (Header/SliverAppBar) арналған ықшам иконка батырмасы.
  icon,

  /// Профиль экранының баптаулар тізіміне арналған толық жол карточкасы.
  settingsRow,
}

/// Түнгі / Күндізгі режимді ауыстыратын анимацияланған виджет (`PremiumBounceButton` ішінде).
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({
    super.key,
    this.style = ThemeToggleStyle.icon,
    this.size = 38,
    this.isCircular = true,
  });

  /// Жоғарғы панельдер үшін ықшам Күн/Ай иконка батырмасы.
  const ThemeToggleButton.icon({
    super.key,
    this.size = 38,
    this.isCircular = true,
  }) : style = ThemeToggleStyle.icon;

  /// Профиль баптаулары үшін толық жол карточкасы ("Түнгі / Күндізгі режим").
  const ThemeToggleButton.tile({
    super.key,
  })  : style = ThemeToggleStyle.settingsRow,
        size = 38,
        isCircular = false;

  final ThemeToggleStyle style;
  final double size;
  final bool isCircular;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, mode, _) {
        final isDark = mode == ThemeMode.dark;
        final colors = AppColors.of(context);
        if (style == ThemeToggleStyle.settingsRow) {
          return _buildSettingsRowTile(colors, isDark);
        }
        return _buildHeaderIconButton(colors, isDark);
      },
    );
  }

  /// 1. Жоғарғы панельге арналған Күн / Ай иконка батырмасы
  Widget _buildHeaderIconButton(AppPalette colors, bool isDark) {
    return PremiumBounceButton(
      onTap: themeController.toggleTheme,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colors.secondarySurface,
          borderRadius: BorderRadius.circular(isCircular ? size / 2 : 12),
          border: Border.all(
            color: colors.border,
            width: 1,
          ),
        ),
        alignment: Alignment.center,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            return RotationTransition(
              turns: Tween<double>(begin: 0.75, end: 1.0).animate(animation),
              child: ScaleTransition(
                scale: animation,
                child: child,
              ),
            );
          },
          child: isDark
              ? Icon(
                  Icons.dark_mode_rounded,
                  key: const ValueKey('dark_moon_icon'),
                  color: colors.primaryText,
                  size: 19,
                )
              : const Icon(
                  Icons.wb_sunny_rounded,
                  key: ValueKey('light_sun_icon'),
                  color: AppColors.warning,
                  size: 20,
                ),
        ),
      ),
    );
  }

  /// 2. Профиль экранына арналған "Түнгі / Күндізгі режим" баптау жолы
  Widget _buildSettingsRowTile(AppPalette colors, bool isDark) {
    return PremiumBounceButton(
      onTap: themeController.toggleTheme,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: colors.border,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.secondarySurface,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: colors.border,
                  width: 1,
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                isDark ? Icons.dark_mode_rounded : Icons.wb_sunny_rounded,
                color: isDark ? colors.primaryText : AppColors.warning,
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppLocalizations.t('menu_dark_mode'),
                    style: GoogleFonts.lato(
                      color: colors.primaryText,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isDark ? 'OLED Dark Mode' : 'Clean Light Mode',
                    style: GoogleFonts.lato(
                      color: colors.secondaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
