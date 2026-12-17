import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../utils/platform_layout.dart';

/// Басты бет соңындағы ықшам қара Footer:
/// - `あ ARIGATO` логотипі
/// - Негізгі бөлім сілтемелері (`Басты бет`, `Жаңа`, `Танымал`, `Категориялар`)
/// - Тіл ауыстырғыш (`ҚАЗ | РУС | ENG`)
/// - Android APK жүктеу сілтемесі және қысқа ақпарат
class ArigatoFooter extends StatelessWidget {
  const ArigatoFooter({
    super.key,
    required this.horizontalPadding,
    required this.onNavigateTab,
    required this.onDownloadApk,
  });

  final double horizontalPadding;
  final ValueChanged<int> onNavigateTab;
  final VoidCallback onDownloadApk;

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final String lang = localeNotifier.currentLanguage;
    final String apkLabel = lang == 'ru'
        ? 'Скачать Android APK'
        : (lang == 'en' ? 'Download Android APK' : 'Android APK жүктеу');
    final String tagline = lang == 'ru'
        ? '© 2026 Arigato Play. Аниме онлайн на казахском, русском и английском.'
        : (lang == 'en'
            ? '© 2026 Arigato Play. Watch anime online in Kazakh, Russian & English.'
            : '© 2026 Arigato Play. Қазақша, орысша және ағылшынша аниме порталы.');

    final colors = AppColors.of(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(
          top: BorderSide(color: colors.border, width: 1),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        isMobile ? 28 : 34,
        horizontalPadding,
        isMobile ? 124 : 36,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: isMobile
              ? _buildMobileFooter(context, lang, apkLabel, tagline)
              : _buildDesktopFooter(context, lang, apkLabel, tagline),
        ),
      ),
    );
  }

  Widget _buildBrandLogo(AppPalette colors) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: const Color(0xFF910029),
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.center,
          child: Text(
            'あ',
            style: GoogleFonts.montserrat(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Text(
          'ARIGATO',
          style: GoogleFonts.montserrat(
            color: colors.primaryText,
            fontSize: 16,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.6,
          ),
        ),
      ],
    );
  }

  Widget _buildLanguageSwitcher(String currentLang, AppPalette colors) {
    const langs = [
      (code: 'kk', label: 'ҚАЗ'),
      (code: 'ru', label: 'РУС'),
      (code: 'en', label: 'ENG'),
    ];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: langs.map((item) {
          final bool active = currentLang == item.code;
          return GestureDetector(
            onTap: () => localeNotifier.setLanguage(item.code),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: active ? const Color(0xFF910029) : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                item.label,
                style: GoogleFonts.montserrat(
                  color: active ? Colors.white : colors.secondaryText,
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildApkButton(String label, AppPalette colors) {
    return InkWell(
      onTap: onDownloadApk,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.android_rounded,
              color: Color(0xFF910029),
              size: 16,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: GoogleFonts.montserrat(
                color: colors.primaryText,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavLinks(BuildContext context) {
    final links = [
      (label: context.tr('nav_home'), tab: 0),
      (label: context.tr('nav_new'), tab: 4),
      (label: context.tr('nav_popular'), tab: 2),
      (label: context.tr('nav_categories'), tab: 2),
    ];
    return Wrap(
      spacing: 20,
      runSpacing: 10,
      children: links.map((l) {
        return _FooterNavLink(
          label: l.label,
          onTap: () => onNavigateTab(l.tab),
        );
      }).toList(),
    );
  }

  Widget _buildDesktopFooter(
    BuildContext context,
    String lang,
    String apkLabel,
    String tagline,
  ) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _buildBrandLogo(colors),
            const SizedBox(width: 36),
            Expanded(child: _buildNavLinks(context)),
            const SizedBox(width: 20),
            _buildApkButton(apkLabel, colors),
            const SizedBox(width: 12),
            _buildLanguageSwitcher(lang, colors),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          tagline,
          style: GoogleFonts.lato(
            color: colors.secondaryText,
            fontSize: 12.5,
          ),
        ),
      ],
    );
  }

  Widget _buildMobileFooter(
    BuildContext context,
    String lang,
    String apkLabel,
    String tagline,
  ) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            _buildBrandLogo(colors),
            _buildLanguageSwitcher(lang, colors),
          ],
        ),
        const SizedBox(height: 18),
        _buildNavLinks(context),
        const SizedBox(height: 16),
        _buildApkButton(apkLabel, colors),
        const SizedBox(height: 16),
        Text(
          tagline,
          style: GoogleFonts.lato(
            color: colors.secondaryText,
            fontSize: 12,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class _FooterNavLink extends StatefulWidget {
  const _FooterNavLink({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  State<_FooterNavLink> createState() => _FooterNavLinkState();
}

class _FooterNavLinkState extends State<_FooterNavLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 160),
          style: GoogleFonts.lato(
            color: _hovered
                ? AppColors.of(context).primaryText
                : AppColors.of(context).secondaryText,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
          child: Text(widget.label),
        ),
      ),
    );
  }
}
