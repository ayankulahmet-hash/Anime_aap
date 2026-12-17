import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../models/anime_model.dart';
import '../screens/anime_detail_screen.dart';
import '../screens/login_screen.dart';
import '../screens/subscription_screen.dart';
import '../services/auth_service.dart';
import '../utils/platform_layout.dart';
import 'network_poster.dart';
import 'premium_bounce_button.dart';
import 'screen_skeletons.dart';

/// Tracks active full/side overlays (Profile drawer, Notification bell popover,
/// Category dropdown) so the floating AI button hides cleanly whenever any
/// blocking overlay is open.
class ArigatoAiOverlayController {
  ArigatoAiOverlayController._();

  static final ValueNotifier<int> blockingOverlayCount = ValueNotifier<int>(0);
  static final ValueNotifier<int> openRequestTick = ValueNotifier<int>(0);

  static void pushBlockingOverlay() {
    blockingOverlayCount.value = blockingOverlayCount.value + 1;
  }

  static void popBlockingOverlay() {
    final next = blockingOverlayCount.value - 1;
    blockingOverlayCount.value = next < 0 ? 0 : next;
  }

  static void requestOpen() {
    openRequestTick.value = openRequestTick.value + 1;
  }
}

class _MiniAiMessage {
  const _MiniAiMessage({
    required this.isUser,
    required this.text,
    this.recommendations = const [],
  });

  final bool isUser;
  final String text;
  final List<AnimeModel> recommendations;
}

/// Floating circular AI button + Desktop Mini Chat popup / Mobile Bottom Sheet.
/// Mounted once inside [MainShell] so it floats cleanly over all main sections
/// while staying hidden on Auth/Onboarding, AnimeDetail/Player, and blocking overlays.
class FloatingAiChatOverlay extends StatefulWidget {
  const FloatingAiChatOverlay({super.key});

  @override
  State<FloatingAiChatOverlay> createState() => _FloatingAiChatOverlayState();
}

class _FloatingAiChatOverlayState extends State<FloatingAiChatOverlay> {
  final List<_MiniAiMessage> _messages = [];
  bool _isDesktopChatOpen = false;
  bool _isMobileSheetOpen = false;
  int _remaining = 5;
  int _limit = 5;
  bool _isUnlimited = false;
  bool _limitReached = false;
  bool _isSending = false;
  bool _welcomeSeeded = false;

  @override
  void initState() {
    super.initState();
    _syncQuotaFromUser();
    AuthService.instance.currentUser.addListener(_syncQuotaFromUser);
    ArigatoAiOverlayController.blockingOverlayCount.addListener(
      _onBlockingOverlayChanged,
    );
    ArigatoAiOverlayController.openRequestTick.addListener(_onExternalOpen);
  }

  @override
  void dispose() {
    AuthService.instance.currentUser.removeListener(_syncQuotaFromUser);
    ArigatoAiOverlayController.blockingOverlayCount.removeListener(
      _onBlockingOverlayChanged,
    );
    ArigatoAiOverlayController.openRequestTick.removeListener(_onExternalOpen);
    super.dispose();
  }

  void _ensureWelcomeMessage() {
    if (_welcomeSeeded) return;
    _welcomeSeeded = true;
    _messages.add(
      _MiniAiMessage(
        isUser: false,
        text: AppLocalizations.t('ai_welcome_msg'),
      ),
    );
  }

  void _syncQuotaFromUser() {
    final user = AuthService.instance.currentUser.value;
    final nextUnlimited = user?.aiUnlimited ?? false;
    final nextLimit = user?.aiDailyLimit ?? 5;
    final nextRem = user?.aiRemainingToday ?? nextLimit;
    if (!mounted) return;
    setState(() {
      _isUnlimited = nextUnlimited;
      _limit = nextLimit;
      _remaining = nextRem;
      _limitReached = !nextUnlimited && nextRem <= 0;
    });
  }

  void _onBlockingOverlayChanged() {
    if (ArigatoAiOverlayController.blockingOverlayCount.value > 0 &&
        _isDesktopChatOpen &&
        mounted) {
      setState(() => _isDesktopChatOpen = false);
    }
  }

  void _onExternalOpen() {
    if (!mounted) return;
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    if (isMobile) {
      if (!_isMobileSheetOpen) {
        _openMobileBottomSheet();
      }
    } else if (!_isDesktopChatOpen) {
      _ensureWelcomeMessage();
      setState(() => _isDesktopChatOpen = true);
      unawaited(_refreshQuota());
    }
  }

