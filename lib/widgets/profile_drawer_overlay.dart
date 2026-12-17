import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../models/anime_model.dart';
import '../screens/downloads_screen.dart';
import '../screens/main_shell.dart';
import '../screens/notifications_screen.dart';
import '../screens/saved_screen.dart';
import '../screens/subscription_screen.dart';
import '../screens/welcome_screen.dart';
import '../services/auth_service.dart';
import 'floating_ai_chat.dart';
import 'micro_feedback.dart';
import 'premium_bounce_button.dart';
import 'shimmer_skeleton.dart';
import 'ui_state_widgets.dart';

/// Үлкен экрандарға (`shortestSide >= 600`) арналған «Капля» / Liquid Glass
/// оң жақ Профиль панель-мәзірі (`width: 360px`).
/// Толық `ProfileScreen` бетіне ауыспай-ақ аккаунт, аватар, тізімдер және
/// барлық баптауларды (Тіл, Түнгі тақырып, Қосымша студиялар Kodik) осы жерден басқарады.
class ProfileDrawerOverlay {
  static const String _kodikPrefKey = 'arigato_extra_studios_kodik_v1';

  /// Қосымша студиялар (Kodik) күйі (`SharedPreferences`-те сақталады, әдепкіде `false`)
  static final ValueNotifier<bool> extraStudiosKodikNotifier =
      ValueNotifier<bool>(false);
  static bool _kodikLoaded = false;

  static Future<void> ensureKodikPrefLoaded() async {
    if (_kodikLoaded) return;
    _kodikLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getBool(_kodikPrefKey);
      if (stored != null) {
        extraStudiosKodikNotifier.value = stored;
      }
    } catch (_) {}
  }

  static Future<void> setExtraStudiosKodik(bool enabled) async {
    extraStudiosKodikNotifier.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kodikPrefKey, enabled);
    } catch (_) {}
  }

  static Future<void> show(
    BuildContext context, {
    ValueChanged<int>? onSelectTab,
    VoidCallback? onOpenNotifications,
  }) {
    unawaited(ensureKodikPrefLoaded());
    ArigatoAiOverlayController.pushBlockingOverlay();
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: AppLocalizations.t('nav_profile_menu'),
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (dialogCtx, animation, secondaryAnimation) {
        return Stack(
          children: [
            // 1. Сол жақ негізгі бетті бұлдыратпай (blur-сіз!), тек жеңіл 0.35 күңгірттеу
            Positioned.fill(
              child: FadeTransition(
                opacity: CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOutCubic,
                ),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(dialogCtx).pop(),
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.35),
                  ),
                ),
              ),
            ),

            // 2. Оң жақтан сырғып ашылатын 360px Liquid Glass панель
            Align(
              alignment: Alignment.centerRight,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(1.0, 0.0),
                  end: Offset.zero,
                ).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  ),
                ),
                child: _ProfileSideDrawerPanel(
                  rootContext: context,
                  onClose: () => Navigator.of(dialogCtx).pop(),
                  onSelectTab: onSelectTab,
                  onOpenNotifications: onOpenNotifications,
                ),
              ),
            ),
          ],
        );
      },
    ).whenComplete(ArigatoAiOverlayController.popBlockingOverlay);
  }
}

class _ProfileSideDrawerPanel extends StatefulWidget {
  const _ProfileSideDrawerPanel({
    required this.rootContext,
    required this.onClose,
    this.onSelectTab,
    this.onOpenNotifications,
  });

  final BuildContext rootContext;
  final VoidCallback onClose;
  final ValueChanged<int>? onSelectTab;
  final VoidCallback? onOpenNotifications;

  @override
  State<_ProfileSideDrawerPanel> createState() =>
      _ProfileSideDrawerPanelState();
}

