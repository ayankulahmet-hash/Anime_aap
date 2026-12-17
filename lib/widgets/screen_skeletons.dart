import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import 'network_poster.dart';
import 'shimmer_skeleton.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// EXACT SHAPE-MATCHED SCREEN SKELETONS (DESKTOP + MOBILE, DARK + LIGHT)
/// All skeletons share the single lightweight [ArigatoShimmerClock] ticker.
/// ═══════════════════════════════════════════════════════════════════════════

/// 1. HOME SCREEN SKELETON
/// Matches: Hero Banner -> Popular Row -> Continue Watching -> TOP-10 ->
/// Spotlight -> Weekly Schedule -> Movies Bento -> Genre Explorer.
class HomeScreenSkeleton extends StatelessWidget {
  const HomeScreenSkeleton({super.key, required this.isDesktop});

  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    final Size screen = MediaQuery.sizeOf(context);
    final double hPad = isDesktop ? 48.0 : 16.0;
    final double sectionGap = isDesktop ? 48.0 : 32.0;
    final double heroHeight = isDesktop
        ? (screen.height * 0.68).clamp(500.0, 680.0)
        : (screen.height * 0.50).clamp(400.0, 460.0);

    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1) Hero Banner Skeleton
          _HeroBannerSkeleton(height: heroHeight, isDesktop: isDesktop),
          SizedBox(height: isDesktop ? 36 : 24),

          // 2) Popular Row Skeleton (2:3 sharp posters)
          _HorizontalPosterRowSkeleton(
            horizontalPadding: hPad,
            cardWidth: isDesktop ? 182 : 132,
            cardHeight: isDesktop ? 270 : 196,
            count: isDesktop ? 7 : 4,
          ),
          SizedBox(height: sectionGap),

          // 3) Continue Watching Skeleton (16:9 horizontal cards)
          _ContinueWatchingSkeleton(horizontalPadding: hPad, isDesktop: isDesktop),
          SizedBox(height: sectionGap),

          // 4) TOP-10 Row Skeleton (large rank + 2:3 poster)
          _TopTenRowSkeleton(horizontalPadding: hPad, isDesktop: isDesktop),
          SizedBox(height: sectionGap),

          // 5) Spotlight Promo Banner Skeleton
          Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: ShimmerBox(
              width: double.infinity,
              height: isDesktop ? 340 : 220,
              borderRadius: BorderRadius.zero,
            ),
          ),
          SizedBox(height: sectionGap),

          // 6) Weekly Schedule Skeleton
          _WeeklyScheduleSkeleton(horizontalPadding: hPad, isDesktop: isDesktop),
          SizedBox(height: sectionGap),

          // 7) Movies Bento Skeleton (Desktop: 1 large + 4 small; Mobile: horizontal row)
          _MoviesBentoSkeleton(horizontalPadding: hPad, isDesktop: isDesktop),
          SizedBox(height: sectionGap),

          // 8) Genre Explorer Skeleton (capsule tabs + poster row)
          _GenreExplorerSkeleton(horizontalPadding: hPad, isDesktop: isDesktop),
          const SizedBox(height: 96),
        ],
      ),
    );
  }
}

class _HeroBannerSkeleton extends StatelessWidget {
  const _HeroBannerSkeleton({required this.height, required this.isDesktop});

