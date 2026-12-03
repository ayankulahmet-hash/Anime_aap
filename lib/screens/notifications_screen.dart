import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../data/api_service.dart';
import '../data/bookmark_state.dart';
import '../widgets/arigato_header.dart';
import '../widgets/mascot_empty_state.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/shimmer_skeleton.dart';
import 'main_shell.dart';

/// Хабарламалар экраны (Notifications Screen) — PDF дизайны мен қосымшаның
/// премиум стилі негізінде жасалған (Түнгі және Күндізгі режимді қолдайды).
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

enum _NotificationActionType {
  watchEpisode,
  trailer,
  durationInfo,
  premiumBadges,
  addToCalendar,
  commentQuote,
  systemUpdated,
}

class _NotificationItemData {
  const _NotificationItemData({
    required this.id,
    required this.section,
    required this.tag,
    required this.timeAgo,
    required this.title,
    required this.description,
    required this.actionType,
    this.isPrimaryTag = false,
    this.posterUrl,
    this.episodeBadge,
    this.hasUnreadDot = false,
  });

  final int id;
  final String section; // 'БҮГІН', 'КЕШЕ', 'ОСЫ АПТАДА'
  final String tag;
  final String timeAgo;
  final String title;
  final String description;
  final _NotificationActionType actionType;
  final bool isPrimaryTag;
  final String? posterUrl;
  final String? episodeBadge;
  final bool hasUnreadDot;
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  int _selectedFilterIndex = 0;
  List<Map<String, dynamic>> _adminNotifications = const [];

  @override
  void initState() {
    super.initState();
    _loadServerNotifications();
  }

  Future<void> _loadServerNotifications() async {
    final items = await ApiService.fetchNotifications();
    if (!mounted || items.isEmpty) return;
    setState(() {
      _adminNotifications = items;
    });
  }

  List<({String label, String? count})> _getFilters(int count) => [
    (label: AppLocalizations.t('notifications_tab_all'), count: count > 0 ? '$count' : null),
    (label: AppLocalizations.t('notifications_tab_episodes'), count: count > 0 ? '$count' : null),
    (label: AppLocalizations.t('notifications_tab_system'), count: null),
    (label: AppLocalizations.t('notifications_tab_alerts'), count: null),
  ];

  List<_NotificationItemData> _buildNotificationsFromSaved(
    List<AnimeModel> ongoingList,
  ) {
    final List<_NotificationItemData> combined = [];

    for (int i = 0; i < _adminNotifications.length; i++) {
      final n = _adminNotifications[i];
      combined.add(
        _NotificationItemData(
          id: 9000 + i,
          section: 'TODAY',
          tag: (n['tag'] ?? AppLocalizations.t('notif_badge_system')).toString(),
          isPrimaryTag: true,
          timeAgo: AppLocalizations.t('notifications_time_15m'),
          title: (n['title'] ?? '').toString(),
          description: (n['message'] ?? '').toString(),
          actionType: _NotificationActionType.systemUpdated,
          posterUrl: n['posterUrl']?.toString(),
          hasUnreadDot: true,
        ),
      );
    }

    combined.addAll(List.generate(ongoingList.length, (index) {
      final anime = ongoingList[index];
      return _NotificationItemData(
        id: int.tryParse(anime.id) ?? index + 1,
        section: 'TODAY',
        tag: AppLocalizations.t('notifications_tag_new_ep'),
        isPrimaryTag: true,
        timeAgo: AppLocalizations.t('notifications_time_15m'),
        title: anime.displayTitle(),
        description: AppLocalizations.t('notifications_desc_new_ep'),
        actionType: _NotificationActionType.watchEpisode,
        posterUrl: anime.imageUrl,
        episodeBadge: AppLocalizations.t('notifications_badge_new_ep'),
        hasUnreadDot: true,
      );
    }));

    return combined;
  }

