import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../models/anime_model.dart';
import '../utils/arigato_motion.dart';
import '../utils/platform_layout.dart';
import 'premium_bounce_button.dart';
import 'shimmer_skeleton.dart';

/// Басты бет — «Апталық онгоинг кестесі»:
/// `Дс..Жс` капсула табтары, «Танымал анимелермен» бірдей `2:3` постер өлшемі,
/// күңгірт жартылай мөлдір уақыт белгішесі, біркелкі биіктіктегі атау жолы.
class WeeklyScheduleSection extends StatefulWidget {
  const WeeklyScheduleSection({
    super.key,
    required this.horizontalPadding,
    required this.onAnimeTap,
  });

  final double horizontalPadding;
  final ValueChanged<AnimeModel> onAnimeTap;

  @override
  State<WeeklyScheduleSection> createState() => _WeeklyScheduleSectionState();
}

class _WeeklyScheduleSectionState extends State<WeeklyScheduleSection> {
  static const List<({String apiKey, String labelKey})> _days = [
    (apiKey: 'monday', labelKey: 'day_mon_short'),
    (apiKey: 'tuesday', labelKey: 'day_tue_short'),
    (apiKey: 'wednesday', labelKey: 'day_wed_short'),
    (apiKey: 'thursday', labelKey: 'day_thu_short'),
    (apiKey: 'friday', labelKey: 'day_fri_short'),
    (apiKey: 'saturday', labelKey: 'day_sat_short'),
    (apiKey: 'sunday', labelKey: 'day_sun_short'),
  ];

  late int _selectedDayIndex;
  final Map<String, List<AnimeModel>> _dayCache = {};
  bool _isLoading = true;
  bool _initialLoadFailedOrEmpty = false;

  @override
  void initState() {
    super.initState();
    _selectedDayIndex = (DateTime.now().weekday - 1).clamp(0, 6);
    unawaited(_loadDay(_days[_selectedDayIndex].apiKey, isInitial: true));
  }

  Future<void> _loadDay(String dayKey, {bool isInitial = false}) async {
    if (_dayCache.containsKey(dayKey)) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
      });
    }

    try {
      final items = await AnimeRepository.fetchDaySchedule(dayKey);
      if (!mounted) return;
      setState(() {
        _dayCache[dayKey] = items;
        _isLoading = false;
        if (isInitial && items.isEmpty) {
          _initialLoadFailedOrEmpty = true;
        } else if (items.isNotEmpty) {
          _initialLoadFailedOrEmpty = false;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _dayCache[dayKey] = const [];
        _isLoading = false;
        if (isInitial) {
          _initialLoadFailedOrEmpty = true;
        }
      });
    }
  }

  void _selectDay(int idx) {
    if (idx == _selectedDayIndex) return;
    setState(() {
      _selectedDayIndex = idx;
    });
    unawaited(_loadDay(_days[idx].apiKey));
  }

  String _formatBroadcastTime(AnimeModel anime) {
    final direct = (anime.broadcastTimeAlmaty ?? '').trim();
    if (direct.isNotEmpty) return direct;
    final next = anime.nextAiring;
    if (next != null && next.airingAt > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch(next.airingAt * 1000)
          .toLocal();
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    if (_initialLoadFailedOrEmpty &&
        _dayCache.values.every((list) => list.isEmpty)) {
      return const SizedBox.shrink();
    }

    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final colors = AppColors.of(context);
    final String activeDayKey = _days[_selectedDayIndex].apiKey;
    final List<AnimeModel> items = _dayCache[activeDayKey] ?? const [];
    // «Танымал анимелер» қатарымен дәл бірдей постер ені мен 2:3 биіктігі
    final double cardW = Responsive.horizontalPosterWidth(context);
    final double posterH = cardW * 1.5;
    // Тұрақты 2 жолдық атау аймағы (38px) + үсті/асты тыныс (12px)
    final double listH = posterH + 58.0;
    final int memCacheW = (cardW * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(240, 420);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
          child: Text(
            context.tr('home_weekly_schedule'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.montserrat(
              color: colors.primaryText,
              fontSize: isMobile ? 19 : 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Дс | Сс | Ср | Бс | Жм | Сб | Жс капсула табтары
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
            itemCount: _days.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final bool isSelected = index == _selectedDayIndex;
              return PremiumBounceButton(
                onTap: () => _selectDay(index),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF910029)
                        : colors.card,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF910029)
                          : colors.border,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    context.tr(_days[index].labelKey),
                    style: GoogleFonts.montserrat(
                      color: isSelected ? Colors.white : colors.secondaryText,
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),

        SizedBox(
          height: listH,
          child: ArigatoContentSwitch(
            switchKey: '${activeDayKey}_$_isLoading',
            child: _isLoading
                ? ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.horizontalPadding,
                      vertical: 6,
                    ),
                    itemCount: 7,
                    separatorBuilder: (_, __) => SizedBox(
                      width: isMobile ? 14 : 16,
                    ),
                    itemBuilder: (_, __) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PosterShimmerPlaceholder(
                          width: cardW,
                          height: posterH,
                          borderRadius: BorderRadius.zero,
                        ),
                        const SizedBox(height: 8),
                        ShimmerBox(
                          width: cardW * 0.78,
                          height: 12,
                        ),
                      ],
                    ),
                  )
                : items.isEmpty
                    ? Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: widget.horizontalPadding,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            context.tr('empty_section_subtitle'),
                            style: GoogleFonts.lato(
                              color: colors.secondaryText,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      )
                    : Stack(
                      children: [
                        ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.symmetric(
                            horizontal: widget.horizontalPadding,
                            vertical: 6,
                          ),
                          itemCount: items.length,
                          separatorBuilder: (_, __) => SizedBox(
                            width: isMobile ? 14 : 16,
                          ),
                          itemBuilder: (context, index) {
                            final anime = items[index];
                            final String posterUrl = ApiService.webSafeImageUrl(
                              anime.posterUrl.trim(),
                            );
                            final String timeText = _formatBroadcastTime(anime);
                            return _SchedulePosterCard(
                              anime: anime,
                              posterUrl: posterUrl,
                              timeText: timeText,
                              cardW: cardW,
                              posterH: posterH,
                              memCacheW: memCacheW,
                              isMobile: isMobile,
                              textColor: colors.primaryText,
                              onTap: () => widget.onAnimeTap(anime),
                            );
                          },
                        ),
                        if (!isMobile)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            right: 0,
                            width: 56,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    colors: [
                                      Colors.transparent,
                                      Theme.of(context)
                                          .scaffoldBackgroundColor
                                          .withValues(alpha: 0.90),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
          ),
        ),
      ],
    );
  }
}