  final double height;
  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    return SizedBox(
      width: double.infinity,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const PosterShimmerPlaceholder(borderRadius: BorderRadius.zero),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  palette.bg.withValues(alpha: 0.72),
                  palette.bg,
                ],
                stops: const [0.35, 0.80, 1.0],
              ),
            ),
          ),
          Positioned(
            left: isDesktop ? 56 : 16,
            right: isDesktop ? null : 16,
            bottom: isDesktop ? 52 : 24,
            child: SizedBox(
              width: isDesktop ? 460 : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Logo slot
                  ShimmerBox(
                    width: isDesktop ? 280 : 210,
                    height: isDesktop ? 58 : 42,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  const SizedBox(height: 16),
                  // 2-3 description lines
                  ShimmerBox(
                    width: isDesktop ? 420 : double.infinity,
                    height: 13,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 8),
                  ShimmerBox(
                    width: isDesktop ? 360 : 240,
                    height: 13,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  if (isDesktop) ...[
                    const SizedBox(height: 8),
                    ShimmerBox(
                      width: 260,
                      height: 13,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                  const SizedBox(height: 22),
                  // Two capsule action buttons
                  Row(
                    children: [
                      if (isDesktop)
                        ShimmerBox(
                          width: 170,
                          height: 48,
                          borderRadius: BorderRadius.circular(999),
                        )
                      else
                        Expanded(
                          child: ShimmerBox(
                            height: 48,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      const SizedBox(width: 12),
                      ShimmerBox(
                        width: isDesktop ? 150 : 48,
                        height: 48,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ],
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

class _HorizontalPosterRowSkeleton extends StatelessWidget {
  const _HorizontalPosterRowSkeleton({
    required this.horizontalPadding,
    required this.cardWidth,
    required this.cardHeight,
    required this.count,
  });

  final double horizontalPadding;
  final double cardWidth;
  final double cardHeight;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Row(
            children: [
              const ShimmerBox(width: 200, height: 22),
              const Spacer(),
              ShimmerBox(
                width: 68,
                height: 28,
                borderRadius: BorderRadius.circular(999),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: cardHeight + 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            itemCount: count,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (_, __) => SizedBox(
              width: cardWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PosterShimmerPlaceholder(
                    width: cardWidth,
                    height: cardHeight,
                    borderRadius: BorderRadius.zero,
                  ),
                  const SizedBox(height: 10),
                  ShimmerBox(width: cardWidth * 0.85, height: 13),
                  const SizedBox(height: 6),
                  ShimmerBox(width: cardWidth * 0.52, height: 11),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ContinueWatchingSkeleton extends StatelessWidget {
  const _ContinueWatchingSkeleton({
    required this.horizontalPadding,
    required this.isDesktop,
  });

  final double horizontalPadding;
  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    final int count = isDesktop ? 3 : 2;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ShimmerBox(width: 220, height: 22),
          const SizedBox(height: 16),
          Row(
            children: List.generate(count, (i) {
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i == count - 1 ? 0 : 16),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: PosterShimmerPlaceholder(
                          borderRadius: BorderRadius.zero,
                        ),
                      ),
                      SizedBox(height: 10),
                      ShimmerBox(width: 160, height: 13),
                      SizedBox(height: 6),
                      ShimmerBox(width: 96, height: 11),
                    ],
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _TopTenRowSkeleton extends StatelessWidget {
  const _TopTenRowSkeleton({
    required this.horizontalPadding,
    required this.isDesktop,
  });

  final double horizontalPadding;
  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    final double posterW = isDesktop ? 164 : 126;
    final double posterH = isDesktop ? 242 : 186;
    final int count = isDesktop ? 6 : 3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: const ShimmerBox(width: 210, height: 22),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: posterH + 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            itemCount: count,
            separatorBuilder: (_, __) => const SizedBox(width: 20),
            itemBuilder: (_, __) => Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ShimmerBox(
                  width: isDesktop ? 42 : 30,
                  height: isDesktop ? 86 : 64,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(width: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PosterShimmerPlaceholder(
                      width: posterW,
                      height: posterH,
                      borderRadius: BorderRadius.zero,
                    ),
                    const SizedBox(height: 10),
                    ShimmerBox(width: posterW * 0.8, height: 13),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _WeeklyScheduleSkeleton extends StatelessWidget {
  const _WeeklyScheduleSkeleton({
    required this.horizontalPadding,
    required this.isDesktop,
  });

  final double horizontalPadding;
  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ShimmerBox(width: 240, height: 22),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(
              7,
              (_) => ShimmerBox(
                width: isDesktop ? 76 : 54,
                height: 36,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 18),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: isDesktop ? 4 : 3,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: isDesktop ? 2 : 1,
              mainAxisSpacing: 12,
              crossAxisSpacing: 14,
              mainAxisExtent: 82,
            ),
            itemBuilder: (_, __) => Row(
              children: [
                const PosterShimmerPlaceholder(
                  width: 56,
                  height: 80,
                  borderRadius: BorderRadius.zero,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShimmerBox(width: 170, height: 14),
                      SizedBox(height: 8),
                      ShimmerBox(width: 110, height: 11),
                    ],
                  ),
                ),
                ShimmerBox(
                  width: 56,
                  height: 26,
                  borderRadius: BorderRadius.circular(999),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MoviesBentoSkeleton extends StatelessWidget {
  const _MoviesBentoSkeleton({
    required this.horizontalPadding,
    required this.isDesktop,
  });

  final double horizontalPadding;
  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    if (!isDesktop) {
      return _HorizontalPosterRowSkeleton(
        horizontalPadding: horizontalPadding,
        cardWidth: 132,
        cardHeight: 196,
        count: 4,
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShimmerBox(width: 240, height: 22),
          SizedBox(height: 16),
          SizedBox(
            height: 360,
            child: Row(
              children: [
                // 1 Large Featured Movie
                Expanded(
                  flex: 5,
                  child: PosterShimmerPlaceholder(
                    borderRadius: BorderRadius.zero,
                  ),
                ),
                SizedBox(width: 14),
                // 4 Smaller Movies (2x2)
                Expanded(
                  flex: 5,
                  child: Column(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              child: PosterShimmerPlaceholder(
                                borderRadius: BorderRadius.zero,
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: PosterShimmerPlaceholder(
                                borderRadius: BorderRadius.zero,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 14),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              child: PosterShimmerPlaceholder(
                                borderRadius: BorderRadius.zero,
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: PosterShimmerPlaceholder(
                                borderRadius: BorderRadius.zero,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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

class _GenreExplorerSkeleton extends StatelessWidget {
  const _GenreExplorerSkeleton({
    required this.horizontalPadding,
    required this.isDesktop,
  });

  final double horizontalPadding;
  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            children: List.generate(
              isDesktop ? 7 : 4,
              (_) => ShimmerBox(
                width: 96,
                height: 36,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        _HorizontalPosterRowSkeleton(
          horizontalPadding: horizontalPadding,
          cardWidth: isDesktop ? 176 : 132,
          cardHeight: isDesktop ? 260 : 196,
          count: isDesktop ? 6 : 3,
        ),
      ],
    );
  }
}

/// 2. VERTICAL POSTER GRID SKELETON (New Releases, Catalog/Categories, Saved, Genre Detail)
class PosterGridSkeleton extends StatelessWidget {
  const PosterGridSkeleton({
    super.key,
    required this.isDesktop,
    this.itemCount,
    this.padding,
    this.shrinkWrap = false,
  });

  final bool isDesktop;
  final int? itemCount;
  final EdgeInsetsGeometry? padding;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    final int crossAxisCount = width >= 1400
        ? 6
        : width >= 1100
            ? 5
            : width >= 800
                ? 4
                : width >= 540
                    ? 3
                    : 2;
    final int total = itemCount ?? (crossAxisCount * 2);

    return GridView.builder(
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap
          ? const NeverScrollableScrollPhysics()
          : const NeverScrollableScrollPhysics(),
      padding: padding ??
          EdgeInsets.symmetric(
            horizontal: isDesktop ? 48 : 16,
            vertical: 16,
          ),
      itemCount: total,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: isDesktop ? 18 : 12,
        mainAxisSpacing: isDesktop ? 24 : 18,
        childAspectRatio: 0.57,
      ),
      itemBuilder: (_, __) => const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: PosterShimmerPlaceholder(borderRadius: BorderRadius.zero),
          ),
          SizedBox(height: 10),
          ShimmerBox(width: double.infinity, height: 13),
          SizedBox(height: 6),
          ShimmerBox(width: 78, height: 11),
        ],
      ),
    );
  }
}

/// 3. ALPHABETICAL CATALOG LIST SKELETON (Wide horizontal banner + 3-line description)
class AlphabeticalCatalogSkeleton extends StatelessWidget {
  const AlphabeticalCatalogSkeleton({
    super.key,
    required this.isDesktop,
    this.itemCount = 6,
    this.padding,
  });

  final bool isDesktop;
  final int itemCount;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: padding ??
          EdgeInsets.symmetric(
            horizontal: isDesktop ? 48 : 16,
            vertical: 12,
          ),
      itemCount: itemCount,
      separatorBuilder: (_, __) => const SizedBox(height: 16),
      itemBuilder: (_, __) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PosterShimmerPlaceholder(
            width: isDesktop ? 210 : 128,
            height: isDesktop ? 120 : 82,
            borderRadius: BorderRadius.zero,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShimmerBox(
                  width: isDesktop ? 260 : 160,
                  height: 16,
                ),
                const SizedBox(height: 10),
                const ShimmerBox(width: double.infinity, height: 12),
                const SizedBox(height: 6),
                const ShimmerBox(width: double.infinity, height: 12),
                const SizedBox(height: 6),
                ShimmerBox(width: isDesktop ? 320 : 140, height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 4. NOTIFICATION LIST SKELETON (NotificationsScreen + Desktop Bell Popover)
class NotificationListSkeleton extends StatelessWidget {
  const NotificationListSkeleton({
    super.key,
    this.compact = false,
    this.itemCount = 5,
  });

  final bool compact;
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 16,
        vertical: compact ? 8 : 14,
      ),
      itemCount: itemCount,
      separatorBuilder: (_, __) => SizedBox(height: compact ? 10 : 14),
      itemBuilder: (_, __) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PosterShimmerPlaceholder(
            width: compact ? 42 : 52,
            height: compact ? 58 : 72,
            borderRadius: BorderRadius.zero,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShimmerBox(width: compact ? 150 : 210, height: 14),
                const SizedBox(height: 8),
                const ShimmerBox(width: double.infinity, height: 11),
                const SizedBox(height: 5),
                ShimmerBox(width: compact ? 120 : 180, height: 11),
                const SizedBox(height: 8),
                const ShimmerBox(width: 68, height: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 5. ANIME DETAIL SCREEN SKELETON (Shows known poster/title immediately if available)
class AnimeDetailSkeleton extends StatelessWidget {
  const AnimeDetailSkeleton({
    super.key,
    required this.isDesktop,
    this.initialTitle,
    this.initialPosterUrl,
  });

  final bool isDesktop;
  final String? initialTitle;
  final String? initialPosterUrl;

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final double hPad = isDesktop ? 48 : 16;

    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(hPad, isDesktop ? 88 : 68, hPad, 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isDesktop)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left: 16:9 Player / Banner Area (~65%)
                  Expanded(
                    flex: 65,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (initialTitle != null && initialTitle!.isNotEmpty) ...[
                          Text(
                            initialTitle!,
                            style: AppTheme.heading(
                              color: palette.primaryText,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 14),
                        ] else ...[
                          const ShimmerBox(width: 300, height: 28),
                          const SizedBox(height: 14),
                        ],
                        const AspectRatio(
                          aspectRatio: 16 / 9,
                          child: PosterShimmerPlaceholder(
                            borderRadius: BorderRadius.all(Radius.circular(16)),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            ShimmerBox(
                              width: 150,
                              height: 44,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            const SizedBox(width: 12),
                            ShimmerBox(
                              width: 150,
                              height: 44,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 20),
                  // Right: Episodes & Voiceover Panel (~35%)
                  const Expanded(
                    flex: 35,
                    child: EpisodesPanelSkeleton(),
                  ),
                ],
              )
            else ...[
              // Mobile: Banner + Title + Buttons + Episodes
              AspectRatio(
                aspectRatio: 16 / 9,
                child: (initialPosterUrl != null && initialPosterUrl!.isNotEmpty)
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          NetworkPoster(url: initialPosterUrl!, fit: BoxFit.cover),
                          ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
                        ],
                      )
                    : const PosterShimmerPlaceholder(
                        borderRadius: BorderRadius.all(Radius.circular(14)),
                      ),
              ),
              const SizedBox(height: 16),
              if (initialTitle != null && initialTitle!.isNotEmpty)
                Text(
                  initialTitle!,
                  style: AppTheme.heading(
                    color: palette.primaryText,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                )
              else
                const ShimmerBox(width: 240, height: 24),
              const SizedBox(height: 12),
              const ShimmerBox(width: double.infinity, height: 13),
              const SizedBox(height: 8),
              const ShimmerBox(width: 260, height: 13),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ShimmerBox(
                      height: 46,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ShimmerBox(
                    width: 46,
                    height: 46,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const EpisodesPanelSkeleton(compact: true),
            ],
            const SizedBox(height: 28),
            // Description lines
            const ShimmerBox(width: double.infinity, height: 13),
            const SizedBox(height: 8),
            const ShimmerBox(width: double.infinity, height: 13),
            const SizedBox(height: 8),
            const ShimmerBox(width: 340, height: 13),
          ],
        ),
      ),
    );
  }
}

/// 6. PLAYER CINEMA SKELETON (16:9 shimmer cinema + compact "Preparing episode..." pill)
class PlayerCinemaSkeleton extends StatelessWidget {
  const PlayerCinemaSkeleton({
    super.key,
    this.statusText,
    this.borderRadius = BorderRadius.zero,
  });

  final String? statusText;
  final BorderRadiusGeometry borderRadius;

  @override
  Widget build(BuildContext context) {
    final String label = (statusText != null && statusText!.trim().isNotEmpty)
        ? statusText!.trim()
        : AppLocalizations.t('preparing_episode');

    return ClipRRect(
      borderRadius: borderRadius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const PosterShimmerPlaceholder(borderRadius: BorderRadius.zero),
          // Subtle cinema vignette
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 1.1,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.45),
                ],
              ),
            ),
          ),
          // Centered compact status pill
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.68),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: const Color(0xFF910029).withValues(alpha: 0.55),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFF910029),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Bottom fake timeline skeleton
          Positioned(
            left: 18,
            right: 18,
            bottom: 16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ShimmerBox(
                  width: double.infinity,
                  height: 4,
                  borderRadius: BorderRadius.circular(999),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    ShimmerBox(
                      width: 28,
                      height: 28,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    const SizedBox(width: 10),
                    const ShimmerBox(width: 64, height: 12),
                    const Spacer(),
                    ShimmerBox(
                      width: 28,
                      height: 28,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 7. EPISODES & VOICEOVER PANEL SKELETON
class EpisodesPanelSkeleton extends StatelessWidget {
  const EpisodesPanelSkeleton({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Voiceover chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(
              3,
              (_) => ShimmerBox(
                width: 82,
                height: 30,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Episode cards
          ...List.generate(
            compact ? 4 : 6,
            (i) => Padding(
              padding: EdgeInsets.only(bottom: i == (compact ? 3 : 5) ? 0 : 8),
              child: ShimmerBox(
                width: double.infinity,
                height: 52,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 8. PROFILE STATS SKELETON
class ProfileStatsSkeleton extends StatelessWidget {
  const ProfileStatsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 2.1,
      children: List.generate(
        4,
        (_) => ShimmerBox(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}

/// 9. AI ASSISTANT THINKING / RESPONSE SKELETON
class AiThinkingSkeleton extends StatelessWidget {
  const AiThinkingSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ShimmerBox(
                width: 24,
                height: 24,
                borderRadius: BorderRadius.circular(999),
              ),
              const SizedBox(width: 10),
              const ShimmerBox(width: 120, height: 13),
            ],
          ),
          const SizedBox(height: 12),
          const ShimmerBox(width: double.infinity, height: 12),
          const SizedBox(height: 7),
          const ShimmerBox(width: 220, height: 12),
          const SizedBox(height: 14),
          const Row(
            children: [
              Expanded(
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: PosterShimmerPlaceholder(
                    borderRadius: BorderRadius.zero,
                  ),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: PosterShimmerPlaceholder(
                    borderRadius: BorderRadius.zero,
                  ),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: PosterShimmerPlaceholder(
                    borderRadius: BorderRadius.zero,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 10. SUBSCRIPTION SCREEN SKELETON
class SubscriptionSkeleton extends StatelessWidget {
  const SubscriptionSkeleton({super.key, required this.isDesktop});

  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    final double hPad = isDesktop ? 48 : 16;
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: ShimmerBox(
              width: 240,
              height: 44,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 24),
          if (isDesktop)
            Row(
              children: List.generate(
                3,
                (i) => Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i == 2 ? 0 : 18),
                    child: ShimmerBox(
                      height: 360,
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ),
            )
          else
            Column(
              children: List.generate(
                3,
                (i) => Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: ShimmerBox(
                    width: double.infinity,
                    height: 240,
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 24),
          const ShimmerBox(width: 180, height: 18),
          const SizedBox(height: 12),
          ShimmerBox(
            width: double.infinity,
            height: 72,
            borderRadius: BorderRadius.circular(14),
          ),
        ],
      ),
    );
  }
}
