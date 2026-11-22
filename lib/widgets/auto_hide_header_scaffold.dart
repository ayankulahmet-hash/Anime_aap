import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Экранаралық авто-жасырылатын мөлдір виньеткалы жоғарғы панель мен құрылым (Scaffold).
class AutoHideHeaderScaffold extends StatefulWidget {
  const AutoHideHeaderScaffold({
    super.key,
    required this.header,
    required this.body,
    this.bottomBar,
    this.backgroundColor,
  });

  final Widget header;
  final Widget body;
  final Widget? bottomBar;
  final Color? backgroundColor;

  @override
  State<AutoHideHeaderScaffold> createState() => _AutoHideHeaderScaffoldState();
}

class _AutoHideHeaderScaffoldState extends State<AutoHideHeaderScaffold> {
  bool _isHeaderVisible = true;

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth == 0) {
      if (notification is UserScrollNotification) {
        if (notification.direction == ScrollDirection.reverse &&
            notification.metrics.pixels > 20) {
          if (_isHeaderVisible) {
            setState(() => _isHeaderVisible = false);
          }
        } else if (notification.direction == ScrollDirection.forward ||
            notification.metrics.pixels <= 20) {
          if (!_isHeaderVisible) {
            setState(() => _isHeaderVisible = true);
          }
        }
      } else if (notification is ScrollUpdateNotification) {
        if (notification.metrics.pixels <= 20) {
          if (!_isHeaderVisible) {
            setState(() => _isHeaderVisible = true);
          }
        } else if (notification.scrollDelta != null) {
          if (notification.scrollDelta! < -6.0) {
            if (!_isHeaderVisible) {
              setState(() => _isHeaderVisible = true);
            }
          } else if (notification.scrollDelta! > 6.0 &&
              notification.metrics.pixels > 20) {
            if (_isHeaderVisible) {
              setState(() => _isHeaderVisible = false);
            }
          }
        }
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor:
          widget.backgroundColor ?? Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      body: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: Stack(
          children: [
            // 1. Негізгі айналдырмалы мазмұн (Full-bleed басталады)
            widget.body,

            // 2. Авто-жасырылатын мөлдір виньеткалы жоғарғы панель
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedSlide(
                offset: _isHeaderVisible ? Offset.zero : const Offset(0, -1.0),
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: _isHeaderVisible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: widget.header,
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

/// Жоғарғы жағы қара көлеңке градиентімен көмкерілген, төменгі шеті толық мөлдір
/// виньеткалы панель (Top Dark Shadow Vignette).
class TopVignetteHeader extends StatelessWidget {
  const TopVignetteHeader({
    super.key,
    required this.child,
    this.topPadding = 4.0,
    this.bottomPadding = 24.0,
    this.horizontalPadding = 20.0,
    this.rightPadding = 8.0,
  });

  final Widget child;
  final double topPadding;
  final double bottomPadding;
  final double horizontalPadding;
  final double rightPadding;

  @override
  Widget build(BuildContext context) {
    final bgColor = Theme.of(context).scaffoldBackgroundColor;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            bgColor.withValues(alpha: 0.92),
            bgColor.withValues(alpha: 0.55),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.only(
            left: horizontalPadding,
            right: rightPadding,
            top: topPadding,
            bottom: bottomPadding,
          ),
          child: child,
        ),
      ),
    );
  }
}