class _SchedulePosterCard extends StatefulWidget {
  const _SchedulePosterCard({
    required this.anime,
    required this.posterUrl,
    required this.timeText,
    required this.cardW,
    required this.posterH,
    required this.memCacheW,
    required this.isMobile,
    required this.textColor,
    required this.onTap,
  });

  final AnimeModel anime;
  final String posterUrl;
  final String timeText;
  final double cardW;
  final double posterH;
  final int memCacheW;
  final bool isMobile;
  final Color textColor;
  final VoidCallback onTap;

  @override
  State<_SchedulePosterCard> createState() => _SchedulePosterCardState();
}

class _SchedulePosterCardState extends State<_SchedulePosterCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.cardW,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: widget.cardW,
                height: widget.posterH,
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.zero,
                  border: Border.all(
                    color: _hovered
                        ? const Color(0xFF910029)
                        : Colors.white10,
                    width: _hovered ? 1.5 : 1.0,
                  ),
                ),
                clipBehavior: Clip.hardEdge,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (widget.posterUrl.isNotEmpty)
                      AnimatedScale(
                        scale: _hovered ? 1.04 : 1.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: CachedNetworkImage(
                          imageUrl: widget.posterUrl,
                          fit: BoxFit.cover,
                          alignment: const Alignment(0.0, -0.25),
                          memCacheWidth: widget.memCacheW,
                          filterQuality: FilterQuality.medium,
                          fadeInDuration: const Duration(milliseconds: 200),
                          placeholder: (_, __) =>
                              const PosterShimmerPlaceholder(),
                          errorWidget: (_, __, ___) =>
                              const ColoredBox(color: Color(0xFF141418)),
                        ),
                      ),
                    if (widget.timeText.isNotEmpty)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: Colors.white24,
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            widget.timeText,
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              // Біркелкі 2 жолдық биіктік — 1 және 2 жолды атаулар бір түзу бойында тұрады
              SizedBox(
                height: 34,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    widget.anime.displayTitle(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.lato(
                      color: widget.textColor,
                      fontSize: widget.isMobile ? 12.5 : 13.5,
                      fontWeight: FontWeight.w700,
                      height: 1.24,
                    ),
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
