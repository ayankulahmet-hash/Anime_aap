import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../data/watch_history_state.dart';
import '../utils/platform_layout.dart';
import '../widgets/mascot_empty_state.dart';
import '../widgets/mobile_anime_action_sheet.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_detail_screen.dart';
import 'anime_player_screen.dart';
import 'main_shell.dart';

enum _SavedWideTab {
  saved,
  favorites,
  history,
}

enum _SavedSortMode {
  recent,
  title,
  rating,
}

enum _SavedFormatFilter {
  all,
  series,
  movies,
}

/// Сақталғандар экраны (Saved Screen) — ешқандай шаблон/лекаласыз,
/// тек глобал `savedAnimeNotifier`, `favoriteAnimeIdsNotifier` және `watchHistoryState` арқылы жұмыс істейді.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  /// Кең экранда Профиль бүйір мәзірінен тікелей қойындыға өту үшін (0: Сақталғандар, 1: Таңдаулылар, 2: Көру тарихы)
  static final ValueNotifier<int?> requestedWideTabNotifier =
      ValueNotifier<int?>(null);

  static void openWideTab(int tabIndex) {
    requestedWideTabNotifier.value = tabIndex.clamp(0, 2);
  }

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  _SavedWideTab _activeTab = _SavedWideTab.saved;
  _SavedSortMode _sortMode = _SavedSortMode.recent;
  _SavedFormatFilter _formatFilter = _SavedFormatFilter.all;
  String _watchStatusFilter = 'all';

  @override
  void initState() {
    super.initState();
    SavedScreen.requestedWideTabNotifier.addListener(_onRequestedWideTab);
    _applyRequestedWideTab();
    // Бет ашылғанда жергілікті және сервердегі деректерді біріктіріп жаңарту
    WidgetsBinding.instance.addPostFrameCallback((_) {
      BookmarkManager.loadBookmarks();
      if (!watchHistoryState.isInitialized) {
        watchHistoryState.loadHistory();
      }
    });
  }

  @override
  void dispose() {
    SavedScreen.requestedWideTabNotifier.removeListener(_onRequestedWideTab);
    super.dispose();
  }

  void _onRequestedWideTab() {
    if (!mounted) return;
    _applyRequestedWideTab();
  }

  void _applyRequestedWideTab() {
    final int? req = SavedScreen.requestedWideTabNotifier.value;
    if (req == null) return;
    SavedScreen.requestedWideTabNotifier.value = null;
    final next =
        _SavedWideTab.values[req.clamp(0, _SavedWideTab.values.length - 1)];
    if (_activeTab != next && mounted) {
      setState(() => _activeTab = next);
    }
  }

  Future<void> _onRefresh() async {
    await Future.wait([
      BookmarkManager.loadBookmarks(),
      watchHistoryState.loadHistory(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, _, __) {
        final colors = AppColors.of(context);

        return ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) {
            final bool isMobile = PlatformLayout.isMobileLayout(context);
            if (!isMobile) {
              return _buildWideSavedScaffold(context, colors);
            }
            return _buildMobileSavedScaffold(context, colors);
          },
        );
      },
    );
  }

  Widget _buildWatchStatusFilterRow(AppPalette colors) {
    const statuses = [
      (key: 'all', labelKey: 'status_all'),
      (key: 'watching', labelKey: 'status_watching'),
      (key: 'planned', labelKey: 'status_planned'),
      (key: 'completed', labelKey: 'status_completed'),
      (key: 'dropped', labelKey: 'status_dropped'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: statuses.map((s) {
          final bool active = _watchStatusFilter == s.key;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: PremiumBounceButton(
              onTap: () => setState(() => _watchStatusFilter = s.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: active ? const Color(0xFF910029) : colors.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: active ? const Color(0xFF910029) : colors.border,
                  ),
                ),
                child: Text(
                  AppLocalizations.t(s.labelKey),
                  style: GoogleFonts.montserrat(
                    color: active ? Colors.white : colors.secondaryText,
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  String _wideSectionSubtitle() {
    switch (_activeTab) {
      case _SavedWideTab.saved:
        return AppLocalizations.t('saved_tab_recent');
      case _SavedWideTab.favorites:
        return AppLocalizations.t('nav_favorites');
      case _SavedWideTab.history:
        return AppLocalizations.t('menu_watch_history');
    }
  }

  String _sortModeLabel(_SavedSortMode mode) {
    switch (mode) {
      case _SavedSortMode.recent:
        return AppLocalizations.t('saved_sort_recent');
      case _SavedSortMode.title:
        return AppLocalizations.t('saved_sort_title');
      case _SavedSortMode.rating:
        return AppLocalizations.t('saved_sort_rating');
    }
  }

  String _formatFilterLabel(_SavedFormatFilter filter) {
    switch (filter) {
      case _SavedFormatFilter.all:
        return AppLocalizations.t('all');
      case _SavedFormatFilter.series:
        return AppLocalizations.t('filter_series');
      case _SavedFormatFilter.movies:
        return AppLocalizations.t('filter_movies');
    }
  }

  bool _matchesFormatFilter(AnimeModel anime) {
    switch (_formatFilter) {
      case _SavedFormatFilter.all:
        return true;
      case _SavedFormatFilter.movies:
        return anime.isMovie ||
            (anime.format ?? '').trim().toUpperCase() == 'MOVIE';
      case _SavedFormatFilter.series:
        return !anime.isMovie &&
            (anime.format ?? '').trim().toUpperCase() != 'MOVIE';
    }
  }

  List<_WideWatchlistEntry> _buildWideEntries({
    required List<AnimeModel> savedList,
    required Set<String> favoriteIds,
    required List<WatchProgressItem> historyItems,
  }) {
    final Map<String, WatchProgressItem> historyById = {
      for (final h in historyItems) h.animeId.trim(): h,
    };

    List<_WideWatchlistEntry> entries;
    switch (_activeTab) {
      case _SavedWideTab.saved:
        entries = savedList
            .where((a) =>
                _watchStatusFilter == 'all' ||
                BookmarkManager.getWatchStatus(a.id) == _watchStatusFilter)
            .map(
              (a) => _WideWatchlistEntry(
                anime: a,
                historyItem: historyById[a.id.trim()],
              ),
            )
            .toList();
        break;
      case _SavedWideTab.favorites:
        final Map<String, AnimeModel> pool = {};
        for (final entry in favoriteAnimeModelsNotifier.value.entries) {
          pool[entry.key.trim()] = entry.value;
        }
        for (final a in savedList) {
          pool[a.id.trim()] = a;
        }
        for (final h in historyItems) {
          pool.putIfAbsent(h.animeId.trim(), () => h.resolveAnimeModel());
        }
        entries = pool.values
            .where((a) => favoriteIds.contains(a.id.trim()))
            .map(
              (a) => _WideWatchlistEntry(
                anime: a,
                historyItem: historyById[a.id.trim()],
              ),
            )
            .toList();
        break;
      case _SavedWideTab.history:
        entries = historyItems
            .map(
              (h) => _WideWatchlistEntry(
                anime: h.resolveAnimeModel(),
                historyItem: h,
              ),
            )
            .toList();
        break;
    }

    entries = entries.where((e) => _matchesFormatFilter(e.anime)).toList();

    switch (_sortMode) {
      case _SavedSortMode.recent:
        break;
      case _SavedSortMode.title:
        entries.sort(
          (a, b) => a.anime
              .displayTitle()
              .toLowerCase()
              .compareTo(b.anime.displayTitle().toLowerCase()),
        );
        break;
      case _SavedSortMode.rating:
        entries.sort((a, b) => b.anime.rating.compareTo(a.anime.rating));
        break;
    }

    return entries;
  }

  void _openAnimeDetail(AnimeModel anime) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimeDetailScreen(
          anime: anime,
          id: anime.id,
          title: anime.displayTitle(),
          posterUrl: anime.imageUrl,
          subtitleInfo: anime.genre,
          rating: anime.rating,
        ),
      ),
    );
  }

  void _openAnimePlayer(
    AnimeModel anime, {
    int episodeNumber = 1,
    int initialPosition = 0,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimePlayerScreen(
          anime: anime,
          animeTitle: anime.displayTitle(),
          originalTitle: anime.originalTitle,
          russianTitle: anime.targetRussianTitle,
          episodeNumber: episodeNumber,
          initialPosition: initialPosition,
          episodeTitle: AppLocalizations.tp(
            'episode_item_title',
            {'num': '$episodeNumber'},
          ),
          thumbnailUrl:
              anime.bannerUrl.isNotEmpty ? anime.bannerUrl : anime.posterUrl,
        ),
      ),
    );
  }

  void _handleDeleteEntry(_WideWatchlistEntry entry) {
    final anime = entry.anime;
    switch (_activeTab) {
      case _SavedWideTab.saved:
        BookmarkManager.remove(anime.id);
        AppSuccessSnackBar.show(
          context,
          message: AppLocalizations.t('saved_removed_snackbar'),
          actionLabel: AppLocalizations.t('action_undo'),
          onAction: () => BookmarkManager.save(anime),
        );
        break;
      case _SavedWideTab.favorites:
        BookmarkManager.toggleFavorite(anime);
        AppSuccessSnackBar.show(
          context,
          message: AppLocalizations.t('favorites_removed_short'),
          actionLabel: AppLocalizations.t('action_undo'),
          onAction: () => BookmarkManager.toggleFavorite(anime),
        );
        break;
      case _SavedWideTab.history:
        watchHistoryState.removeFromHistory(anime.id);
        AppSuccessSnackBar.show(
          context,
          message: AppLocalizations.t('history_removed_short'),
        );
        break;
    }
  }

  Widget _buildWideTabButton({
    required _SavedWideTab tab,
    required String label,
  }) {
    final bool isActive = _activeTab == tab;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_activeTab != tab) {
            setState(() => _activeTab = tab);
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isActive ? const Color(0xFF910029) : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Text(
            label,
            style: GoogleFonts.montserrat(
              color: isActive
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.56),
              fontSize: 13,
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              letterSpacing: 0.7,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWideEmptyState() {
    final IconData icon;
    final String title;
    final String description;

    switch (_activeTab) {
      case _SavedWideTab.saved:
        icon = Icons.bookmark_border_rounded;
        title = _formatFilter != _SavedFormatFilter.all
            ? AppLocalizations.t('saved_filter_empty_title')
            : AppLocalizations.t('saved_empty_title');
        description = _formatFilter != _SavedFormatFilter.all
            ? AppLocalizations.t('saved_filter_empty_subtitle')
            : AppLocalizations.t('saved_empty_desc_unified');
        break;
      case _SavedWideTab.favorites:
        icon = Icons.favorite_border_rounded;
        title = AppLocalizations.t('favorites_empty_title');
        description = AppLocalizations.t('favorites_empty_subtitle');
        break;
      case _SavedWideTab.history:
        icon = Icons.history_rounded;
        title = AppLocalizations.t('history_empty_title');
        description = AppLocalizations.t('history_empty_subtitle');
        break;
    }

    final String assetPath = _activeTab == _SavedWideTab.history
        ? 'assets/images/empty_history.webp'
        : 'assets/images/empty_saved.webp';

    return MascotEmptyState(
      assetPath: assetPath,
      fallbackIcon: icon,
      title: title,
      subtitle: description,
      actionLabel: AppLocalizations.t('cta_go_popular'),
      onAction: () => MainShell.switchToTab(2),
    );
  }

  /// Кең экранды «Сақталғандар» беті (`shortestSide >= 600`):
  /// Орталанған тақырып + 3 қойынды (`САҚТАЛҒАНДАР` / `ТАҢДАУЛЫЛАР` / `КӨРУ ТАРИХЫ`) +
  /// сұрыптау/фильтр жолағы + 16:9 кең карточкалар торы.
  Widget _buildWideSavedScaffold(BuildContext context, AppPalette colors) {
    final double topSafe = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        color: AppColors.accent,
        backgroundColor: colors.card,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            savedAnimeNotifier,
            favoriteAnimeIdsNotifier,
            favoriteAnimeModelsNotifier,
            animeWatchStatusNotifier,
            watchHistoryState,
          ]),
          builder: (context, _) {
            final savedList = savedAnimeNotifier.value;
            final favoriteIds = favoriteAnimeIdsNotifier.value;
            final historyItems = watchHistoryState.items;
            final entries = _buildWideEntries(
              savedList: savedList,
              favoriteIds: favoriteIds,
              historyItems: historyItems,
            );

            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                // 1. Жоғарғы панельдің дәл астындағы жинақы 3 қойынды
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      SizedBox(height: topSafe + 74),
                      Container(
                        width: double.infinity,
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: Colors.white12,
                              width: 1,
                            ),
                          ),
                        ),
                        child: Center(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildWideTabButton(
                                  tab: _SavedWideTab.saved,
                                  label: AppLocalizations.t('nav_saved')
                                      .toUpperCase(),
                                ),
                                const SizedBox(width: 8),
                                _buildWideTabButton(
                                  tab: _SavedWideTab.favorites,
                                  label: AppLocalizations.t('nav_favorites')
                                      .toUpperCase(),
                                ),
                                const SizedBox(width: 8),
                                _buildWideTabButton(
                                  tab: _SavedWideTab.history,
                                  label:
                                      AppLocalizations.t('menu_watch_history')
                                          .toUpperCase(),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 2. Сұрыптау және Фильтр жолағы (maxWidth: 1240, орталанған)
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1240),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(32, 16, 32, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _wideSectionSubtitle(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.montserrat(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            // ≡ СОҢҒЫЛАР (Сұрыптау)
                            PopupMenuButton<_SavedSortMode>(
                              initialValue: _sortMode,
                              color: const Color(0xFF141418),
                              surfaceTintColor: Colors.transparent,
                              elevation: 14,
                              offset: const Offset(0, 40),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              onSelected: (mode) {
                                if (_sortMode != mode) {
                                  setState(() => _sortMode = mode);
                                }
                              },
                              itemBuilder: (ctx) => [
                                for (final mode in _SavedSortMode.values)
                                  PopupMenuItem<_SavedSortMode>(
                                    value: mode,
                                    height: 40,
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 18,
                                          child: _sortMode == mode
                                              ? const Icon(
                                                  Icons.check_rounded,
                                                  color: Color(0xFF910029),
                                                  size: 17,
                                                )
                                              : null,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          _sortModeLabel(mode),
                                          style: GoogleFonts.lato(
                                            color: _sortMode == mode
                                                ? Colors.white
                                                : Colors.white
                                                    .withValues(alpha: 0.78),
                                            fontSize: 13.5,
                                            fontWeight: _sortMode == mode
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                              child: Container(
                                height: 36,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.12),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.sort_rounded,
                                      color: Colors.white,
                                      size: 17,
                                    ),
                                    const SizedBox(width: 7),
                                    Text(
                                      _sortMode == _SavedSortMode.recent
                                          ? AppLocalizations.t(
                                              'saved_sort_btn_upper',
                                            )
                                          : _sortModeLabel(_sortMode)
                                              .toUpperCase(),
                                      style: GoogleFonts.montserrat(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            // ⚙ ФИЛЬТР
                            PopupMenuButton<_SavedFormatFilter>(
                              initialValue: _formatFilter,
                              color: const Color(0xFF141418),
                              surfaceTintColor: Colors.transparent,
                              elevation: 14,
                              offset: const Offset(0, 40),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              onSelected: (filter) {
                                if (_formatFilter != filter) {
                                  setState(() => _formatFilter = filter);
                                }
                              },
                              itemBuilder: (ctx) => [
                                for (final filter in _SavedFormatFilter.values)
                                  PopupMenuItem<_SavedFormatFilter>(
                                    value: filter,
                                    height: 40,
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 18,
                                          child: _formatFilter == filter
                                              ? const Icon(
                                                  Icons.check_rounded,
                                                  color: Color(0xFF910029),
                                                  size: 17,
                                                )
                                              : null,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          _formatFilterLabel(filter),
                                          style: GoogleFonts.lato(
                                            color: _formatFilter == filter
                                                ? Colors.white
                                                : Colors.white
                                                    .withValues(alpha: 0.78),
                                            fontSize: 13.5,
                                            fontWeight: _formatFilter == filter
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                              child: Container(
                                height: 36,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: _formatFilter != _SavedFormatFilter.all
                                      ? const Color(0xFF910029)
                                          .withValues(alpha: 0.22)
                                      : Colors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: _formatFilter !=
                                            _SavedFormatFilter.all
                                        ? const Color(0xFF910029)
                                        : Colors.white.withValues(alpha: 0.12),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.tune_rounded,
                                      color: Colors.white,
                                      size: 17,
                                    ),
                                    const SizedBox(width: 7),
                                    Text(
                                      _formatFilter == _SavedFormatFilter.all
                                          ? AppLocalizations.t(
                                              'filter_btn_upper',
                                            )
                                          : _formatFilterLabel(_formatFilter)
                                              .toUpperCase(),
                                      style: GoogleFonts.montserrat(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // 2.5. Көру статусы қойындылары («Барлығы», «Қарап жүрмін», «Жоспарда», «Аяқтадым», «Тастадым»)
                if (_activeTab == _SavedWideTab.saved)
                  SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1240),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(32, 0, 32, 18),
                          child: _buildWatchStatusFilterRow(
                            AppColors.of(context),
                          ),
                        ),
                      ),
                    ),
                  ),

                // 3. 16:9 кең карточкалар торы (maxWidth: 1240, орталанған)
                if (entries.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 18, 24, 48),
                      child: Center(child: _buildWideEmptyState()),
                    ),
                  )
                else
                  SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1240),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(32, 0, 32, 56),
                          child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: entries.length,
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 285,
                              childAspectRatio: 1.02,
                              crossAxisSpacing: 20,
                              mainAxisSpacing: 26,
                            ),
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              final anime = entry.anime;
                              final bool isFav =
                                  favoriteIds.contains(anime.id.trim());
                              return _WideWatchlistCard(
                                key: ValueKey<String>(
                                  'wide_wl_${_activeTab.name}_${anime.id}',
                                ),
                                entry: entry,
                                isFavorite: isFav,
                                isHistoryTab:
                                    _activeTab == _SavedWideTab.history,
                                onTapCard: () => _openAnimeDetail(anime),
                                onTapWatch: () => _openAnimePlayer(
                                  anime,
                                  episodeNumber:
                                      entry.historyItem?.episodeNumber ?? 1,
                                  initialPosition:
                                      entry.historyItem?.positionSeconds ?? 0,
                                ),
                                onToggleFavorite: () =>
                                    BookmarkManager.toggleFavorite(anime),
                                onDelete: () => _handleDeleteEntry(entry),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Мобильді («shortestSide < 600») Crunchyroll / Apple TV+ стиліндегі «Сақталғандар» беті:
  /// - Жұмсақ көлеңкелі тақырып (`Сақталғандар`, қатты бөлу сызығынсыз)
  /// - 3 қойынды: `Сақталғандар`, `Таңдаулылар`, `Көру тарихы` (`#910029` индикатор сызығымен)
  /// - 16:9 кең форматты тік бұрышты (`0px`) тізім карточкалары (`145 × 82`) + оң жағында `⋮` (3 нүкте) мәзірі
  /// - Бос күйде экран ортасында маскот + `#910029` «Каталогқа өту» батырмасы (төменгі капсулаға тимейді)
  Widget _buildMobileSavedScaffold(BuildContext context, AppPalette colors) {
    final double topSafe = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: colors.bg,
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        color: AppColors.accent,
        backgroundColor: colors.card,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            savedAnimeNotifier,
            favoriteAnimeIdsNotifier,
            favoriteAnimeModelsNotifier,
            animeWatchStatusNotifier,
            watchHistoryState,
          ]),
          builder: (context, _) {
            final savedList = savedAnimeNotifier.value;
            final favoriteIds = favoriteAnimeIdsNotifier.value;
            final historyItems = watchHistoryState.items;
            final entries = _buildWideEntries(
              savedList: savedList,
              favoriteIds: favoriteIds,
              historyItems: historyItems,
            );

            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                // 1. Жұмсақ көлеңкелі тақырып + 3 қойынды
                SliverToBoxAdapter(
                  child: Container(
                    padding: EdgeInsets.only(top: topSafe + 14),
                    decoration: BoxDecoration(
                      color: colors.bg,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: colors.isDark ? 0.45 : 0.06,
                          ),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                          child: Row(
                            children: [
                              Text(
                                AppLocalizations.t('nav_saved'),
                                style: GoogleFonts.montserrat(
                                  color: colors.primaryText,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const Spacer(),
                              if (entries.isNotEmpty)
                                Text(
                                  '${entries.length}',
                                  style: GoogleFonts.lato(
                                    color: colors.secondaryText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _buildMobileTabButton(
                                tab: _SavedWideTab.saved,
                                label: AppLocalizations.t('nav_saved'),
                                colors: colors,
                              ),
                            ),
                            Expanded(
                              child: _buildMobileTabButton(
                                tab: _SavedWideTab.favorites,
                                label: AppLocalizations.t('nav_favorites'),
                                colors: colors,
                              ),
                            ),
                            Expanded(
                              child: _buildMobileTabButton(
                                tab: _SavedWideTab.history,
                                label: AppLocalizations.t('menu_watch_history'),
                                colors: colors,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                // 2. Бос күй немесе 16:9 кең тізім карточкалары
                if (entries.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 28, 16, 104),
                      child: Center(child: _buildMobileEmptyState()),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 12, 112),
                    sliver: SliverList.separated(
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => Divider(
                        color: colors.isDark
                            ? Colors.white.withValues(alpha: 0.07)
                            : colors.border,
                        height: 22,
                        thickness: 1,
                      ),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final anime = entry.anime;
                        final String removeLabel = switch (_activeTab) {
                          _SavedWideTab.saved =>
                            AppLocalizations.t('action_remove_saved'),
                          _SavedWideTab.favorites =>
                            AppLocalizations.t('action_remove_favorites_del'),
                          _SavedWideTab.history =>
                            AppLocalizations.t('action_remove_history'),
                        };
                        return _MobileWatchlistRowCard(
                          key: ValueKey<String>(
                            'mobile_wl_${_activeTab.name}_${anime.id}',
                          ),
                          entry: entry,
                          isHistoryTab: _activeTab == _SavedWideTab.history,
                          colors: colors,
                          onTap: () => _openAnimeDetail(anime),
                          onMenuTap: () => showMobileAnimeActionSheet(
                            context,
                            anime: anime,
                            onOpenDetail: () => _openAnimeDetail(anime),
                            onWatch: () => _openAnimePlayer(
                              anime,
                              episodeNumber:
                                  entry.historyItem?.episodeNumber ?? 1,
                              initialPosition:
                                  entry.historyItem?.positionSeconds ?? 0,
                            ),
                            showToggleSave: _activeTab != _SavedWideTab.saved,
                            showToggleFavorite:
                                _activeTab != _SavedWideTab.favorites,
                            onRemoveFromList: () => _handleDeleteEntry(entry),
                            removeLabel: removeLabel,
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildMobileTabButton({
    required _SavedWideTab tab,
    required String label,
    required AppPalette colors,
  }) {
    final bool isActive = _activeTab == tab;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_activeTab != tab) {
          setState(() => _activeTab = tab);
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: GoogleFonts.montserrat(
                color: isActive ? colors.primaryText : colors.secondaryText,
                fontSize: 12.5,
                fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 3,
            width: double.infinity,
            color: isActive ? const Color(0xFF910029) : Colors.transparent,
          ),
        ],
      ),
    );
  }

  Widget _buildMobileEmptyState() {
    final IconData icon;
    final String title;
    final String description;
    final String assetPath;

    switch (_activeTab) {
      case _SavedWideTab.saved:
        icon = Icons.bookmark_border_rounded;
        title = AppLocalizations.t('saved_empty_title');
        description = AppLocalizations.t('saved_empty_desc_unified');
        assetPath = 'assets/images/empty_saved.webp';
        break;
      case _SavedWideTab.favorites:
        icon = Icons.favorite_border_rounded;
        title = AppLocalizations.t('favorites_empty_title');
        description = AppLocalizations.t('favorites_empty_subtitle_mobile');
        assetPath = 'assets/images/empty_saved.webp';
        break;
      case _SavedWideTab.history:
        icon = Icons.history_rounded;
        title = AppLocalizations.t('history_empty_title');
        description = AppLocalizations.t('history_empty_subtitle');
        assetPath = 'assets/images/empty_history.webp';
        break;
    }

    return MascotEmptyState(
      assetPath: assetPath,
      fallbackIcon: icon,
      title: title,
      subtitle: description,
      actionLabel: AppLocalizations.t('cta_go_catalog'),
      onAction: () => MainShell.switchToTab(2),
    );
  }
}

/// Мобильді «Сақталғандар» бетіндегі 16:9 кең тізім карточкасы (`145 × 82`, `0px` тік бұрыш):
/// - Сол жақта 16:9 `BorderRadius.zero` кадр (прогресс болса астында жіңішке `#910029` жолақ)
/// - Ортада (`Expanded`): атауы (`14.5px`, w700, maxLines: 2) + серия саны және дыбыстама/прогресс (`12px`, `#8A8A93`)
/// - Оң жақта `⋮` (3 нүкте) мәзірі
class _MobileWatchlistRowCard extends StatelessWidget {
  const _MobileWatchlistRowCard({
    super.key,
    required this.entry,
    required this.isHistoryTab,
    required this.colors,
    required this.onTap,
    required this.onMenuTap,
  });

  final _WideWatchlistEntry entry;
  final bool isHistoryTab;
  final AppPalette colors;
  final VoidCallback onTap;
  final VoidCallback onMenuTap;

  String _resolveWideImageUrl(AnimeModel anime) {
    final cached = ApiService.getCachedArtwork(anime.id);
    if (cached != null && cached.hasConfirmedTmdbBackdrop) {
      return ApiService.webSafeImageUrl(cached.backdropUrl.trim());
    }
    if (anime.coverUrl.trim().isNotEmpty) {
      return ApiService.webSafeImageUrl(anime.coverUrl.trim());
    }
    if (anime.bannerUrl.trim().isNotEmpty) {
      return ApiService.webSafeImageUrl(anime.bannerUrl.trim());
    }
    return ApiService.webSafeImageUrl(anime.posterUrl.trim());
  }

  String _metaLine() {
    final anime = entry.anime;
    final history = entry.historyItem;
    final String dub = AppLocalizations.t('dub_only');
    if (history != null &&
        (isHistoryTab ||
            history.episodeNumber > 1 ||
            history.positionSeconds > 0)) {
      final String epPart = anime.isMovie
          ? AppLocalizations.t('format_movie')
          : AppLocalizations.tp(
              'episode_number',
              {'num': '${history.episodeNumber}'},
            );
      final String rem = history.formattedRemaining.trim();
      return rem.isNotEmpty ? '$epPart • $rem' : '$epPart • $dub';
    }
    if (anime.isMovie) {
      return '${AppLocalizations.t('format_movie_full')} • $dub';
    }
    final int eps = anime.computedEpisodes;
    return eps > 0
        ? '${AppLocalizations.formatEpisodes(eps)} • $dub'
        : '${AppLocalizations.t('format_tv')} • $dub';
  }

  @override
  Widget build(BuildContext context) {
    final anime = entry.anime;
    final history = entry.historyItem;
    final String imageUrl = _resolveWideImageUrl(anime);
    final double progress =
        history != null ? history.progress.clamp(0.0, 1.0) : 0.0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Сол жақ: 145 × 82 (16:9), BorderRadius.zero (0px)
          SizedBox(
            width: 145,
            height: 82,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          memCacheWidth: 420,
                          fadeInDuration: const Duration(milliseconds: 200),
                          filterQuality: FilterQuality.high,
                          placeholder: (_, __) =>
                              const PosterShimmerPlaceholder(),
                          errorWidget: (_, __, ___) => Container(
                            color: colors.surface,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: colors.secondaryText,
                              size: 24,
                            ),
                          ),
                        )
                      : Container(
                          color: colors.surface,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.movie_outlined,
                            color: colors.secondaryText,
                            size: 24,
                          ),
                        ),
                  if (progress > 0.02)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SizedBox(
                        height: 3,
                        child: LinearProgressIndicator(
                          value: progress,
                          backgroundColor: Colors.white.withValues(alpha: 0.24),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFF910029),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 12),

          // Ортасы: Атауы (14.5px, maxLines: 2) + серия / прогресс (12px, #8A8A93)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  anime.displayTitle(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: colors.primaryText,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _metaLine(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: const Color(0xFF8A8A93),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),

          // Оң жақ шетінде ⋮ (3 нүкте) мәзірі
          IconButton(
            onPressed: onMenuTap,
            icon: Icon(
              Icons.more_vert_rounded,
              color: colors.secondaryText,
              size: 20,
            ),
            splashRadius: 20,
            tooltip: AppLocalizations.t('menu_tooltip'),
          ),
        ],
      ),
    );
  }
}

class _WideWatchlistEntry {
  const _WideWatchlistEntry({
    required this.anime,
    this.historyItem,
  });

  final AnimeModel anime;
  final WatchProgressItem? historyItem;
}

/// Кең экранды «Сақталғандар» бетіндегі 16:9 кең карточка (`BorderRadius.zero`):
/// - Таза 16:9 `backdropUrl` (hover scale 1.02)
/// - 1 жолдық атау + серия күйі (`Көру: 1-серия` / `Жалғастыру: X-серия`)
/// - Төменгі жол: формат/озвучка + Жүрекше (#910029) + Себет (өшіру)
class _WideWatchlistCard extends StatefulWidget {
  const _WideWatchlistCard({
    super.key,
    required this.entry,
    required this.isFavorite,
    required this.isHistoryTab,
    required this.onTapCard,
    required this.onTapWatch,
    required this.onToggleFavorite,
    required this.onDelete,
  });

  final _WideWatchlistEntry entry;
  final bool isFavorite;
  final bool isHistoryTab;
  final VoidCallback onTapCard;
  final VoidCallback onTapWatch;
  final VoidCallback onToggleFavorite;
  final VoidCallback onDelete;

  @override
  State<_WideWatchlistCard> createState() => _WideWatchlistCardState();
}

class _WideWatchlistCardState extends State<_WideWatchlistCard> {
  bool _isHovered = false;

  String _resolveWideImageUrl(AnimeModel anime) {
    final cached = ApiService.getCachedArtwork(anime.id);
    if (cached != null && cached.hasConfirmedTmdbBackdrop) {
      return ApiService.webSafeImageUrl(cached.backdropUrl.trim());
    }
    if (anime.coverUrl.trim().isNotEmpty) {
      return ApiService.webSafeImageUrl(anime.coverUrl.trim());
    }
    if (anime.bannerUrl.trim().isNotEmpty) {
      return ApiService.webSafeImageUrl(anime.bannerUrl.trim());
    }
    return ApiService.webSafeImageUrl(anime.posterUrl.trim());
  }

  String _formatAudioLabel(AnimeModel anime) {
    final String fmt = (anime.format ?? '').trim().toUpperCase();
    final String formatName = (anime.isMovie || fmt == 'MOVIE')
        ? AppLocalizations.t('format_movie')
        : ((fmt == 'OVA' || fmt == 'ONA' || fmt == 'SPECIAL')
            ? AppLocalizations.t('format_ova')
            : AppLocalizations.t('format_tv'));
    return '$formatName • ${AppLocalizations.t('dub_only')}';
  }

  String _episodeStatusLabel() {
    final anime = widget.entry.anime;
    final history = widget.entry.historyItem;
    if (history != null &&
        (widget.isHistoryTab ||
            history.episodeNumber > 1 ||
            history.positionSeconds > 0)) {
      if (anime.isMovie) return AppLocalizations.t('continue_movie');
      return AppLocalizations.tp(
        'continue_ep',
        {'num': '${history.episodeNumber}'},
      );
    }
    if (anime.isMovie) return AppLocalizations.t('watch_movie_label');
    return AppLocalizations.t('watch_ep_1_label');
  }

  @override
  Widget build(BuildContext context) {
    final anime = widget.entry.anime;
    final String imageUrl = _resolveWideImageUrl(anime);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. 16:9 таза кең сурет (BorderRadius.zero, hover scale 1.02)
          GestureDetector(
            onTap: widget.onTapCard,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRect(
                child: AnimatedScale(
                  scale: _isHovered ? 1.02 : 1.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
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
          ),
          const SizedBox(height: 10),
          // 2. 1-жолдық атау + серия күйі + төменгі иконкалар жолы
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: widget.onTapCard,
                      child: Text(
                        anime.displayTitle(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.lato(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    GestureDetector(
                      onTap: widget.onTapWatch,
                      child: Text(
                        _episodeStatusLabel(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.lato(
                          color: const Color(0xFFA0A0A0),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _formatAudioLabel(anime),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.lato(
                          color: const Color(0xFF75757D),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: widget.isFavorite
                          ? AppLocalizations.t('action_remove_favorites')
                          : AppLocalizations.t('action_add_favorites'),
                      child: InkWell(
                        onTap: widget.onToggleFavorite,
                        borderRadius: BorderRadius.circular(999),
                        child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: Icon(
                            widget.isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: widget.isFavorite
                                ? const Color(0xFF910029)
                                : const Color(0xFFA0A0A0),
                            size: 19,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Tooltip(
                      message: AppLocalizations.t('delete'),
                      child: InkWell(
                        onTap: widget.onDelete,
                        borderRadius: BorderRadius.circular(999),
                        child: const Padding(
                          padding: EdgeInsets.all(5),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            color: Color(0xFFA0A0A0),
                            size: 19,
                          ),
                        ),
                      ),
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
