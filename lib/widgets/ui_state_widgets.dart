import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import 'premium_bounce_button.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// SIX CONSISTENT UI STATES (UNIFIED DESIGN SYSTEM)
/// 1. AppLoadingState
/// 2. AppSuccessSnackBar
/// 3. AppErrorState & mapExceptionToErrorType
/// 4. AppEmptyState
/// 5. AppConfirmationDialog
/// 6. AppWarningBanner
/// ═══════════════════════════════════════════════════════════════════════════

// ── 1. AppLoadingState ───────────────────────────────────────────────────────
/// Standard loading indicator with red CircularProgressIndicator (#E50914)
/// and localized status/help text in 3 languages.
class AppLoadingState extends StatelessWidget {
  const AppLoadingState({
    super.key,
    this.text,
    this.compact = false,
  });

  /// Custom status text. If null, defaults to localized "loading_please_wait".
  final String? text;

  /// If true, renders a smaller spinner suitable for inline blocks or cards.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final String displayText = text ?? AppLocalizations.t('loading_please_wait');
    final secondaryTextColor = AppColors.of(context).secondaryText;

    if (compact) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  color: AppColors.accentRed,
                  strokeWidth: 2.8,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                displayText,
                textAlign: TextAlign.center,
                style: GoogleFonts.lato(
                  color: secondaryTextColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 38,
              height: 38,
              child: CircularProgressIndicator(
                color: AppColors.accentRed,
                strokeWidth: 3.2,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              displayText,
              textAlign: TextAlign.center,
              style: GoogleFonts.lato(
                color: secondaryTextColor,
                fontSize: 13,
                fontWeight: FontWeight.w400,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── 2. AppSuccessSnackBar ───────────────────────────────────────────────────
/// Floating snackbar on elevated #121212 background with green check #00C853.
/// Strictly reserved for:
/// - Saved to favorites (action: View list)
/// - Removed from favorites (action: Undo)
/// - History cleared
class AppSuccessSnackBar {
  static void show(
    BuildContext context, {
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 4),
  }) {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    final palette = AppColors.of(context);
    final theme = Theme.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: theme.cardColor,
        elevation: 6,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.border, width: 1.0),
        ),
        duration: duration,
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: AppColors.success,
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.lato(
                  color: theme.colorScheme.onSurface,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(width: 8),
              PremiumBounceButton(
                onTap: () {
                  messenger.hideCurrentSnackBar();
                  onAction();
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Text(
                    actionLabel,
                    style: GoogleFonts.lato(
                      color: AppColors.success,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── 3. AppErrorType & AppErrorState ──────────────────────────────────────────
/// Five distinct error categories defined by design requirements.
enum AppErrorType {
  network,
  notFound,
  audioUnavailable,
  serverUnreachable,
  generic,
}

/// Central exception mapper: maps any caught error/exception to AppErrorType.
/// Never exposes raw exception messages or stack traces to users.
AppErrorType mapExceptionToErrorType(Object? error) {
  if (error == null) return AppErrorType.generic;
  final String s = error.toString().toLowerCase();

  if (error is SocketException ||
      error is TimeoutException ||
      s.contains('socketexception') ||
      s.contains('timeoutexception') ||
      s.contains('failed host lookup') ||
      s.contains('network') ||
      s.contains('offline') ||
      s.contains('connection refused') ||
      s.contains('clientexception')) {
    return AppErrorType.network;
  }

  if (s.contains('404') ||
      s.contains('not found') ||
      s.contains('notfound') ||
      s.contains('қолжетімсіз') ||
      s.contains('табылмады')) {
    return AppErrorType.notFound;
  }

  if (s.contains('500') ||
      s.contains('502') ||
      s.contains('503') ||
      s.contains('504') ||
      s.contains('server unreachable') ||
      s.contains('unreachable') ||
      s.contains('сервер')) {
    return AppErrorType.serverUnreachable;
  }

  if (s.contains('audio') ||
      s.contains('dub') ||
      s.contains('voice') ||
      s.contains('озвучк') ||
      s.contains('дыбыс')) {
    return AppErrorType.audioUnavailable;
  }

  return AppErrorType.generic;
}

String getLocalizedErrorMessage(AppErrorType type) {
  switch (type) {
    case AppErrorType.network:
      return AppLocalizations.t('error_state_network');
    case AppErrorType.notFound:
      return AppLocalizations.t('error_state_not_found');
    case AppErrorType.audioUnavailable:
      return AppLocalizations.t('error_state_audio_unavailable');
    case AppErrorType.serverUnreachable:
      return AppLocalizations.t('error_state_server_unreachable');
    case AppErrorType.generic:
      return AppLocalizations.t('error_state_generic');
  }
}

/// Standard error view: card with elevated #121212 background, 1px red #E50914 border,
/// 48dp error icon, localized user message, and a 48dp-tall red Retry button.
class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    required this.type,
    this.messageOverride,
    this.onRetry,
    this.padding = const EdgeInsets.all(24.0),
  });

  final AppErrorType type;
  final String? messageOverride;
  final VoidCallback? onRetry;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final String message = messageOverride ?? getLocalizedErrorMessage(type);
    final theme = Theme.of(context);
    final palette = AppColors.of(context);

    return Center(
      child: Padding(
        padding: padding,
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: palette.border,
              width: 1.0,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x18910029),
                blurRadius: 18,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 48,
                color: AppColors.accentRed,
              ),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: AppTheme.heading(
                  color: theme.colorScheme.onSurface,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 20),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 180,
                      maxWidth: 260,
                    ),
                    child: PremiumBounceButton(
                      onTap: onRetry!,
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        decoration: BoxDecoration(
                          color: const Color(0xFF910029),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          AppLocalizations.t('retry'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.montserrat(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
  }
}

// ── 4. AppEmptyState ────────────────────────────────────────────────────────
/// Standard empty state: 64dp icon, 18sp bold title, 14sp secondary description,
/// and an optional min-height 48dp red #E50914 CTA button.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.ctaLabel,
    this.onCta,
    this.hintText,
  });

  final IconData icon;
  final String title;
  final String description;
  final String? ctaLabel;
  final VoidCallback? onCta;
  final String? hintText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 36.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 64,
              color: palette.secondaryText,
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTheme.heading(
                color: theme.colorScheme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              textAlign: TextAlign.center,
              style: GoogleFonts.lato(
                color: palette.secondaryText,
                fontSize: 14,
                fontWeight: FontWeight.w400,
                height: 1.45,
              ),
            ),
            if (hintText != null && hintText!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                hintText!,
                textAlign: TextAlign.center,
                style: GoogleFonts.lato(
                  color: palette.secondaryText.withValues(alpha: 0.8),
                  fontSize: 12.5,
                  fontStyle: FontStyle.italic,
                  height: 1.35,
                ),
              ),
            ],
            if (ctaLabel != null && onCta != null) ...[
              const SizedBox(height: 22),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 180,
                    maxWidth: 260,
                    minHeight: 48,
                  ),
                  child: PremiumBounceButton(
                    onTap: onCta!,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF910029),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        ctaLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── 5. AppConfirmationDialog ────────────────────────────────────────────────
/// Confirmation dialog with elevated #121212 background, 16px radius,
/// destructive red #E50914 confirm button, and focused cancel action.
/// Used strictly for "Clear all saved and history".
class AppConfirmationDialog {
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    String? cancelLabel,
  }) async {
    final String cancelText = cancelLabel ?? AppLocalizations.t('cancel');

    final bool? result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext dialogContext) {
        final theme = Theme.of(dialogContext);
        final palette = AppColors.of(dialogContext);
        return AlertDialog(
          backgroundColor: theme.cardColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: palette.border, width: 1.0),
          ),
          title: Text(
            title,
            style: AppTheme.heading(
              color: theme.colorScheme.onSurface,
              fontSize: 17.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            message,
            style: GoogleFonts.lato(
              color: palette.secondaryText,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          actionsPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          actions: [
            PremiumBounceButton(
              onTap: () => Navigator.of(dialogContext).pop(false),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text(
                  cancelText,
                  style: GoogleFonts.lato(
                    color: palette.secondaryText,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            PremiumBounceButton(
              onTap: () => Navigator.of(dialogContext).pop(true),
              child: Container(
                constraints: const BoxConstraints(minWidth: 80, minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: AppColors.accentRed,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  confirmLabel,
                  style: GoogleFonts.lato(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    return result ?? false;
  }
}

// ── 6. AppWarningBanner ─────────────────────────────────────────────────────
/// Compact banner with amber border #FFB300, warning icon and text.
/// Used in:
/// - anime_detail_screen.dart (releasing anime with unreleased episodes hidden)
/// - anime_player_screen.dart (when fallback audio is chosen)
class AppWarningBanner extends StatelessWidget {
  const AppWarningBanner({
    super.key,
    required this.message,
    this.margin = const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
  });

  final String message;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.warning,
          width: 1.0,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.warning,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.lato(
                color: theme.colorScheme.onSurface,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
