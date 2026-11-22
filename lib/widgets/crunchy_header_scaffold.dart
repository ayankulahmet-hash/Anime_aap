import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../data/bookmark_state.dart';
import '../screens/notifications_screen.dart';
import 'premium_bounce_button.dart';

/// Crunchyroll стиліндегі 3 күйлі біртұтас жоғарғы панель мен құрылым (CrunchyHeaderScaffold).
class CrunchyHeaderScaffold extends StatefulWidget {
  const CrunchyHeaderScaffold({
    super.key,
    required this.body,
    this.title,
    this.showBackButton = false,
    this.onBackTap,
    this.customLeading,
    this.customActions,
    this.bottomBar,
    this.backgroundColor,
  });

  final Widget body;
  final String? title;
  final bool showBackButton;
  final VoidCallback? onBackTap;
  final Widget? customLeading;
  final List<Widget>? customActions;
  final Widget? bottomBar;
  final Color? backgroundColor;

  @override
  State<CrunchyHeaderScaffold> createState() => _CrunchyHeaderScaffoldState();
}

class _CrunchyHeaderScaffoldState extends State<CrunchyHeaderScaffold> {
  bool _isVisible = true;
  bool _isMidPage = false;

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth == 0) {
      final offset = notification.metrics.pixels;
      final isAtTop = offset <= 15;

      if (isAtTop) {
        if (!_isVisible || _isMidPage) {
          setState(() {
            _isVisible = true;
            _isMidPage = false;
          });
        }
      } else {
        if (!_isMidPage) {
          setState(() {
            _isMidPage = true;
          });
        }

        if (notification is UserScrollNotification) {
          if (notification.direction == ScrollDirection.reverse) {
            if (_isVisible) {
              setState(() => _isVisible = false);
            }
          } else if (notification.direction == ScrollDirection.forward) {
            if (!_isVisible) {
              setState(() => _isVisible = true);
            }
          }
        } else if (notification is ScrollUpdateNotification) {
          if (notification.scrollDelta != null) {
            if (notification.scrollDelta! < -5.0) {
              if (!_isVisible) {
                setState(() => _isVisible = true);
              }
            } else if (notification.scrollDelta! > 5.0) {
              if (_isVisible) {
                setState(() => _isVisible = false);
              }
            }
          }
        }
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppColors.of(context);
    final scaffoldBg = widget.backgroundColor ?? theme.scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: scaffoldBg,
      extendBodyBehindAppBar: true,
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: Stack(
          children: [
            // 1. Негізгі толыққанды мазмұн (Full-bleed)
            widget.body,

            // 2. Біртұтас Crunchyroll стиліндегі жоғарғы панель
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedSlide(
                offset: _isVisible ? Offset.zero : const Offset(0, -1.0),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: _isVisible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    decoration: _isMidPage
                        ? BoxDecoration(
                            color: palette.appBar,
                            border: Border(
                              bottom: BorderSide(
                                color: palette.navDivider,
                                width: 1,
                              ),
                            ),
                          )
                        : BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                scaffoldBg.withValues(alpha: 0.88),
                                scaffoldBg.withValues(alpha: 0.45),
                                Colors.transparent,
                              ],
                              stops: const [0.0, 0.65, 1.0],
                            ),
                          ),
                    child: SafeArea(
                      bottom: false,
                      child: Container(
                        height: 58.0,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // Сол жақ: Arigato Play брендтік белгішесі + Тақырып
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.customLeading != null)
                                  widget.customLeading!
                                else if (widget.showBackButton)
                                  PremiumBounceButton(
                                    onTap: () {
                                      if (widget.onBackTap != null) {
                                        widget.onBackTap!();
                                      } else if (Navigator.of(context)
                                          .canPop()) {
                                        Navigator.of(context).pop();
                                      }
                                    },
                                    child: SizedBox(
                                      width: 38,
                                      height: 38,
                                      child: Center(
                                        child: Icon(
                                          Icons.arrow_back_ios_new_rounded,
                                          color: theme.colorScheme.onSurface,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                  )
                                else ...[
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
                                        fontWeight: FontWeight.w800,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                ],
                                if (widget.title != null &&
                                    widget.title!.isNotEmpty) ...[
                                  const SizedBox(width: 12),
                                  Text(
                                    widget.title!,
                                    style: AppTheme.heading(
                                      color: theme.colorScheme.onSurface,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ],
                            ),

                            // Оң жақ: Таза Қоңырау (Notifications) иконкасы
                            if (widget.customActions != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: widget.customActions!,
                              )
                            else
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ValueListenableBuilder<List<AnimeModel>>(
                                    valueListenable: savedAnimeNotifier,
                                    builder: (context, saved, _) {
                                      final int ongoingCount = saved.where((a) {
                                        final s = (a.status ?? '').toUpperCase();
                                        return s == 'RELEASING' || s.contains('ONGOING');
                                      }).length;

                                      return Semantics(
                                        button: true,
                                        label: AppLocalizations.t('nav_notifications'),
                                        child: Tooltip(
                                          message: AppLocalizations.t('nav_notifications'),
                                          child: PremiumBounceButton(
                                            onTap: () {
                                              Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      const NotificationsScreen(),
                                                ),
                                              );
                                            },
                                            child: SizedBox(
                                              width: 38,
                                              height: 38,
                                              child: Center(
                                                child: Badge(
                                                  isLabelVisible: ongoingCount > 0,
                                                  smallSize: 8,
                                                  backgroundColor: AppColors.accent,
                                                  child: Icon(
                                                    Icons.notifications_none_rounded,
                                                    size: 24,
                                                    color: theme.colorScheme.onSurface,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // 3. Қосымша төменгі бекітілген элемент
            if (widget.bottomBar != null) widget.bottomBar!,
          ],
        ),
      ),
    );
  }
}