class _ProfileSideDrawerPanelState extends State<_ProfileSideDrawerPanel> {
  static const List<({String code, String label})> _langs = [
    (code: 'kk', label: 'ҚАЗ'),
    (code: 'ru', label: 'РУС'),
    (code: 'en', label: 'ENG'),
  ];

  void _goToMainTab(int tabIndex) {
    widget.onClose();
    final cb = widget.onSelectTab;
    if (cb != null) {
      cb(tabIndex);
      return;
    }
    Navigator.of(widget.rootContext).popUntil((route) => route.isFirst);
    MainShell.switchToTab(tabIndex);
  }

  void _openSavedSubTab(int subTabIndex) {
    SavedScreen.openWideTab(subTabIndex);
    _goToMainTab(1);
  }

  void _openNotifications() {
    widget.onClose();
    final cb = widget.onOpenNotifications;
    if (cb != null) {
      cb();
      return;
    }
    Navigator.of(widget.rootContext).push(
      MaterialPageRoute(
        builder: (_) => const NotificationsScreen(),
      ),
    );
  }

  void _openDownloads() {
    widget.onClose();
    Navigator.of(widget.rootContext).push(
      MaterialPageRoute(
        builder: (_) => const DownloadsScreen(),
      ),
    );
  }

  void _openAuthWelcome() {
    widget.onClose();
    Navigator.of(widget.rootContext).push(
      MaterialPageRoute(
        builder: (_) => const WelcomeScreen(),
      ),
    );
  }

