import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../models/anime_model.dart';
import '../services/auth_service.dart';
import '../utils/platform_layout.dart';
import '../utils/web_url_sync.dart';
import '../widgets/arigato_header.dart';
import '../widgets/floating_ai_chat.dart';
import '../widgets/micro_feedback.dart';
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
  final ValueNotifier<bool> _isHomeScrolledNotifier =
      ValueNotifier<bool>(false);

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
    ArigatoTopNotice.show(
      context,
      message: msg,
      isError: true,
      duration: const Duration(seconds: 4),
    );
  }

  static String _urlForTab(int index) {
    switch (index) {
      case 1:
        return '/saved';
      case 2:
        return '/catalog';
      case 3:
        return '/profile';
      case 4:
        return '/new';
      case 0:
      default:
        return '/';
    }
  }

  void _onActiveTabChanged() {
    if (mounted && _currentIndex != MainShell.activeTabNotifier.value) {
      final int next = MainShell.activeTabNotifier.value.clamp(0, 4);
      setState(() {
        _previousIndex = _currentIndex;
        _currentIndex = next;
      });
      syncBrowserUrl(_urlForTab(next));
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
              body: Stack(
                children: [
                  Positioned.fill(
                    child: showDesktopTopNav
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
                                      activeSection:
                                          _sectionForTab(_currentIndex),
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
                  ),
                  const Positioned.fill(
                    child: FloatingAiChatOverlay(),
                  ),
                ],
              ),
              bottomNavigationBar: isMobile
                  ? _buildDockedBottomNav(context, colors, isDark)
                  : null,
            );
          },
        );
      },
    );
  }

  /// Телефон (`shortestSide < 600`): шетінен шетіне нық отыратын минималистік
  /// кинотеатрлық төменгі навигация панелі (сырғымалы #910029 жоғарғы сызықпен, вибрациясыз).
  Widget _buildDockedBottomNav(
    BuildContext context,
    AppPalette colors,
    bool isDark,
  ) {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final int activeIdx = _currentIndex.clamp(0, _navTabs.length - 1);
    final Color barBg =
        isDark ? const Color(0xF008080C) : const Color(0xF5FFFFFF);
    final Color topBorderColor =
        isDark ? Colors.white.withValues(alpha: 0.08) : colors.border;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: reduceMotion ? 1.0 : 0.0, end: 1.0),
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: barBg,
          border: Border(
            top: BorderSide(color: topBorderColor, width: 1.0),
          ),
        ),
        child: SafeArea(
          top: false,
          bottom: true,
          child: SizedBox(
            height: 60,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final double tabWidth = constraints.maxWidth / _navTabs.length;
                final double indicatorWidth = (tabWidth * 0.44).clamp(28.0, 56.0);
                final double indicatorLeft =
                    (activeIdx * tabWidth) + ((tabWidth - indicatorWidth) / 2);

                return Stack(
                  children: [
                    // Жоғарғы жиекте бірқалыпты сырғып өтетін #910029 шие-қызыл индикатор сызығы
                    AnimatedPositioned(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      top: 0,
                      left: indicatorLeft,
                      width: indicatorWidth,
                      height: 2.5,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xFF910029),
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(2),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF910029)
                                  .withValues(alpha: 0.5),
                              blurRadius: 6,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // 4 тең енді бөлім: Басты, Сақталған, Іздеу, Профиль
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: List.generate(_navTabs.length, (index) {
                        final bool isSelected = _currentIndex == index;
                        return Expanded(
                          child: _DockedNavTabItem(
                            icon: _navTabs[index].icon,
                            label: context.tr(_navTabs[index].labelKey),
                            isSelected: isSelected,
                            isDark: isDark,
                            inactiveColor: colors.secondaryText,
                            onTap: () => _selectTab(index),
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Төменгі минималистік навигация панелінің жеке таб элементі (вибрациясыз):
/// - Басқанда `scale: 0.93` жұмсақ серпіліс + нәзік жарықтық реакциясы
/// - Белсенді иконка мен атау жұмсақ түс ауысуымен ерекшеленеді
/// - Барлық 4 бөлімде иконка + ықшам жазу әрқашан анық көрінеді
class _DockedNavTabItem extends StatefulWidget {
  const _DockedNavTabItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.isDark,
    required this.inactiveColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isSelected;
  final bool isDark;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  State<_DockedNavTabItem> createState() => _DockedNavTabItemState();
}

class _DockedNavTabItemState extends State<_DockedNavTabItem> {
  bool _isPressed = false;

  void _setPressed(bool value) {
    if (_isPressed != value && mounted) {
      setState(() => _isPressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isSelected = widget.isSelected;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final Color activeColor =
        widget.isDark ? Colors.white : const Color(0xFF910029);
    final Color effectiveColor = isSelected ? activeColor : widget.inactiveColor;

    return Semantics(
      button: true,
      label: widget.label,
      selected: isSelected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) {
          _setPressed(false);
          widget.onTap();
        },
        onTapCancel: () => _setPressed(false),
        child: AnimatedOpacity(
          opacity: _isPressed ? 0.72 : 1.0,
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          child: AnimatedScale(
            scale: (_isPressed && !reduceMotion) ? 0.93 : 1.0,
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedScale(
                  scale: (isSelected && !reduceMotion) ? 1.08 : 1.0,
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    widget.icon,
                    size: 22,
                    color: effectiveColor,
                  ),
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: AnimatedDefaultTextStyle(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    style: GoogleFonts.montserrat(
                      color: effectiveColor,
                      fontSize: 10.5,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                      letterSpacing: 0.1,
                      height: 1.1,
                    ),
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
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
