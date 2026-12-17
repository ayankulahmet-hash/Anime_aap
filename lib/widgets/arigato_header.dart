import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../screens/anime_detail_screen.dart';
import '../screens/genre_detail_screen.dart';
import '../screens/main_shell.dart';
import '../screens/notifications_screen.dart';
import '../services/auth_service.dart';
import 'category_overlay.dart';
import 'floating_ai_chat.dart';
import 'mascot_empty_state.dart';
import 'screen_skeletons.dart';
import 'premium_bounce_button.dart';
import 'profile_drawer_overlay.dart';

/// Белсенді навигация бөлімі (бірыңғай 70px жоғарғы панель үшін)
enum ArigatoNavSection {
  home,
  newReleases,
  popular,
  categories,
  saved,
  profile,
  none,
}

/// Барлық кең экранды беттерде (`shortestSide >= 600`) 100% бірдей көрінетін
/// мөлдір жоғарғы панель (`height: 70px`, glassmorphism blur):
/// - Сол жақ: (қосымша `←` артқа) + `assets/images/app_icon.png` (32px) + `ARIGATO`
/// - Орта: `Басты бет` | `Популярный` | `Категории ▾` (Mega-Menu)
/// - Оң жақ: Анимациялы іздеу значогы + Сақталғандар иконкасы + Қоңырау + дөңгелек Профиль аватары
class ArigatoWebTopNavbar extends StatefulWidget {
  const ArigatoWebTopNavbar({
    super.key,
    required this.activeSection,
    this.isFrosted = true,
    this.onSelectTab,
    this.onOpenGenre,
    this.onQuickFilter,
    this.onNotificationsTap,
    this.replaceRouteOnSearchSelect = false,
  });

  final ArigatoNavSection activeSection;
  final bool isFrosted;
  final ValueChanged<int>? onSelectTab;
  final ValueChanged<ArigatoGenreInfo>? onOpenGenre;
  final ValueChanged<CategoryQuickFilter>? onQuickFilter;
  final VoidCallback? onNotificationsTap;
  final bool replaceRouteOnSearchSelect;

  static const double barHeight = 70.0;

  @override
  State<ArigatoWebTopNavbar> createState() => _ArigatoWebTopNavbarState();
}

class _ArigatoWebTopNavbarState extends State<ArigatoWebTopNavbar> {
  // 1. Анимациялы іздеу күйі
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _isSearchExpanded = false;
  final LayerLink _searchLayerLink = LayerLink();
  final OverlayPortalController _searchOverlayController =
      OverlayPortalController();
  final Object _searchTapRegionGroupId = Object();
  Timer? _searchDebounce;
  List<AnimeModel> _searchSuggestions = [];
  bool _isSearchLoading = false;
  int _searchToken = 0;

  // 2. «Категории ▾» мөлдір Mega-Menu күйі
  final LayerLink _categoriesLayerLink = LayerLink();
  final OverlayPortalController _categoriesOverlayController =
      OverlayPortalController();
  final Object _categoriesTapRegionGroupId = Object();
  bool _isCategoriesOpen = false;

