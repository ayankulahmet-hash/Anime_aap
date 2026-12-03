import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../data/anime_repository.dart';
import '../utils/platform_layout.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/shimmer_skeleton.dart';
import 'login_screen.dart';
import 'onboarding_emotion_screen.dart';

/// "Arigato Play" қосымшасына қош келдіңіз (Welcome Screen) — `image_8bdab8.jpg`
/// дизайны негізінде жаңартылған нұсқа.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;

  List<String> _col1Posters = const [];
  List<String> _col2Posters = const [];
  List<String> _col3Posters = const [];

  @override
  void initState() {
    super.initState();
    // Өте баяу әрі байсалды қозғалыс (80 секундтық толық цикл)
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 80),
    )..repeat();
    _loadApiPosters();
  }

  Future<void> _loadApiPosters() async {
    try {
      final list = await AnimeRepository.fetchTopAnime(1);
      if (!mounted || list.isEmpty) return;
      final urls =
          list.map((a) => a.imageUrl).where((u) => u.isNotEmpty).toList();
      if (urls.length >= 18) {
        setState(() {
          _col1Posters = urls.sublist(0, 6);
          _col2Posters = urls.sublist(6, 12);
          _col3Posters = urls.sublist(12, 18);
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _navigateToStep1() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const OnboardingEmotionScreen()),
    );
  }

  void _navigateToLogin() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginScreen(fromWelcome: true)),
    );
  }

  void _showNotice(String message) {
    final theme = Theme.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: AppTheme.body(color: theme.colorScheme.onSurface),
          ),
          backgroundColor: theme.cardColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    // Үлкен экрандарда (shortestSide >= 600) ескі созылған WelcomeScreen көрсетілмейді —
    // бірден орталанған Arigato SSO Кіру экраны ашылады.
    if (!PlatformLayout.isMobileLayout(context)) {
      return const LoginScreen(fromWelcome: true);
    }

    final screenSize = MediaQuery.sizeOf(context);
    final theme = Theme.of(context);
    final bgColor = theme.scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: bgColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. BACKGROUND LAYER (Толық экран — SafeArea-ны елемейді)
          Positioned.fill(
            child: _TiltedPosterWall(
              controller: _animController,
              screenSize: screenSize,
              col1: _col1Posters,
              col2: _col2Posters,
              col3: _col3Posters,
            ),
          ),

          // 2. GRADIENT OVERLAY (Top: Transparent -> Middle: 60% bg -> Bottom: Solid bg)
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.42, 0.68, 1.0],
                    colors: [
                      Colors.transparent,
                      bgColor.withValues(alpha: 0.60),
                      bgColor,
                      bgColor,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 3. CONTENT LAYER (SafeArea ішінде, төменгі жаққа бекітілген)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: PremiumEntrance(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // 3. TAGS ROW (3 small pill-shaped tags)
                    const _FeatureTagsRow(),

                    const SizedBox(height: 20),

                    // 4. TEXT CONTENT
                    Text(
                      AppLocalizations.t('welcome_hero_title'),
                      textAlign: TextAlign.center,
                      style: AppTheme.heading(
                        color: theme.colorScheme.onSurface,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),

                    const SizedBox(height: 12),

                    Text(
                      AppLocalizations.t('welcome_hero_subtitle'),
                      textAlign: TextAlign.center,
                      style: AppTheme.body(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),

                    const SizedBox(height: 20),

                    // PAGINATION (16x6 pill #910029 + two 6x6 circles)
                    const _PageIndicators(),

                    const SizedBox(height: 30),

                    // 5. BUTTONS & FOOTER
                    _PrimaryActionButton(onTap: _navigateToStep1),

                    const SizedBox(height: 12),

                    _SecondaryActionButton(onTap: _navigateToLogin),

                    const SizedBox(height: 20),

                    Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: _TermsAndPrivacyFooter(
                        onTermsTap: () => _showNotice(
                          AppLocalizations.t('welcome_terms_toast'),
                        ),
                        onPrivacyTap: () => _showNotice(
                          AppLocalizations.t('welcome_privacy_toast'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 3 бағанды, қиғашталған әрі өте баяу сырғитын аниме постер торы
class _TiltedPosterWall extends StatelessWidget {
  const _TiltedPosterWall({
    required this.controller,
    required this.screenSize,
    required this.col1,
    required this.col2,
    required this.col3,
  });

  final AnimationController controller;
  final Size screenSize;
  final List<String> col1;
  final List<String> col2;
  final List<String> col3;

  static const double cardHeight = 165;
  static const double cardSpacing = 12;
  static const double itemTotal = cardHeight + cardSpacing;
  static const double middleInitialOffset = 80;

  @override
  Widget build(BuildContext context) {
    if (col1.isEmpty) return const SizedBox.shrink();
    final colWidth =
        ((screenSize.width - (cardSpacing * 2)) / 3).clamp(112.0, 126.0);
    final wallWidth = (colWidth * 3) + (cardSpacing * 2);
    final cycleHeight = col1.length * itemTotal;

    return IgnorePointer(
      child: Center(
        child: Transform.scale(
          scale: 1.28,
          child: Transform.rotate(
            angle: 0.18,
            child: SizedBox(
              width: wallWidth,
              height: screenSize.height * 1.5,
              child: AnimatedBuilder(
                animation: controller,
                builder: (context, _) {
                  final progress = controller.value;

                  final offset1 = (progress * cycleHeight) % cycleHeight;
                  final offset2 =
                      (((1.0 - progress) * cycleHeight) + middleInitialOffset) %
                          cycleHeight;
                  final offset3 = (progress * cycleHeight) % cycleHeight;

                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _PosterColumn(
                        images: col1,
                        width: colWidth,
                        offsetY: -offset1,
                        itemHeight: cardHeight,
                        spacing: cardSpacing,
                      ),
                      const SizedBox(width: cardSpacing),
                      _PosterColumn(
                        images: col2,
                        width: colWidth,
                        offsetY: -offset2,
                        itemHeight: cardHeight,
                        spacing: cardSpacing,
                      ),
                      const SizedBox(width: cardSpacing),
                      _PosterColumn(
                        images: col3,
                        width: colWidth,
                        offsetY: -offset3,
                        itemHeight: cardHeight,
                        spacing: cardSpacing,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PosterColumn extends StatelessWidget {
  const _PosterColumn({
    required this.images,
    required this.width,
    required this.offsetY,
    required this.itemHeight,
    required this.spacing,
  });

  final List<String> images;
  final double width;
  final double offsetY;
  final double itemHeight;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final duplicated = [...images, ...images];

    return SizedBox(
      width: width,
      child: ClipRect(
        child: Transform.translate(
          offset: Offset(0, offsetY),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final url in duplicated) ...[
                _PosterCard(
                  imageUrl: url,
                  width: width,
                  height: itemHeight,
                ),
                SizedBox(height: spacing),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PosterCard extends StatelessWidget {
  const _PosterCard({
    required this.imageUrl,
    required this.width,
    required this.height,
  });

  final String imageUrl;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.network(
        imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => ColoredBox(
          color: theme.cardColor,
          child: Center(
            child: Icon(
              Icons.movie_creation_outlined,
              color: colors.secondaryText,
              size: 24,
            ),
          ),
        ),
        loadingBuilder: (_, child, progress) {
          if (progress == null) return child;
          return const PosterShimmerPlaceholder();
        },
      ),
    );
  }
}

/// 3. TAGS ROW: 3 small pill-shaped tags
class _FeatureTagsRow extends StatelessWidget {
  const _FeatureTagsRow();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final onSurface = theme.colorScheme.onSurface;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // 1. [★ 1000+ Аниме]
          _TagPill(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.star_rounded,
                  size: 13,
                  color: AppColors.ratingStar,
                ),
                const SizedBox(width: 5),
                Text(
                  AppLocalizations.t('welcome_tag_1000_anime'),
                  style: AppTheme.body(
                    color: onSurface,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // 2. [🎤 QazDub дубляжы]
          _TagPill(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.mic_none_rounded,
                  size: 13,
                  color: onSurface,
                ),
                const SizedBox(width: 5),
                Text(
                  AppLocalizations.t('welcome_tag_qazdub'),
                  style: AppTheme.body(
                    color: onSurface,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // 3. [4K Ultra HD]
          _TagPill(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '4K ',
                  style: AppTheme.body(
                    color: onSurface,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'Ultra HD',
                  style: AppTheme.body(
                    color: colors.secondaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.secondarySurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
      ),
      child: child,
    );
  }
}

/// 4. PAGINATION: 3 dots (first is 16x6 pill #910029, others are 6x6 circles)
class _PageIndicators extends StatelessWidget {
  const _PageIndicators();

  @override
  Widget build(BuildContext context) {
    final inactiveColor = AppColors.of(context).shimmerHighlight;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 16,
          height: 6,
          decoration: BoxDecoration(
            color: AppColors.accent,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        const SizedBox(width: 6),
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: inactiveColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: inactiveColor,
            shape: BoxShape.circle,
          ),
        ),
      ],
    );
  }
}

/// 5. Primary Button: "Бастау →" (height: 54px, borderRadius: 14px, background #910029)
class _PrimaryActionButton extends StatelessWidget {
  const _PrimaryActionButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PremiumBounceButton(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 54,
        decoration: BoxDecoration(
          color: AppColors.accent,
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              AppLocalizations.t('welcome_start_btn'),
              style: AppTheme.heading(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.arrow_forward_rounded,
              size: 19,
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

/// Secondary Button: "Менде тіркелгі бар (Кіру)" (height: 54px, borderRadius: 14px)
class _SecondaryActionButton extends StatelessWidget {
  const _SecondaryActionButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return PremiumBounceButton(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 54,
        decoration: BoxDecoration(
          color: colors.secondarySurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border, width: 1),
        ),
        alignment: Alignment.center,
        child: Text(
          AppLocalizations.t('welcome_have_account_login'),
          style: AppTheme.body(
            color: theme.colorScheme.onSurface,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Footer Text (11px, highlighted links)
class _TermsAndPrivacyFooter extends StatelessWidget {
  const _TermsAndPrivacyFooter({
    required this.onTermsTap,
    required this.onPrivacyTap,
  });

  final VoidCallback onTermsTap;
  final VoidCallback onPrivacyTap;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        text: AppLocalizations.t('welcome_footer_prefix'),
        children: [
          TextSpan(
            text: AppLocalizations.t('welcome_footer_terms'),
            style: AppTheme.body(
              color: AppColors.textSecondary,
              fontSize: 11,
            ).copyWith(
              decoration: TextDecoration.underline,
              decorationColor: AppColors.textSecondary,
            ),
            recognizer: TapGestureRecognizer()..onTap = onTermsTap,
          ),
          TextSpan(text: AppLocalizations.t('welcome_footer_and')),
          TextSpan(
            text: AppLocalizations.t('welcome_footer_privacy'),
            style: AppTheme.body(
              color: AppColors.textSecondary,
              fontSize: 11,
            ).copyWith(
              decoration: TextDecoration.underline,
              decorationColor: AppColors.textSecondary,
            ),
            recognizer: TapGestureRecognizer()..onTap = onPrivacyTap,
          ),
          TextSpan(text: AppLocalizations.t('welcome_footer_suffix')),
        ],
      ),
      textAlign: TextAlign.center,
      style: AppTheme.body(
        color: AppColors.textSecondary,
        fontSize: 11,
        height: 1.4,
      ),
    );
  }
}