  void _showNotice(String message) {
    final colors = AppColors.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: AppTheme.body(color: colors.primaryText),
          ),
          backgroundColor: colors.card,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1400),
        ),
      );
  }

  List<_NotificationItemData> _itemsForSection(
    List<_NotificationItemData> allItems,
    String section,
  ) {
    return allItems.where((item) {
      if (item.section != section) return false;
      if (_selectedFilterIndex == 1) {
        return item.posterUrl != null; // Жаңа бөлімдер
      }
      if (_selectedFilterIndex == 2) {
        return item.posterUrl == null; // Жүйелік
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, _, __) {
        final theme = Theme.of(context);
        final colors = AppColors.of(context);

        return Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          body: ValueListenableBuilder<List<AnimeModel>>(
            valueListenable: savedAnimeNotifier,
            builder: (context, savedList, _) {
              final ongoingSaved = savedList.where((a) {
                final s = (a.status ?? '').toUpperCase();
                return s == 'RELEASING' || s.contains('ONGOING');
              }).toList();

              if (ongoingSaved.isEmpty && _adminNotifications.isEmpty) {
                return CustomScrollView(
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    ArigatoHeader(title: AppLocalizations.t('nav_notifications')),
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: MascotEmptyState(
                        assetPath: 'assets/images/empty_notifications.gif',
                        fallbackIcon: Icons.notifications_none_rounded,
                        title: AppLocalizations.t('notifications_empty_title'),
                        subtitle:
                            AppLocalizations.t('notifications_empty_subtitle'),
                        actionLabel: AppLocalizations.t('saved_empty_cta_home'),
                        onAction: () {
                          if (Navigator.canPop(context)) {
                            Navigator.of(context).pop();
                          }
                          MainShell.switchToTab(0);
                        },
                      ),
                    ),
                  ],
                );
              }

              final allNotifications =
                  _buildNotificationsFromSaved(ongoingSaved);
              final todayItems = _itemsForSection(allNotifications, 'TODAY');
              final yesterdayItems =
                  _itemsForSection(allNotifications, 'YESTERDAY');
              final weekItems = _itemsForSection(allNotifications, 'WEEK');

              return CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  ArigatoHeader(title: AppLocalizations.t('nav_notifications')),

                  // Негізгі айналдырмалы мазмұн
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 120),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 16),

                          // 2. Көлденең сүзгі чиптері
                          _buildFilterChips(colors, allNotifications.length),

                          const SizedBox(height: 16),

                          // 3. Негізгі хабарламалар тізімі
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Ақпараттық баннер ("Жаңа хабарландырулар" + "Тазарту")
                                PremiumEntrance(
                                  child: _buildSummaryBanner(colors),
                                ),

                                const SizedBox(height: 22),

                                // БҮГІН бөлімі
                                if (todayItems.isNotEmpty) ...[
                                  _buildDateSectionHeader(
                                    colors: colors,
                                    title: AppLocalizations.t(
                                      'notifications_section_today',
                                    ),
                                    countText: AppLocalizations.tp(
                                      'notifications_count_label',
                                      {'count': '${todayItems.length}'},
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  for (int i = 0; i < todayItems.length; i++)
                                    PremiumEntrance(
                                      delay: Duration(milliseconds: i * 35),
                                      child: _buildNotificationCard(
                                        todayItems[i],
                                        colors,
                                      ),
                                    ),
                                  const SizedBox(height: 12),
                                ],

                                // КЕШЕ бөлімі
                                if (yesterdayItems.isNotEmpty) ...[
                                  _buildDateSectionHeader(
                                    colors: colors,
                                    title: AppLocalizations.t(
                                      'notifications_section_yesterday',
                                    ),
                                    countText: AppLocalizations.tp(
                                      'notifications_count_label',
                                      {'count': '${yesterdayItems.length}'},
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  for (int i = 0;
                                      i < yesterdayItems.length;
                                      i++)
                                    PremiumEntrance(
                                      delay: Duration(
                                        milliseconds: (i + 1) * 35,
                                      ),
                                      child: _buildNotificationCard(
                                        yesterdayItems[i],
                                        colors,
                                      ),
                                    ),
                                  const SizedBox(height: 12),
                                ],

                                // ОСЫ АПТАДА бөлімі
                                if (weekItems.isNotEmpty) ...[
                                  _buildDateSectionHeader(
                                    colors: colors,
                                    title: AppLocalizations.t(
                                      'notifications_section_week',
                                    ),
                                    countText: AppLocalizations.tp(
                                      'notifications_count_label',
                                      {'count': '${weekItems.length}'},
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  for (int i = 0; i < weekItems.length; i++)
                                    PremiumEntrance(
                                      delay: Duration(
                                        milliseconds: (i + 2) * 35,
                                      ),
                                      child: _buildNotificationCard(
                                        weekItems[i],
                                        colors,
                                      ),
                                    ),
                                ],

                                if (todayItems.isEmpty &&
                                    yesterdayItems.isEmpty &&
                                    weekItems.isEmpty)
                                  MascotEmptyState(
                                    assetPath:
                                        'assets/images/empty_notifications.gif',
                                    fallbackIcon:
                                        Icons.notifications_none_rounded,
                                    title: AppLocalizations.t(
                                      'notifications_empty_title',
                                    ),
                                    subtitle: AppLocalizations.t(
                                      'notifications_empty_subtitle',
                                    ),
                                  ),

                                const SizedBox(height: 12),

                                // Төменгі қорытынды мәтін
                                _buildFooter(colors),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }


  /// 2. Көлденең сүзгі чиптері
  Widget _buildFilterChips(AppPalette colors, [int totalCount = 0]) {
    final filters = _getFilters(totalCount);
    return SizedBox(
      height: 40,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: filters.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final isSelected = _selectedFilterIndex == index;
          final filter = filters[index];

          return PremiumBounceButton(
            onTap: () => setState(() => _selectedFilterIndex = index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.accentBtn
                    : colors.secondarySurface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: isSelected ? AppColors.accentBtn : colors.border,
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    filter.label,
                    style: AppTheme.body(
                      color: isSelected ? Colors.white : colors.primaryText,
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  if (filter.count != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Colors.white
                            : AppColors.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        filter.count!,
                        style: AppTheme.body(
                          color: isSelected
                              ? AppColors.accentBtn
                              : AppColors.buttonText,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// "Жаңа хабарландырулар" жоғарғы ақпараттық карточкасы
  Widget _buildSummaryBanner(AppPalette colors) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: colors.secondarySurface,
              shape: BoxShape.circle,
              border: Border.all(
                color: colors.border,
                width: 1,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.notifications_active_outlined,
              color: colors.primaryText,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.t('notifications_summary_title'),
                  style: AppTheme.heading(
                    color: colors.primaryText,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  AppLocalizations.t('notifications_summary_subtitle'),
                  style: AppTheme.body(
                    color: colors.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PremiumBounceButton(
            onTap: () => _showNotice(
              AppLocalizations.t('notifications_cleared_toast'),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: colors.secondarySurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.border,
                  width: 1,
                ),
              ),
              child: Text(
                AppLocalizations.t('action_reset'),
                style: AppTheme.body(
                  color: colors.primaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 3. Уақыт бөлімінің тақырыбы
  Widget _buildDateSectionHeader({
    required AppPalette colors,
    required String title,
    required String countText,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: AppTheme.heading(
            color: colors.secondaryText,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          countText,
          style: AppTheme.body(
            color: colors.secondaryText,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  /// 4. Хабарлама карточкасы (Әмбебап компонент)
  Widget _buildNotificationCard(
    _NotificationItemData item,
    AppPalette colors,
  ) {
    final hasPoster = item.posterUrl != null;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Сол жақ: Постер немесе Жүйелік иконка
          if (hasPoster)
            _buildPosterThumbnail(item, colors)
          else
            _buildSystemIconBox(item, colors),

          const SizedBox(width: 12),

          // Оң жақ: Мета, Тақырып, Сипаттама, Әрекет (Action)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Жоғарғы мета қатары (Тег + Уақыты)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: item.isPrimaryTag ? 7 : 0,
                        vertical: item.isPrimaryTag ? 2.5 : 0,
                      ),
                      decoration: item.isPrimaryTag
                          ? BoxDecoration(
                              color: colors.secondarySurface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: colors.border,
                                width: 1,
                              ),
                            )
                          : null,
                      child: Text(
                        item.tag,
                        style: AppTheme.body(
                          color: item.isPrimaryTag
                              ? colors.primaryText
                              : colors.secondaryText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      item.timeAgo,
                      style: AppTheme.body(
                        color: colors.secondaryText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                        fontFeatures: const [
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 6),

                // Негізгі тақырып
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

                // Сипаттама мәтіні
                Text(
                  item.description,
                  style: AppTheme.body(
                    color: colors.secondaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    height: 1.38,
                  ),
                ),

                const SizedBox(height: 12),

                // Төменгі динамикалық әрекет (Bottom Action Area)
                _buildCardActionArea(item, colors),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Аниме постерінің миниатюрасы (R_inner = R_outer - P = 16 - 10 = 6)
  Widget _buildPosterThumbnail(
    _NotificationItemData item,
    AppPalette colors,
  ) {
    final isWatchCard =
        item.actionType == _NotificationActionType.watchEpisode;
    final width = isWatchCard ? 90.0 : 80.0;
    final height = isWatchCard ? 120.0 : 94.0;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.secondarySurface,
        borderRadius: BorderRadius.circular(6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.network(
            item.posterUrl!,
            fit: BoxFit.cover,
            loadingBuilder: (_, child, progress) => progress == null
                ? child
                : const PosterShimmerPlaceholder(),
            errorBuilder: (_, __, ___) =>
                ColoredBox(color: colors.secondarySurface),
          ),
          if (item.hasUnreadDot)
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.bg, width: 1.5),
                ),
              ),
            ),
          if (item.episodeBadge != null)
            Positioned(
              right: 5,
              bottom: 5,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  item.episodeBadge!,
                  style: AppTheme.body(
                    color: Colors.white,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Жүйелік / Қауымдастық хабарламаларының сол жақ иконкасы
  Widget _buildSystemIconBox(
    _NotificationItemData item,
    AppPalette colors,
  ) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: colors.secondarySurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.notifications_none_rounded,
        color: colors.primaryText,
        size: 21,
      ),
    );
  }

  /// Хабарлама түріне қарай төменгі әрекет блогы
  Widget _buildCardActionArea(
    _NotificationItemData item,
    AppPalette colors,
  ) {
    switch (item.actionType) {
      case _NotificationActionType.watchEpisode:
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.subtitles_outlined,
                  color: colors.secondaryText,
                  size: 15,
                ),
                const SizedBox(width: 5),
                Text(
                  'QazDub • 1080p',
                  style: AppTheme.body(
                    color: colors.secondaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            PremiumBounceButton(
              onTap: () => _showNotice(
                AppLocalizations.tp(
                  'notifications_playing_ep_toast',
                  {'title': item.title},
                ),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentBtn,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.play_arrow_rounded,
                      color: AppColors.buttonText,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      AppLocalizations.t('notifications_action_watch'),
                      style: AppTheme.heading(
                        color: AppColors.buttonText,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );

      case _NotificationActionType.trailer:
        return PremiumBounceButton(
          onTap: () => _showNotice(
            AppLocalizations.t('notifications_trailer_toast'),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.play_circle_outline_rounded,
                color: colors.primaryText,
                size: 16,
              ),
              const SizedBox(width: 6),
              Text(
                AppLocalizations.t('notifications_action_trailer'),
                style: AppTheme.body(
                  color: colors.primaryText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );

      case _NotificationActionType.durationInfo:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.access_time_rounded,
              color: colors.secondaryText,
              size: 15,
            ),
            const SizedBox(width: 6),
            Text(
              AppLocalizations.t('notifications_ep_duration'),
              style: AppTheme.body(
                color: colors.secondaryText,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        );

      case _NotificationActionType.premiumBadges:
        return Row(
          children: [
            _buildOutlineChip('4K Ultra HD', colors),
            const SizedBox(width: 8),
            _buildOutlineChip(
              AppLocalizations.t('notifications_badge_ad_free'),
              colors,
            ),
          ],
        );

      case _NotificationActionType.addToCalendar:
        return PremiumBounceButton(
          onTap: () => _showNotice(
            AppLocalizations.t('notifications_calendar_toast'),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.calendar_today_outlined,
                color: colors.secondaryText,
                size: 14,
              ),
              const SizedBox(width: 6),
              Text(
                AppLocalizations.t('notifications_action_calendar'),
                style: AppTheme.body(
                  color: colors.secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        );

      case _NotificationActionType.commentQuote:
        return Row(
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              color: colors.secondaryText,
              size: 14,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                AppLocalizations.t('notifications_comment_quote'),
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
        );

      case _NotificationActionType.systemUpdated:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_rounded,
              color: colors.primaryText,
              size: 15,
            ),
            const SizedBox(width: 6),
            Text(
              AppLocalizations.t('notifications_system_updated'),
              style: AppTheme.body(
                color: colors.primaryText,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        );
    }
  }

  Widget _buildOutlineChip(String label, AppPalette colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: colors.secondarySurface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
      ),
      child: Text(
        label,
        style: AppTheme.body(
          color: colors.primaryText,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// 5. Төменгі қорытынды жазу ("Барлық хабарламалар көрсетілді")
  Widget _buildFooter(AppPalette colors) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.done_all_rounded,
              color: colors.secondaryText,
              size: 16,
            ),
            const SizedBox(width: 6),
            Text(
              AppLocalizations.t('notifications_footer_all_shown'),
              style: AppTheme.body(
                color: colors.secondaryText,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
