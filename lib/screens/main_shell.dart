import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../models/anime_model.dart';
import '../services/auth_service.dart';
import '../utils/platform_layout.dart';
import '../widgets/arigato_header.dart';
import '../widgets/category_overlay.dart';
import 'anime_player_screen.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'new_releases_screen.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import 'saved_screen.dart';
import 'search_screen.dart';

/// Негізгі қабық (Main Shell):
/// - Телефон (`shortestSide < 600`): 4 бөлімді жүзбелі капсула (BottomNavigationBar)
/// - Планшет / Ноутбук / ПК / 4K (`shortestSide >= 600`): Бірыңғай 70px мөлдір жоғарғы панель (`ArigatoWebTopNavbar`)
class MainShell extends StatefulWidget {
  const MainShell({super.key, this.initialTopAnimeFuture});

  final Future<List<AnimeModel>>? initialTopAnimeFuture;

  /// Global notifier for the currently active shell tab.
  static final ValueNotifier<int> activeTabNotifier = ValueNotifier<int>(0);

  /// Global notifier to trigger a search query directly from the Top Navbar.
  static final ValueNotifier<String?> desktopSearchQueryNotifier =
      ValueNotifier<String?>(null);

  /// Global notifier for Mega-Menu quick filter presets on the Popular tab.
  static final ValueNotifier<CategoryQuickFilter?> popularPresetNotifier =
      ValueNotifier<CategoryQuickFilter?>(null);

  /// Seamlessly switches tabs without pushing new routes.
  static void switchToTab(int index) {
    activeTabNotifier.value = index;
  }

  /// Switches to the Popular tab and submits a search query.
  static void openSearchWithQuery(String query) {
    popularPresetNotifier.value = null;
    desktopSearchQueryNotifier.value = query;
    activeTabNotifier.value = 2;
  }

  /// Switches to the Popular tab with a specific Mega-Menu quick filter preset.
  static void openPopularWithPreset(CategoryQuickFilter preset) {
    desktopSearchQueryNotifier.value = '';
    popularPresetNotifier.value = preset;
    activeTabNotifier.value = 2;
  }

