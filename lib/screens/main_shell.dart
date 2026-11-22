import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../services/auth_service.dart';
import '../widgets/premium_bounce_button.dart';
import 'anime_player_screen.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import 'saved_screen.dart';
import 'search_screen.dart';

/// Негізгі қабық (Main Shell):
/// - Сотка (width < 768): 4 бөлімді жүзбелі капсула (BottomNavigationBar)
/// - Планшет (768 <= width < 1100): Сол жақтағы жинақы NavigationRail (0: Басты бет, 1: Сақталғандар, 2: Іздеу, 3: Профиль)
/// - Ноутбук / ПК (width >= 1100): Толыққанды сайттың Жоғарғы Навигация Панелі (Top Sticky Navbar, 68px, blur қара фон)
class MainShell extends StatefulWidget {
  const MainShell({super.key, this.initialTopAnimeFuture});

  final Future<List<AnimeModel>>? initialTopAnimeFuture;

  /// Global notifier for the currently active shell tab.
  static final ValueNotifier<int> activeTabNotifier = ValueNotifier<int>(0);

  /// Global notifier to trigger a search query directly from the Desktop Top Navbar.
  static final ValueNotifier<String?> desktopSearchQueryNotifier =
      ValueNotifier<String?>(null);

  /// Seamlessly switches tabs without pushing new routes.
  static void switchToTab(int index) {
    activeTabNotifier.value = index;
  }

