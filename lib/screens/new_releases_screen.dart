import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../widgets/mascot_empty_state.dart';
import '../widgets/screen_skeletons.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_detail_screen.dart';

/// Кең экранды (`shortestSide >= 600`) «Жаңа» беті —
/// тек соңғы 7 күн (168 сағат / 1 апта) ішінде жаңа сериясы шыққан анимелер,
/// ресми 16:9 баннерлер (0px тік бұрыш) және `⋮` әрекет мәзірімен.
class NewReleasesScreen extends StatefulWidget {
  const NewReleasesScreen({super.key});

  @override
  State<NewReleasesScreen> createState() => _NewReleasesScreenState();
}

class _NewReleasesScreenState extends State<NewReleasesScreen> {
  static const int _kOneWeekSeconds = 7 * 24 * 3600;

  List<NewReleaseItem> _items = const [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadReleases();
  }

  Future<void> _loadReleases({bool forceRefresh = false}) async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final list = await ApiService.fetchNewReleases(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      final int nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      // Тек соңғы 7 күн (168 сағат) ішінде шыққан сериялар ғана сақталады
      final List<NewReleaseItem> onlyLastWeek = list.where((item) {
        if (item.airingAt <= 0) return false;
        final int age = nowSec - item.airingAt;
        return age >= 0 && age <= _kOneWeekSeconds;
      }).toList();

      setState(() {
        _items = onlyLastWeek;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = getLocalizedErrorMessage(mapExceptionToErrorType(e));
        _isLoading = false;
      });
    }
  }

  void _openAnimeDetail(NewReleaseItem item) {
    final anime = item.toAnimeModel();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimeDetailScreen(
          anime: anime,
          id: anime.id,
          title: anime.displayTitle(),
          posterUrl: anime.posterUrl,
          subtitleInfo: AppLocalizations.tp(
            'new_episode_badge_line',
            {'num': '${item.episode}'},
          ),
          rating: anime.rating,
        ),
      ),
    );
  }

  static String _formatRelativeTime(int airingAtUnix) =>
      AppLocalizations.formatRelativeTime(airingAtUnix);

  /// Басты бет стиліндегі таза бөлім тақырыбы (сол жақтағы тік қызыл сызықсыз!)
  Widget _buildSectionTitle(String title, int count, double hPad) {
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 18),
      child: Row(
        children: [
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.montserrat(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$count',
            style: GoogleFonts.lato(
              color: const Color(0xFF8E8E93),
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGridSliver(
    List<NewReleaseItem> sectionItems, {
    required double hPad,
  }) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 34),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 310,
          childAspectRatio: 1.24,
          crossAxisSpacing: 20,
          mainAxisSpacing: 24,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final item = sectionItems[index];
            return _NewReleaseCard(
              key:
                  ValueKey<String>('new_rel_${item.anilistId}_${item.episode}'),
              item: item,
              relativeTime: _formatRelativeTime(item.airingAt),
              onTap: () => _openAnimeDetail(item),
            );
          },
          childCount: sectionItems.length,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double screenW = MediaQuery.sizeOf(context).width;
    final double hPad = screenW >= 1100 ? 48.0 : 28.0;
    final double topSafe = MediaQuery.of(context).padding.top;
    final int nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    // 7 күннен асқандарды экран деңгейінде де қатаң алып тастау
    final List<NewReleaseItem> freshWeekItems = _items
        .where(
          (i) =>
              i.airingAt > 0 &&
              (nowSec - i.airingAt) >= 0 &&
              (nowSec - i.airingAt) <= _kOneWeekSeconds,
        )
        .toList();

    final List<NewReleaseItem> last24h =
        freshWeekItems.where((i) => (nowSec - i.airingAt) <= 86400).toList();
    final List<NewReleaseItem> thisWeek =
        freshWeekItems.where((i) => (nowSec - i.airingAt) > 86400).toList();

    return ListenableBuilder(
      listenable: localeNotifier,
      builder: (context, _) => Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: RefreshIndicator(
          onRefresh: () => _loadReleases(forceRefresh: true),
          color: AppColors.accent,
          backgroundColor: const Color(0xFF141418),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              // Жоғарғы тақырып («Жаңа» / «Новинки» / «New»)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, topSafe + 92, hPad, 16),
                  child: Row(
                    children: [
                      Text(
                        AppLocalizations.t('nav_new'),
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: screenW >= 1100 ? 30 : 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const Spacer(),
                      Tooltip(
                        message: AppLocalizations.t('new_releases_refresh'),
                        child: IconButton(
                          onPressed: () => _loadReleases(forceRefresh: true),
                          icon: const Icon(
                            Icons.refresh_rounded,
                            color: Color(0xFFA0A0A0),
                            size: 22,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              if (_isLoading)
                SliverToBoxAdapter(
                  child: PosterGridSkeleton(
                    isDesktop: MediaQuery.sizeOf(context).width >= 600,
                    shrinkWrap: true,
                  ),
                )
              else if (_errorMessage != null && freshWeekItems.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: MascotEmptyState(
                    assetPath: 'assets/images/empty_error.webp',
                    fallbackIcon: Icons.wifi_off_rounded,
                    title:
                        _errorMessage ?? AppLocalizations.t('error_load_data'),
                    actionLabel: AppLocalizations.t('retry'),
                    onAction: () => _loadReleases(forceRefresh: true),
                  ),
                )
              else if (freshWeekItems.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: MascotEmptyState(
                    assetPath: 'assets/images/empty_search.webp',
                    fallbackIcon: Icons.new_releases_outlined,
                    title: AppLocalizations.t('new_releases_empty'),
                    actionLabel: AppLocalizations.t('retry'),
                    onAction: () => _loadReleases(forceRefresh: true),
                  ),
                )
              else ...[
                if (last24h.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _buildSectionTitle(
                      AppLocalizations.t('new_releases_24h'),
                      last24h.length,
                      hPad,
                    ),
                  ),
                  _buildGridSliver(last24h, hPad: hPad),
                ],
                if (thisWeek.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _buildSectionTitle(
                      AppLocalizations.t('new_releases_week'),
                      thisWeek.length,
                      hPad,
                    ),
                  ),
                  _buildGridSliver(thisWeek, hPad: hPad),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 36)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NewReleaseCard extends StatefulWidget {
  const _NewReleaseCard({
    super.key,
    required this.item,
    required this.relativeTime,
    required this.onTap,
  });

  final NewReleaseItem item;
  final String relativeTime;
  final VoidCallback onTap;

  @override
  State<_NewReleaseCard> createState() => _NewReleaseCardState();
}

class _NewReleaseCardState extends State<_NewReleaseCard> {
  bool _isHovered = false;

  String _pickOfficialBannerUrl(NewReleaseItem item) {
    final String bd = item.backdropUrl.trim();
    final String ps = item.posterUrl.trim();
    // Кездейсоқ кадрлар емес, тек ресми көлденең баннер (backdropUrl) немесе HD coverImage
    final String raw = bd.isNotEmpty ? bd : ps;
    return ApiService.webSafeImageUrl(raw);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final String imageUrl = _pickOfficialBannerUrl(item);
    final AnimeModel animeModel = item.toAnimeModel();

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Ресми 16:9 көлденең баннер (0px тік бұрыш, Басты бет стилінде)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRect(
                child: AnimatedScale(
                  scale: _isHovered ? 1.03 : 1.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                          memCacheWidth: 720,
                          fadeInDuration: const Duration(milliseconds: 200),
                          filterQuality: FilterQuality.high,
                          placeholder: (_, __) =>
                              const PosterShimmerPlaceholder(),
                          errorWidget: (_, __, ___) => Container(
                            color: const Color(0xFF141418),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.broken_image_outlined,
                              color: Color(0xFF75757D),
                              size: 28,
                            ),
                          ),
                        )
                      : Container(
                          color: const Color(0xFF141418),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.movie_outlined,
                            color: Color(0xFF75757D),
                            size: 28,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // 1-жол: Аниме атауы + оң жақ шетінде ⋮ (3 нүкте) мәзірі
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    item.toAnimeModel().displayTitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.lato(
                      color: AppColors.of(context).primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                ),
                ValueListenableBuilder<List<AnimeModel>>(
                  valueListenable: savedAnimeNotifier,
                  builder: (context, _, __) {
                    final bool isSaved = BookmarkManager.isSaved(animeModel.id);
                    final bool isFav =
                        BookmarkManager.isFavorite(animeModel.id);
                    return PopupMenuButton<String>(
                      tooltip: AppLocalizations.t('actions_tooltip'),
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      color: const Color(0xFF141418),
                      surfaceTintColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      onSelected: (action) {
                        if (action == 'open') {
                          widget.onTap();
                        } else if (action == 'save') {
                          BookmarkManager.toggleSave(animeModel);
                          AppSuccessSnackBar.show(
                            context,
                            message: !isSaved
                                ? AppLocalizations.t('saved_added_snackbar')
                                : AppLocalizations.t('saved_removed_snackbar'),
                          );
                        } else if (action == 'fav') {
                          BookmarkManager.toggleFavorite(animeModel);
                          AppSuccessSnackBar.show(
                            context,
                            message: !isFav
                                ? AppLocalizations.t('favorites_added_short')
                                : AppLocalizations.t('favorites_removed_short'),
                          );
                        }
                      },
                      itemBuilder: (ctx) => [
                        PopupMenuItem<String>(
                          value: 'open',
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                AppLocalizations.t('btn_watch'),
                                style: GoogleFonts.lato(
                                  color: Colors.white,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuItem<String>(
                          value: 'save',
                          height: 38,
                          child: Row(
                            children: [
                              Icon(
                                isSaved
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                color: isSaved
                                    ? const Color(0xFF910029)
                                    : Colors.white,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isSaved
                                    ? AppLocalizations.t('action_remove_saved')
                                    : AppLocalizations.t('add_to_list_short'),
                                style: GoogleFonts.lato(
                                  color: Colors.white,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuItem<String>(
                          value: 'fav',
                          height: 38,
                          child: Row(
                            children: [
                              Icon(
                                isFav
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                color: isFav
                                    ? const Color(0xFF910029)
                                    : Colors.white,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isFav
                                    ? AppLocalizations.t(
                                        'action_remove_favorites',
                                      )
                                    : AppLocalizations.t(
                                        'action_add_favorites',
                                      ),
                                style: GoogleFonts.lato(
                                  color: Colors.white,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      child: const Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.more_vert_rounded,
                          color: Color(0xFF9E9EA6),
                          size: 18,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 3),
            // 2-жол: «Жаңа • 7-серия» және шыққан уақыты («4 сағат бұрын» / «2 күн бұрын»)
            Text(
              '${AppLocalizations.tp('new_episode_badge_line', {
                    'num': '${item.episode}'
                  })} • ${widget.relativeTime}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.lato(
                color: const Color(0xFFA0A0A8),
                fontSize: 12.2,
                fontWeight: FontWeight.w500,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