  Future<void> _openAvatarEditor() async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (dialogCtx) => _GlassAvatarPickerDialog(
        currentAvatarUrl: authService.avatarUrlNotifier.value,
        onSave: (url) async {
          await authService.updateAvatar(url);
          if (!mounted) return;
          AppSuccessSnackBar.show(
            context,
            message: url.isEmpty
                ? AppLocalizations.t('avatar_removed_toast')
                : AppLocalizations.t('avatar_updated_toast'),
          );
        },
      ),
    );
  }

  Future<void> _handleLogout() async {
    widget.onClose();
    await authService.logout();
    if (!widget.rootContext.mounted) return;
    Navigator.of(widget.rootContext).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const WelcomeScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final double topSafe = MediaQuery.of(context).padding.top;
    final double bottomSafe = MediaQuery.of(context).padding.bottom;

    return ListenableBuilder(
      listenable: Listenable.merge([
        authService.currentUser,
        authService.avatarUrlNotifier,
        localeNotifier,
        themeController,
        ProfileDrawerOverlay.extraStudiosKodikNotifier,
      ]),
      builder: (context, _) {
        final bool isDark = themeController.themeMode == ThemeMode.dark;
        final AuthUser? user = authService.currentUser.value;
        final bool isSignedIn = user != null && user.isLoggedIn;
        final String displayName = isSignedIn && user.username.trim().isNotEmpty
            ? user.username.trim()
            : AppLocalizations.t('guest_name');
        final String initial =
            displayName.isNotEmpty ? displayName[0].toUpperCase() : 'A';
        final String userAvatar = (user?.avatarUrl ?? '').trim();
        final String avatarUrl = userAvatar.isNotEmpty
            ? userAvatar
            : authService.avatarUrlNotifier.value.trim();
        final bool hasAvatar = avatarUrl.startsWith('http');
        final String currentLang = localeNotifier.currentLanguage;
        final bool kodikEnabled =
            ProfileDrawerOverlay.extraStudiosKodikNotifier.value;

        // Тақырыпқа бейімделетін Liquid Glass түстері
        final Color glassFill = isDark
            ? const Color(0xFF141418).withValues(alpha: 0.78)
            : Colors.white.withValues(alpha: 0.82);
        final Color glassEdgeColor = isDark
            ? Colors.white.withValues(alpha: 0.16)
            : Colors.black.withValues(alpha: 0.12);
        final Color primaryText =
            isDark ? Colors.white : const Color(0xFF141418);
        final Color secondaryText =
            isDark ? const Color(0xFFA0A0AA) : const Color(0xFF5A5A64);
        final Color dividerColor = isDark
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.black.withValues(alpha: 0.09);
        final Color hoverFill = isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.05);
        final Color pillSurface = isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.05);

        return Material(
          color: Colors.transparent,
          child: Container(
            width: 360,
            height: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.zero,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.65 : 0.20),
                  blurRadius: 36,
                  offset: const Offset(-10, 0),
                ),
              ],
            ),
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  decoration: BoxDecoration(
                    color: glassFill,
                    borderRadius: BorderRadius.zero,
                    border: Border(
                      left: BorderSide(
                        color: glassEdgeColor,
                        width: 1.2,
                      ),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? [
                              Colors.white.withValues(alpha: 0.07),
                              const Color(0xFF141418).withValues(alpha: 0.78),
                              const Color(0xFF0E0E12).withValues(alpha: 0.84),
                            ]
                          : [
                              Colors.white.withValues(alpha: 0.90),
                              Colors.white.withValues(alpha: 0.80),
                              const Color(0xFFF3F3F7).withValues(alpha: 0.86),
                            ],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            0,
                            topSafe + 22,
                            0,
                            bottomSafe + 20,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 1. Жоғарғы Аккаунт блогы (48x48 аватар + аты/email + қарындаш + Қонақ батырмасы немесе цитата)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  0,
                                  16,
                                  18,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Tooltip(
                                          message: AppLocalizations.t(
                                            'avatar_change',
                                          ),
                                          child: MouseRegion(
                                            cursor: SystemMouseCursors.click,
                                            child: GestureDetector(
                                              onTap: _openAvatarEditor,
                                              child: Container(
                                                width: 48,
                                                height: 48,
                                                padding:
                                                    const EdgeInsets.all(2),
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color:
                                                        const Color(0xFF910029),
                                                    width: 1.8,
                                                  ),
                                                ),
                                                child: CircleAvatar(
                                                  radius: 21,
                                                  backgroundColor: isDark
                                                      ? const Color(0xFF1E1E26)
                                                      : const Color(0xFFE5E5EC),
                                                  backgroundImage: hasAvatar
                                                      ? NetworkImage(
                                                          ApiService
                                                              .webSafeImageUrl(
                                                            avatarUrl,
                                                          ),
                                                        )
                                                      : null,
                                                  child: !hasAvatar
                                                      ? Text(
                                                          initial,
                                                          style: GoogleFonts
                                                              .montserrat(
                                                            color: primaryText,
                                                            fontSize: 17,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                        )
                                                      : null,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                displayName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.montserrat(
                                                  color: primaryText,
                                                  fontSize: 17,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              if (isSignedIn &&
                                                  user.email
                                                      .trim()
                                                      .isNotEmpty) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  user.email.trim(),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: GoogleFonts.lato(
                                                    color: secondaryText,
                                                    fontSize: 12.5,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        Tooltip(
                                          message: AppLocalizations.t(
                                            'avatar_edit',
                                          ),
                                          child: IconButton(
                                            onPressed: _openAvatarEditor,
                                            splashRadius: 18,
                                            icon: Icon(
                                              Icons.edit_outlined,
                                              color: secondaryText,
                                              size: 20,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (!isSignedIn) ...[
                                      const SizedBox(height: 16),
                                      PremiumBounceButton(
                                        onTap: _openAuthWelcome,
                                        child: Container(
                                          width: double.infinity,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF910029),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            boxShadow: [
                                              BoxShadow(
                                                color: const Color(0xFF910029)
                                                    .withValues(alpha: 0.42),
                                                blurRadius: 14,
                                                offset: const Offset(0, 5),
                                              ),
                                            ],
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            AppLocalizations.t(
                                              'auth_sign_in_or_register',
                                            ),
                                            style: GoogleFonts.montserrat(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ] else ...[
                                      const SizedBox(height: 14),
                                      // Кіріктірілген шағын цитата/статус блогы
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 11,
                                        ),
                                        decoration: BoxDecoration(
                                          color: pillSurface,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: dividerColor,
                                            width: 1,
                                          ),
                                        ),
                                        child: Text(
                                          AppLocalizations.t('profile_quote'),
                                          style: GoogleFonts.lato(
                                            color: primaryText.withValues(
                                              alpha: 0.85,
                                            ),
                                            fontSize: 12,
                                            height: 1.45,
                                            fontStyle: FontStyle.italic,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),

                              Divider(height: 1, color: dividerColor),
                              const SizedBox(height: 8),

                              // 2. Жазылымдар (Бар / Жоқ + тариф бейджі + мерзімі)
                              _DrawerMenuTile(
                                icon: Icons.workspace_premium_rounded,
                                label: (user?.isPaidPlan ?? false)
                                    ? '${AppLocalizations.t('nav_subscription')}: ${(user?.plan ?? 'plus').toUpperCase()}'
                                    : '${AppLocalizations.t('nav_subscription')}: ${AppLocalizations.t('sub_free_name')}',
                                primaryText: primaryText,
                                hoverFill: hoverFill,
                                onTap: () {
                                  Navigator.of(context).pop();
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const SubscriptionScreen(),
                                    ),
                                  );
                                },
                              ),
                              _DrawerMenuTile(
                                icon: Icons.bookmark_border_rounded,
                                label: AppLocalizations.t('nav_saved'),
                                primaryText: primaryText,
                                hoverFill: hoverFill,
                                onTap: () => _openSavedSubTab(0),
                              ),
                              _DrawerMenuTile(
                                icon: Icons.favorite_border_rounded,
                                label: AppLocalizations.t('nav_favorites'),
                                primaryText: primaryText,
                                hoverFill: hoverFill,
                                onTap: () => _openSavedSubTab(1),
                              ),
                              _DrawerMenuTile(
                                icon: Icons.history_rounded,
                                label: AppLocalizations.t('menu_watch_history'),
                                primaryText: primaryText,
                                hoverFill: hoverFill,
                                onTap: () => _openSavedSubTab(2),
                              ),
                              _DrawerMenuTile(
                                icon: Icons.notifications_none_rounded,
                                label: AppLocalizations.t('nav_notifications'),
                                primaryText: primaryText,
                                hoverFill: hoverFill,
                                onTap: _openNotifications,
                              ),
                              _DrawerMenuTile(
                                icon: kIsWeb
                                    ? Icons.android_rounded
                                    : Icons.download_outlined,
                                label: kIsWeb
                                    ? AppLocalizations.t('menu_download_apk')
                                    : AppLocalizations.t('menu_downloads'),
                                primaryText: primaryText,
                                hoverFill: hoverFill,
                                onTap: () {
                                  if (kIsWeb) {
                                    Navigator.of(context).pop();
                                    ArigatoTopNotice.show(
                                      widget.rootContext,
                                      message: AppLocalizations.t(
                                        'menu_download_apk_sub',
                                      ),
                                      isError: false,
                                    );
                                  } else {
                                    _openDownloads();
                                  }
                                },
                              ),

                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Divider(height: 1, color: dividerColor),
                              ),

                              // 3. Баптаулар блогы (тікелей панель ішінде)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  4,
                                  20,
                                  10,
                                ),
                                child: Text(
                                  AppLocalizations.t('settings_upper'),
                                  style: GoogleFonts.montserrat(
                                    color: secondaryText,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                              ),

                              // 3.1. Тіл: ҚАЗ | РУС | ENG
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.language_rounded,
                                      color:
                                          primaryText.withValues(alpha: 0.88),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Flexible(
                                      child: Text(
                                        AppLocalizations.t('label_language'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.lato(
                                          color: primaryText,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        color: pillSurface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: dividerColor),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: _langs.map((lang) {
                                          final bool active =
                                              currentLang == lang.code;
                                          return MouseRegion(
                                            cursor: SystemMouseCursors.click,
                                            child: GestureDetector(
                                              onTap: () {
                                                localeNotifier
                                                    .setLanguage(lang.code);
                                                unawaited(
                                                  authService
                                                      .syncLanguagePreference(
                                                    lang.code,
                                                  ),
                                                );
                                              },
                                              child: AnimatedContainer(
                                                duration: const Duration(
                                                  milliseconds: 160,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: active
                                                      ? const Color(0xFF910029)
                                                      : Colors.transparent,
                                                  borderRadius:
                                                      BorderRadius.circular(7),
                                                ),
                                                child: Text(
                                                  lang.label,
                                                  style: GoogleFonts.montserrat(
                                                    color: active
                                                        ? Colors.white
                                                        : secondaryText,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // 3.2. Түнгі тақырып Switch (#910029)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 4,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      isDark
                                          ? Icons.dark_mode_outlined
                                          : Icons.wb_sunny_outlined,
                                      color:
                                          primaryText.withValues(alpha: 0.88),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        AppLocalizations.t('label_dark_theme'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.lato(
                                          color: primaryText,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Switch(
                                      value: isDark,
                                      activeThumbColor: Colors.white,
                                      activeTrackColor: const Color(0xFF910029),
                                      inactiveThumbColor: secondaryText,
                                      inactiveTrackColor: pillSurface,
                                      onChanged: (val) =>
                                          themeController.setDarkMode(val),
                                    ),
                                  ],
                                ),
                              ),

                              // 3.3. Қосымша студиялар (Kodik) Switch
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 4,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.tune_rounded,
                                      color:
                                          primaryText.withValues(alpha: 0.88),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        AppLocalizations.t(
                                          'label_extra_studios',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.lato(
                                          color: primaryText,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Switch(
                                      value: kodikEnabled,
                                      activeThumbColor: Colors.white,
                                      activeTrackColor: const Color(0xFF910029),
                                      inactiveThumbColor: secondaryText,
                                      inactiveTrackColor: pillSurface,
                                      onChanged: (val) => ProfileDrawerOverlay
                                          .setExtraStudiosKodik(val),
                                    ),
                                  ],
                                ),
                              ),

                              // 4. Төменгі бөлік — Шығу (тек тіркелген қолданушыға, #910029 акцентпен)
                              if (isSignedIn) ...[
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  child: Divider(
                                    height: 1,
                                    color: dividerColor,
                                  ),
                                ),
                                _DrawerMenuTile(
                                  icon: Icons.logout_rounded,
                                  label: AppLocalizations.t('action_logout'),
                                  primaryText: const Color(0xFF910029),
                                  iconColor: const Color(0xFF910029),
                                  hoverFill: const Color(0xFF910029)
                                      .withValues(alpha: 0.10),
                                  onTap: _handleLogout,
                                ),
                              ],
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
        );
      },
    );
  }
}

class _DrawerMenuTile extends StatefulWidget {
  const _DrawerMenuTile({
    required this.icon,
    required this.label,
    required this.primaryText,
    required this.hoverFill,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final Color primaryText;
  final Color hoverFill;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  State<_DrawerMenuTile> createState() => _DrawerMenuTileState();
}

class _DrawerMenuTileState extends State<_DrawerMenuTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          color: _isHovered ? widget.hoverFill : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          child: Row(
            children: [
              Icon(
                widget.icon,
                color: widget.iconColor ??
                    widget.primaryText.withValues(alpha: 0.88),
                size: 21,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.lato(
                    color: widget.primaryText,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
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

/// Профиль панелінің ішінен тікелей ашылатын Аватар таңдау / өңдеу терезесі
class _GlassAvatarPickerDialog extends StatefulWidget {
  const _GlassAvatarPickerDialog({
    required this.currentAvatarUrl,
    required this.onSave,
  });

  final String currentAvatarUrl;
  final Future<void> Function(String url) onSave;

  @override
  State<_GlassAvatarPickerDialog> createState() =>
      _GlassAvatarPickerDialogState();
}

class _GlassAvatarPickerDialogState extends State<_GlassAvatarPickerDialog> {
  late final TextEditingController _urlController;
  late final Future<List<AnimeModel>> _avatarsFuture;
  String _selectedUrl = '';
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _selectedUrl = widget.currentAvatarUrl.trim();
    _urlController = TextEditingController(text: _selectedUrl);
    _avatarsFuture = AnimeRepository.fetchTopAnime();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _submit(String url) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await widget.onSave(url.trim());
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = themeController.themeMode == ThemeMode.dark;
    final Color primaryText = isDark ? Colors.white : const Color(0xFF141418);
    final Color secondaryText =
        isDark ? const Color(0xFFA0A0AA) : const Color(0xFF5A5A64);
    final Color borderCol = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.12);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 540),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF141418).withValues(alpha: 0.90)
                    : Colors.white.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: borderCol, width: 1.2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        AppLocalizations.t('avatar_choose'),
                        style: GoogleFonts.montserrat(
                          color: primaryText,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        splashRadius: 18,
                        icon: Icon(
                          Icons.close_rounded,
                          color: secondaryText,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _urlController,
                    onChanged: (v) => setState(() => _selectedUrl = v.trim()),
                    style: GoogleFonts.lato(color: primaryText, fontSize: 13.5),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText:
                          AppLocalizations.t('profile_avatar_custom_hint'),
                      hintStyle: GoogleFonts.lato(
                        color: secondaryText,
                        fontSize: 13,
                      ),
                      filled: true,
                      fillColor: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.black.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: Color(0xFF910029),
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: FutureBuilder<List<AnimeModel>>(
                      future: _avatarsFuture,
                      builder: (context, snapshot) {
                        final list = (snapshot.data ?? const <AnimeModel>[])
                            .where((a) => a.posterUrl.startsWith('http'))
                            .take(12)
                            .toList();
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const SizedBox(
                            height: 140,
                            child: Center(
                              child: CircularProgressIndicator(
                                color: Color(0xFF910029),
                                strokeWidth: 2.4,
                              ),
                            ),
                          );
                        }
                        if (list.isEmpty) {
                          return const SizedBox(height: 16);
                        }
                        return GridView.builder(
                          shrinkWrap: true,
                          itemCount: list.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                          itemBuilder: (context, idx) {
                            final url = list[idx].posterUrl;
                            final bool selected = _selectedUrl == url;
                            return GestureDetector(
                              onTap: () {
                                setState(() {
                                  _selectedUrl = url;
                                  _urlController.text = url;
                                });
                              },
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: selected
                                        ? const Color(0xFF910029)
                                        : borderCol,
                                    width: selected ? 2.6 : 1,
                                  ),
                                ),
                                child: ClipOval(
                                  child: CachedNetworkImage(
                                    imageUrl: ApiService.webSafeImageUrl(url),
                                    fit: BoxFit.cover,
                                    placeholder: (_, __) =>
                                        const PosterShimmerPlaceholder(),
                                    errorWidget: (_, __, ___) => Container(
                                      color: const Color(0xFF1E1E26),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (_selectedUrl.isNotEmpty) ...[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _isSaving ? null : () => _submit(''),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: secondaryText,
                              side: BorderSide(color: borderCol),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                            ),
                            child: Text(
                              AppLocalizations.t('reset'),
                              style: GoogleFonts.montserrat(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _isSaving
                              ? null
                              : () => _submit(_urlController.text),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF910029),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          child: Text(
                            AppLocalizations.t('btn_save'),
                            style: GoogleFonts.montserrat(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