  /// Switches to the Search tab and submits a query.
  static void openSearchWithQuery(String query) {
    desktopSearchQueryNotifier.value = query;
    activeTabNotifier.value = 2;
  }

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;
  final GlobalKey _tabsStackKey = GlobalKey();
  final TextEditingController _topSearchController = TextEditingController();
  final FocusNode _topSearchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _currentIndex = MainShell.activeTabNotifier.value;
    MainShell.activeTabNotifier.addListener(_onActiveTabChanged);
    ApiService.bannedMessageNotifier.addListener(_onUserBanned);
    _topSearchFocusNode.addListener(_onTopSearchFocusChanged);
  }

  @override
  void dispose() {
    MainShell.activeTabNotifier.removeListener(_onActiveTabChanged);
    ApiService.bannedMessageNotifier.removeListener(_onUserBanned);
    _topSearchFocusNode.removeListener(_onTopSearchFocusChanged);
    _topSearchController.dispose();
    _topSearchFocusNode.dispose();
    super.dispose();
  }

  void _onTopSearchFocusChanged() {
    if (mounted) setState(() {});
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
      setState(
        () => _currentIndex = MainShell.activeTabNotifier.value.clamp(0, 3),
      );
    }
  }

  static const List<({IconData icon, String labelKey})> _navTabs = [
    (icon: Icons.home_rounded, labelKey: 'nav_home'),
    (icon: Icons.bookmark_rounded, labelKey: 'nav_saved'),
    (icon: Icons.search_rounded, labelKey: 'nav_search'),
    (icon: Icons.person_rounded, labelKey: 'nav_profile'),
  ];

  void _selectTab(int index) {
    final clamped = index.clamp(0, 3);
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
            final double screenWidth = MediaQuery.sizeOf(context).width;
            final bool isMobile = screenWidth < Responsive.mobileBreakpoint;
            final bool isTablet =
                screenWidth >= Responsive.mobileBreakpoint &&
                screenWidth < Responsive.desktopBreakpoint;
            final bool isDesktop =
                screenWidth >= Responsive.desktopBreakpoint;

            final bool isKeyboardVisible =
                MediaQuery.viewInsetsOf(context).bottom > 0;
            final bool showRail =
                isTablet && !isKeyboardVisible && !isPlayerActive;
            final bool showDesktopTopNav = isDesktop && !isPlayerActive;

            final Widget tabsContent = KeyedSubtree(
              key: _tabsStackKey,
              child: IndexedStack(
                index: _currentIndex,
                children: [
                  // 0: Басты бет (HomeScreen)
                  HomeScreen(
                    initialTopAnimeFuture: widget.initialTopAnimeFuture,
                    onProfileTap: () => _selectTab(3),
                    onNotificationsTap: _openNotifications,
                    onDownloadsTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DownloadsScreen(),
                        ),
                      );
                    },
                  ),

                  // 1: Сақталғандар (SavedScreen)
                  const SavedScreen(),

                  // 2: Іздеу (SearchScreen)
                  const SearchScreen(),

                  // 3: Жеке профиль (ProfileScreen)
                  const ProfileScreen(),
                ],
              ),
            );

            return Scaffold(
              backgroundColor: theme.scaffoldBackgroundColor,
              extendBody: isMobile,
              body: Column(
                children: [
                  if (showDesktopTopNav)
                    _buildDesktopTopNavbar(context, colors),
                  Expanded(
                    child: Row(
                      children: [
                        if (showRail) _buildNavigationRail(context, colors),
                        Expanded(child: tabsContent),
                      ],
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: isMobile
                  ? _buildCapsuleBottomNav(context, colors, isDark)
                  : null,
            );
          },
        );
      },
    );
  }

  /// Ноутбук / ПК (width >= 1100): Жоғарғы Навигация Панелі (Top Sticky Navbar, биіктігі 68px, blur қара фон)
  Widget _buildDesktopTopNavbar(BuildContext context, AppPalette colors) {
    final bool hasSearchFocus = _topSearchFocusNode.hasFocus;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          height: 68,
          width: double.infinity,
          decoration: BoxDecoration(
            color: const Color(0xFF000000).withValues(alpha: 0.88),
            border: Border(
              bottom: BorderSide(
                color: Colors.white.withValues(alpha: 0.08),
                width: 1,
              ),
            ),
          ),
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: Responsive.contentMaxWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Row(
                children: [
                  // 1. Сол жақта: Arigato логотипі
                  PremiumBounceButton(
                    onTap: () => _selectTab(0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFF910029),
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF910029)
                                    .withValues(alpha: 0.45),
                                blurRadius: 12,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'あ',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Arigato',
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 36),

                  // 2. Көлденең сілтемелер: Басты бет (0), Каталог / Іздеу (2), Сақталғандар (1)
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildDesktopNavLink(
                            label: context.tr('nav_home'),
                            tabIndex: 0,
                            icon: Icons.home_rounded,
                          ),
                          const SizedBox(width: 8),
                          _buildDesktopNavLink(
                            label:
                                'Каталог / ${context.tr('nav_search')}',
                            tabIndex: 2,
                            icon: Icons.explore_rounded,
                          ),
                          const SizedBox(width: 8),
                          _buildDesktopNavLink(
                            label: context.tr('nav_saved'),
                            tabIndex: 1,
                            icon: Icons.bookmark_rounded,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(width: 16),

                  // 3. Оң жақта: Ықшам іздеу өрісі + Қоңырау иконкасы (#910029 badge) + Профиль аватары
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141418),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: hasSearchFocus
                              ? const Color(0xFF910029)
                              : Colors.white.withValues(alpha: 0.12),
                          width: hasSearchFocus ? 1.4 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.search_rounded,
                            color: hasSearchFocus
                                ? const Color(0xFF910029)
                                : const Color(0xFF8E8E93),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _topSearchController,
                              focusNode: _topSearchFocusNode,
                              cursorColor: const Color(0xFF910029),
                              style: GoogleFonts.lato(
                                color: Colors.white,
                                fontSize: 13.5,
                              ),
                              textInputAction: TextInputAction.search,
                              onChanged: (val) {
                                MainShell.openSearchWithQuery(val);
                              },
                              onSubmitted: (val) {
                                MainShell.openSearchWithQuery(val);
                              },
                              decoration: InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: EdgeInsets.zero,
                                hintText: AppLocalizations.t('search_hint'),
                                hintStyle: GoogleFonts.lato(
                                  color: const Color(0xFF8E8E93),
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                          if (_topSearchController.text.isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                _topSearchController.clear();
                                MainShell.openSearchWithQuery('');
                                setState(() {});
                              },
                              child: const Icon(
                                Icons.close_rounded,
                                color: Color(0xFF8E8E93),
                                size: 16,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(width: 14),

                  // Қоңырау иконкасы (#910029 badge-бен)
                  ValueListenableBuilder<List<AnimeModel>>(
                    valueListenable: savedAnimeNotifier,
                    builder: (context, saved, _) {
                      final int ongoingCount = saved.where((a) {
                        final s = (a.status ?? '').toUpperCase();
                        return s == 'RELEASING' || s.contains('ONGOING');
                      }).length;

                      return PremiumBounceButton(
                        onTap: _openNotifications,
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: const Color(0xFF141418),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.10),
                              width: 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Badge(
                            isLabelVisible: true,
                            smallSize: ongoingCount > 0 ? null : 8,
                            label: ongoingCount > 0
                                ? Text(
                                    '$ongoingCount',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  )
                                : null,
                            backgroundColor: const Color(0xFF910029),
                            child: const Icon(
                              Icons.notifications_none_rounded,
                              color: Colors.white,
                              size: 21,
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  const SizedBox(width: 12),

                  // Профиль аватары
                  ValueListenableBuilder<AuthUser?>(
                    valueListenable: authService.currentUser,
                    builder: (context, user, _) {
                      final bool isProfileActive = _currentIndex == 3;
                      final bool isLoggedIn = user != null && user.isLoggedIn;
                      final String userName = user?.username ?? 'A';
                      final String initial = userName.trim().isNotEmpty
                          ? userName.trim()[0].toUpperCase()
                          : 'A';

                      return PremiumBounceButton(
                        onTap: () => _selectTab(3),
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: isProfileActive
                                ? const Color(0xFF910029).withValues(alpha: 0.24)
                                : const Color(0xFF141418),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isProfileActive
                                  ? const Color(0xFF910029)
                                  : Colors.white.withValues(alpha: 0.14),
                              width: isProfileActive ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF910029),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  initial,
                                  style: GoogleFonts.montserrat(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 96),
                                child: Text(
                                  isLoggedIn
                                      ? userName
                                      : context.tr('nav_profile'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.lato(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopNavLink({
    required String label,
    required int tabIndex,
    required IconData icon,
  }) {
    final bool isActive = _currentIndex == tabIndex;
    return PremiumBounceButton(
      onTap: () => _selectTab(tabIndex),
      child: Container(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(height: 3),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: isActive
                      ? const Color(0xFF910029)
                      : const Color(0xFFB0B0B8),
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.montserrat(
                    color: isActive ? Colors.white : const Color(0xFFB0B0B8),
                    fontSize: 13.5,
                    fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              height: 3,
              width: isActive ? 36 : 0,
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

  /// Планшет (768 <= width < 1100) үшін сол жақтағы жинақы NavigationRail
  Widget _buildNavigationRail(BuildContext context, AppPalette colors) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          right: BorderSide(color: colors.border, width: 1),
        ),
      ),
      child: SafeArea(
        right: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    backgroundColor: Colors.transparent,
                    selectedIndex: _currentIndex.clamp(0, _navTabs.length - 1),
                    onDestinationSelected: _selectTab,
                    labelType: NavigationRailLabelType.all,
                    groupAlignment: 0.0,
                    minWidth: 76,
                    useIndicator: true,
                    indicatorColor: AppColors.accent,
                    selectedLabelTextStyle: GoogleFonts.lato(
                      color: theme.colorScheme.onSurface,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                    unselectedLabelTextStyle: GoogleFonts.lato(
                      color: colors.secondaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                    destinations: List.generate(_navTabs.length, (index) {
                      final item = _navTabs[index];
                      final String label = context.tr(item.labelKey);
                      return NavigationRailDestination(
                        icon: Icon(
                          item.icon,
                          size: 22,
                          color: colors.secondaryText,
                        ),
                        selectedIcon: Icon(
                          item.icon,
                          size: 22,
                          color: Colors.white,
                        ),
                        label: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Сотка (width < 768): 4 бөлімді жүзбелі капсула BottomNavigationBar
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
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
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
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: List.generate(_navTabs.length, (index) {
            return _buildCapsuleTabItem(index, colors);
          }),
        ),
      ),
    );
  }

  /// Жеке капсулалық таб элементі (nav_B_pill)
  Widget _buildCapsuleTabItem(int index, AppPalette colors) {
    final bool isSelected = _currentIndex == index;
    final item = _navTabs[index];
    final String label = context.tr(item.labelKey);

    return Semantics(
      button: true,
      label: label,
      selected: isSelected,
      child: Tooltip(
        message: label,
        child: PremiumBounceButton(
          onTap: () => _selectTab(index),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(
              horizontal: isSelected ? 16 : 12,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: isSelected ? AppColors.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(
                  item.icon,
                  size: 22,
                  color: isSelected ? Colors.white : colors.secondaryText,
                ),
                ClipRect(
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    child: isSelected
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.lato(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : const SizedBox.shrink(),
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
