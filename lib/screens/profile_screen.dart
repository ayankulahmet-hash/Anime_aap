import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../data/anime_repository.dart';
import '../data/bookmark_state.dart';
import '../data/downloads_state.dart';
import '../data/watch_history_state.dart';
import '../services/auth_service.dart';
import '../utils/platform_layout.dart';
import '../widgets/arigato_header.dart';
import '../widgets/mascot_empty_state.dart';
import '../widgets/micro_feedback.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/profile_drawer_overlay.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_player_screen.dart';
import 'downloads_screen.dart';
import 'subscription_screen.dart';
import 'welcome_screen.dart';

/// Жеке профиль және баптаулар экраны (Profile / Settings Screen)
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const List<({String code, String label})> _languageOptions = [
    (code: 'kk', label: 'Қазақша'),
    (code: 'ru', label: 'Русский'),
    (code: 'en', label: 'English'),
  ];

  Future<void> _handleClearWatchHistory() async {
    final bool confirmed = await AppConfirmationDialog.show(
      context,
      title: AppLocalizations.t('confirm_clear_title'),
      message: AppLocalizations.t('confirm_clear_message'),
      confirmLabel: AppLocalizations.t('confirm_clear_btn'),
    );
    if (!mounted) return;
    if (confirmed) {
      await watchHistoryState.clearHistory();
      if (!mounted) return;
      AppSuccessSnackBar.show(
        context,
        message: AppLocalizations.t('history_cleared_snackbar'),
      );
    }
  }

  void _openHistoryItemPlayer(WatchProgressItem item) {
    final anime = item.resolveAnimeModel();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimePlayerScreen(
          anime: anime,
          animeTitle: anime.displayTitle().isNotEmpty
              ? anime.displayTitle()
              : item.title,
          originalTitle: anime.originalTitle,
          russianTitle: anime.targetRussianTitle,
          episodeNumber: item.episodeNumber,
          initialPosition: item.positionSeconds,
          episodeTitle: AppLocalizations.tp(
            'episode_item_title',
            {'num': '${item.episodeNumber}'},
          ),
          thumbnailUrl:
              anime.bannerUrl.isNotEmpty ? anime.bannerUrl : item.posterUrl,
        ),
      ),
    );
  }

  void _openAvatarPickerSheet(AppPalette colors) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return _AvatarPickerSheet(
          colors: colors,
          currentAvatarUrl: authService.avatarUrlNotifier.value,
          title: AppLocalizations.t('avatar_choose'),
          subtitle: AppLocalizations.t('avatar_choose_subtitle'),
          customHint: AppLocalizations.t('profile_avatar_custom_hint'),
          saveLabel: AppLocalizations.t('btn_save'),
          resetLabel: AppLocalizations.t('reset'),
          onSelect: (selectedUrl) async {
            await authService.updateAvatar(selectedUrl);
            if (!mounted) return;
            AppSuccessSnackBar.show(
              context,
              message: selectedUrl.isEmpty
                  ? AppLocalizations.t('avatar_removed_toast')
                  : AppLocalizations.t('avatar_updated_toast'),
            );
          },
        );
      },
    );
  }

  void _openWatchHistorySheet(AppPalette colors) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _WatchHistoryScreen(
          onOpenPlayer: _openHistoryItemPlayer,
          onClearAll: _handleClearWatchHistory,
        ),
      ),
    );
  }

  void _showNotice(String message) {
    // Routine actions (settings, save profile, clear history) use in-place feedback.
  }

  void _handleLogout() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const WelcomeScreen()),
      (route) => false,
    );
  }

  Widget _buildAppLanguageCard(AppPalette colors) {
    final String currentLang = localeNotifier.currentLanguage;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.surface,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.language_rounded,
                  color: colors.primaryText,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.t('app_language'),
                      style: AppTheme.heading(
                        color: colors.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2.5),
                    Text(
                      AppLocalizations.t('menu_language_sub'),
                      style: AppTheme.body(
                        color: colors.secondaryText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (int i = 0; i < _languageOptions.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final opt = _languageOptions[i];
                      final bool isSelected = currentLang == opt.code;
                      return PremiumBounceButton(
                        onTap: () {
                          localeNotifier.setLanguage(opt.code);
                          unawaited(
                            authService.syncLanguagePreference(opt.code),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color:
                                isSelected ? AppColors.accent : colors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  isSelected ? AppColors.accent : colors.border,
                              width: 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            opt.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(
                              color: isSelected
                                  ? Colors.white
                                  : colors.primaryText,
                              fontSize: 12.5,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, _, __) {
        final theme = Theme.of(context);
        final colors = AppColors.of(context);
        final isDark = colors.isDark;

        return ListenableBuilder(
          listenable: localeNotifier,
          builder: (context, _) {
            final bool isMobile = PlatformLayout.isMobileLayout(context);
            return Scaffold(
              backgroundColor: theme.scaffoldBackgroundColor,
              body: SafeArea(
                top: isMobile,
                bottom: false,
                child: CustomScrollView(
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    if (isMobile)
                      ArigatoHeader(title: AppLocalizations.t('nav_settings')),

                    // Негізгі айналдырмалы мазмұн
                    SliverToBoxAdapter(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: isMobile ? double.infinity : 880,
                          ),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              isMobile ? 20 : 32,
                              isMobile ? 16 : 24,
                              isMobile ? 20 : 32,
                              isMobile ? 120 : 56,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // 2. Пайдаланушы ақпараты, дәйексөз және статистика карточкасы
                                PremiumEntrance(
                                  child: _buildUserInfoCard(colors),
                                ),

                                // 3. Arigato Premium баннері
                                PremiumEntrance(
                                  delay: const Duration(milliseconds: 45),
                                  child: _buildPremiumBanner(colors),
                                ),

                                // 4. МӘЗІР БӨЛІМДЕРІ (Menu Sections)
                                // Бөлім 1: МЕДИА ЖӘНЕ БЕЛСЕНДІЛІК
                                PremiumEntrance(
                                  delay: const Duration(milliseconds: 90),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _buildSectionHeader(
                                        AppLocalizations.t(
                                            'menu_media_activity'),
                                        colors,
                                      ),
                                      ValueListenableBuilder<AuthUser?>(
                                        valueListenable:
                                            AuthService.instance.currentUser,
                                        builder: (context, authUser, _) {
                                          final String planLabel =
                                              (authUser?.plan ?? 'free')
                                                  .toUpperCase();
                                          final int rem =
                                              authUser?.aiRemainingToday ?? 5;
                                          final int lim =
                                              authUser?.aiDailyLimit ?? 5;
                                          final bool hasSub =
                                              authUser?.isPaidPlan ?? false;
                                          final String expShort = (authUser
                                                      ?.planExpiresAt ??
                                                  '')
                                              .split('T')
                                              .first;
                                          final String subStatusText = hasSub
                                              ? '${AppLocalizations.t('nav_subscription')}: ${planLabel.toUpperCase()}${expShort.isNotEmpty ? ' ($expShort)' : ''}'
                                              : '${AppLocalizations.t('nav_subscription')}: ${AppLocalizations.t('sub_free_name')}';
                                          return Column(
                                            children: [
                                              _buildPersonalStatsCard(
                                                colors,
                                                isPaid: hasSub,
                                              ),
                                              const SizedBox(height: 10),
                                              _buildMenuTile(
                                                colors: colors,
                                                icon: Icons
                                                    .workspace_premium_rounded,
                                                title: subStatusText,
                                                subtitle:
                                                    '${AppLocalizations.t('sub_demo_badge')} • ${(authUser?.aiUnlimited ?? false) ? AppLocalizations.t('ai_unlimited_label') : AppLocalizations.tp('ai_remaining_today', {'rem': '$rem', 'lim': '$lim'})}',
                                                trailing: _buildTextWithChevron(
                                                  planLabel,
                                                  colors,
                                                ),
                                                onTap: () {
                                                  Navigator.of(context).push(
                                                    MaterialPageRoute(
                                                      builder: (_) =>
                                                          const SubscriptionScreen(),
                                                    ),
                                                  );
                                                },
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                      ListenableBuilder(
                                        listenable: watchHistoryState,
                                        builder: (context, _) {
                                          final historyItems =
                                              watchHistoryState.items;
                                          return _buildMenuTile(
                                            colors: colors,
                                            icon: Icons.access_time,
                                            title: AppLocalizations.t(
                                              'menu_watch_history',
                                            ),
                                            subtitle: AppLocalizations.t(
                                              'menu_watch_history_sub',
                                            ),
                                            trailing: _buildTextWithChevron(
                                              '${historyItems.length}',
                                              colors,
                                            ),
                                            onTap: () =>
                                                _openWatchHistorySheet(colors),
                                          );
                                        },
                                      ),
                                      ListenableBuilder(
                                        listenable: downloadsState,
                                        builder: (context, _) {
                                          final dlItems = downloadsState.items;
                                          return _buildMenuTile(
                                            colors: colors,
                                            icon: kIsWeb
                                                ? Icons.android_rounded
                                                : Icons.download_done_rounded,
                                            title: kIsWeb
                                                ? AppLocalizations.t(
                                                    'menu_download_apk',
                                                  )
                                                : AppLocalizations.t(
                                                    'menu_downloads',
                                                  ),
                                            subtitle: kIsWeb
                                                ? AppLocalizations.t(
                                                    'menu_download_apk_sub',
                                                  )
                                                : (dlItems.isEmpty
                                                    ? AppLocalizations.t(
                                                        'menu_downloads_sub',
                                                      )
                                                    : '${dlItems.length} • ${downloadsState.formattedTotalSize}'),
                                            trailing: _buildTextWithChevron(
                                              kIsWeb
                                                  ? 'APK'
                                                  : '${dlItems.length}',
                                              colors,
                                            ),
                                            onTap: () {
                                              if (kIsWeb) {
                                                ArigatoTopNotice.show(
                                                  context,
                                                  message: AppLocalizations.t(
                                                    'menu_download_apk_sub',
                                                  ),
                                                  isError: false,
                                                );
                                                return;
                                              }
                                              Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      const DownloadsScreen(),
                                                ),
                                              );
                                            },
                                          );
                                        },
                                      ),
                                      ValueListenableBuilder<List<AnimeModel>>(
                                        valueListenable: savedAnimeNotifier,
                                        builder: (context, savedList, _) {
                                          return _buildMenuTile(
                                            colors: colors,
                                            icon: Icons.bookmark_outline,
                                            title: AppLocalizations.t(
                                                'menu_saved_anime'),
                                            subtitle: AppLocalizations.t(
                                              'menu_saved_anime_lists_sub',
                                            ),
                                            trailing: _buildTextWithChevron(
                                              AppLocalizations.tp(
                                                'suggestions_count_anime',
                                                {
                                                  'count': '${savedList.length}'
                                                },
                                              ),
                                              colors,
                                            ),
                                            onTap: () => _showNotice(
                                              AppLocalizations.t(
                                                'menu_saved_anime_toast',
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),

                                // Бөлім 2: БАПТАУЛАР МЕН ИНТЕРФЕЙС
                                PremiumEntrance(
                                  delay: const Duration(milliseconds: 135),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _buildSectionHeader(
                                        AppLocalizations.t(
                                            'menu_settings_interface'),
                                        colors,
                                      ),
                                      _buildAppLanguageCard(colors),
                                      _buildMenuTile(
                                        colors: colors,
                                        icon: Icons.tv,
                                        title: AppLocalizations.t(
                                            'menu_video_quality'),
                                        subtitle: AppLocalizations.t(
                                          'menu_video_quality_sub',
                                        ),
                                        trailing: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colors.surface,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: colors.border,
                                              width: 1,
                                            ),
                                          ),
                                          child: Text(
                                            '4K Ultra HD',
                                            style: AppTheme.body(
                                              color: colors.primaryText,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        onTap: () => _showNotice(
                                          AppLocalizations.t(
                                            'menu_video_quality_toast',
                                          ),
                                        ),
                                      ),
                                      _buildMenuTile(
                                        colors: colors,
                                        icon: isDark
                                            ? Icons.dark_mode_outlined
                                            : Icons.wb_sunny_outlined,
                                        title: AppLocalizations.t(
                                            'menu_dark_mode'),
                                        subtitle: isDark
                                            ? 'Arigato OLED Dark'
                                            : 'Arigato Light',
                                        trailing: Transform.scale(
                                          scale: 0.85,
                                          alignment: Alignment.centerRight,
                                          child: CupertinoSwitch(
                                            value: isDark,
                                            activeTrackColor: AppColors.accent,
                                            onChanged: (bool value) {
                                              themeController
                                                  .setDarkMode(value);
                                            },
                                          ),
                                        ),
                                        onTap: () {
                                          themeController.toggleTheme();
                                        },
                                      ),
                                      ValueListenableBuilder<bool>(
                                        valueListenable: ProfileDrawerOverlay
                                            .extraStudiosKodikNotifier,
                                        builder: (context, kodikEnabled, _) {
                                          return _buildMenuTile(
                                            colors: colors,
                                            icon: Icons.layers_outlined,
                                            title: AppLocalizations.t(
                                              'label_extra_studios',
                                            ),
                                            subtitle: AppLocalizations.t(
                                              'extra_studios_kodik_sub',
                                            ),
                                            trailing: Transform.scale(
                                              scale: 0.85,
                                              alignment: Alignment.centerRight,
                                              child: CupertinoSwitch(
                                                value: kodikEnabled,
                                                activeTrackColor:
                                                    AppColors.accent,
                                                onChanged: (bool value) {
                                                  ProfileDrawerOverlay
                                                      .setExtraStudiosKodik(
                                                          value);
                                                },
                                              ),
                                            ),
                                            onTap: () {
                                              ProfileDrawerOverlay
                                                  .setExtraStudiosKodik(
                                                !kodikEnabled,
                                              );
                                            },
                                          );
                                        },
                                      ),
                                      _buildMenuTile(
                                        colors: colors,
                                        icon: Icons.notifications_none,
                                        title: AppLocalizations.t(
                                            'menu_notifications'),
                                        subtitle: AppLocalizations.t(
                                          'menu_notifications_ep_sub',
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              AppLocalizations.t(
                                                  'status_enabled'),
                                              style: AppTheme.body(
                                                color: AppColors.success,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Icon(
                                              Icons.chevron_right_rounded,
                                              color: colors.secondaryText,
                                              size: 18,
                                            ),
                                          ],
                                        ),
                                        onTap: () => _showNotice(
                                          AppLocalizations.t(
                                            'menu_notifications_toast',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // Бөлім 3: ҚОЛДАУ ЖӘНЕ ЗАҢДЫ АҚПАРАТ
                                _buildSectionHeader(
                                  AppLocalizations.t('menu_support_legal'),
                                  colors,
                                ),
                                _buildMenuTile(
                                  colors: colors,
                                  icon: Icons.help_outline,
                                  title: AppLocalizations.t('menu_help_faq'),
                                  trailing: Icon(
                                    Icons.chevron_right_rounded,
                                    color: colors.secondaryText,
                                    size: 18,
                                  ),
                                  onTap: () => _showNotice(
                                    AppLocalizations.t('menu_help_faq'),
                                  ),
                                ),
                                _buildMenuTile(
                                  colors: colors,
                                  icon: Icons.lock_outline,
                                  title: AppLocalizations.t(
                                      'menu_privacy_security'),
                                  trailing: Icon(
                                    Icons.chevron_right_rounded,
                                    color: colors.secondaryText,
                                    size: 18,
                                  ),
                                  onTap: () => _showNotice(
                                    AppLocalizations.t(
                                        'menu_privacy_security_toast'),
                                  ),
                                ),
                                _buildMenuTile(
                                  colors: colors,
                                  icon: Icons.logout,
                                  iconColor: isDark
                                      ? AppColors.softAccent
                                      : AppColors.burgundy,
                                  iconBgColor: isDark
                                      ? AppColors.accent.withValues(alpha: 0.14)
                                      : AppColors.burgundy
                                          .withValues(alpha: 0.12),
                                  title: AppLocalizations.t('profile_logout'),
                                  titleColor: isDark
                                      ? AppColors.softAccent
                                      : AppColors.burgundy,
                                  subtitle: 'v2.4.1 (Arigato Release)',
                                  subtitleColor: isDark
                                      ? AppColors.softAccent
                                          .withValues(alpha: 0.75)
                                      : AppColors.burgundy
                                          .withValues(alpha: 0.75),
                                  trailing: Icon(
                                    Icons.chevron_right_rounded,
                                    color: isDark
                                        ? AppColors.softAccent
                                        : AppColors.burgundy,
                                    size: 18,
                                  ),
                                  onTap: _handleLogout,
                                ),

                                // 5. Төменгі қорытынды мәтін (Footer)
                                _buildFooter(colors),
                              ],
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
      },
    );
  }

  /// 2. Пайдаланушы ақпараты, аватар таңдау және дәйексөз карточкасы (Dynamic Auth Profile Card)
  Widget _buildUserInfoCard(AppPalette colors) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        authService.currentUser,
        authService.avatarUrlNotifier,
      ]),
      builder: (context, _) {
        final AuthUser? user = authService.currentUser.value;
        final bool isSignedIn = user != null && user.isLoggedIn;
        final String notifierAvatar =
            authService.avatarUrlNotifier.value.trim();
        final String effectiveAvatar = notifierAvatar.isNotEmpty
            ? notifierAvatar
            : (user?.avatarUrl.trim() ?? '');

        return Container(
          padding: const EdgeInsets.all(16),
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
              if (!isSignedIn) ...[
                // Not signed in state
                Row(
                  children: [
                    _buildTappableAvatar(
                      colors: colors,
                      avatarUrl: effectiveAvatar,
                      isSignedIn: false,
                      fallbackInitial: '',
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppLocalizations.t('profile_not_logged_in_title'),
                            style: AppTheme.heading(
                              color: colors.primaryText,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            AppLocalizations.t(
                                'profile_not_logged_in_subtitle'),
                            style: AppTheme.body(
                              color: colors.secondaryText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w400,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                PremiumBounceButton(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const WelcomeScreen(),
                      ),
                    );
                  },
                  child: Container(
                    width: double.infinity,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      AppLocalizations.t('profile_sign_in_or_up'),
                      style: AppTheme.heading(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ] else ...[
                // Signed in state
                Row(
                  children: [
                    _buildTappableAvatar(
                      colors: colors,
                      avatarUrl: effectiveAvatar,
                      isSignedIn: true,
                      fallbackInitial: user.username.isNotEmpty
                          ? user.username[0].toUpperCase()
                          : 'あ',
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  user.username,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.heading(
                                    color: colors.primaryText,
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: colors.border,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  'Pro',
                                  style: AppTheme.body(
                                    color: colors.secondaryText,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            user.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(
                              color: colors.secondaryText,
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              // Quote Box
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.border,
                    width: 1,
                  ),
                ),
                child: Text(
                  AppLocalizations.t('profile_quote'),
                  style: AppTheme.body(
                    color: colors.primaryText.withValues(alpha: 0.85),
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTappableAvatar({
    required AppPalette colors,
    required String avatarUrl,
    required bool isSignedIn,
    required String fallbackInitial,
  }) {
    final double size = isSignedIn ? 58 : 56;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openAvatarPickerSheet(colors),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.surface,
              border: Border.all(
                color: avatarUrl.isNotEmpty
                    ? AppColors.accent.withValues(alpha: 0.85)
                    : colors.border,
                width: 1.5,
              ),
            ),
            child: ClipOval(
              child: _renderAvatarImage(
                colors: colors,
                avatarUrl: avatarUrl,
                isSignedIn: isSignedIn,
                fallbackInitial: fallbackInitial,
                size: size,
              ),
            ),
          ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: AppColors.accent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: colors.card,
                  width: 2,
                ),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.camera_alt_rounded,
                color: Colors.white,
                size: 11,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _renderAvatarImage({
    required AppPalette colors,
    required String avatarUrl,
    required bool isSignedIn,
    required String fallbackInitial,
    required double size,
  }) {
    final Widget fallback = Center(
      child: isSignedIn
          ? Text(
              fallbackInitial.isNotEmpty ? fallbackInitial : 'あ',
              style: AppTheme.heading(
                color: colors.primaryText,
                fontSize: 24,
                fontWeight: FontWeight.w800,
                height: 1.0,
              ),
            )
          : Icon(
              Icons.person_outline_rounded,
              color: colors.secondaryText,
              size: 30,
            ),
    );

    final String trimmed = avatarUrl.trim();
    if (trimmed.isEmpty) {
      return fallback;
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return CachedNetworkImage(
        imageUrl: trimmed,
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, __) => fallback,
        errorWidget: (_, __, ___) => fallback,
      );
    }

    if (!kIsWeb) {
      final file = File(trimmed);
      if (file.existsSync()) {
        return Image.file(
          file,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback,
        );
      }
    }

    return fallback;
  }

  /// 3. Arigato Premium баннері
  Widget _buildPremiumBanner(AppPalette colors) {
    return Container(
      margin: const EdgeInsets.only(top: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.surface,
            colors.card,
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.card,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: colors.border,
                              width: 1,
                            ),
                          ),
                          child: Text(
                            AppLocalizations.t('profile_vip_badge'),
                            style: AppTheme.body(
                              color: AppColors.ratingStar,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            AppLocalizations.t('profile_vip_until'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(
                              color: colors.secondaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      AppLocalizations.t('profile_vip_title'),
                      style: AppTheme.heading(
                        color: colors.primaryText,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            AppLocalizations.t('profile_vip_desc'),
            style: AppTheme.body(
              color: colors.secondaryText,
              fontSize: 12,
              fontWeight: FontWeight.w400,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  AppLocalizations.t('profile_vip_plan'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(
                    color: colors.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PremiumBounceButton(
                onTap: () => _showNotice(
                  AppLocalizations.t('profile_vip_manage_toast'),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7.5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    AppLocalizations.t('profile_vip_manage'),
                    style: AppTheme.heading(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Жеке статистика блогы (қаралған серия, уақыт, жиі озвучка, сүйікті жанрлар)
  Widget _buildPersonalStatsCard(AppPalette colors, {required bool isPaid}) {
    return ListenableBuilder(
      listenable: Listenable.merge([watchHistoryState, savedAnimeNotifier]),
      builder: (context, _) {
        final history = watchHistoryState.items;
        final saved = savedAnimeNotifier.value;

        int totalEps = 0;
        int totalSeconds = 0;
        final Map<String, int> voiceCounts = {};
        final Map<String, int> genreCounts = {};

        for (final h in history) {
          final int epCount = h.watchedEpisodes.isNotEmpty
              ? h.watchedEpisodes.length
              : h.episodeNumber;
          totalEps += epCount;
          totalSeconds += h.positionSeconds > 0
              ? h.positionSeconds + ((epCount - 1).clamp(0, 500) * 1440)
              : epCount * 1440;
          final v = (h.selectedVoiceover ?? '').trim();
          if (v.isNotEmpty) {
            voiceCounts[v] = (voiceCounts[v] ?? 0) + 1;
          }
          if (h.anime != null) {
            for (final g in h.anime!.genres) {
              genreCounts[g] = (genreCounts[g] ?? 0) + 1;
            }
          }
        }
        for (final a in saved) {
          for (final g in a.genres) {
            genreCounts[g] = (genreCounts[g] ?? 0) + 1;
          }
        }

        final int totalMinutes = (totalSeconds / 60).round();
        final int hours = totalMinutes ~/ 60;
        final int mins = totalMinutes % 60;
        final String timeText = hours > 0 ? '${hours}h ${mins}m' : '${mins}m';

        String topVoice = 'AniLibria';
        if (voiceCounts.isNotEmpty) {
          final sortedV = voiceCounts.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          topVoice = sortedV.first.key;
        }

        final sortedGenres = genreCounts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        final topGenres = sortedGenres.take(4).toList();
        final int maxGenreCount =
            topGenres.isNotEmpty ? topGenres.first.value : 1;

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isPaid
                  ? const Color(0xFF910029).withValues(alpha: 0.55)
                  : colors.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.insights_rounded,
                    color: Color(0xFF910029),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    AppLocalizations.t('stats_title'),
                    style: AppTheme.heading(
                      color: colors.primaryText,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildStatMiniTile(
                      colors: colors,
                      value: '$totalEps',
                      label: AppLocalizations.t('stats_watched_episodes'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildStatMiniTile(
                      colors: colors,
                      value: timeText,
                      label: AppLocalizations.t('stats_watch_time'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildStatMiniTile(
                      colors: colors,
                      value: topVoice,
                      label: AppLocalizations.t('stats_top_voiceover'),
                    ),
                  ),
                ],
              ),
              if (topGenres.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  AppLocalizations.t('stats_favorite_genres'),
                  style: AppTheme.body(
                    color: colors.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                if (isPaid)
                  ...topGenres.map((entry) {
                    final ratio = (entry.value / maxGenreCount).clamp(0.1, 1.0);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 110,
                            child: Text(
                              AppLocalizations.displayGenre(entry.key),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.body(
                                color: colors.primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 6,
                                backgroundColor: colors.border,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Color(0xFF910029),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${entry.value}',
                            style: AppTheme.body(
                              color: colors.secondaryText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    );
                  })
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: topGenres.map((entry) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: colors.border),
                        ),
                        child: Text(
                          AppLocalizations.displayGenre(entry.key),
                          style: AppTheme.body(
                            color: colors.primaryText,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatMiniTile({
    required AppPalette colors,
    required String value,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.heading(
              color: colors.primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.body(
              color: colors.secondaryText,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  /// 4. Бөлім тақырыбы (Section Header)
  Widget _buildSectionHeader(String title, AppPalette colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: Text(
        title,
        style: AppTheme.heading(
          color: colors.secondaryText,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  /// Қайта қолданылатын мәзір элементі (Reusable Custom ListTile)
  Widget _buildMenuTile({
    required AppPalette colors,
    required IconData icon,
    required String title,
    String? subtitle,
    required Widget trailing,
    required VoidCallback onTap,
    Color? iconColor,
    Color? iconBgColor,
    Color? titleColor,
    Color? subtitleColor,
  }) {
    final resolvedIconColor = iconColor ?? colors.primaryText;
    final resolvedIconBgColor = iconBgColor ?? colors.surface;
    final resolvedTitleColor = titleColor ?? colors.primaryText;
    final resolvedSubtitleColor = subtitleColor ?? colors.secondaryText;

    return PremiumBounceButton(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: colors.border,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: resolvedIconBgColor,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                color: resolvedIconColor,
                size: 18,
              ),
            ),
            const SizedBox(width: 12),

            // Ортаңғы мәтіндер (Title + Subtitle)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTheme.heading(
                      color: resolvedTitleColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2.5),
                    Text(
                      subtitle,
                      style: AppTheme.body(
                        color: resolvedSubtitleColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(width: 8),

            // Оң жақ элемент (Trailing)
            trailing,
          ],
        ),
      ),
    );
  }

  Widget _buildTextWithChevron(String text, AppPalette colors) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: AppTheme.body(
            color: colors.secondaryText,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 4),
        Icon(
          Icons.chevron_right_rounded,
          color: colors.secondaryText,
          size: 18,
        ),
      ],
    );
  }

  /// 5. Төменгі қорытынды мәтін (Footer)
  Widget _buildFooter(AppPalette colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        children: [
          Text(
            AppLocalizations.t('profile_footer_copyright'),
            textAlign: TextAlign.center,
            style: AppTheme.body(
              color: colors.secondaryText,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            AppLocalizations.t('profile_footer_tagline'),
            textAlign: TextAlign.center,
            style: AppTheme.body(
              color: colors.secondaryText,
              fontSize: 11,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _AvatarPickerSheet extends StatefulWidget {
  final AppPalette colors;
  final String? currentAvatarUrl;
  final String title;
  final String subtitle;
  final String customHint;
  final String saveLabel;
  final String resetLabel;
  final Future<void> Function(String avatarUrl) onSelect;

  const _AvatarPickerSheet({
    required this.colors,
    required this.currentAvatarUrl,
    required this.title,
    required this.subtitle,
    required this.customHint,
    required this.saveLabel,
    required this.resetLabel,
    required this.onSelect,
  });

  @override
  State<_AvatarPickerSheet> createState() => _AvatarPickerSheetState();
}

class _AvatarPickerSheetState extends State<_AvatarPickerSheet> {
  late final TextEditingController _urlController;
  late final Future<List<AnimeModel>> _avatarsFuture;
  String _selectedUrl = '';
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _selectedUrl = (widget.currentAvatarUrl ?? '').trim();
    _urlController = TextEditingController(text: _selectedUrl);
    _avatarsFuture = AnimeRepository.fetchTopAnime();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _submit(String avatarUrl) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await widget.onSelect(avatarUrl.trim());
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Widget _buildPreviewCircle(double size) {
    final trimmed = _selectedUrl.trim();
    final fallback = Container(
      width: size,
      height: size,
      color: widget.colors.secondarySurface,
      alignment: Alignment.center,
      child: Icon(
        Icons.person_outline_rounded,
        color: widget.colors.secondaryText,
        size: size * 0.5,
      ),
    );

    Widget content = fallback;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      content = CachedNetworkImage(
        imageUrl: trimmed,
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, __) => fallback,
        errorWidget: (_, __, ___) => fallback,
      );
    } else if (!kIsWeb && trimmed.isNotEmpty) {
      final file = File(trimmed);
      if (file.existsSync()) {
        content = Image.file(
          file,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback,
        );
      }
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: trimmed.isNotEmpty ? AppColors.accent : widget.colors.border,
          width: 2,
        ),
      ),
      child: ClipOval(child: content),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.85;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: colors.border, width: 1),
            left: BorderSide(color: colors.border, width: 1),
            right: BorderSide(color: colors.border, width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    _buildPreviewCircle(52),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: AppTheme.heading(
                              color: colors.primaryText,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(
                              color: colors.secondaryText,
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        color: colors.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(color: colors.border, height: 1),
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FutureBuilder<List<AnimeModel>>(
                        future: _avatarsFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: 8,
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                              ),
                              itemBuilder: (_, __) => Container(
                                decoration: BoxDecoration(
                                  color: colors.secondarySurface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: colors.border),
                                ),
                              ),
                            );
                          }

                          final uniqueUrls = <String>[];
                          final seen = <String>{};
                          for (final anime
                              in snapshot.data ?? const <AnimeModel>[]) {
                            final url = anime.imageUrl.trim();
                            if (url.isNotEmpty && seen.add(url)) {
                              uniqueUrls.add(url);
                            }
                            if (uniqueUrls.length >= 12) break;
                          }

                          if (uniqueUrls.isEmpty) {
                            return const SizedBox.shrink();
                          }

                          return GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: uniqueUrls.length,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                            ),
                            itemBuilder: (_, index) {
                              final url = uniqueUrls[index];
                              final bool isSelected = _selectedUrl == url;
                              return GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _selectedUrl = url;
                                    _urlController.text = url;
                                  });
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: isSelected
                                          ? AppColors.accent
                                          : colors.border,
                                      width: isSelected ? 2.5 : 1,
                                    ),
                                    boxShadow: isSelected
                                        ? [
                                            BoxShadow(
                                              color: AppColors.accent
                                                  .withValues(alpha: 0.38),
                                              blurRadius: 10,
                                              offset: const Offset(0, 3),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        CachedNetworkImage(
                                          imageUrl: url,
                                          fit: BoxFit.cover,
                                          errorWidget: (_, __, ___) =>
                                              Container(
                                            color: colors.secondarySurface,
                                            child: Icon(
                                              Icons.image_not_supported_rounded,
                                              color: colors.secondaryText,
                                              size: 20,
                                            ),
                                          ),
                                        ),
                                        if (isSelected)
                                          Positioned(
                                            right: 5,
                                            bottom: 5,
                                            child: Container(
                                              width: 20,
                                              height: 20,
                                              decoration: const BoxDecoration(
                                                color: AppColors.accent,
                                                shape: BoxShape.circle,
                                              ),
                                              alignment: Alignment.center,
                                              child: const Icon(
                                                Icons.check_rounded,
                                                color: Colors.white,
                                                size: 13,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(
                          color: colors.secondarySurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: colors.border, width: 1),
                        ),
                        child: TextField(
                          controller: _urlController,
                          style: AppTheme.body(
                            color: colors.primaryText,
                            fontSize: 13.5,
                          ),
                          onChanged: (value) {
                            setState(() => _selectedUrl = value.trim());
                          },
                          decoration: InputDecoration(
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            errorBorder: InputBorder.none,
                            focusedErrorBorder: InputBorder.none,
                            hintText: widget.customHint,
                            hintStyle: AppTheme.body(
                              color: colors.secondaryText,
                              fontSize: 13,
                            ),
                            prefixIcon: Icon(
                              Icons.link_rounded,
                              color: colors.secondaryText,
                              size: 19,
                            ),
                            suffixIcon: _urlController.text.isNotEmpty
                                ? IconButton(
                                    onPressed: () {
                                      setState(() {
                                        _urlController.clear();
                                        _selectedUrl = '';
                                      });
                                    },
                                    icon: Icon(
                                      Icons.close_rounded,
                                      color: colors.secondaryText,
                                      size: 18,
                                    ),
                                  )
                                : null,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: colors.border, width: 1),
                  ),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _isSaving ? null : () => _submit(''),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: colors.border, width: 1),
                        ),
                        child: Text(
                          widget.resetLabel,
                          style: AppTheme.body(
                            color: colors.primaryText,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: _isSaving
                            ? null
                            : () => _submit(_urlController.text.trim()),
                        child: Container(
                          height: 46,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [AppColors.accent, Color(0xFF6A001E)],
                            ),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.accent.withValues(alpha: 0.35),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: _isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  widget.saveLabel,
                                  style: AppTheme.heading(
                                    color: Colors.white,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Бөлек "Көру тарихы" экраны (Profile бетінен ашылады)
class _WatchHistoryScreen extends StatelessWidget {
  const _WatchHistoryScreen({
    required this.onOpenPlayer,
    required this.onClearAll,
  });

  final ValueChanged<WatchProgressItem> onOpenPlayer;
  final Future<void> Function() onClearAll;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, _, __) {
        final theme = Theme.of(context);
        final colors = AppColors.of(context);
        return ListenableBuilder(
          listenable: Listenable.merge([watchHistoryState, localeNotifier]),
          builder: (context, _) {
            final items = watchHistoryState.items;
            return Scaffold(
              backgroundColor: theme.scaffoldBackgroundColor,
              appBar: AppBar(
                backgroundColor: theme.scaffoldBackgroundColor,
                elevation: 0,
                scrolledUnderElevation: 0,
                leading: IconButton(
                  tooltip: AppLocalizations.t('back'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: colors.primaryText,
                    size: 20,
                  ),
                ),
                title: Text(
                  AppLocalizations.t('menu_watch_history'),
                  style: AppTheme.heading(
                    color: colors.primaryText,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                actions: [
                  if (items.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Center(
                        child: PremiumBounceButton(
                          onTap: () => onClearAll(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.accent.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              AppLocalizations.t('watch_history_clear_btn'),
                              style: AppTheme.body(
                                color: colors.isDark
                                    ? Colors.white
                                    : AppColors.accent,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(1),
                  child: Container(height: 1, color: colors.border),
                ),
              ),
              body: SafeArea(
                top: false,
                child: items.isEmpty
                    ? MascotEmptyState(
                        assetPath: 'assets/images/empty_history.webp',
                        fallbackIcon: Icons.history_toggle_off_rounded,
                        title: AppLocalizations.t('history_empty_title'),
                        subtitle: AppLocalizations.t('history_empty_subtitle'),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                        physics: const BouncingScrollPhysics(),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          return PremiumBounceButton(
                            onTap: () {
                              Navigator.of(context).pop();
                              onOpenPlayer(item);
                            },
                            child: Container(
                              decoration: BoxDecoration(
                                color: colors.card,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: colors.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Row(
                                      children: [
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          child: SizedBox(
                                            width: 56,
                                            height: 78,
                                            child: item.posterUrl.isNotEmpty
                                                ? CachedNetworkImage(
                                                    imageUrl: item.posterUrl,
                                                    fit: BoxFit.cover,
                                                    placeholder: (_, __) =>
                                                        const PosterShimmerPlaceholder(),
                                                    errorWidget: (_, __, ___) =>
                                                        Container(
                                                      color: colors.surface,
                                                      child: Icon(
                                                        Icons
                                                            .play_circle_outline_rounded,
                                                        color: colors
                                                            .secondaryText,
                                                      ),
                                                    ),
                                                  )
                                                : Container(
                                                    color: colors.surface,
                                                    child: Icon(
                                                      Icons
                                                          .play_circle_outline_rounded,
                                                      color:
                                                          colors.secondaryText,
                                                    ),
                                                  ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTheme.heading(
                                                  color: colors.primaryText,
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                item.durationSeconds > 0
                                                    ? '${AppLocalizations.tp('episode_number', {
                                                            'num':
                                                                '${item.episodeNumber}'
                                                          })} • ${item.formattedPosition} / ${WatchProgressItem.formatDurationSeconds(item.durationSeconds)}'
                                                    : '${AppLocalizations.tp('episode_number', {
                                                            'num':
                                                                '${item.episodeNumber}'
                                                          })} • ${item.formattedPosition}',
                                                style: AppTheme.body(
                                                  color: colors.secondaryText,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w500,
                                                  fontFeatures: const [
                                                    FontFeature
                                                        .tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 7),
                                              Row(
                                                children: [
                                                  const Icon(
                                                    Icons.play_arrow_rounded,
                                                    color: AppColors.accent,
                                                    size: 17,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    AppLocalizations.t(
                                                      'btn_continue',
                                                    ),
                                                    style: AppTheme.body(
                                                      color: AppColors.accent,
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: AppLocalizations.t(
                                            'watch_history_remove_tooltip',
                                          ),
                                          onPressed: () {
                                            watchHistoryState.removeFromHistory(
                                              item.animeId,
                                            );
                                          },
                                          icon: Icon(
                                            Icons.close_rounded,
                                            color: colors.secondaryText,
                                            size: 18,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  SizedBox(
                                    height: 3.5,
                                    width: double.infinity,
                                    child: LinearProgressIndicator(
                                      value: item.progress.clamp(0.02, 1.0),
                                      backgroundColor: colors.surface,
                                      valueColor:
                                          const AlwaysStoppedAnimation<Color>(
                                        AppColors.accent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            );
          },
        );
      },
    );
  }
}
