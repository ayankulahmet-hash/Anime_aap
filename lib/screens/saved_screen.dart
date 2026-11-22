import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../data/bookmark_state.dart';
import '../widgets/arigato_header.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_detail_screen.dart';
import 'main_shell.dart';

/// Сақталғандар экраны (Saved Screen) — ешқандай шаблон/лекаласыз,
/// тек глобал `savedAnimeNotifier` арқылы жұмыс істейді.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  @override
  void initState() {
    super.initState();
    // Бет ашылғанда жергілікті және сервердегі деректерді біріктіріп жаңарту
    WidgetsBinding.instance.addPostFrameCallback((_) {
      BookmarkManager.loadBookmarks();
    });
  }

  Future<void> _onRefresh() async {
    await BookmarkManager.loadBookmarks();
  }

  Future<void> _onClearAllPressed() async {
    final bool confirmed = await AppConfirmationDialog.show(
      context,
      title: AppLocalizations.t('confirm_clear_title'),
      message: AppLocalizations.t('confirm_clear_message'),
      confirmLabel: AppLocalizations.t('confirm_clear_btn'),
    );
    if (confirmed && mounted) {
      BookmarkManager.clearAll();
      AppSuccessSnackBar.show(
        context,
        message: AppLocalizations.t('history_cleared_snackbar'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, _, __) {
        final theme = Theme.of(context);
        final colors = AppColors.of(context);

        return ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) {
            final bool isMobile = Responsive.isMobile(context);
            final bool isDesktop = Responsive.isDesktop(context);
            final Widget content = RefreshIndicator(
              onRefresh: _onRefresh,
              color: AppColors.accent,
              backgroundColor: colors.card,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                slivers: [
                  if (!isDesktop)
                    ArigatoHeader(title: AppLocalizations.t('nav_saved')),
                  SliverFillRemaining(
                    hasScrollBody: true,
                    child: ValueListenableBuilder<List<AnimeModel>>(
                      valueListenable: savedAnimeNotifier,
                      builder: (context, savedList, _) {
                        if (savedList.isEmpty) {
                          return _buildEmptyState();
                        }
                        return _buildSavedGrid(savedList, colors);
                      },
                    ),
                  ),
                ],
              ),
            );

            return Scaffold(
              backgroundColor: theme.scaffoldBackgroundColor,
              body: isMobile
                  ? content
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: Responsive.contentMaxWidth,
                        ),
                        child: content,
                      ),
                    ),
            );
          },
        );
      },
    );
  }

  /// Бос күй: Тізім бос болса, бірыңғай AppEmptyState және басты бетке өту батырмасы
  Widget _buildEmptyState() {
    return AppEmptyState(
      icon: Icons.bookmark_border_rounded,
      title: AppLocalizations.t('saved_empty_title'),
      description: AppLocalizations.t('saved_empty_desc_unified'),
      ctaLabel: AppLocalizations.t('saved_empty_cta_home'),
      onCta: () => MainShell.switchToTab(0),
    );
  }

  /// Сақталған анимелердің адаптивті торы (SliverGridDelegateWithMaxCrossAxisExtent)
  Widget _buildSavedGrid(List<AnimeModel> savedList, AppPalette colors) {
    final bool isMobile = Responsive.isMobile(context);
    final double hPad = Responsive.horizontalPagePadding(context);
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${savedList.length}',
                style: GoogleFonts.lato(
                  color: colors.secondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              PremiumBounceButton(
                onTap: _onClearAllPressed,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.delete_outline_rounded,
                        size: 16,
                        color: colors.secondaryText,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        AppLocalizations.t('confirm_clear_title'),
                        style: GoogleFonts.lato(
                          color: colors.secondaryText,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, isMobile ? 120 : 40),
            physics: const BouncingScrollPhysics(),
            itemCount: savedList.length,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 210,
              childAspectRatio: 0.66,
              crossAxisSpacing: 16,
              mainAxisSpacing: 20,
            ),
            itemBuilder: (context, index) {
              final anime = savedList[index];
              return PremiumEntrance(
                delay: Duration(milliseconds: (index % 6) * 28),
                child: _buildSavedCard(anime, colors),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Жеке сақталған аниме карточкасы (ПК-да hover scale 1.03 және #910029 жиекпен)
  Widget _buildSavedCard(
    AnimeModel anime,
    AppPalette colors,
  ) {
    final String displayTitle = anime.displayTitle();
    return _HoverableSavedCard(
      key: ValueKey<String>(anime.id),
      anime: anime,
      colors: colors,
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AnimeDetailScreen(
              anime: anime,
              id: anime.id,
              title: displayTitle,
              posterUrl: anime.imageUrl,
              subtitleInfo: anime.genre,
              rating: anime.rating,
            ),
          ),
        );
      },
    );
  }
}

class _HoverableSavedCard extends StatefulWidget {
  const _HoverableSavedCard({
    super.key,
    required this.anime,
    required this.colors,
    required this.onTap,
  });

  final AnimeModel anime;
  final AppPalette colors;
  final VoidCallback onTap;

  @override
  State<_HoverableSavedCard> createState() => _HoverableSavedCardState();
}

class _HoverableSavedCardState extends State<_HoverableSavedCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final anime = widget.anime;
    final colors = widget.colors;
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedScale(
        scale: _isHovered ? 1.03 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: PremiumBounceButton(
          onTap: widget.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _isHovered
                          ? const Color(0xFF910029)
                          : colors.border,
                      width: _isHovered ? 1.6 : 1.0,
                    ),
                    boxShadow: _isHovered
                        ? [
                            BoxShadow(
                              color: const Color(0xFF910029)
                                  .withValues(alpha: 0.30),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : null,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.network(
                          anime.imageUrl,
                          fit: BoxFit.cover,
                          cacheWidth: 400,
                          loadingBuilder: (context, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            return const PosterShimmerPlaceholder();
                          },
                          errorBuilder: (context, error, stackTrace) =>
                              Container(
                            color: AppColors.shimmerBase,
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.broken_image_outlined,
                              color: AppColors.textSecondary,
                              size: 32,
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.3, 0.65, 1.0],
                                colors: [
                                  Colors.black.withValues(alpha: 0.45),
                                  Colors.transparent,
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.80),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  color: AppColors.ratingStar,
                                  size: 13,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  anime.rating.toStringAsFixed(1),
                                  style: GoogleFonts.lato(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: ValueListenableBuilder<List<AnimeModel>>(
                            valueListenable: savedAnimeNotifier,
                            builder: (context, _, __) {
                              final bool isSaved =
                                  BookmarkManager.isSaved(anime.id);

                              return PremiumBounceButton(
                                onTap: () {
                                  final AnimeModel removedItem = anime;
                                  BookmarkManager.remove(removedItem.id);
                                  AppSuccessSnackBar.show(
                                    context,
                                    message: AppLocalizations.t(
                                        'saved_removed_snackbar'),
                                    actionLabel:
                                        AppLocalizations.t('action_undo'),
                                    onAction: () {
                                      BookmarkManager.save(removedItem);
                                    },
                                  );
                                },
                                child: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color:
                                        Colors.black.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSaved
                                          ? AppColors.accent
                                          : Colors.white
                                              .withValues(alpha: 0.18),
                                      width: 1.0,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: AnimatedSwitcher(
                                    duration:
                                        const Duration(milliseconds: 300),
                                    transitionBuilder: (child, anim) =>
                                        ScaleTransition(
                                            scale: anim, child: child),
                                    child: Icon(
                                      isSaved
                                          ? Icons.bookmark_rounded
                                          : Icons.bookmark_border_rounded,
                                      key: ValueKey<bool>(isSaved),
                                      color: isSaved
                                          ? AppColors.accent
                                          : Colors.white,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        Positioned(
                          left: 8,
                          right: 8,
                          bottom: 8,
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.76),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                anime.localizedStatus(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.lato(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                anime.displayTitle(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.lato(
                  color: _isHovered ? Colors.white : colors.primaryText,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                anime.genre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.lato(
                  color: colors.secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
