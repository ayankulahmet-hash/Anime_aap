import 'dart:async';

import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../data/api_service.dart';
import '../services/auth_service.dart';
import '../utils/auth_validators.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/ui_state_widgets.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// AUTHENTICATION SCREEN (LOCAL DEMO PROFILE: SIGN IN / SIGN UP)
/// ═══════════════════════════════════════════════════════════════════════════
class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    this.initialIsSignUp = false,
  });

  final bool initialIsSignUp;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();

  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();
  final FocusNode _usernameFocus = FocusNode();

  final ScrollController _scrollController = ScrollController();

  late bool _isSignUp;
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _isSignUp = widget.initialIsSignUp;
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _usernameController.dispose();

    _emailFocus.dispose();
    _passwordFocus.dispose();
    _usernameFocus.dispose();

    _scrollController.dispose();
    super.dispose();
  }

  void _toggleMode(bool isSignUp) {
    if (_isSignUp == isSignUp || _isLoading) return;
    setState(() {
      _isSignUp = isSignUp;
      _statusMessage = null;
      // Note: _emailController is intentionally preserved
      _passwordController.clear();
      _usernameController.clear();
      _formKey.currentState?.reset();
    });
  }

  Future<void> _handleSubmit() async {
    if (_isLoading) return;

    final String? emailError = validateEmail(_emailController.text);
    final String? passwordError = validatePassword(_passwordController.text);
    final String? usernameError =
        _isSignUp ? validateUsername(_usernameController.text) : null;

    final bool isValid =
        emailError == null && passwordError == null && usernameError == null;

    if (!isValid) {
      _formKey.currentState?.validate();

      // Focus first invalid field
      if (emailError != null) {
        _emailFocus.requestFocus();
        _scrollToTop();
      } else if (passwordError != null) {
        _passwordFocus.requestFocus();
      } else if (_isSignUp && usernameError != null) {
        _usernameFocus.requestFocus();
      }

      _showErrorSnackBar(AppLocalizations.t('auth_form_error_snackbar'));
      return;
    }

    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });

    final String email = _emailController.text.trim().toLowerCase();
    final String password = _passwordController.text;
    final String username = _usernameController.text.trim();

    try {
      if (_isSignUp) {
        await _performSignUp(username, email, password);
      } else {
        await _performSignIn(email, password);
      }
    } catch (e) {
      if (!mounted) return;
      _handleAuthError(e);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _performSignUp(
    String username,
    String email,
    String password,
  ) async {
    try {
      await authService.register(
        username,
        email,
        password,
        forceOverwrite: false,
      );
    } on AuthException catch (e) {
      if (!mounted) return;
      if (e.code == AuthException.differentAccountExists) {
        // Confirmation dialog: different local account exists on this device
        final bool confirmed = await AppConfirmationDialog.show(
          context,
          title: AppLocalizations.t('auth_confirm_replace_title'),
          message: AppLocalizations.t('auth_confirm_replace_message'),
          confirmLabel: AppLocalizations.t('auth_confirm_replace_btn'),
        );

        if (!mounted || !confirmed) return;

        // User confirmed overwrite
        await authService.register(
          username,
          email,
          password,
          forceOverwrite: true,
        );
      } else {
        rethrow;
      }
    }

    if (!mounted) return;
    unawaited(_syncRegisteredUser(username: username, email: email));
    AppSuccessSnackBar.show(
      context,
      message: AppLocalizations.t('auth_success_registered'),
    );
    Navigator.of(context).pop();
  }

  Future<void> _syncRegisteredUser({
    required String username,
    required String email,
  }) async {
    final favoriteGenres = await ApiService.loadFavoriteGenres();
    await ApiService.registerUser(
      name: username,
      email: email,
      favoriteGenres: favoriteGenres,
    );
  }

  Future<void> _performSignIn(String email, String password) async {
    await authService.login(email, password);

    if (!mounted) return;
    AppSuccessSnackBar.show(
      context,
      message: AppLocalizations.t('auth_success_logged_in'),
    );
    Navigator.of(context).pop();
  }

  void _handleAuthError(Object error) {
    if (error is AuthException) {
      switch (error.code) {
        case AuthException.alreadyRegistered:
          _showErrorSnackBar(
              AppLocalizations.t('auth_error_already_registered'));
          setState(() {
            _statusMessage =
                AppLocalizations.t('auth_error_already_registered');
          });
          break;
        case AuthException.noAccount:
          _showErrorSnackBar(AppLocalizations.t('auth_error_no_account'));
          setState(() {
            _statusMessage = AppLocalizations.t('auth_error_no_account');
          });
          break;
        case AuthException.wrongCredentials:
          // ONE generic message; do not reveal whether email or password was wrong
          _showErrorSnackBar(
              AppLocalizations.t('auth_error_wrong_credentials'));
          setState(() {
            _statusMessage =
                AppLocalizations.t('auth_error_wrong_credentials');
          });
          break;
        default:
          _showErrorSnackBar(AppLocalizations.t('error_state_generic'));
      }
    } else {
      _showErrorSnackBar(AppLocalizations.t('error_state_generic'));
    }
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  void _showErrorSnackBar(String message) {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Theme.of(context).cardColor,
        elevation: 6,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.error, width: 1.0),
        ),
        duration: const Duration(seconds: 4),
        content: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: AppColors.error,
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: AppTheme.body(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return ListenableBuilder(
      listenable: localeNotifier,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          appBar: AppBar(
            backgroundColor: theme.scaffoldBackgroundColor,
            elevation: 0,
            leading: PremiumBounceButton(
              onTap: () => Navigator.of(context).pop(),
              child: Semantics(
                button: true,
                label: AppLocalizations.t('back'),
                child: Tooltip(
                  message: AppLocalizations.t('back'),
                  child: Center(
                    child: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: theme.colorScheme.onSurface,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
            title: Text(
              _isSignUp
                  ? AppLocalizations.t('auth_title_sign_up')
                  : AppLocalizations.t('auth_title_sign_in'),
              style: AppTheme.heading(
                color: theme.colorScheme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            centerTitle: true,
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              physics: const BouncingScrollPhysics(),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: PremiumEntrance(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 8),

                        // Segmented Mode Switcher (Sign in / Sign up)
                        _buildModeSwitcher(),

                        const SizedBox(height: 24),

                        // Header subtitle
                        Text(
                          _isSignUp
                              ? AppLocalizations.t('auth_subtitle_sign_up')
                              : AppLocalizations.t('auth_subtitle_sign_in'),
                          style: AppTheme.body(
                            color: AppColors.textSecondary,
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Username field (Sign Up ONLY)
                        if (_isSignUp) ...[
                          _buildFieldLabel(
                              AppLocalizations.t('auth_label_username')),
                          const SizedBox(height: 8),
                          Semantics(
                            label: AppLocalizations.t('auth_label_username'),
                            textField: true,
                            child: TextFormField(
                              controller: _usernameController,
                              focusNode: _usernameFocus,
                              validator: validateUsername,
                              textInputAction: TextInputAction.next,
                              keyboardType: TextInputType.name,
                              autofillHints: const [AutofillHints.username],
                              style: AppTheme.body(
                                color: theme.colorScheme.onSurface,
                                fontSize: 15,
                              ),
                              decoration: _buildInputDecoration(
                                hintText:
                                    AppLocalizations.t('auth_hint_username'),
                                prefixIcon: Icons.person_outline_rounded,
                              ),
                              onFieldSubmitted: (_) =>
                                  _emailFocus.requestFocus(),
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],

                        // Email field
                        _buildFieldLabel(AppLocalizations.t('auth_label_email')),
                        const SizedBox(height: 8),
                        Semantics(
                          label: AppLocalizations.t('auth_label_email'),
                          textField: true,
                          child: TextFormField(
                            controller: _emailController,
                            focusNode: _emailFocus,
                            validator: validateEmail,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            style: AppTheme.body(
                              color: theme.colorScheme.onSurface,
                              fontSize: 15,
                            ),
                            decoration: _buildInputDecoration(
                              hintText: AppLocalizations.t('auth_hint_email'),
                              prefixIcon: Icons.email_outlined,
                            ),
                            onFieldSubmitted: (_) =>
                                _passwordFocus.requestFocus(),
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Password field
                        _buildFieldLabel(
                            AppLocalizations.t('auth_label_password')),
                        const SizedBox(height: 8),
                        Semantics(
                          label: AppLocalizations.t('auth_label_password'),
                          textField: true,
                          child: TextFormField(
                            controller: _passwordController,
                            focusNode: _passwordFocus,
                            validator: validatePassword,
                            obscureText: _obscurePassword,
                            enableSuggestions: false,
                            autocorrect: false,
                            textInputAction: TextInputAction.done,
                            autofillHints: [
                              _isSignUp
                                  ? AutofillHints.newPassword
                                  : AutofillHints.password,
                            ],
                            style: AppTheme.body(
                              color: theme.colorScheme.onSurface,
                              fontSize: 15,
                            ),
                            decoration: _buildInputDecoration(
                              hintText:
                                  AppLocalizations.t('auth_hint_password'),
                              prefixIcon: Icons.lock_outline_rounded,
                              suffixIcon: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                child: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    color: colors.secondaryText,
                                    size: 22,
                                  ),
                                  tooltip: AppLocalizations.t(
                                      'auth_tooltip_toggle_password'),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                              ),
                            ),
                            onFieldSubmitted: (_) => _handleSubmit(),
                          ),
                        ),

                        // Optional live region for status announcements
                        if (_statusMessage != null) ...[
                          const SizedBox(height: 14),
                          Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: colors.secondarySurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: AppColors.error,
                                  width: 1.0,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.error_outline_rounded,
                                    color: AppColors.error,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _statusMessage!,
                                      style: AppTheme.body(
                                        color: AppColors.error,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],

                        const SizedBox(height: 28),

                        // Primary action button
                        Semantics(
                          button: true,
                          enabled: !_isLoading,
                          label: _isSignUp
                              ? AppLocalizations.t('auth_btn_sign_up')
                              : AppLocalizations.t('auth_btn_sign_in'),
                          child: PremiumBounceButton(
                            enabled: !_isLoading,
                            onTap: _isLoading ? () {} : _handleSubmit,
                            child: Container(
                              height: 52,
                              decoration: BoxDecoration(
                                color: _isLoading
                                    ? AppColors.accent.withValues(alpha: 0.55)
                                    : AppColors.accent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: _isLoading
                                  ? const SizedBox(
                                      width: 24,
                                      height: 24,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2.6,
                                      ),
                                    )
                                  : Text(
                                      _isSignUp
                                          ? AppLocalizations.t(
                                              'auth_btn_sign_up',
                                            )
                                          : AppLocalizations.t(
                                              'auth_btn_sign_in',
                                            ),
                                      style: AppTheme.heading(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Mode switch link
                        Center(
                          child: PremiumBounceButton(
                            onTap: () => _toggleMode(!_isSignUp),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Text(
                                  _isSignUp
                                      ? AppLocalizations.t(
                                          'auth_switch_to_sign_in',
                                        )
                                      : AppLocalizations.t(
                                          'auth_switch_to_sign_up',
                                        ),
                                  style: AppTheme.body(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),

                        // Demo note
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: colors.secondarySurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: colors.border,
                              width: 1.0,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                color: colors.secondaryText,
                                size: 18,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  AppLocalizations.t('auth_demo_note'),
                                  style: AppTheme.body(
                                    color: colors.secondaryText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w400,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFieldLabel(String label) {
    return Text(
      label,
      style: AppTheme.body(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _buildModeSwitcher() {
    final colors = AppColors.of(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.secondarySurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border, width: 1.0),
      ),
      child: Row(
        children: [
          Expanded(
            child: PremiumBounceButton(
              onTap: () => _toggleMode(false),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: BoxDecoration(
                  color: !_isSignUp ? AppColors.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Text(
                  AppLocalizations.t('auth_title_sign_in'),
                  style: AppTheme.body(
                    color: !_isSignUp ? Colors.white : colors.secondaryText,
                    fontSize: 14,
                    fontWeight:
                        !_isSignUp ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: PremiumBounceButton(
              onTap: () => _toggleMode(true),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: BoxDecoration(
                  color: _isSignUp ? AppColors.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Text(
                  AppLocalizations.t('auth_title_sign_up'),
                  style: AppTheme.body(
                    color: _isSignUp ? Colors.white : colors.secondaryText,
                    fontSize: 14,
                    fontWeight:
                        _isSignUp ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _buildInputDecoration({
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    final colors = AppColors.of(context);
    return InputDecoration(
      filled: true,
      fillColor: colors.secondarySurface,
      hintText: hintText,
      hintStyle: AppTheme.body(
        color: colors.secondaryText.withValues(alpha: 0.7),
        fontSize: 14.5,
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      prefixIcon: Icon(
        prefixIcon,
        color: colors.secondaryText,
        size: 20,
      ),
      suffixIcon: suffixIcon,
      errorStyle: AppTheme.body(
        color: AppColors.error,
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        height: 1.3,
      ),
      errorMaxLines: 2,
      // Default: 1px hairline border
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: colors.border,
          width: 1.0,
        ),
      ),
      // Focused: border #910029, 1.5px
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: AppColors.accent,
          width: 1.5,
        ),
      ),
      // Error: border #FF3B30
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: AppColors.error,
          width: 1.2,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: AppColors.error,
          width: 1.5,
        ),
      ),
    );
  }
}