  Future<void> _refreshQuota() async {
    if (!AuthService.instance.isLoggedIn) return;
    final quota = await ApiService.fetchAiQuota();
    if (!mounted || quota == null) return;
    setState(() {
      _isUnlimited = quota['unlimited'] == true;
      _limit = (quota['limit'] is num) ? (quota['limit'] as num).toInt() : _limit;
      _remaining = (quota['remaining'] is num)
          ? (quota['remaining'] as num).toInt()
          : _remaining;
      _limitReached = !_isUnlimited && _remaining <= 0;
    });
  }

  Future<void> _sendPrompt(
    String rawPrompt, {
    VoidCallback? onUpdated,
  }) async {
    final prompt = rawPrompt.trim();
    if (prompt.isEmpty || _isSending) return;
    if (!AuthService.instance.isLoggedIn) return;

    _ensureWelcomeMessage();
    setState(() {
      _messages.add(_MiniAiMessage(isUser: true, text: prompt));
      _isSending = true;
    });
    onUpdated?.call();

    try {
      final res = await ApiService.askAiAssistant(
        prompt: prompt,
        lang: localeNotifier.currentLanguage,
      );
      if (!mounted) return;
      if (res == null) {
        setState(() {
          _messages.add(
            _MiniAiMessage(
              isUser: false,
              text: AppLocalizations.t('error_state_server_unreachable'),
            ),
          );
        });
        return;
      }

      final int statusCode = (res['statusCode'] is num)
          ? (res['statusCode'] as num).toInt()
          : 200;

      if (statusCode == 401 || res['code'] == 'AUTH_REQUIRED') {
        setState(() {
          _messages.add(
            _MiniAiMessage(
              isUser: false,
              text: AppLocalizations.t('ai_session_expired'),
            ),
          );
        });
        return;
      }

      if (res['quota'] is Map) {
        final q = res['quota'] as Map;
        _isUnlimited = q['unlimited'] == true;
        _limit = (q['limit'] is num) ? (q['limit'] as num).toInt() : _limit;
        _remaining = (q['remaining'] is num)
            ? (q['remaining'] as num).toInt()
            : _remaining;
        _limitReached = !_isUnlimited && _remaining <= 0;
      }

      if (res['code'] == 'AI_LIMIT_REACHED' || statusCode == 429) {
        final String serverMsg = (res['message'] ?? res['error'] ?? '').toString().trim();
        setState(() {
          if (res['code'] == 'AI_LIMIT_REACHED') {
            _limitReached = true;
            _remaining = 0;
          }
          _messages.add(
            _MiniAiMessage(
              isUser: false,
              text: serverMsg.isNotEmpty
                  ? serverMsg
                  : AppLocalizations.t('ai_limit_reached'),
            ),
          );
        });
        return;
      }

      final List<AnimeModel> recs = [];
      if (res['recommendations'] is List) {
        for (final item in res['recommendations'] as List) {
          if (item is Map) {
            recs.add(AnimeModel.fromJson(Map<String, dynamic>.from(item)));
          }
        }
      }

      setState(() {
        _messages.add(
          _MiniAiMessage(
            isUser: false,
            text: (res['reply'] ?? '').toString().trim().isNotEmpty
                ? res['reply'].toString().trim()
                : AppLocalizations.t('error_state_generic'),
            recommendations: recs,
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
        onUpdated?.call();
      }
    }
  }

  void _closeChat({BuildContext? sheetContext}) {
    if (sheetContext != null && Navigator.of(sheetContext).canPop()) {
      Navigator.of(sheetContext).pop();
    }
    if (_isDesktopChatOpen && mounted) {
      setState(() => _isDesktopChatOpen = false);
    }
  }

  void _openAnime(AnimeModel anime, {BuildContext? sheetContext}) {
    _closeChat(sheetContext: sheetContext);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnimeDetailScreen(
          anime: anime,
          id: anime.id,
          title: anime.displayTitle(),
          posterUrl: anime.posterUrl,
          rating: anime.rating,
        ),
      ),
    );
  }

  Future<void> _openSubscriptions({BuildContext? sheetContext}) async {
    _closeChat(sheetContext: sheetContext);
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SubscriptionScreen()),
    );
    await _refreshQuota();
  }

  void _openLogin({BuildContext? sheetContext}) {
    _closeChat(sheetContext: sheetContext);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  void _toggleAiChat() {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    if (isMobile) {
      _openMobileBottomSheet();
      return;
    }

    _ensureWelcomeMessage();
    final bool willOpen = !_isDesktopChatOpen;
    setState(() => _isDesktopChatOpen = willOpen);
    if (willOpen) {
      unawaited(_refreshQuota());
    }
  }

  Future<void> _openMobileBottomSheet() async {
    if (_isMobileSheetOpen) return;
    _ensureWelcomeMessage();
    setState(() => _isMobileSheetOpen = true);
    unawaited(_refreshQuota());

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final double screenH = MediaQuery.sizeOf(sheetCtx).height;
            final double viewInsetsBottom =
                MediaQuery.viewInsetsOf(sheetCtx).bottom;
            final double sheetHeight = (screenH * 0.68).clamp(380.0, 620.0);
            final colors = AppColors.of(sheetCtx);

            return Padding(
              padding: EdgeInsets.only(bottom: viewInsetsBottom),
              child: Container(
                height: sheetHeight,
                decoration: BoxDecoration(
                  color: colors.bg,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  border: Border(
                    top: BorderSide(color: colors.border, width: 1),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 24,
                      offset: const Offset(0, -6),
                    ),
                  ],
                ),
                child: Column(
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
                    Expanded(
                      child: _MiniAiChatPanel(
                        messages: _messages,
                        remaining: _remaining,
                        limit: _limit,
                        isUnlimited: _isUnlimited,
                        limitReached: _limitReached,
                        isSending: _isSending,
                        onClose: () => _closeChat(sheetContext: sheetCtx),
                        onSend: (text) async {
                          await _sendPrompt(
                            text,
                            onUpdated: () {
                              if (sheetCtx.mounted) setSheetState(() {});
                            },
                          );
                        },
                        onOpenAnime: (anime) =>
                            _openAnime(anime, sheetContext: sheetCtx),
                        onOpenSubscriptions: () =>
                            _openSubscriptions(sheetContext: sheetCtx),
                        onOpenLogin: () => _openLogin(sheetContext: sheetCtx),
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

    if (mounted) {
      setState(() => _isMobileSheetOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isMobile = PlatformLayout.isMobileLayout(context);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final colors = AppColors.of(context);
    final Size size = MediaQuery.sizeOf(context);
    final double bottomSafe = MediaQuery.paddingOf(context).bottom;

    // Desktop: bottom-right margin (24, 24)
    // Mobile: cleanly above the 60px docked minimalist bottom nav + safe area
    final double fabRight = isMobile ? 16.0 : 24.0;
    final double fabBottom = isMobile ? (74.0 + bottomSafe) : 24.0;

    const double popupWidth = 376.0;
    final double popupHeight = (size.height - 130.0).clamp(380.0, 510.0);

    return ValueListenableBuilder<int>(
      valueListenable: ArigatoAiOverlayController.blockingOverlayCount,
      builder: (context, blockingCount, _) {
        final bool isHidden = blockingCount > 0 || _isMobileSheetOpen;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            // Desktop Floating Mini Chat Window (non-blocking, anchored bottom-right)
            if (!isMobile)
              Positioned(
                right: fabRight,
                bottom: fabBottom + 66,
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) {
                    if (reduceMotion) return child;
                    return FadeTransition(
                      opacity: anim,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.92, end: 1.0)
                            .animate(anim),
                        alignment: Alignment.bottomRight,
                        child: child,
                      ),
                    );
                  },
                  child: (_isDesktopChatOpen && !isHidden)
                      ? RepaintBoundary(
                          key: const ValueKey('desktop_mini_ai_open'),
                          child: Material(
                            color: Colors.transparent,
                            child: Container(
                              width: popupWidth,
                              height: popupHeight,
                              decoration: BoxDecoration(
                                color: colors.bg,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.12)
                                      : colors.border,
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: isDark ? 0.62 : 0.18,
                                    ),
                                    blurRadius: 28,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: _MiniAiChatPanel(
                                messages: _messages,
                                remaining: _remaining,
                                limit: _limit,
                                isUnlimited: _isUnlimited,
                                limitReached: _limitReached,
                                isSending: _isSending,
                                onClose: _closeChat,
                                onSend: (text) => _sendPrompt(text),
                                onOpenAnime: _openAnime,
                                onOpenSubscriptions: _openSubscriptions,
                                onOpenLogin: _openLogin,
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('desktop_mini_ai_closed'),
                        ),
                ),
              ),

            // Floating Circular AI Button (Desktop + Mobile)
            Positioned(
              right: fabRight,
              bottom: fabBottom,
              child: IgnorePointer(
                ignoring: isHidden,
                child: AnimatedOpacity(
                  opacity: isHidden ? 0.0 : 1.0,
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: AnimatedScale(
                    scale: isHidden ? 0.8 : 1.0,
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: Semantics(
                      button: true,
                      label: 'Arigato AI',
                      child: PremiumBounceButton(
                        onTap: _toggleAiChat,
                        pressedScale: 0.92,
                        enableHaptic: false,
                        child: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF910029),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.18)
                                  : Colors.white.withValues(alpha: 0.85),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF910029).withValues(
                                  alpha: isDark ? 0.48 : 0.36,
                                ),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.45 : 0.16,
                                ),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: AnimatedSwitcher(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            transitionBuilder: (child, anim) =>
                                RotationTransition(
                              turns: Tween<double>(begin: 0.75, end: 1.0)
                                  .animate(anim),
                              child: ScaleTransition(scale: anim, child: child),
                            ),
                            child: _isDesktopChatOpen && !isMobile
                                ? const Icon(
                                    Icons.close_rounded,
                                    key: ValueKey('ai_close'),
                                    color: Colors.white,
                                    size: 24,
                                  )
                                : const Icon(
                                    Icons.auto_awesome_rounded,
                                    key: ValueKey('ai_sparkle'),
                                    color: Colors.white,
                                    size: 24,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Shared Mini Chat interior for both Desktop Floating Popup and Mobile Sheet.
class _MiniAiChatPanel extends StatefulWidget {
  const _MiniAiChatPanel({
    required this.messages,
    required this.remaining,
    required this.limit,
    required this.isUnlimited,
    required this.limitReached,
    required this.onClose,
    required this.onSend,
    required this.onOpenAnime,
    required this.onOpenSubscriptions,
    required this.onOpenLogin,
    required this.isSending,
  });

  final List<_MiniAiMessage> messages;
  final int remaining;
  final int limit;
  final bool isUnlimited;
  final bool limitReached;
  final bool isSending;
  final VoidCallback onClose;
  final Future<void> Function(String text) onSend;
  final ValueChanged<AnimeModel> onOpenAnime;
  final VoidCallback onOpenSubscriptions;
  final VoidCallback onOpenLogin;

  @override
  State<_MiniAiChatPanel> createState() => _MiniAiChatPanelState();
}

class _MiniAiChatPanelState extends State<_MiniAiChatPanel> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _handleSubmit([String? overrideText]) async {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty || widget.isSending) return;
    if (overrideText == null) {
      _inputController.clear();
    }
    _scrollToBottom();
    await widget.onSend(text);
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color solidBg = isDark ? const Color(0xFF0E0E13) : Colors.white;
    final bool isLoggedIn = AuthService.instance.isLoggedIn;
    final quickPrompts = [
      context.tr('ai_quick_mood'),
      context.tr('ai_quick_short'),
      context.tr('ai_quick_similar'),
      context.tr('ai_quick_classic'),
    ];

    return ColoredBox(
      color: solidBg,
      child: Column(
      children: [
        // 1. Compact Header: Arigato AI + Quota (4 / 5) + Close (×)
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.border)),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: const Color(0xFF910029).withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Color(0xFF910029),
                  size: 16,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Arigato AI',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.montserrat(
                    color: colors.primaryText,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (isLoggedIn) ...[
                Tooltip(
                  message: widget.isUnlimited
                      ? context.tr('ai_unlimited_label')
                      : '${widget.remaining} / ${widget.limit}',
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: widget.limitReached && !widget.isUnlimited
                          ? const Color(0xFF910029).withValues(alpha: 0.16)
                          : colors.card,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: widget.limitReached && !widget.isUnlimited
                            ? const Color(0xFF910029)
                            : colors.border,
                      ),
                    ),
                    child: Text(
                      widget.isUnlimited
                          ? '∞'
                          : '${widget.remaining} / ${widget.limit}',
                      style: GoogleFonts.montserrat(
                        color: widget.limitReached && !widget.isUnlimited
                            ? const Color(0xFF910029)
                            : colors.primaryText,
                        fontSize: widget.isUnlimited ? 14 : 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              IconButton(
                onPressed: widget.onClose,
                icon: Icon(
                  Icons.close_rounded,
                  color: colors.secondaryText,
                  size: 20,
                ),
                splashRadius: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              ),
            ],
          ),
        ),

        // 2. Guest prompt OR Chat messages + Quick prompts + Input
        if (!isLoggedIn)
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: const Color(0xFF910029).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: Color(0xFF910029),
                        size: 26,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      context.tr('ai_login_required'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.lato(
                        color: colors.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 18),
                    PremiumBounceButton(
                      onTap: widget.onOpenLogin,
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        decoration: BoxDecoration(
                          color: const Color(0xFF910029),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          context.tr('auth_sign_in_or_register'),
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        else ...[
          // Horizontal scrollable quick prompt chips (solid opaque background)
          Container(
            height: 46,
            color: solidBg,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              itemCount: quickPrompts.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final p = quickPrompts[index];
                return PremiumBounceButton(
                  onTap: () => _handleSubmit(p),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: colors.border),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      p,
                      style: GoogleFonts.lato(
                        color: colors.primaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Limit reached upgrade banner (never shown for unlimited admin)
          if (widget.limitReached && !widget.isUnlimited)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 2, 14, 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFF910029).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF910029).withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('ai_limit_reached'),
                      style: GoogleFonts.lato(
                        color: colors.primaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PremiumBounceButton(
                    onTap: widget.onOpenSubscriptions,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF910029),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        context.tr('ai_upgrade_plan'),
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Chat history list
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              itemCount: widget.messages.length + (widget.isSending ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == widget.messages.length) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: AiThinkingSkeleton(),
                  );
                }

                final msg = widget.messages[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: msg.isUser
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.start,
                    children: [
                      Container(
                        constraints: const BoxConstraints(maxWidth: 300),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: msg.isUser
                              ? const Color(0xFF910029)
                              : colors.card,
                          borderRadius: BorderRadius.circular(14),
                          border: msg.isUser
                              ? null
                              : Border.all(color: colors.border),
                        ),
                        child: Text(
                          msg.text,
                          style: GoogleFonts.lato(
                            color: msg.isUser
                                ? Colors.white
                                : colors.primaryText,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                      if (msg.recommendations.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 178,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.only(left: 4, right: 12),
                            itemCount: msg.recommendations.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 10),
                            itemBuilder: (context, recIdx) {
                              final anime = msg.recommendations[recIdx];
                              return PremiumBounceButton(
                                onTap: () => widget.onOpenAnime(anime),
                                child: SizedBox(
                                  width: 102,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: 102,
                                        height: 136,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            NetworkPoster(
                                              url: anime.posterUrl,
                                              fit: BoxFit.cover,
                                              cacheWidth: 240,
                                            ),
                                            if (anime.rating > 0)
                                              Positioned(
                                                top: 5,
                                                right: 5,
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 5,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: Colors.black
                                                        .withValues(alpha: 0.78),
                                                    borderRadius:
                                                        BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    '★ ${anime.rating.toStringAsFixed(1)}',
                                                    style: GoogleFonts.lato(
                                                      color: const Color(
                                                          0xFFFFD54F),
                                                      fontSize: 9.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        anime.displayTitle(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.lato(
                                          color: colors.primaryText,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          height: 1.15,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),

          // Message Input Bar
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            decoration: BoxDecoration(
              color: solidBg,
              border: Border(top: BorderSide(color: colors.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    enabled: !widget.limitReached && !widget.isSending,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _handleSubmit(),
                    style: GoogleFonts.lato(
                      color: colors.primaryText,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      hintText: context.tr('ai_input_hint'),
                      hintStyle: GoogleFonts.lato(
                        color: colors.secondaryText,
                        fontSize: 12.5,
                      ),
                      filled: true,
                      fillColor: colors.card,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(
                          color: Color(0xFF910029),
                          width: 1.3,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                PremiumBounceButton(
                  enabled: !widget.limitReached && !widget.isSending,
                  onTap: () => _handleSubmit(),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      color: Color(0xFF910029),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.send_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
      ),
    );
  }
}
