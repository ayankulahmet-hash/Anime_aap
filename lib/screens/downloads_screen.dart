import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../data/downloads_state.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/shimmer_skeleton.dart';
import '../widgets/ui_state_widgets.dart';
import 'anime_player_screen.dart';

/// Офлайн жүктеулер экраны ("Жүктелгендер")
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  int _selectedFilterIndex = 0;
  bool _autoDownloadNext = true;

  String _trDownloads(String kk, String ru, String en) {
    switch (localeNotifier.currentLanguage) {
      case 'ru':
        return ru;
      case 'en':
        return en;
      default:
        return kk;
    }
  }

  void _showNotice(String message, {bool isSuccess = true}) {
    if (!mounted) return;
    if (isSuccess) {
      AppSuccessSnackBar.show(context, message: message);
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: theme.cardColor,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.border, width: 1),
        ),
        content: Text(
          message,
          style: AppTheme.body(
            color: theme.colorScheme.onSurface,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Future<void> _confirmAndClearAll(AppPalette colors) async {
    if (downloadsState.items.isEmpty) {
      _showNotice(
        AppLocalizations.t('downloads_empty_title'),
        isSuccess: false,
      );
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Theme.of(dialogContext).cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.border, width: 1),
        ),
        title: Text(
          AppLocalizations.t('downloads_clear_all'),
          style: AppTheme.heading(
            color: colors.primaryText,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          _trDownloads(
            'Барлық жүктелген және жүктелу үстіндегі сериялар өшірілсін бе?',
            'Удалить все скачанные и текущие загрузки?',
            'Remove all downloaded and active episodes?',
          ),
          style: AppTheme.body(
            color: colors.secondaryText,
            fontSize: 13.5,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              _trDownloads('Болдырмау', 'Отмена', 'Cancel'),
              style: AppTheme.body(
                color: colors.secondaryText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              _trDownloads('Өшіру', 'Удалить', 'Delete'),
              style: AppTheme.heading(
                color: AppColors.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await downloadsState.clearAll();
      _showNotice(AppLocalizations.t('downloads_cleared_toast'));
    }
  }

  void _openOfflinePlayer(DownloadedEpisodeItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AnimePlayerScreen(
          anime: item.resolveAnimeModel(),
          animeTitle: item.animeTitle,
          episodeTitle: item.episodeTitle,
          episodeNumber: item.episodeNumber,
          thumbnailUrl: item.displayThumbnail,
          videoUrl: item.videoUrl,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        themeController,
        downloadsState,
        localeNotifier,
      ]),
      builder: (context, _) {
        final colors = AppColors.of(context);
        final activeItems = downloadsState.activeItems;
        final completedItems = downloadsState.completedItems;
        final seriesCount = completedItems.where((e) => !e.isMovie).length;
        final moviesCount = completedItems.where((e) => e.isMovie).length;

        final List<DownloadedEpisodeItem> filteredCompleted;
        if (_selectedFilterIndex == 1) {
          filteredCompleted = completedItems.where((e) => !e.isMovie).toList();
        } else if (_selectedFilterIndex == 2) {
          filteredCompleted = completedItems.where((e) => e.isMovie).toList();
        } else {
          filteredCompleted = completedItems;
        }

        return Scaffold(
          backgroundColor: colors.bg,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _buildHeader(colors),
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildDeviceStorageCard(colors),
                        const SizedBox(height: 18),
                        _buildFilterChips(
                          colors: colors,
                          allCount: completedItems.length,
                          seriesCount: seriesCount,
                          moviesCount: moviesCount,
                        ),
                        if (activeItems.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          _buildActiveSectionHeader(colors, activeItems.length),
                          const SizedBox(height: 10),
                          ...activeItems.map(
                            (item) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _buildActiveDownloadCard(colors, item),
                            ),
                          ),
                        ],
                        _buildDownloadedSectionHeader(
                          colors,
                          filteredCompleted.length,
                        ),
                        const SizedBox(height: 12),
                        if (downloadsState.items.isEmpty)
                          Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: colors.card,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: colors.border, width: 1),
                            ),
                            child: AppEmptyState(
                              icon: Icons.download_for_offline_outlined,
                              title: AppLocalizations.t('downloads_empty_title'),
                              description:
                                  AppLocalizations.t('downloads_empty_subtitle'),
                            ),
                          )
                        else if (filteredCompleted.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: colors.card,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: colors.border, width: 1),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.filter_list_off_rounded,
                                  color: colors.secondaryText,
                                  size: 32,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _trDownloads(
                                    'Бұл санатта жүктелген бөлімдер жоқ',
                                    'В этой категории нет скачанных серий',
                                    'No downloaded episodes in this filter',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: AppTheme.body(
                                    color: colors.secondaryText,
                                    fontSize: 13.5,
                                  ),
                                ),
                                if (_selectedFilterIndex != 0) ...[
                                  const SizedBox(height: 12),
                                  PremiumBounceButton(
                                    onTap: () =>
                                        setState(() => _selectedFilterIndex = 0),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.secondarySurface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: colors.border,
                                          width: 1,
                                        ),
                                      ),
                                      child: Text(
                                        _trDownloads(
                                          'Барлығын көрсету',
                                          'Показать все',
                                          'Show all',
                                        ),
                                        style: AppTheme.body(
                                          color: colors.primaryText,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          )
                        else
                          ...filteredCompleted.map(
                            (item) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _buildCompletedDownloadCard(colors, item),
                            ),
                          ),
                        _buildDownloadSettingsCard(colors),
                      ],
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

  Widget _buildHeader(AppPalette colors) {
    final canPop = Navigator.of(context).canPop();
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: colors.bg,
        border: Border(
          bottom: BorderSide(color: colors.border, width: 1),
        ),
      ),
      child: Row(
        children: [
          if (canPop)
            PremiumBounceButton(
              onTap: () => Navigator.of(context).maybePop(),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.secondarySurface,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: colors.border, width: 1),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: colors.primaryText,
                  size: 16,
                ),
              ),
            )
          else
            const SizedBox(width: 4),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              AppLocalizations.t('downloads_title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.heading(
                color: colors.primaryText,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (downloadsState.items.isNotEmpty)
            PremiumBounceButton(
              onTap: () => _confirmAndClearAll(colors),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: colors.secondarySurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.border, width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.delete_sweep_outlined,
                      color: AppColors.accent,
                      size: 16,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      AppLocalizations.t('downloads_clear_all'),
                      style: AppTheme.body(
                        color: colors.primaryText,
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
    );
  }

  /// Құрылғы жады карточкасы
  Widget _buildDeviceStorageCard(AppPalette colors) {
    final totalUsedMb = downloadsState.totalUsedMb;
    const double cacheBudgetMb = 16384.0; // 16 GB визуалды кэш шегі
    final double ratio = totalUsedMb <= 0
        ? 0.0
        : (totalUsedMb / cacheBudgetMb).clamp(0.03, 1.0);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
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
                  color: AppColors.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.accent.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.sd_storage_rounded,
                  color: AppColors.accent,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.t('downloads_storage_title'),
                      style: AppTheme.heading(
                        color: colors.primaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${AppLocalizations.t('downloads_used_label')}${downloadsState.formattedTotalSize}',
                      style: AppTheme.body(
                        color: colors.secondaryText,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              PremiumBounceButton(
                onTap: () => _confirmAndClearAll(colors),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: colors.secondarySurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.border, width: 1),
                  ),
                  child: Text(
                    AppLocalizations.t('downloads_free_up_btn'),
                    style: AppTheme.body(
                      color: colors.primaryText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 7,
              backgroundColor: colors.border,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accent),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Arigato Offline (${downloadsState.formattedTotalSize})',
                    style: AppTheme.body(
                      color: colors.secondaryText,
                      fontSize: 11.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              Text(
                '${downloadsState.completedItems.length} ${_trDownloads('дайын', 'готово', 'ready')} • ${downloadsState.activeItems.length} ${_trDownloads('жүктелуде', 'активных', 'active')}',
                style: AppTheme.body(
                  color: colors.secondaryText,
                  fontSize: 11.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Санат сүзгілері ("Барлығы", "Сериалдар", "Фильмдер")
  Widget _buildFilterChips({
    required AppPalette colors,
    required int allCount,
    required int seriesCount,
    required int moviesCount,
  }) {
    final filters = [
      '${_trDownloads('Барлығы', 'Все', 'All')} ($allCount)',
      '${_trDownloads('Сериалдар', 'Сериалы', 'Series')} ($seriesCount)',
      '${AppLocalizations.t('downloads_filter_movies')} ($moviesCount)',
    ];

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: filters.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final isSelected = _selectedFilterIndex == index;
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
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: AppColors.accent.withValues(alpha: 0.35),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(
                filters[index],
                style: AppTheme.body(
                  color: AppColors.buttonText,
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildActiveSectionHeader(AppPalette colors, int count) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          AppLocalizations.t('downloads_in_progress'),
          style: AppTheme.heading(
            color: colors.primaryText,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: AppColors.accent.withValues(alpha: 0.4),
              width: 1,
            ),
          ),
          child: Text(
            '$count',
            style: AppTheme.body(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  /// Белсенді жүктелу карточкасы
  Widget _buildActiveDownloadCard(
    AppPalette colors,
    DownloadedEpisodeItem item,
  ) {
    final percent = (item.progress * 100).clamp(0, 100).round();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 52,
                  height: 68,
                  child: item.displayThumbnail.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: item.displayThumbnail,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => const PosterShimmerPlaceholder(
                            width: 52,
                            height: 68,
                          ),
                          errorWidget: (_, __, ___) => Container(
                            color: colors.secondarySurface,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.downloading_rounded,
                              color: colors.primaryText,
                              size: 22,
                            ),
                          ),
                        )
                      : Container(
                          color: colors.secondarySurface,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.downloading_rounded,
                            color: colors.primaryText,
                            size: 22,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: item.isPaused
                                ? colors.secondarySurface
                                : AppColors.accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: item.isPaused
                                  ? colors.border
                                  : AppColors.accent.withValues(alpha: 0.45),
                              width: 1,
                            ),
                          ),
                          child: Text(
                            item.isPaused
                                ? AppLocalizations.t('downloads_status_paused')
                                : AppLocalizations.t(
                                    'downloads_status_downloading',
                                  ),
                            style: AppTheme.body(
                              color: colors.primaryText,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            item.quality,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(
                              color: colors.secondaryText,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      item.animeTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.heading(
                        color: colors.primaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${item.episodeNumber}-${_trDownloads('бөлім', 'серия', 'ep')} • ${item.episodeTitle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
                onTap: () => downloadsState.togglePause(item.id),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: colors.secondarySurface,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.border, width: 1),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    item.isPaused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                    color: colors.primaryText,
                    size: 17,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PremiumBounceButton(
                onTap: () async {
                  await downloadsState.removeDownload(item.id);
                  _showNotice(
                    AppLocalizations.tp(
                      'downloads_removed_item_toast',
                      {'title': item.animeTitle},
                    ),
                  );
                },
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: colors.secondarySurface,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.border, width: 1),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.close_rounded,
                    color: colors.primaryText,
                    size: 17,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: item.progress.clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: colors.border,
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppColors.accent,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                item.formattedDownloadedMb,
                style: AppTheme.body(
                  color: colors.secondaryText,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                '$percent%',
                style: AppTheme.body(
                  color: colors.primaryText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Жүктелген анимелер бөлімінің тақырыбы
  Widget _buildDownloadedSectionHeader(AppPalette colors, int count) {
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            AppLocalizations.t('downloads_completed_section'),
            style: AppTheme.heading(
              color: colors.primaryText,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            '$count ${_trDownloads('бөлім', 'серий', 'ep.')}',
            style: AppTheme.body(
              color: colors.secondaryText,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  /// Дайын жүктелген серия карточкасы
  Widget _buildCompletedDownloadCard(
    AppPalette colors,
    DownloadedEpisodeItem item,
  ) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 82,
              height: 114,
              child: item.displayThumbnail.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: item.displayThumbnail,
                      width: 82,
                      height: 114,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const PosterShimmerPlaceholder(
                        width: 82,
                        height: 114,
                      ),
                      errorWidget: (_, __, ___) => Container(
                        color: colors.secondarySurface,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.movie_outlined,
                          color: colors.secondaryText,
                        ),
                      ),
                    )
                  : Container(
                      color: colors.secondarySurface,
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.movie_outlined,
                        color: colors.secondaryText,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.quality,
                        style: AppTheme.body(
                          color: AppColors.success,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.secondarySurface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: colors.border, width: 1),
                      ),
                      child: Text(
                        item.formattedSize,
                        style: AppTheme.body(
                          color: colors.primaryText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const Spacer(),
                    PremiumBounceButton(
                      onTap: () async {
                        await downloadsState.removeDownload(item.id);
                        _showNotice(
                          AppLocalizations.tp(
                            'downloads_removed_item_toast',
                            {'title': item.animeTitle},
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          color: colors.secondaryText,
                          size: 19,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  item.animeTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.heading(
                    color: colors.primaryText,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.episodeNumber}-${_trDownloads('бөлім', 'серия', 'ep')} • ${item.episodeTitle}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(
                    color: colors.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (item.dubbing.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.dubbing,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(
                      color: colors.secondaryText.withValues(alpha: 0.8),
                      fontSize: 11,
                    ),
                  ),
                ],
                const SizedBox(height: 11),
                PremiumBounceButton(
                  onTap: () => _openOfflinePlayer(item),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentBtn,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.play_arrow_outlined,
                          color: AppColors.buttonText,
                          size: 17,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          AppLocalizations.t('downloads_watch_offline'),
                          style: AppTheme.heading(
                            color: AppColors.buttonText,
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
          ),
        ],
      ),
    );
  }

  /// Жүктеу баптаулары
  Widget _buildDownloadSettingsCard(AppPalette colors) {
    return Container(
      margin: const EdgeInsets.only(top: 22),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.tune_rounded,
                color: colors.primaryText,
                size: 19,
              ),
              const SizedBox(width: 8),
              Text(
                AppLocalizations.t('downloads_settings_title'),
                style: AppTheme.heading(
                  color: colors.primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.t('downloads_auto_next_title'),
                      style: AppTheme.heading(
                        color: colors.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      AppLocalizations.t('downloads_auto_next_desc'),
                      style: AppTheme.body(
                        color: colors.secondaryText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Transform.scale(
                scale: 0.85,
                alignment: Alignment.centerRight,
                child: CupertinoSwitch(
                  value: _autoDownloadNext,
                  activeTrackColor: AppColors.accent,
                  onChanged: (value) {
                    setState(() => _autoDownloadNext = value);
                  },
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Divider(color: colors.border, height: 1),
          ),
          PremiumBounceButton(
            onTap: () => _showNotice(
              AppLocalizations.t('downloads_quality_toast'),
              isSuccess: false,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppLocalizations.t('downloads_quality_title'),
                        style: AppTheme.heading(
                          color: colors.primaryText,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        AppLocalizations.t('downloads_quality_value'),
                        style: AppTheme.body(
                          color: colors.secondaryText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppLocalizations.t('downloads_change_btn'),
                      style: AppTheme.body(
                        color: colors.primaryText,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: colors.secondaryText,
                      size: 16,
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