  /// Clears any active Mega-Menu preset when tapping "Популярный" directly.
  static void clearPopularPreset() {
    popularPresetNotifier.value = null;
  }

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;
  int _previousIndex = 0;
  final GlobalKey _tabsStackKey = GlobalKey();
  final ValueNotifier<bool> _isHomeScrolledNotifier = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    _currentIndex = MainShell.activeTabNotifier.value;
    _previousIndex = _currentIndex;
    MainShell.activeTabNotifier.addListener(_onActiveTabChanged);
    ApiService.bannedMessageNotifier.addListener(_onUserBanned);
  }

  @override
  void dispose() {
    MainShell.activeTabNotifier.removeListener(_onActiveTabChanged);
    ApiService.bannedMessageNotifier.removeListener(_onUserBanned);
    _isHomeScrolledNotifier.dispose();
    super.dispose();
  }

  void _onUserBanned() {
    final msg = ApiService.bannedMessageNotifier.value;
    if (msg == null || msg.isEmpty || !mounted) return;
    ApiService.bannedMessageNotifier.value = null;
    authService.logout();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            msg,
            style: GoogleFonts.lato(color: Colors.white),
          ),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
        ),
      );
  }

  void _onActiveTabChanged() {
    if (mounted && _currentIndex != MainShell.activeTabNotifier.value) {
      final int next = MainShell.activeTabNotifier.value.clamp(0, 4);
      setState(() {
        _previousIndex = _currentIndex;
        _currentIndex = next;
      });
    }
  }

  static const List<({IconData icon, String labelKey})> _navTabs = [
    (icon: Icons.home_rounded, labelKey: 'nav_home_short'),
    (icon: Icons.bookmark_rounded, labelKey: 'nav_saved'),
    (icon: Icons.search_rounded, labelKey: 'nav_search'),
    (icon: Icons.person_rounded, labelKey: 'nav_profile'),
  ];

  void _selectTab(int index) {
    final clamped = index.clamp(0, 4);
    if (_currentIndex != clamped) {
      MainShell.activeTabNotifier.value = clamped;
    }
  }

  void _openNotifications() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const NotificationsScreen(),
      ),
    );
  }

  ArigatoNavSection _sectionForTab(int idx) {
    switch (idx) {
      case 0:
        return ArigatoNavSection.home;
      case 1:
        return ArigatoNavSection.saved;
      case 2:
        return ArigatoNavSection.popular;
      case 3:
        return ArigatoNavSection.profile;
      case 4:
        return ArigatoNavSection.newReleases;
      default:
        return ArigatoNavSection.home;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return ListenableBuilder(
      listenable: localeNotifier,
      builder: (context, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: isPlayerRouteActiveNotifier,
          builder: (context, isPlayerActive, _) {
            // Телефон (shortestSide < 600): төменгі капсула; Планшет / ПК (shortestSide >= 600): 70px мөлдір жоғарғы панель
            final bool isMobile = PlatformLayout.isMobileLayout(context);
            final bool showDesktopTopNav = !isMobile && !isPlayerActive;

            Widget buildTabPage(int idx) {
              switch (idx) {
                case 0:
                  return HomeScreen(
                    key: const PageStorageKey<String>('shell_tab_home'),
                    initialTopAnimeFuture: widget.initialTopAnimeFuture,
                    onProfileTap: () => _selectTab(3),
                    onNotificationsTap: _openNotifications,
                    onScrolledChanged: (scrolled) {
                      if (_isHomeScrolledNotifier.value != scrolled) {
                        _isHomeScrolledNotifier.value = scrolled;
                      }
                    },
                    onDownloadsTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DownloadsScreen(),
                        ),
                      );
                    },
                  );
                case 1:
                  return const SavedScreen(
                    key: PageStorageKey<String>('shell_tab_saved'),
                  );
                case 2:
                  return const SearchScreen(
                    key: PageStorageKey<String>('shell_tab_search'),
                  );
                case 3:
                  return const ProfileScreen(
                    key: PageStorageKey<String>('shell_tab_profile'),
                  );
                case 4:
                  return const NewReleasesScreen(
                    key: PageStorageKey<String>('shell_tab_new'),
                  );
                default:
                  return HomeScreen(
                    key: const PageStorageKey<String>('shell_tab_home'),
                    initialTopAnimeFuture: widget.initialTopAnimeFuture,
                    onProfileTap: () => _selectTab(3),
                    onNotificationsTap: _openNotifications,
                  );
              }
            }

            final int slideSign = _currentIndex >= _previousIndex ? 1 : -1;

            final Widget tabsContent = isMobile
                ? AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (currentChild, previousChildren) {
                      return Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          ...previousChildren,
                          if (currentChild != null) currentChild,
                        ],
                      );
                    },
                    transitionBuilder: (child, animation) {
                      final bool isIncoming =
                          child.key == ValueKey<int>(_currentIndex);
                      final double beginX =
                          isIncoming ? 0.04 * slideSign : -0.03 * slideSign;
                      final curved = CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      );
                      return FadeTransition(
                        opacity: curved,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: Offset(beginX, 0.0),
                            end: Offset.zero,
                          ).animate(curved),
                          child: child,
                        ),
                      );
                    },
                    child: KeyedSubtree(
                      key: ValueKey<int>(_currentIndex),
                      child: buildTabPage(_currentIndex),
                    ),
                  )
                : KeyedSubtree(
                    key: _tabsStackKey,
                    child: IndexedStack(
                      index: _currentIndex,
                      children: [
                        buildTabPage(0),
                        buildTabPage(1),
                        buildTabPage(2),
                        buildTabPage(3),
                        buildTabPage(4),
                      ],
                    ),
                  );

            return Scaffold(
              backgroundColor: theme.scaffoldBackgroundColor,
              extendBody: isMobile,
              body: showDesktopTopNav
                  ? Stack(
                      children: [
                        // Басты бет, Популярный және Сақталғандар беттері 70px мөлдір панельдің дәл астынан өтеді;
                        // Профиль бетіне жоғарыдан 70px бос орын беріледі.
                        Positioned.fill(
                          child: Padding(
                            padding: EdgeInsets.only(
                              top: _currentIndex == 3
                                  ? ArigatoWebTopNavbar.barHeight
                                  : 0,
                            ),
                            child: tabsContent,
                          ),
                        ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _isHomeScrolledNotifier,
                            builder: (context, isHomeScrolled, _) {
                              final bool isFrosted =
                                  _currentIndex != 0 || isHomeScrolled;
                              return ArigatoWebTopNavbar(
                                activeSection: _sectionForTab(_currentIndex),
                                isFrosted: isFrosted,
                                onSelectTab: _selectTab,
                                onNotificationsTap: _openNotifications,
                              );
                            },
                          ),
                        ),
                      ],
                    )
                  : tabsContent,
              bottomNavigationBar: isMobile
                  ? _buildCapsuleBottomNav(context, colors, isDark)
                  : null,
            );
          },
        );
      },
    );
  }

  /// Телефон (`shortestSide < 600`): 4 бөлімді жүзбелі капсула BottomNavigationBar
  Widget _buildCapsuleBottomNav(
    BuildContext context,
    AppPalette colors,
    bool isDark,
  ) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      bottom: true,
      child: Container(
        height: 64,
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 16),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: isDark ? AppColors.elevated : theme.cardColor,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(
            color: colors.border,
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: isDark ? const Color(0x66000000) : const Color(0x18000000),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: List.generate(_navTabs.length, (index) {
            final bool isSelected = _currentIndex == index;
            final tabWidget = _CapsuleNavTabItem(
              icon: _navTabs[index].icon,
              label: context.tr(_navTabs[index].labelKey),
              isSelected: isSelected,
              inactiveColor: colors.secondaryText,
              onTap: () => _selectTab(index),
            );
            if (isSelected) {
              return Flexible(
                fit: FlexFit.loose,
                child: tabWidget,
              );
            }
            return tabWidget;
          }),
        ),
      ),
    );
  }
}