  // 3. Қоңырау / Хабарламалар 380px Popover күйі
  final LayerLink _notifLayerLink = LayerLink();
  final OverlayPortalController _notifOverlayController =
      OverlayPortalController();
  final Object _notifTapRegionGroupId = Object();
  bool _isNotifOpen = false;
  List<Map<String, dynamic>> _adminNotifications = const [];
  bool _hasFetchedAdminNotifs = false;

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onSearchFocusChanged);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _navigateTab(int tabIndex) {
    _closeCategories();
    _closeNotificationsPopover();
    final onSelectTab = widget.onSelectTab;
    if (onSelectTab != null) {
      onSelectTab(tabIndex);
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
    MainShell.switchToTab(tabIndex);
  }

  void _openGenre(ArigatoGenreInfo genre) {
    _closeCategories();
    final onOpenGenre = widget.onOpenGenre;
    if (onOpenGenre != null) {
      onOpenGenre(genre);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GenreDetailScreen(
          genre: genre.apiValue,
          title: genre.label,
        ),
      ),
    );
  }

  void _applyQuickFilter(CategoryQuickFilter filter) {
    _closeCategories();
    final onQuickFilter = widget.onQuickFilter;
    if (onQuickFilter != null) {
      onQuickFilter(filter);
      return;
    }
    MainShell.openPopularWithPreset(filter);
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  void _toggleCategories() {
    if (_isCategoriesOpen) {
      _closeCategories();
    } else {
      _closeSearchDropdown(unfocus: true);
      _closeNotificationsPopover();
      setState(() => _isCategoriesOpen = true);
      if (!_categoriesOverlayController.isShowing) {
        _categoriesOverlayController.show();
      }
    }
  }

  void _closeCategories() {
    if (_categoriesOverlayController.isShowing) {
      _categoriesOverlayController.hide();
    }
    if (_isCategoriesOpen && mounted) {
      setState(() => _isCategoriesOpen = false);
    }
  }

  void _toggleNotificationsPopover() {
    if (_isNotifOpen) {
      _closeNotificationsPopover();
    } else {
      _closeCategories();
      _closeSearchDropdown(unfocus: true);
      setState(() => _isNotifOpen = true);
      ArigatoAiOverlayController.pushBlockingOverlay();
      if (!_notifOverlayController.isShowing) {
        _notifOverlayController.show();
      }
      if (!_hasFetchedAdminNotifs) {
        _hasFetchedAdminNotifs = true;
        unawaited(
          ApiService.fetchNotifications().then((items) {
            if (mounted && items.isNotEmpty) {
              setState(() => _adminNotifications = items);
            }
          }),
        );
      }
    }
  }

  void _closeNotificationsPopover() {
    if (_notifOverlayController.isShowing) {
      _notifOverlayController.hide();
    }
    if (_isNotifOpen) {
      ArigatoAiOverlayController.popBlockingOverlay();
    }
    if (_isNotifOpen && mounted) {
      setState(() => _isNotifOpen = false);
    }
  }

  void _openFullNotificationsScreen() {
    _closeNotificationsPopover();
    final onNotifTap = widget.onNotificationsTap;
    if (onNotifTap != null) {
      onNotifTap();
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const NotificationsScreen(),
        ),
      );
    }
  }

  void _expandSearch() {
    _closeCategories();
    _closeNotificationsPopover();
    if (!_isSearchExpanded) {
      setState(() => _isSearchExpanded = true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isSearchExpanded) {
        _searchFocusNode.requestFocus();
      }
    });
  }

  void _collapseSearch() {
    _searchDebounce?.cancel();
    _searchToken++;
    _searchController.clear();
    _closeSearchDropdown(unfocus: true);
    if (mounted) {
      setState(() {
        _isSearchExpanded = false;
        _searchSuggestions = [];
        _isSearchLoading = false;
      });
    }
  }

  void _onSearchFocusChanged() {
    if (!mounted) return;
    if (_searchFocusNode.hasFocus &&
        _searchController.text.trim().isNotEmpty &&
        (_searchSuggestions.isNotEmpty || _isSearchLoading)) {
      if (!_searchOverlayController.isShowing) {
        _searchOverlayController.show();
      }
    }
    setState(() {});
  }

  void _closeSearchDropdown({bool unfocus = false}) {
    if (_searchOverlayController.isShowing) {
      _searchOverlayController.hide();
    }
    if (unfocus) {
      _searchFocusNode.unfocus();
    }
  }

  void _onSearchTextChanged(String raw) {
    _searchDebounce?.cancel();
    final q = raw.trim();
    if (q.isEmpty) {
      _searchToken++;
      _closeSearchDropdown();
      setState(() {
        _searchSuggestions = [];
        _isSearchLoading = false;
      });
      return;
    }

    if (!_searchOverlayController.isShowing) {
      _searchOverlayController.show();
    }
    setState(() => _isSearchLoading = true);

    final int token = ++_searchToken;
    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final results = await AnimeRepository.searchAnime(q, 1, 7);
        if (!mounted || token != _searchToken) return;
        setState(() {
          _searchSuggestions = results;
          _isSearchLoading = false;
        });
        if (_searchController.text.trim().isNotEmpty &&
            !_searchOverlayController.isShowing) {
          _searchOverlayController.show();
        }
      } catch (_) {
        if (!mounted || token != _searchToken) return;
        setState(() => _isSearchLoading = false);
      }
    });
  }

  void _openAnimeFromSearch(AnimeModel anime) {
    _searchDebounce?.cancel();
    _closeSearchDropdown(unfocus: true);
    setState(() => _isSearchExpanded = false);
    final route = MaterialPageRoute<void>(
      builder: (_) => AnimeDetailScreen(
        anime: anime,
        id: anime.id,
        title: anime.displayTitle(),
        posterUrl: anime.posterUrl,
        rating: anime.rating,
      ),
    );
    if (widget.replaceRouteOnSearchSelect) {
      Navigator.of(context).pushReplacement(route);
    } else {
      Navigator.of(context).push(route);
    }
  }

  void _submitSearchQuery(String query) {
    _closeSearchDropdown(unfocus: true);
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    MainShell.openSearchWithQuery(query);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: localeNotifier,
      builder: (context, _) => _buildNavbar(context),
    );
  }

  Widget _buildNavbar(BuildContext context) {
    final bool hasSearchFocus = _searchFocusNode.hasFocus;
    final double screenW = MediaQuery.sizeOf(context).width;
    final double expandedSearchWidth = screenW < 1040 ? 200.0 : 276.0;
    final double topSafe = MediaQuery.of(context).padding.top;
    final bool effectiveFrosted = widget.isFrosted || _isCategoriesOpen;

    final double totalBarHeight = ArigatoWebTopNavbar.barHeight + topSafe;

    final Widget navbarContent = Container(
      height: totalBarHeight,
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        screenW < 820 ? 20 : 40,
        topSafe,
        screenW < 820 ? 20 : 40,
        0,
      ),
      child: Row(
        children: [
          // 1. Сол жақ: assets/images/app_icon.png (32px) + ARIGATO (барлық беттерде таза әрі қозғалмай тұрады)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PremiumBounceButton(
                onTap: () => _navigateTab(0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset(
                        'assets/images/app_icon.png',
                        height: 32,
                        width: 32,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: const Color(0xFF910029),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'あ',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'ARIGATO',
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.8,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // 2. Орта: 4 бөлім (Басты бет | Новый | Популярный | Категории ▾)
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildNavLink(
                      label: AppLocalizations.t('nav_home'),
                      isActive:
                          widget.activeSection == ArigatoNavSection.home &&
                              !_isCategoriesOpen,
                      onTap: () => _navigateTab(0),
                    ),
                    const SizedBox(width: 24),
                    _buildNavLink(
                      label: AppLocalizations.t('nav_new'),
                      isActive: widget.activeSection ==
                              ArigatoNavSection.newReleases &&
                          !_isCategoriesOpen,
                      showUnderline: false,
                      onTap: () => _navigateTab(4),
                    ),
                    const SizedBox(width: 24),
                    _buildNavLink(
                      label: AppLocalizations.t('nav_popular'),
                      isActive:
                          widget.activeSection == ArigatoNavSection.popular &&
                              !_isCategoriesOpen,
                      onTap: () {
                        MainShell.clearPopularPreset();
                        _navigateTab(2);
                      },
                    ),
                    const SizedBox(width: 24),
                    // «Категории ▾» мөлдір Mega-Menu түймесі
                    OverlayPortal(
                      controller: _categoriesOverlayController,
                      overlayChildBuilder: (overlayCtx) {
                        return Stack(
                          children: [
                            // Фонды басқанда Mega-Menu жабылады
                            Positioned.fill(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onTap: _closeCategories,
                                child: const SizedBox.expand(),
                              ),
                            ),
                            CompositedTransformFollower(
                              link: _categoriesLayerLink,
                              showWhenUnlinked: false,
                              targetAnchor: Alignment.bottomCenter,
                              followerAnchor: Alignment.topCenter,
                              offset: const Offset(0, 2),
                              child: TapRegion(
                                groupId: _categoriesTapRegionGroupId,
                                child: CategoryMegaMenuPanel(
                                  onSelectGenre: _openGenre,
                                  onSelectQuickFilter: _applyQuickFilter,
                                  onClose: _closeCategories,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                      child: TapRegion(
                        groupId: _categoriesTapRegionGroupId,
                        child: CompositedTransformTarget(
                          link: _categoriesLayerLink,
                          child: _buildNavLink(
                            label: AppLocalizations.t('nav_categories'),
                            isActive: widget.activeSection ==
                                    ArigatoNavSection.categories ||
                                _isCategoriesOpen,
                            trailingIcon: AnimatedRotation(
                              turns: _isCategoriesOpen ? 0.5 : 0.0,
                              duration: const Duration(milliseconds: 200),
                              child: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 18,
                                color: (widget.activeSection ==
                                            ArigatoNavSection.categories ||
                                        _isCategoriesOpen)
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.72),
                              ),
                            ),
                            onTap: _toggleCategories,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 3. Оң жақ: Анимациялы Іздеу значогы + Қоңырау + дөңгелек Профиль аватары
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OverlayPortal(
                controller: _searchOverlayController,
                overlayChildBuilder: (overlayCtx) {
                  return CompositedTransformFollower(
                    link: _searchLayerLink,
                    showWhenUnlinked: false,
                    targetAnchor: Alignment.bottomRight,
                    followerAnchor: Alignment.topRight,
                    offset: const Offset(0, 8),
                    child: Align(
                      alignment: Alignment.topRight,
                      child: TapRegion(
                        groupId: _searchTapRegionGroupId,
                        onTapOutside: (_) {
                          _closeSearchDropdown(unfocus: true);
                          if (_searchController.text.trim().isEmpty &&
                              _isSearchExpanded) {
                            setState(() => _isSearchExpanded = false);
                          }
                        },
                        child: Material(
                          color: Colors.transparent,
                          child: Container(
                            width: 380,
                            constraints: const BoxConstraints(maxHeight: 420),
                            decoration: BoxDecoration(
                              color: const Color(0xFF000000),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                                width: 1,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.78),
                                  blurRadius: 28,
                                  offset: const Offset(0, 12),
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: _buildSearchDropdownBody(),
                          ),
                        ),
                      ),
                    ),
                  );
                },
                child: TapRegion(
                  groupId: _searchTapRegionGroupId,
                  onTapOutside: (_) {
                    _closeSearchDropdown(unfocus: true);
                    if (_searchController.text.trim().isEmpty &&
                        _isSearchExpanded) {
                      setState(() => _isSearchExpanded = false);
                    }
                  },
                  child: CompositedTransformTarget(
                    link: _searchLayerLink,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      width: _isSearchExpanded ? expandedSearchWidth : 40,
                      height: 40,
                      padding: EdgeInsets.symmetric(
                        horizontal: _isSearchExpanded ? 12 : 0,
                      ),
                      decoration: BoxDecoration(
                        color: _isSearchExpanded
                            ? Colors.black.withValues(alpha: 0.54)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _isSearchExpanded
                              ? (hasSearchFocus
                                  ? const Color(0xFF910029)
                                  : Colors.white.withValues(alpha: 0.24))
                              : Colors.transparent,
                          width: hasSearchFocus && _isSearchExpanded ? 1.4 : 1.0,
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (ctx, box) {
                          if (!_isSearchExpanded || box.maxWidth < 96) {
                            return InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: _expandSearch,
                              child: const Center(
                                child: Icon(
                                  Icons.search_rounded,
                                  color: Colors.white,
                                  size: 23,
                                ),
                              ),
                            );
                          }
                          return Row(
                            children: [
                              Icon(
                                Icons.search_rounded,
                                color: hasSearchFocus
                                    ? const Color(0xFF910029)
                                    : Colors.white.withValues(alpha: 0.85),
                                size: 19,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _searchController,
                                  focusNode: _searchFocusNode,
                                  cursorColor: const Color(0xFF910029),
                                  style: GoogleFonts.lato(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                  ),
                                  textInputAction: TextInputAction.search,
                                  onChanged: _onSearchTextChanged,
                                  onSubmitted: _submitSearchQuery,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: EdgeInsets.zero,
                                    hintText: AppLocalizations.t('search_hint'),
                                    hintStyle: GoogleFonts.lato(
                                      color:
                                          Colors.white.withValues(alpha: 0.58),
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: _collapseSearch,
                                child: const Padding(
                                  padding: EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.close_rounded,
                                    color: Color(0xFFB5B5BE),
                                    size: 17,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // Сақталғандар иконкасы (Іздеу мен Қоңырау дәл ортасында)
              _NavbarBookmarkButton(
                isActive: widget.activeSection == ArigatoNavSection.saved &&
                    !_isCategoriesOpen,
                onTap: () => _navigateTab(1),
              ),

              const SizedBox(width: 8),

              // Қоңырау иконкасы (#910029 badge + 380px Popover)
              ValueListenableBuilder<List<AnimeModel>>(
                valueListenable: savedAnimeNotifier,
                builder: (context, saved, _) {
                  final ongoingSaved = saved.where((a) {
                    final s = (a.status ?? '').toUpperCase();
                    return s == 'RELEASING' || s.contains('ONGOING');
                  }).toList();
                  final int totalNotifs =
                      ongoingSaved.length + _adminNotifications.length;

                  return OverlayPortal(
                    controller: _notifOverlayController,
                    overlayChildBuilder: (overlayCtx) {
                      return CompositedTransformFollower(
                        link: _notifLayerLink,
                        showWhenUnlinked: false,
                        targetAnchor: Alignment.bottomRight,
                        followerAnchor: Alignment.topRight,
                        offset: const Offset(0, 8),
                        child: Align(
                          alignment: Alignment.topRight,
                          child: TapRegion(
                            groupId: _notifTapRegionGroupId,
                            onTapOutside: (_) => _closeNotificationsPopover(),
                            child: Material(
                              color: Colors.transparent,
                              child: _buildNotificationsPopover(ongoingSaved),
                            ),
                          ),
                        ),
                      );
                    },
                    child: TapRegion(
                      groupId: _notifTapRegionGroupId,
                      child: CompositedTransformTarget(
                        link: _notifLayerLink,
                        child: Tooltip(
                          message: AppLocalizations.t('nav_notifications'),
                          child: PremiumBounceButton(
                            onTap: _toggleNotificationsPopover,
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Badge(
                                isLabelVisible: totalNotifs > 0,
                                label: totalNotifs > 0
                                    ? Text(
                                        '$totalNotifs',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      )
                                    : null,
                                backgroundColor: const Color(0xFF910029),
                                child: Icon(
                                  _isNotifOpen
                                      ? Icons.notifications_rounded
                                      : Icons.notifications_none_rounded,
                                  color: _isNotifOpen
                                      ? const Color(0xFF910029)
                                      : Colors.white,
                                  size: 23,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(width: 12),

              // Дөңгелек Профиль аватары (#910029 жиек)
              ValueListenableBuilder<AuthUser?>(
                valueListenable: authService.currentUser,
                builder: (context, user, _) {
                  return ValueListenableBuilder<String>(
                    valueListenable: authService.avatarUrlNotifier,
                    builder: (context, notifierAvatar, _) {
                      final bool isProfileActive =
                          widget.activeSection == ArigatoNavSection.profile;
                      final String userName = (user?.username ?? 'A').trim();
                      final String initial =
                          userName.isNotEmpty ? userName[0].toUpperCase() : 'A';
                      final String userAvatar = (user?.avatarUrl ?? '').trim();
                      final String avatarUrl = userAvatar.isNotEmpty
                          ? userAvatar
                          : notifierAvatar.trim();
                      final bool hasAvatar = avatarUrl.startsWith('http');

                      return Tooltip(
                        message: AppLocalizations.t('nav_profile_menu'),
                        child: PremiumBounceButton(
                          enableHaptic: false,
                          onTap: () {
                            _closeCategories();
                            _closeNotificationsPopover();
                            _closeSearchDropdown(unfocus: true);
                            ProfileDrawerOverlay.show(
                              context,
                              onSelectTab: widget.onSelectTab,
                              onOpenNotifications: _openFullNotificationsScreen,
                            );
                          },
                          child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF910029),
                              width: isProfileActive ? 2.2 : 1.6,
                            ),
                            boxShadow: isProfileActive
                                ? [
                                    BoxShadow(
                                      color: const Color(0xFF910029)
                                          .withValues(alpha: 0.55),
                                      blurRadius: 12,
                                    ),
                                  ]
                                : null,
                          ),
                          child: CircleAvatar(
                            radius: 17,
                            backgroundColor: const Color(0xFF1A1A20),
                            backgroundImage: hasAvatar
                                ? NetworkImage(
                                    ApiService.webSafeImageUrl(avatarUrl),
                                  )
                                : null,
                            child: !hasAvatar
                                ? Text(
                                    initial,
                                    style: GoogleFonts.montserrat(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                        ),
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );

    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return SizedBox(
      height: totalBarHeight,
      width: double.infinity,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 1. Ықшам, жеңіл фон: Hero үстінде тар жеңіл градиент,
          //    скролл кезінде төменге қара перде түсірмейтін таза сәл мөлдір фон + нәзік сызық.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                decoration: effectiveFrosted
                    ? BoxDecoration(
                        color: isDark
                            ? const Color(0xEB07070A)
                            : const Color(0xF2FFFFFF),
                        border: Border(
                          bottom: BorderSide(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : colors.border,
                            width: 1,
                          ),
                        ),
                      )
                    : BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0.0, 0.55, 1.0],
                          colors: isDark
                              ? [
                                  Colors.black.withValues(alpha: 0.46),
                                  Colors.black.withValues(alpha: 0.16),
                                  Colors.transparent,
                                ]
                              : [
                                  Colors.black.withValues(alpha: 0.28),
                                  Colors.black.withValues(alpha: 0.08),
                                  Colors.transparent,
                                ],
                        ),
                      ),
              ),
            ),
          ),
          navbarContent,
        ],
      ),
    );
  }

  Widget _buildNavLink({
    required String label,
    required bool isActive,
    required VoidCallback onTap,
    Widget? trailingIcon,
    bool showUnderline = true,
  }) {
    return PremiumBounceButton(
      onTap: onTap,
      child: Container(
        height: ArigatoWebTopNavbar.barHeight,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.montserrat(
                    color: isActive
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.74),
                    fontSize: 14,
                    fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: -0.1,
                  ),
                ),
                if (trailingIcon != null) ...[
                  const SizedBox(width: 2),
                  trailingIcon,
                ],
              ],
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              height: 3,
              width: (isActive && showUnderline) ? 34 : 0,
              decoration: BoxDecoration(
                color: const Color(0xFF910029),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotificationsPopover(List<AnimeModel> ongoingSaved) {
    final bool isEmpty = ongoingSaved.isEmpty && _adminNotifications.isEmpty;

    return Container(
      width: 380,
      constraints: const BoxConstraints(maxHeight: 460),
      decoration: BoxDecoration(
        color: const Color(0xFF000000),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.82),
            blurRadius: 32,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Тақырып жолы
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
            child: Row(
              children: [
                Text(
                  AppLocalizations.t('nav_notifications'),
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: _closeNotificationsPopover,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Color(0xFFA0A0A0),
                    size: 19,
                  ),
                  splashRadius: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          if (isEmpty)
            MascotEmptyState(
              assetPath: 'assets/images/empty_notifications.webp',
              fallbackIcon: Icons.notifications_none_rounded,
              title: AppLocalizations.t('notifications_empty_title'),
              subtitle: AppLocalizations.t('notifications_empty_subtitle'),
              compactPopover: true,
            )
          else ...[
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                children: [
                  for (final n in _adminNotifications)
                    ListTile(
                      dense: true,
                      leading: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: const Color(0xFF910029).withValues(alpha: 0.18),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.campaign_rounded,
                          color: Color(0xFF910029),
                          size: 18,
                        ),
                      ),
                      title: Text(
                        (n['title'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        (n['message'] ?? '').toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.lato(
                          color: const Color(0xFFA0A0A0),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  for (final anime in ongoingSaved)
                    InkWell(
                      onTap: () {
                        _closeNotificationsPopover();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AnimeDetailScreen(
                              anime: anime,
                              id: anime.id,
                              title: anime.displayTitle(),
                              posterUrl: anime.posterUrl,
                              rating: anime.rating,
                            ),
                          ),
                        );
                      },
                      hoverColor:
                          const Color(0xFF910029).withValues(alpha: 0.14),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 40,
                              height: 54,
                              child: anime.posterUrl.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: anime.posterUrl,
                                      fit: BoxFit.cover,
                                      memCacheWidth: 120,
                                      errorWidget: (_, __, ___) => Container(
                                        color: const Color(0xFF141418),
                                      ),
                                    )
                                  : Container(color: const Color(0xFF141418)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    anime.displayTitle(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.montserrat(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    AppLocalizations.t(
                                      'notifications_desc_new_ep',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.lato(
                                      color: const Color(0xFFA0A0A0),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF910029),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            InkWell(
              onTap: _openFullNotificationsScreen,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E0E12),
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  AppLocalizations.t('header_view_all_notifications'),
                  style: GoogleFonts.lato(
                    color: const Color(0xFF910029),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchDropdownBody() {
    if (_isSearchLoading) {
      return const NotificationListSkeleton(
        compact: true,
        itemCount: 3,
      );
    }

    if (_searchSuggestions.isEmpty) {
      return MascotEmptyState(
        assetPath: 'assets/images/empty_search.webp',
        fallbackIcon: Icons.search_off_rounded,
        title: AppLocalizations.t('search_empty_title'),
        subtitle: AppLocalizations.t('search_empty_query_hint'),
        compactPopover: true,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 6),
            itemCount: _searchSuggestions.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              color: Colors.white.withValues(alpha: 0.06),
            ),
            itemBuilder: (context, index) {
              final item = _searchSuggestions[index];
              final String ruTitle = (item.titleRu ?? '').trim();
              final String subtitle = ruTitle.isNotEmpty &&
                      ruTitle.toLowerCase() !=
                          item.displayTitle().toLowerCase()
                  ? ruTitle
                  : item.genres.take(2).join(' • ');

              return Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _openAnimeFromSearch(item),
                  hoverColor: const Color(0xFF910029).withValues(alpha: 0.16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 40,
                          height: 56,
                          child: item.posterUrl.isNotEmpty
                              ? CachedNetworkImage(
                                  imageUrl: item.posterUrl,
                                  fit: BoxFit.cover,
                                  memCacheWidth: 120,
                                  errorWidget: (_, __, ___) => Container(
                                    color: const Color(0xFF1A1A20),
                                  ),
                                )
                              : Container(color: const Color(0xFF1A1A20)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.displayTitle(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.montserrat(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (subtitle.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.lato(
                                    color: const Color(0xFF9A9AA4),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  if (item.year.isNotEmpty) ...[
                                    Text(
                                      item.year,
                                      style: GoogleFonts.lato(
                                        color: const Color(0xFFB5B5BE),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  if (item.rating > 0) ...[
                                    const Icon(
                                      Icons.star_rounded,
                                      color: Color(0xFFF5C518),
                                      size: 13,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      item.rating.toStringAsFixed(1),
                                      style: GoogleFonts.lato(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        InkWell(
          onTap: () => _submitSearchQuery(_searchController.text.trim()),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF16161C),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.08),
                ),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              AppLocalizations.t('header_view_all_results'),
              style: GoogleFonts.lato(
                color: const Color(0xFF910029),
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NavbarBookmarkButton extends StatefulWidget {
  const _NavbarBookmarkButton({
    required this.isActive,
    required this.onTap,
  });

  final bool isActive;
  final VoidCallback onTap;

  @override
  State<_NavbarBookmarkButton> createState() => _NavbarBookmarkButtonState();
}

class _NavbarBookmarkButtonState extends State<_NavbarBookmarkButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final bool active = widget.isActive;
    return Tooltip(
      message: AppLocalizations.t('nav_saved'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: PremiumBounceButton(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: _isHovered
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.transparent,
              shape: BoxShape.circle,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  active
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: active ? const Color(0xFF910029) : Colors.white,
                  size: 23,
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.only(top: 2),
                  height: 2.5,
                  width: active ? 16 : (_isHovered ? 10 : 0),
                  decoration: BoxDecoration(
                    color: const Color(0xFF910029),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Мобильді экрандарға арналған SliverAppBar (өзгеріссіз сақталған)
class ArigatoHeader extends StatelessWidget {
  final String title;
  final List<Widget>? actions;

  const ArigatoHeader({
    super.key,
    required this.title,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return SliverAppBar(
      automaticallyImplyLeading: false,
      leading: Navigator.canPop(context)
          ? Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Tooltip(
                message: AppLocalizations.t('back'),
                child: PremiumBounceButton(
                  onTap: () => Navigator.of(context).pop(),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Center(
                      child: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: theme.colorScheme.onSurface,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
      floating: false,
      snap: false,
      pinned: true,
      backgroundColor: theme.scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 60.0,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(
          height: 1,
          color: colors.border,
        ),
      ),
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: const Text(
              'あ',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.heading(
                color: theme.colorScheme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      actions: actions,
    );
  }
}
