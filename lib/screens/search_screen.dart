import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../core/theme/app_theme.dart';
import '../data/anime_dictionary.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../data/russian_title_cache.dart';
import '../models/anime_model.dart';
import '../utils/platform_layout.dart';
import '../widgets/category_overlay.dart';
import '../widgets/mascot_empty_state.dart';
import '../widgets/popular_card.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/screen_skeletons.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_detail_screen.dart';
import 'anime_player_screen.dart';
import 'main_shell.dart';

enum _PopularSortMode {
  popularity,
  rating,
  newest,
  alphabetical,
}

/// Іздеу экраны (Search Screen) — 500ms debounce, сүзгілер (ModalBottomSheet + ChoiceChips),
/// ескі сұраныстарды елемеу (request token) және шексіз айналдырумен (infinite scroll).
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  Timer? _debounceTimer;

  List<AnimeModel> _searchResults = [];
  List<AnimeSuggestion> _suggestions = [];
  bool _showSuggestions = false;

  bool _isLoading = true;
  bool _isLoadingMore = false;
  int _currentPage = 1;
  bool _hasNextPage = false;
  int _requestToken = 0;

  String _activeQuery = '';
  String? _errorMessage;
  String? _loadMoreError;
  bool _isKazakhNoMatch = false;

  // Сүзгі күйлері (null == "All")
  String? _selectedGenre;
  String? _selectedFormat;
  String? _selectedStatus;
  int? _selectedYear; // > 0 нақты жыл, -1 == "Older"
  _PopularSortMode _sortMode = _PopularSortMode.popularity;
  CategoryQuickFilter? _activeQuickPreset;
  String?
      _selectedAlphabetLetter; // null == "Барлығы", "#" == сан/белгі, "A".."Z"

  static const String _kAlphaAllToken = '__ALL__';

  static const List<String> _alphabetOptions = [
    _kAlphaAllToken,
    '#',
    'A',
    'B',
    'C',
    'D',
    'E',
    'F',
    'G',
    'H',
    'I',
    'J',
    'K',
    'L',
    'M',
    'N',
    'O',
    'P',
    'Q',
    'R',
    'S',
    'T',
    'U',
    'V',
    'W',
    'X',
    'Y',
    'Z',
  ];
  final LayerLink _filterLayerLink = LayerLink();
  final OverlayPortalController _filterOverlayController =
      OverlayPortalController();
  final Object _filterTapRegionGroupId = Object();
  bool _isFilterPopoverOpen = false;
  bool _showScrollToTop = false;
  final ValueNotifier<int> _resultsCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<bool> _isSearchingNotifier = ValueNotifier<bool>(true);

  int get _activeFilterCount {
    int count = 0;
    if (_selectedGenre != null) count++;
    if (_selectedFormat != null) count++;
    if (_selectedStatus != null) count++;
    if (_selectedYear != null) count++;
    return count;
  }

  int get _wideFilterCount {
    int count = 0;
    if (_selectedFormat != null) count++;
    if (_selectedStatus != null) count++;
    return count;
  }

  @override
  void initState() {
    super.initState();
    RussianTitleCache.init();
    RussianTitleCache.changeNotifier.addListener(_onRussianTitlesUpdated);
    MainShell.desktopSearchQueryNotifier.addListener(_onDesktopNavbarSearch);
    MainShell.popularPresetNotifier.addListener(_onPopularPresetChanged);
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _scrollController.addListener(_onScroll);
    final initialPreset = MainShell.popularPresetNotifier.value;
    if (initialPreset != null) {
      _applyPopularPreset(initialPreset, triggerSearch: false);
      MainShell.clearPopularPreset();
    }
    _triggerFreshSearch(queryOverride: '');
  }

  void _onPopularPresetChanged() {
    final preset = MainShell.popularPresetNotifier.value;
    if (preset == null || !mounted) return;
    _applyPopularPreset(preset, triggerSearch: true);
    MainShell.clearPopularPreset();
  }

  void _applyPopularPreset(
    CategoryQuickFilter preset, {
    required bool triggerSearch,
  }) {
    _debounceTimer?.cancel();
    _closeFilterPopover();
    _searchController.clear();
    setState(() {
      _activeQuickPreset = preset;
      _activeQuery = '';
      _selectedGenre = null;
      _selectedYear = null;
      _selectedStatus = null;
      _selectedAlphabetLetter = null;
      switch (preset) {
        case CategoryQuickFilter.allAlphabetical:
          _sortMode = _PopularSortMode.alphabetical;
          _selectedFormat = null;
          break;
        case CategoryQuickFilter.newReleases:
          _sortMode = _PopularSortMode.newest;
          _selectedFormat = null;
          break;
        case CategoryQuickFilter.movies:
          _sortMode = _PopularSortMode.popularity;
          _selectedFormat = 'MOVIE';
          break;
        case CategoryQuickFilter.ovaSpecial:
          _sortMode = _PopularSortMode.popularity;
          _selectedFormat = 'OVA';
          break;
      }
    });
    if (triggerSearch) {
      _triggerFreshSearch(queryOverride: '');
    }
  }

  void _onDesktopNavbarSearch() {
    final externalQuery = MainShell.desktopSearchQueryNotifier.value;
    if (externalQuery == null || !mounted) return;
    _activeQuickPreset = null;
    if (_searchController.text != externalQuery) {
      _searchController.text = externalQuery;
      _searchController.selection = TextSelection.fromPosition(
        TextPosition(offset: _searchController.text.length),
      );
      _onSearchChanged(externalQuery);
    }
  }

  void _onRussianTitlesUpdated() {
    if (mounted) setState(() {});
  }

  void _onSearchFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    RussianTitleCache.changeNotifier.removeListener(_onRussianTitlesUpdated);
    MainShell.desktopSearchQueryNotifier.removeListener(_onDesktopNavbarSearch);
    MainShell.popularPresetNotifier.removeListener(_onPopularPresetChanged);
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _debounceTimer?.cancel();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _resultsCountNotifier.dispose();
    _isSearchingNotifier.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final bool shouldShowTop = position.pixels > 360;
    if (shouldShowTop != _showScrollToTop && mounted) {
      setState(() {
        _showScrollToTop = shouldShowTop;
      });
    }
    if (position.pixels >= position.maxScrollExtent - 320) {
      if (!_isLoading &&
          !_isLoadingMore &&
          _hasNextPage &&
          _loadMoreError == null) {
        _loadNextPage();
      }
    }
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
    );
  }

  void _onSearchChanged(String value) {
    _debounceTimer?.cancel();
    final trimmed = value.trim();

    if (trimmed.isEmpty) {
      setState(() {
        _suggestions = [];
        _showSuggestions = false;
      });
    } else {
      final suggestions = AnimeDictionary.getSuggestions(trimmed);
      setState(() {
        _suggestions = suggestions;
        _showSuggestions = suggestions.isNotEmpty;
      });
    }

    // 500 мс debounce
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      setState(() {
        _showSuggestions = false;
      });
      _triggerFreshSearch(queryOverride: trimmed);
    });
  }

  void _onSelectSuggestion(AnimeSuggestion suggestion) {
    _debounceTimer?.cancel();

    final String lang = AppLanguageController.currentLangCode;
    final String selectedDisplay = lang == 'en'
        ? suggestion.canonicalTitle
        : (lang == 'ru' ? suggestion.russianTitle : suggestion.kazakhTitle);

    _searchController.text = selectedDisplay;
    _searchController.selection = TextSelection.fromPosition(
      TextPosition(offset: _searchController.text.length),
    );
    _searchFocusNode.unfocus();

    setState(() {
      _showSuggestions = false;
      _suggestions = [];
    });

    _triggerFreshSearch(queryOverride: selectedDisplay);
  }

  Future<void> _triggerFreshSearch({String? queryOverride}) async {
    final int token = ++_requestToken;
    final String displayQuery =
        (queryOverride ?? _searchController.text).trim();

    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }

    _isSearchingNotifier.value = true;
    setState(() {
      _isLoading = true;
      _isLoadingMore = false;
      _currentPage = 1;
      _hasNextPage = false;
      _isKazakhNoMatch = false;
      _errorMessage = null;
      _loadMoreError = null;
      _activeQuery = displayQuery;
    });

    try {
      final result = await AnimeRepository.searchMultilingual(
        query: displayQuery,
        genre: _selectedGenre,
        year: _selectedYear,
        status: _selectedStatus,
        format: _selectedFormat,
        page: 1,
        perPage: 30,
      );
      if (!mounted || token != _requestToken) return;
      _resultsCountNotifier.value = result.items.length;
      _isSearchingNotifier.value = false;
      setState(() {
        _searchResults = result.items;
        _isKazakhNoMatch = result.isKazakhNoMatch;
        _currentPage = 1;
        _hasNextPage = result.hasNextPage;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted || token != _requestToken) return;
      _isSearchingNotifier.value = false;
      setState(() {
        _errorMessage = AppLocalizations.t('error_search');
        _isLoading = false;
      });
    }
  }

  Future<void> _loadNextPage() async {
    if (_isLoading || _isLoadingMore || !_hasNextPage) return;

    final int token = _requestToken;
    final int nextPage = _currentPage + 1;

    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });

    try {
      final result = await AnimeRepository.searchMultilingual(
        query: _activeQuery,
        genre: _selectedGenre,
        year: _selectedYear,
        status: _selectedStatus,
        format: _selectedFormat,
        page: nextPage,
        perPage: 30,
      );
      if (!mounted || token != _requestToken) return;
      final nextItems = [..._searchResults, ...result.items];
      _resultsCountNotifier.value = nextItems.length;
      setState(() {
        _searchResults = nextItems;
        _currentPage = nextPage;
        _hasNextPage = result.hasNextPage;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _loadMoreError = AppLocalizations.t('error_load_data');
        _isLoadingMore = false;
      });
    }
  }

  void _resetAllFilters([StateSetter? setSheetState]) {
    if (setSheetState != null) {
      setSheetState(() {
        _selectedGenre = null;
        _selectedFormat = null;
        _selectedStatus = null;
        _selectedYear = null;
      });
    }
    setState(() {
      _selectedGenre = null;
      _selectedFormat = null;
      _selectedStatus = null;
      _selectedYear = null;
    });
    _triggerFreshSearch();
  }

  IconData _genreIcon(String apiValue) {
    switch (apiValue) {
      case 'Action':
        return Icons.local_fire_department_rounded;
      case 'Romance':
        return Icons.favorite_rounded;
      case 'Fantasy':
        return Icons.auto_fix_high_rounded;
      case 'Sci-Fi':
        return Icons.rocket_launch_rounded;
      case 'Adventure':
        return Icons.explore_rounded;
      case 'Comedy':
        return Icons.sentiment_very_satisfied_rounded;
      case 'Drama':
        return Icons.theater_comedy_rounded;
      case 'Horror':
        return Icons.nights_stay_rounded;
      case 'Sports':
        return Icons.sports_soccer_rounded;
      case 'Mystery':
        return Icons.search_rounded;
      case 'Psychological':
        return Icons.psychology_alt_rounded;
      case 'Mecha':
        return Icons.precision_manufacturing_rounded;
      case 'Slice of Life':
        return Icons.coffee_rounded;
      case 'Supernatural':
        return Icons.bolt_rounded;
      case 'Thriller':
        return Icons.flash_on_rounded;
      default:
        return Icons.category_rounded;
    }
  }

  void _openFilterSheet(AppPalette colors) {
    final int currentYear = DateTime.now().year;
    final List<int> recentYears = List.generate(7, (i) => currentYear - i);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            void updateFilter(VoidCallback fn) {
              setSheetState(fn);
              setState(() {});
              _triggerFreshSearch();
            }

            final int activeCount = _activeFilterCount;

            final sheetTheme = Theme.of(sheetContext);
            final sheetColors = AppColors.of(sheetContext);

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
              ),
              decoration: BoxDecoration(
                color: sheetColors.isDark
                    ? const Color(0xFF0E0E12)
                    : sheetTheme.scaffoldBackgroundColor,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.all(color: sheetColors.border, width: 1),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top sticky header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Column(
                      children: [
                        Center(
                          child: Container(
                            width: 42,
                            height: 4,
                            decoration: BoxDecoration(
                              color:
                                  colors.secondaryText.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Text(
                              AppLocalizations.t('filters'),
                              style: AppTheme.heading(
                                color: colors.primaryText,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (activeCount > 0) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.accent,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '$activeCount',
                                  style: AppTheme.body(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                            const Spacer(),
                            PremiumBounceButton(
                              onTap: () => _resetAllFilters(setSheetState),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: activeCount > 0
                                      ? AppColors.accent.withValues(alpha: 0.16)
                                      : sheetTheme.cardColor,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: activeCount > 0
                                        ? AppColors.accent
                                            .withValues(alpha: 0.5)
                                        : colors.border,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.restart_alt_rounded,
                                      color: activeCount > 0
                                          ? AppColors.softAccent
                                          : colors.secondaryText,
                                      size: 15,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      AppLocalizations.t('reset'),
                                      style: GoogleFonts.lato(
                                        color: activeCount > 0
                                            ? colors.primaryText
                                            : colors.secondaryText,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.border),

                  // Scrollable options
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. Жанрлар
                          _buildFilterGroupTitle(
                            AppLocalizations.t('filter_genres'),
                            colors,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _buildChoiceChip(
                                label: AppLocalizations.t('all'),
                                icon: Icons.apps_rounded,
                                selected: _selectedGenre == null,
                                colors: colors,
                                onSelected: () =>
                                    updateFilter(() => _selectedGenre = null),
                              ),
                              ...AnimeRepository.homeGenres.map((g) {
                                return _buildChoiceChip(
                                  label: g.localizedLabel,
                                  icon: _genreIcon(g.apiValue),
                                  selected: _selectedGenre == g.apiValue,
                                  colors: colors,
                                  onSelected: () => updateFilter(
                                    () => _selectedGenre = g.apiValue,
                                  ),
                                );
                              }),
                            ],
                          ),
                          const SizedBox(height: 22),

                          // 2. Формат
                          _buildFilterGroupTitle(
                            AppLocalizations.t('filter_format'),
                            colors,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _buildChoiceChip(
                                label: AppLocalizations.t('all'),
                                icon: Icons.apps_rounded,
                                selected: _selectedFormat == null,
                                colors: colors,
                                onSelected: () =>
                                    updateFilter(() => _selectedFormat = null),
                              ),
                              _buildChoiceChip(
                                label: AppLocalizations.displayFormat('TV'),
                                icon: Icons.tv_rounded,
                                selected: _selectedFormat == 'TV',
                                colors: colors,
                                onSelected: () =>
                                    updateFilter(() => _selectedFormat = 'TV'),
                              ),
                              _buildChoiceChip(
                                label: AppLocalizations.displayFormat('MOVIE'),
                                icon: Icons.movie_rounded,
                                selected: _selectedFormat == 'MOVIE',
                                colors: colors,
                                onSelected: () => updateFilter(
                                  () => _selectedFormat = 'MOVIE',
                                ),
                              ),
                              _buildChoiceChip(
                                label: 'OVA/ONA',
                                icon: Icons.video_collection_rounded,
                                selected: _selectedFormat == 'OVA_ONA',
                                colors: colors,
                                onSelected: () => updateFilter(
                                  () => _selectedFormat = 'OVA_ONA',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),

                          // 3. Күйі
                          _buildFilterGroupTitle(
                            AppLocalizations.t('filter_status'),
                            colors,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _buildChoiceChip(
                                label: AppLocalizations.t('all'),
                                icon: Icons.apps_rounded,
                                selected: _selectedStatus == null,
                                colors: colors,
                                onSelected: () =>
                                    updateFilter(() => _selectedStatus = null),
                              ),
                              _buildChoiceChip(
                                label:
                                    AppLocalizations.displayStatus('RELEASING'),
                                icon: Icons.podcasts_rounded,
                                selected: _selectedStatus == 'RELEASING',
                                colors: colors,
                                onSelected: () => updateFilter(
                                  () => _selectedStatus = 'RELEASING',
                                ),
                              ),
                              _buildChoiceChip(
                                label:
                                    AppLocalizations.displayStatus('FINISHED'),
                                icon: Icons.check_circle_outline_rounded,
                                selected: _selectedStatus == 'FINISHED',
                                colors: colors,
                                onSelected: () => updateFilter(
                                  () => _selectedStatus = 'FINISHED',
                                ),
                              ),
                              _buildChoiceChip(
                                label: AppLocalizations.displayStatus(
                                  'NOT_YET_RELEASED',
                                ),
                                icon: Icons.schedule_rounded,
                                selected: _selectedStatus == 'NOT_YET_RELEASED',
                                colors: colors,
                                onSelected: () => updateFilter(
                                  () => _selectedStatus = 'NOT_YET_RELEASED',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),

                          // 4. Жылы
                          _buildFilterGroupTitle(
                            AppLocalizations.t('filter_year'),
                            colors,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _buildChoiceChip(
                                label: AppLocalizations.t('all'),
                                icon: Icons.apps_rounded,
                                selected: _selectedYear == null,
                                colors: colors,
                                onSelected: () =>
                                    updateFilter(() => _selectedYear = null),
                              ),
                              ...recentYears.map((yr) {
                                return _buildChoiceChip(
                                  label: '$yr',
                                  icon: Icons.calendar_today_rounded,
                                  selected: _selectedYear == yr,
                                  colors: colors,
                                  onSelected: () =>
                                      updateFilter(() => _selectedYear = yr),
                                );
                              }),
                              _buildChoiceChip(
                                label: AppLocalizations.t('filter_older_years'),
                                icon: Icons.history_rounded,
                                selected: _selectedYear == -1,
                                colors: colors,
                                onSelected: () =>
                                    updateFilter(() => _selectedYear = -1),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Bottom sticky primary CTA
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      12,
                      20,
                      MediaQuery.of(sheetContext).padding.bottom + 14,
                    ),
                    decoration: BoxDecoration(
                      color: sheetColors.isDark
                          ? const Color(0xFF0E0E12)
                          : sheetTheme.cardColor,
                      border: Border(
                        top: BorderSide(color: sheetColors.border, width: 1),
                      ),
                    ),
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _isSearchingNotifier,
                      builder: (context, isSearching, _) {
                        return ValueListenableBuilder<int>(
                          valueListenable: _resultsCountNotifier,
                          builder: (context, count, _) {
                            final String applyLabel =
                                AppLocalizations.t('apply_btn');
                            final String labelText = isSearching
                                ? '$applyLabel (...)'
                                : '$applyLabel ($count)';
                            return PremiumBounceButton(
                              onTap: () => Navigator.of(sheetContext).pop(),
                              child: Container(
                                height: 52,
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      AppColors.accent,
                                      AppColors.accentMidDark,
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.accent
                                          .withValues(alpha: 0.42),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  labelText,
                                  style: AppTheme.heading(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildQuickFormatTabs(AppPalette colors) {
    final tabs = <({String label, String? value})>[
      (label: AppLocalizations.t('all'), value: null),
      (label: AppLocalizations.t('filter_series'), value: 'TV'),
      (label: AppLocalizations.t('filter_movies'), value: 'MOVIE'),
      (label: AppLocalizations.t('format_ova'), value: 'OVA'),
    ];
    final String? normalizedSelected =
        _selectedFormat == 'OVA_ONA' ? 'OVA' : _selectedFormat;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (int i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            PremiumBounceButton(
              onTap: () {
                if (normalizedSelected == tabs[i].value) return;
                setState(() {
                  _selectedFormat = tabs[i].value;
                });
                _triggerFreshSearch();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: normalizedSelected == tabs[i].value
                      ? AppColors.accent
                      : colors.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: normalizedSelected == tabs[i].value
                        ? AppColors.accent
                        : colors.border,
                    width: 1,
                  ),
                ),
                child: Text(
                  tabs[i].label,
                  style: GoogleFonts.montserrat(
                    color: normalizedSelected == tabs[i].value
                        ? Colors.white
                        : colors.secondaryText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterGroupTitle(String title, AppPalette colors) {
    return Text(
      title,
      style: AppTheme.heading(
        color: colors.primaryText,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _buildChoiceChip({
    required String label,
    IconData? icon,
    required bool selected,
    required AppPalette colors,
    required VoidCallback onSelected,
  }) {
    return PremiumBounceButton(
      onTap: onSelected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 190),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? null : Theme.of(context).cardColor,
          gradient: selected
              ? const LinearGradient(
                  colors: [AppColors.accent, AppColors.accentMidDark],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? AppColors.softAccent.withValues(alpha: 0.65)
                : colors.border,
            width: selected ? 1.2 : 1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: AppColors.accent.withValues(alpha: 0.38),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                color: selected ? Colors.white : colors.secondaryText,
                size: 15,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: GoogleFonts.lato(
                color: selected ? Colors.white : colors.primaryText,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _matchesAlphabetLetter(AnimeModel anime, String? letter) {
    if (letter == null || letter.isEmpty) return true;
    final candidates = <String>[
      anime.displayTitle().trim(),
      anime.englishTitle.trim(),
      anime.romajiTitle.trim(),
      anime.title.trim(),
    ].where((s) => s.isNotEmpty).toList();
    if (candidates.isEmpty) return false;

    if (letter == '#') {
      final String first = candidates.first;
      return !RegExp(r'^[A-Za-z]').hasMatch(first) &&
          RegExp(r'^[0-9\W_]').hasMatch(first);
    }

    final String upper = letter.toUpperCase();
    for (final c in candidates) {
      if (c[0].toUpperCase() == upper) return true;
    }
    return false;
  }

  List<AnimeModel> get _displayedResults {
    List<AnimeModel> list = List<AnimeModel>.from(_searchResults);
    if (_selectedAlphabetLetter != null) {
      list = list
          .where((a) => _matchesAlphabetLetter(a, _selectedAlphabetLetter))
          .toList();
    }
    switch (_sortMode) {
      case _PopularSortMode.popularity:
        return list;
      case _PopularSortMode.rating:
        list.sort((a, b) => b.rating.compareTo(a.rating));
        return list;
      case _PopularSortMode.newest:
        list.sort((a, b) {
          final int yearB = int.tryParse(b.year) ?? 0;
          final int yearA = int.tryParse(a.year) ?? 0;
          final int cmp = yearB.compareTo(yearA);
          if (cmp != 0) return cmp;
          return (int.tryParse(b.id) ?? 0).compareTo(int.tryParse(a.id) ?? 0);
        });
        return list;
      case _PopularSortMode.alphabetical:
        list.sort(
          (a, b) => a
              .displayTitle()
              .toLowerCase()
              .compareTo(b.displayTitle().toLowerCase()),
        );
        return list;
    }
  }

  String _sortModeLabel(_PopularSortMode mode) {
    switch (mode) {
      case _PopularSortMode.popularity:
        return AppLocalizations.t('sort_popularity');
      case _PopularSortMode.rating:
        return AppLocalizations.t('saved_sort_rating');
      case _PopularSortMode.newest:
        return AppLocalizations.t('sort_newest');
      case _PopularSortMode.alphabetical:
        return AppLocalizations.t('sort_alpha');
    }
  }

  String _wideHeaderTitle() {
    if (_sortMode == _PopularSortMode.alphabetical) {
      return AppLocalizations.t('cat_all_az');
    }
    switch (_activeQuickPreset) {
      case CategoryQuickFilter.allAlphabetical:
        return AppLocalizations.t('cat_all_az');
      case CategoryQuickFilter.newReleases:
        return AppLocalizations.t('cat_new_releases');
      case CategoryQuickFilter.movies:
        return AppLocalizations.t('cat_movies');
      case CategoryQuickFilter.ovaSpecial:
        return AppLocalizations.t('cat_ova');
      case null:
        return AppLocalizations.t('nav_popular');
    }
  }

  Widget _buildWideAlphabetBar(double hPad) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 16),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white10, width: 1),
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: _alphabetOptions.map((option) {
              final bool isAll = option == _kAlphaAllToken;
              final String displayOption =
                  isAll ? AppLocalizations.t('all') : option;
              final bool isSelected = isAll
                  ? _selectedAlphabetLetter == null
                  : _selectedAlphabetLetter == option;
              return Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isAll ? 10 : 6,
                ),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      final String? next = isAll ? null : option;
                      if (_selectedAlphabetLetter != next) {
                        setState(() => _selectedAlphabetLetter = next);
                      }
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Text(
                            displayOption,
                            style: GoogleFonts.montserrat(
                              color: isSelected
                                  ? const Color(0xFF910029)
                                  : Colors.white.withValues(alpha: 0.72),
                              fontSize: isAll ? 13 : 13.5,
                              fontWeight: isSelected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              letterSpacing: isAll ? 0.2 : 0.8,
                            ),
                          ),
                        ),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          height: 2,
                          width: isSelected ? (isAll ? 46 : 16) : 0,
                          decoration: BoxDecoration(
                            color: const Color(0xFF910029),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  void _toggleFilterPopover() {
    if (_filterOverlayController.isShowing) {
      _closeFilterPopover();
    } else {
      _filterOverlayController.show();
      if (mounted) setState(() => _isFilterPopoverOpen = true);
    }
  }

  void _closeFilterPopover() {
    if (_filterOverlayController.isShowing) {
      _filterOverlayController.hide();
    }
    if (_isFilterPopoverOpen && mounted) {
      setState(() => _isFilterPopoverOpen = false);
    }
  }

  void _openAnimeDetailFromWide(AnimeModel anime) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimeDetailScreen(
          anime: anime,
          id: anime.id,
          title: anime.displayTitle(),
          posterUrl: anime.imageUrl,
          subtitleInfo:
              '${anime.year} • ${anime.genre} • ${AppLocalizations.formatEpisodes(anime.computedEpisodes)}',
          rating: anime.rating,
        ),
      ),
    );
  }

  void _watchAnimeNowFromWide(AnimeModel anime) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimePlayerScreen(
          anime: anime,
          animeTitle: anime.displayTitle(),
          originalTitle: anime.originalTitle,
          russianTitle: anime.targetRussianTitle,
          episodeNumber: 1,
          episodeTitle: AppLocalizations.tp('episode_item_title', {'num': '1'}),
          thumbnailUrl:
              anime.bannerUrl.isNotEmpty ? anime.bannerUrl : anime.posterUrl,
        ),
      ),
    );
  }

  Widget _buildWideRadioOption({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        hoverColor: Colors.white.withValues(alpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? const Color(0xFF910029)
                        : Colors.white.withValues(alpha: 0.45),
                    width: selected ? 2.0 : 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: selected
                    ? Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF910029),
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.lato(
                    color: selected
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.78),
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWideFilterDropdownPanel() {
    final formats = <(String?, String)>[
      (null, AppLocalizations.t('all')),
      ('TV', AppLocalizations.t('filter_series')),
      ('MOVIE', AppLocalizations.t('filter_movies')),
      ('OVA', AppLocalizations.t('format_ova')),
    ];
    final statuses = <(String?, String)>[
      (null, AppLocalizations.t('all')),
      ('RELEASING', AppLocalizations.displayStatus('RELEASING')),
      ('FINISHED', AppLocalizations.displayStatus('FINISHED')),
    ];
    final bool hasAnyFilter = _wideFilterCount > 0;

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          width: 268,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.86),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.75),
                blurRadius: 32,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    AppLocalizations.t('filter_format'),
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  if (hasAnyFilter)
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedFormat = null;
                          _selectedStatus = null;
                          _activeQuickPreset = null;
                        });
                        _triggerFreshSearch();
                      },
                      child: Text(
                        AppLocalizations.t('reset'),
                        style: GoogleFonts.lato(
                          color: const Color(0xFFFF4D79),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              for (final item in formats)
                _buildWideRadioOption(
                  label: item.$2,
                  selected: _selectedFormat == item.$1,
                  onTap: () {
                    if (_selectedFormat == item.$1) return;
                    setState(() {
                      _selectedFormat = item.$1;
                      _activeQuickPreset = null;
                    });
                    _triggerFreshSearch();
                  },
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Divider(
                  height: 1,
                  color: Colors.white.withValues(alpha: 0.10),
                ),
              ),
              Text(
                AppLocalizations.t('filter_status'),
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              for (final item in statuses)
                _buildWideRadioOption(
                  label: item.$2,
                  selected: _selectedStatus == item.$1,
                  onTap: () {
                    if (_selectedStatus == item.$1) return;
                    setState(() {
                      _selectedStatus = item.$1;
                    });
                    _triggerFreshSearch();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWidePopularScaffold(BuildContext context, AppPalette colors) {
    final double screenW = MediaQuery.sizeOf(context).width;
    final double hPad = screenW >= 1100 ? 48.0 : 28.0;
    final double topSafe = MediaQuery.of(context).padding.top;
    final List<AnimeModel> items = _displayedResults;
    final int activeFilters = _wideFilterCount;

    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Stack(
        children: [
          CustomScrollView(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              // Таза Crunchyroll стиліндегі жоғарғы тақырып жолы:
              // Сол жақта: ірі «Популярный» / «Барлық анимелер (А–Я)» тақырыбы;
              // Оң жақта: «≡ Сұрыптау» және «⚙ Фильтр» жинақы батырмалары.
              SliverToBoxAdapter(
                child: Builder(
                  builder: (context) {
                    final bool isAlphaMode =
                        _sortMode == _PopularSortMode.alphabetical;
                    final double effectiveHeaderW =
                        isAlphaMode ? math.min(screenW, 1080.0) : screenW;
                    final Widget headerInner = Padding(
                      padding: EdgeInsets.fromLTRB(
                        hPad,
                        topSafe + 96,
                        hPad,
                        24,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            runAlignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 16,
                            runSpacing: 12,
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  minWidth: math.max(
                                    0,
                                    effectiveHeaderW - hPad * 2 - 360,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        _wideHeaderTitle(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.montserrat(
                                          color: Colors.white,
                                          fontSize: screenW >= 1100 ? 30 : 24,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.4,
                                        ),
                                      ),
                                    ),
                                    if (_activeQuery.isNotEmpty) ...[
                                      const SizedBox(width: 14),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF910029)
                                              .withValues(alpha: 0.22),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                            color: const Color(0xFF910029),
                                            width: 1,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '«$_activeQuery»',
                                              style: GoogleFonts.lato(
                                                color: Colors.white,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            GestureDetector(
                                              onTap: () {
                                                _debounceTimer?.cancel();
                                                _searchController.clear();
                                                MainShell
                                                    .desktopSearchQueryNotifier
                                                    .value = null;
                                                _triggerFreshSearch(
                                                  queryOverride: '',
                                                );
                                              },
                                              child: const Icon(
                                                Icons.close_rounded,
                                                color: Colors.white,
                                                size: 15,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // 1. «≡ Сұрыптау»
                                  PopupMenuButton<_PopularSortMode>(
                                    initialValue: _sortMode,
                                    color: const Color(0xFF141418),
                                    surfaceTintColor: Colors.transparent,
                                    elevation: 14,
                                    offset: const Offset(0, 44),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: BorderSide(
                                        color: Colors.white
                                            .withValues(alpha: 0.14),
                                      ),
                                    ),
                                    onSelected: (mode) {
                                      if (_sortMode == mode) return;
                                      setState(() {
                                        _sortMode = mode;
                                        if (mode !=
                                            _PopularSortMode.alphabetical) {
                                          _selectedAlphabetLetter = null;
                                          if (_activeQuickPreset ==
                                              CategoryQuickFilter
                                                  .allAlphabetical) {
                                            _activeQuickPreset = null;
                                          }
                                        }
                                      });
                                    },
                                    itemBuilder: (ctx) => [
                                      for (final mode
                                          in _PopularSortMode.values)
                                        PopupMenuItem<_PopularSortMode>(
                                          value: mode,
                                          height: 42,
                                          child: Row(
                                            children: [
                                              SizedBox(
                                                width: 18,
                                                child: _sortMode == mode
                                                    ? const Icon(
                                                        Icons.check_rounded,
                                                        color:
                                                            Color(0xFF910029),
                                                        size: 18,
                                                      )
                                                    : null,
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                _sortModeLabel(mode),
                                                style: GoogleFonts.lato(
                                                  color: _sortMode == mode
                                                      ? Colors.white
                                                      : Colors.white.withValues(
                                                          alpha: 0.78),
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
                                      height: 40,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.06),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.14),
                                          width: 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.sort_rounded,
                                            color: Colors.white,
                                            size: 18,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            _sortMode ==
                                                    _PopularSortMode.popularity
                                                ? AppLocalizations.t(
                                                    'sort_label')
                                                : _sortModeLabel(_sortMode),
                                            style: GoogleFonts.montserrat(
                                              color: Colors.white,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 0.3,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                  const SizedBox(width: 10),

                                  // 2. «⚙ Фильтр» (оң жақ жиекте қалқымалы мөлдір dropdown)
                                  OverlayPortal(
                                    controller: _filterOverlayController,
                                    overlayChildBuilder: (overlayCtx) {
                                      return CompositedTransformFollower(
                                        link: _filterLayerLink,
                                        showWhenUnlinked: false,
                                        targetAnchor: Alignment.bottomRight,
                                        followerAnchor: Alignment.topRight,
                                        offset: const Offset(0, 8),
                                        child: Align(
                                          alignment: Alignment.topRight,
                                          child: TapRegion(
                                            groupId: _filterTapRegionGroupId,
                                            onTapOutside: (_) =>
                                                _closeFilterPopover(),
                                            child: Material(
                                              color: Colors.transparent,
                                              child:
                                                  _buildWideFilterDropdownPanel(),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                    child: TapRegion(
                                      groupId: _filterTapRegionGroupId,
                                      child: CompositedTransformTarget(
                                        link: _filterLayerLink,
                                        child: MouseRegion(
                                          cursor: SystemMouseCursors.click,
                                          child: GestureDetector(
                                            onTap: _toggleFilterPopover,
                                            child: AnimatedContainer(
                                              duration: const Duration(
                                                  milliseconds: 180),
                                              height: 40,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 14,
                                              ),
                                              decoration: BoxDecoration(
                                                color: _isFilterPopoverOpen ||
                                                        activeFilters > 0
                                                    ? const Color(0xFF910029)
                                                        .withValues(alpha: 0.22)
                                                    : Colors.white.withValues(
                                                        alpha: 0.06),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                border: Border.all(
                                                  color: _isFilterPopoverOpen ||
                                                          activeFilters > 0
                                                      ? const Color(0xFF910029)
                                                      : Colors.white.withValues(
                                                          alpha: 0.14),
                                                  width: 1,
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                    Icons.tune_rounded,
                                                    color: Colors.white,
                                                    size: 18,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    AppLocalizations.t(
                                                      'filter_label',
                                                    ),
                                                    style:
                                                        GoogleFonts.montserrat(
                                                      color: Colors.white,
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      letterSpacing: 0.3,
                                                    ),
                                                  ),
                                                  if (activeFilters > 0) ...[
                                                    const SizedBox(width: 7),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                      decoration:
                                                          const BoxDecoration(
                                                        color:
                                                            Color(0xFF910029),
                                                        shape: BoxShape.circle,
                                                      ),
                                                      child: Text(
                                                        '$activeFilters',
                                                        style: GoogleFonts.lato(
                                                          color: Colors.white,
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                    if (!isAlphaMode) return headerInner;
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1080),
                        child: headerInner,
                      ),
                    );
                  },
                ),
              ),

              // А–Я (Әліпби бойынша) режимінде орталанған көлденең «Барлығы # A–Z» жолағы
              if (_sortMode == _PopularSortMode.alphabetical)
                SliverToBoxAdapter(
                  child: _buildWideAlphabetBar(hPad),
                ),

              if (_isLoading)
                SliverToBoxAdapter(
                  child: _sortMode == _PopularSortMode.alphabetical
                      ? AlphabeticalCatalogSkeleton(
                          isDesktop: true,
                          padding: EdgeInsets.symmetric(
                            horizontal: hPad,
                            vertical: 16,
                          ),
                        )
                      : PosterGridSkeleton(
                          isDesktop: true,
                          shrinkWrap: true,
                          padding: EdgeInsets.symmetric(
                            horizontal: hPad,
                            vertical: 16,
                          ),
                        ),
                )
              else if (_errorMessage != null && items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: MascotEmptyState(
                    assetPath: 'assets/images/empty_error.webp',
                    fallbackIcon: Icons.wifi_off_rounded,
                    title: getLocalizedErrorMessage(
                      mapExceptionToErrorType(_errorMessage),
                    ),
                    actionLabel: AppLocalizations.t('retry'),
                    onAction: _triggerFreshSearch,
                  ),
                )
              else if (items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _selectedAlphabetLetter != null
                      ? MascotEmptyState(
                          assetPath: 'assets/images/empty_search.webp',
                          fallbackIcon: Icons.search_off_rounded,
                          title: AppLocalizations.tp(
                            'alpha_empty_title',
                            {'letter': _selectedAlphabetLetter!},
                          ),
                          subtitle: AppLocalizations.t('alpha_empty_subtitle'),
                          actionLabel: AppLocalizations.t('show_all_btn'),
                          onAction: () =>
                              setState(() => _selectedAlphabetLetter = null),
                        )
                      : _buildEmptyResultsState(colors),
                )
              else if (_sortMode == _PopularSortMode.alphabetical) ...[
                // Таңдалған әріптің орталанған ірі тақырыбы (maxWidth: 860)
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 860),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                        child: Row(
                          children: [
                            Text(
                              _selectedAlphabetLetter ??
                                  AppLocalizations.t('alpha_short'),
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${items.length}',
                                style: GoogleFonts.lato(
                                  color: const Color(0xFFA0A0A0),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Орталанған 16:9 көлденең баннер-карточкалар тізімі (maxWidth: 860)
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final anime = items[index];
                      final int? malId = anime.idMal;
                      if (malId != null) {
                        RussianTitleCache.requestLazyFetch(malId);
                      }
                      final bool isLast = index == items.length - 1;
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 860),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _AlphabeticalBannerCard(
                                  key: ValueKey<String>(
                                    'alpha_row_${anime.id}',
                                  ),
                                  anime: anime,
                                  onTap: () => _openAnimeDetailFromWide(anime),
                                ),
                                if (!isLast)
                                  const Divider(
                                    color: Colors.white10,
                                    height: 28,
                                    thickness: 1,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                    childCount: items.length,
                  ),
                ),
                SliverToBoxAdapter(
                  child: _buildPaginationFooter(colors, false),
                ),
              ] else ...[
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 215,
                      childAspectRatio: 0.56,
                      crossAxisSpacing: 18,
                      mainAxisSpacing: 26,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final anime = items[index];
                        final int? malId = anime.idMal;
                        if (malId != null) {
                          RussianTitleCache.requestLazyFetch(malId);
                        }
                        return PopularCard(
                          anime: anime,
                          width: double.infinity,
                          onTap: () => _openAnimeDetailFromWide(anime),
                          onWatchNow: () => _watchAnimeNowFromWide(anime),
                        );
                      },
                      childCount: items.length,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _buildPaginationFooter(colors, false),
                ),
              ],
            ],
          ),
          Positioned(
            right: 28,
            bottom: 28,
            child: IgnorePointer(
              ignoring: !_showScrollToTop,
              child: AnimatedSlide(
                offset: _showScrollToTop ? Offset.zero : const Offset(0, 0.45),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: _showScrollToTop ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: PremiumBounceButton(
                    onTap: _scrollToTop,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            AppColors.accent,
                            AppColors.accentMidDark,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: AppColors.softAccent.withValues(alpha: 0.55),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.accent.withValues(alpha: 0.45),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.arrow_upward_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            AppLocalizations.t('scroll_to_top'),
                            style: AppTheme.heading(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([themeController, localeNotifier]),
      builder: (context, _) {
        final colors = AppColors.of(context);
        final bool isMobile = PlatformLayout.isMobileLayout(context);
        if (!isMobile) {
          return _buildWidePopularScaffold(context, colors);
        }

        final double hPad = Responsive.horizontalPagePadding(context);
        final List<AnimeModel> mobileItems = _displayedResults;

        final Widget scrollView = CustomScrollView(
          controller: _scrollController,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            // Мобильді таза тақырып (қатты сызықсыз)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 4),
                child: Text(
                  AppLocalizations.t('nav_search'),
                  style: GoogleFonts.montserrat(
                    color: colors.primaryText,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ),

            SliverPersistentHeader(
              pinned: true,
              delegate: _PinnedSearchHeaderDelegate(
                height: 74,
                showBottomBorder: _showScrollToTop,
                bgColor: colors.bg,
                borderColor: colors.border,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 12),
                  child: _buildSearchAndFilterRow(colors),
                ),
              ),
            ),

            // Көлденең сырғымалы «Барлығы # A–Z» әліпби жолағы
            SliverToBoxAdapter(
              child: _buildMobileAlphabetBar(colors, hPad),
            ),

            // Жылдам формат қойындылары: Барлығы | Сериалдар | Фильмдер | OVA
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 14),
                child: _buildQuickFormatTabs(colors),
              ),
            ),

            // 1. Динамикалық подсказкалар тізімі (Search Suggestions / Autocomplete)
            if (_showSuggestions && _suggestions.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  child: _buildSuggestionsCard(colors),
                ),
              ),

            // 2. Негізгі экран күйлері
            if (_isLoading)
              SliverToBoxAdapter(
                child: _sortMode == _PopularSortMode.alphabetical
                    ? AlphabeticalCatalogSkeleton(
                        isDesktop: false,
                        padding: EdgeInsets.symmetric(
                          horizontal: hPad,
                          vertical: 12,
                        ),
                      )
                    : PosterGridSkeleton(
                        isDesktop: false,
                        shrinkWrap: true,
                        padding: EdgeInsets.symmetric(
                          horizontal: hPad,
                          vertical: 12,
                        ),
                      ),
              )
            else if (_errorMessage != null && mobileItems.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 100),
                  child: MascotEmptyState(
                    assetPath: 'assets/images/empty_error.webp',
                    fallbackIcon: Icons.wifi_off_rounded,
                    title: getLocalizedErrorMessage(
                      mapExceptionToErrorType(_errorMessage),
                    ),
                    actionLabel: AppLocalizations.t('retry'),
                    onAction: _triggerFreshSearch,
                  ),
                ),
              )
            else if (mobileItems.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 100),
                  child: _selectedAlphabetLetter != null
                      ? MascotEmptyState(
                          assetPath: 'assets/images/empty_search.webp',
                          fallbackIcon: Icons.search_off_rounded,
                          title: AppLocalizations.tp(
                            'alpha_empty_title',
                            {'letter': _selectedAlphabetLetter!},
                          ),
                          subtitle: AppLocalizations.t('alpha_empty_subtitle'),
                          actionLabel: AppLocalizations.t('show_all_btn'),
                          onAction: () =>
                              setState(() => _selectedAlphabetLetter = null),
                        )
                      : _buildEmptyResultsState(colors),
                ),
              )
            else ...[
              // 2 бағанды тік бұрышты (0px) постерлер торы (атауы + ⋮ 3 нүкте мәзірі + серия саны)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 0.54,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 20,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final anime = mobileItems[index];
                      if (anime.idMal != null) {
                        RussianTitleCache.requestLazyFetch(anime.idMal!);
                      }
                      return PopularCard(
                        key: ValueKey<String>('mob_search_${anime.id}_$index'),
                        anime: anime,
                        width: double.infinity,
                        onTap: () => _openAnimeDetailFromWide(anime),
                        onWatchNow: () => _watchAnimeNowFromWide(anime),
                      );
                    },
                    childCount: mobileItems.length,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _buildPaginationFooter(colors, isMobile),
              ),
            ],
          ],
        );

        final Widget bodyContent = isMobile
            ? scrollView
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: Responsive.contentMaxWidth,
                  ),
                  child: scrollView,
                ),
              );

        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                bodyContent,
                Positioned(
                  right: 20,
                  bottom: isMobile ? 104 : 28,
                  child: IgnorePointer(
                    ignoring: !_showScrollToTop,
                    child: AnimatedSlide(
                      offset: _showScrollToTop
                          ? Offset.zero
                          : const Offset(0, 0.45),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: AnimatedOpacity(
                        opacity: _showScrollToTop ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        child: PremiumBounceButton(
                          onTap: _scrollToTop,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  AppColors.accent,
                                  AppColors.accentMidDark,
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppColors.softAccent
                                    .withValues(alpha: 0.55),
                                width: 1,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      AppColors.accent.withValues(alpha: 0.45),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.arrow_upward_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  AppLocalizations.t('scroll_to_top'),
                                  style: AppTheme.heading(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPaginationFooter(AppPalette colors, bool isMobile) {
    final double bottomPad = isMobile ? 120 : 48;
    if (_isLoadingMore) {
      return Padding(
        padding: EdgeInsets.only(top: 16, bottom: bottomPad),
        child: PosterGridSkeleton(
          isDesktop: !isMobile,
          shrinkWrap: true,
          itemCount: isMobile ? 2 : 5,
          padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 48),
        ),
      );
    }

    final String? loadMoreErr = _loadMoreError;
    if (loadMoreErr != null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 16, 20, bottomPad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              loadMoreErr,
              style: GoogleFonts.lato(
                color: AppColors.danger,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            PremiumBounceButton(
              onTap: _loadNextPage,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  AppLocalizations.t('retry'),
                  style: GoogleFonts.lato(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(height: bottomPad);
  }

  Widget _buildEmptyResultsState(AppPalette colors) {
    if (_activeFilterCount > 0) {
      return MascotEmptyState(
        assetPath: 'assets/images/empty_search.webp',
        fallbackIcon: Icons.filter_alt_off_rounded,
        title: AppLocalizations.t('search_empty_title'),
        subtitle: AppLocalizations.t('search_empty_filters'),
        actionLabel: AppLocalizations.t('search_clear_filters_cta'),
        onAction: _resetAllFilters,
      );
    }

    final String query = _activeQuery.trim();
    final String description = query.isNotEmpty
        ? AppLocalizations.t('search_empty_query').replaceAll('{query}', query)
        : AppLocalizations.t('search_empty_subtitle');

    final String? hint = (_isKazakhNoMatch || query.isNotEmpty)
        ? AppLocalizations.t('search_empty_query_hint')
        : null;

    return MascotEmptyState(
      assetPath: 'assets/images/empty_search.webp',
      fallbackIcon: Icons.search_off_rounded,
      title: AppLocalizations.t('search_empty_title'),
      subtitle: description,
      hintText: hint,
    );
  }

  Widget _buildSearchAndFilterRow(AppPalette colors) {
    final int filterCount = _activeFilterCount;
    final bool hasActiveFilters = filterCount > 0;
    final bool hasFocus = _searchFocusNode.hasFocus;

    return Row(
      children: [
        Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            height: 50,
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: hasFocus
                    ? AppColors.accent.withValues(alpha: 0.65)
                    : colors.border,
                width: 1,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  color: hasFocus ? AppColors.accent : colors.secondaryText,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    cursorColor: AppColors.accent,
                    onChanged: _onSearchChanged,
                    onTap: () {
                      if (_suggestions.isNotEmpty && !_showSuggestions) {
                        setState(() => _showSuggestions = true);
                      }
                    },
                    onSubmitted: (query) {
                      _debounceTimer?.cancel();
                      _searchFocusNode.unfocus();
                      setState(() => _showSuggestions = false);
                      _triggerFreshSearch(queryOverride: query);
                    },
                    textInputAction: TextInputAction.search,
                    style: AppTheme.body(
                      color: colors.primaryText,
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      fillColor: Colors.transparent,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                      hintText: AppLocalizations.t('search_hint'),
                      hintStyle: AppTheme.body(
                        color: colors.secondaryText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
                if (_searchController.text.isNotEmpty ||
                    _activeQuery.isNotEmpty)
                  PremiumBounceButton(
                    onTap: () {
                      _debounceTimer?.cancel();
                      _searchController.clear();
                      setState(() {
                        _suggestions = [];
                        _showSuggestions = false;
                      });
                      _triggerFreshSearch(queryOverride: '');
                    },
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: colors.surface,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.close_rounded,
                        color: colors.secondaryText,
                        size: 16,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        PremiumBounceButton(
          onTap: () => _openFilterSheet(colors),
          child: Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: hasActiveFilters
                  ? AppColors.accent.withValues(alpha: 0.16)
                  : Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: hasActiveFilters ? AppColors.accent : colors.border,
                width: hasActiveFilters ? 1.4 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.tune_rounded,
                  color:
                      hasActiveFilters ? AppColors.accent : colors.primaryText,
                  size: 21,
                ),
                if (hasActiveFilters) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$filterCount',
                      style: GoogleFonts.lato(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Ұсыныстар карточкасы (Arigato Play Dark/Light стиліндегі подсказкалар блогы)
  Widget _buildSuggestionsCard(AppPalette colors) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 15,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 8),
                Text(
                  AppLocalizations.t('search_suggestions'),
                  style: GoogleFonts.lato(
                    color: colors.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  AppLocalizations.tp(
                    'suggestions_count_anime',
                    {'count': '${_suggestions.length}'},
                  ),
                  style: GoogleFonts.lato(
                    color: colors.secondaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.border),
          ListView.separated(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _suggestions.length,
            separatorBuilder: (_, __) =>
                Divider(height: 1, indent: 58, color: colors.border),
            itemBuilder: (context, index) {
              final item = _suggestions[index];
              final String lang = AppLanguageController.currentLangCode;
              final String primarySuggestionTitle = lang == 'en'
                  ? item.canonicalTitle
                  : (lang == 'ru' ? item.russianTitle : item.kazakhTitle);
              return PremiumBounceButton(
                onTap: () => _onSelectSuggestion(item),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.search_rounded,
                          color: AppColors.accent,
                          size: 17,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            RichText(
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              text: TextSpan(
                                children: [
                                  TextSpan(
                                    text: primarySuggestionTitle,
                                    style: GoogleFonts.lato(
                                      color: colors.primaryText,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (primarySuggestionTitle !=
                                      item.canonicalTitle)
                                    TextSpan(
                                      text: ' (${item.canonicalTitle})',
                                      style: GoogleFonts.lato(
                                        color: colors.secondaryText,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (item.matchedHint != null &&
                                item.matchedHint != item.canonicalTitle &&
                                item.matchedHint != item.kazakhTitle) ...[
                              const SizedBox(height: 2),
                              Text(
                                AppLocalizations.tp(
                                  'suggestions_match_hint',
                                  {'hint': item.matchedHint!},
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.lato(
                                  color: colors.secondaryText,
                                  fontSize: 11.5,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.north_west_rounded,
                        color: colors.secondaryText,
                        size: 15,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMobileAlphabetBar(AppPalette colors, double hPad) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: hPad),
        itemCount: _alphabetOptions.length,
        separatorBuilder: (_, __) => const SizedBox(width: 4),
        itemBuilder: (context, index) {
          final String option = _alphabetOptions[index];
          final bool isAll = option == _kAlphaAllToken;
          final String displayOption =
              isAll ? AppLocalizations.t('all') : option;
          final bool isSelected = isAll
              ? _selectedAlphabetLetter == null
              : _selectedAlphabetLetter == option;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              final String? next = isAll ? null : option;
              if (_selectedAlphabetLetter != next) {
                setState(() => _selectedAlphabetLetter = next);
              }
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isAll ? 10 : 7,
                    vertical: 6,
                  ),
                  child: Text(
                    displayOption,
                    style: GoogleFonts.montserrat(
                      color: isSelected
                          ? const Color(0xFF910029)
                          : colors.secondaryText,
                      fontSize: isAll ? 12.5 : 13,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w600,
                      letterSpacing: isAll ? 0.1 : 0.6,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 2,
                  width: isSelected ? (isAll ? 42 : 14) : 0,
                  decoration: BoxDecoration(
                    color: const Color(0xFF910029),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PinnedSearchHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _PinnedSearchHeaderDelegate({
    required this.height,
    required this.showBottomBorder,
    required this.bgColor,
    required this.borderColor,
    required this.child,
  });

  final double height;
  final bool showBottomBorder;
  final Color bgColor;
  final Color borderColor;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final bool isPinned =
        shrinkOffset > 0 || showBottomBorder || overlapsContent;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: bgColor.withValues(alpha: isPinned ? 0.96 : 0.92),
            boxShadow: isPinned
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _PinnedSearchHeaderDelegate oldDelegate) => true;
}

/// Әліпби (А–Я) бетіндегі 16:9 көлденең баннер-карточка (`230x130px`, `BorderRadius.zero`):
/// - Сол жағында 16:9 кең сурет (hover scale 1.04)
/// - Оң жағында атауы (`16px`, w700), 3 жол сипаттама (`#B0B0B8`, `13px`), серия және дыбыстама (`#8A8A93`, `12px`)
class _AlphabeticalBannerCard extends StatefulWidget {
  const _AlphabeticalBannerCard({
    super.key,
    required this.anime,
    required this.onTap,
  });

  final AnimeModel anime;
  final VoidCallback onTap;

  @override
  State<_AlphabeticalBannerCard> createState() =>
      _AlphabeticalBannerCardState();
}

class _AlphabeticalBannerCardState extends State<_AlphabeticalBannerCard> {
  bool _isHovered = false;

  String _resolveBannerUrl(AnimeModel anime) {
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

  String _metaLine(AnimeModel anime) {
    final int eps = anime.computedEpisodes;
    final String dubSub = AppLocalizations.t('dub_sub_short');
    if (anime.isMovie) {
      return '${AppLocalizations.t('format_movie')} • $dubSub';
    }
    final String epPart = eps > 0
        ? AppLocalizations.formatEpisodes(eps)
        : AppLocalizations.t('format_tv');
    return '$epPart • $dubSub';
  }

  @override
  Widget build(BuildContext context) {
    final anime = widget.anime;
    final String imageUrl = _resolveBannerUrl(anime);
    final String rawDesc = anime.displayDescription().trim();
    final String synopsis = rawDesc.isNotEmpty
        ? rawDesc
        : (anime.genres.isNotEmpty
            ? anime.genres.map(AppLocalizations.displayGenre).join(' • ')
            : anime.displayTitle());

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: _isHovered
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.transparent,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Сол жақ: 240x135px 16:9 кең баннер суреті (қатаң BorderRadius.zero)
              SizedBox(
                width: 240,
                height: 135,
                child: ClipRect(
                  child: AnimatedScale(
                    scale: _isHovered ? 1.04 : 1.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: imageUrl.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: imageUrl,
                            fit: BoxFit.cover,
                            memCacheWidth: 520,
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
              const SizedBox(width: 20),
              // Оң жақ: Атауы + 3 жол сипаттама + төменгі серия/озвучка жолы
              Expanded(
                child: SizedBox(
                  height: 135,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        anime.displayTitle(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: Text(
                          synopsis,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.lato(
                            color: const Color(0xFFB0B0B8),
                            fontSize: 13.5,
                            height: 1.4,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _metaLine(anime),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.lato(
                          color: const Color(0xFF8A8A93),
                          fontSize: 12,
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
      ),
    );
  }
}