/// Мобильді жүзбелі капсула панелінің микро-анимациялы таб элементі:
/// - Басқанда `scale: 0.92` жұмсақ серпіліс + `HapticFeedback.selectionClick()`
/// - Белсенді `#910029` капсула `280ms Curves.easeOutCubic` арқылы созылып-жиырылады
/// - Белсенді иконка `AnimatedScale` (`1.0 -> 1.12`) арқылы жеңіл үлкейеді
/// - Белсенді атау `AnimatedSize` (`260ms`) + `AnimatedOpacity` арқылы сырғып ашылады
class _CapsuleNavTabItem extends StatefulWidget {
  const _CapsuleNavTabItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.inactiveColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isSelected;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  State<_CapsuleNavTabItem> createState() => _CapsuleNavTabItemState();
}

class _CapsuleNavTabItemState extends State<_CapsuleNavTabItem> {
  bool _isPressed = false;

  void _setPressed(bool value) {
    if (_isPressed != value && mounted) {
      setState(() => _isPressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isSelected = widget.isSelected;

    return Semantics(
      button: true,
      label: widget.label,
      selected: isSelected,
      child: Tooltip(
        message: widget.label,
        child: Listener(
          onPointerDown: (_) {
            HapticFeedback.selectionClick();
            _setPressed(true);
          },
          onPointerUp: (_) => _setPressed(false),
          onPointerCancel: (_) => _setPressed(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedScale(
              scale: _isPressed ? 0.92 : 1.0,
              duration: const Duration(milliseconds: 110),
              curve: Curves.easeOutCubic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.symmetric(
                  horizontal: isSelected ? 14 : 9,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF910029)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    AnimatedScale(
                      scale: isSelected ? 1.12 : 1.0,
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        widget.icon,
                        size: 22,
                        color:
                            isSelected ? Colors.white : widget.inactiveColor,
                      ),
                    ),
                    Flexible(
                      fit: FlexFit.loose,
                      child: ClipRect(
                        child: AnimatedSize(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.centerLeft,
                          child: AnimatedOpacity(
                            opacity: isSelected ? 1.0 : 0.0,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: isSelected
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const SizedBox(width: 6),
                                      Flexible(
                                        fit: FlexFit.loose,
                                        child: Text(
                                          widget.label,
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.lato(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.15,
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
