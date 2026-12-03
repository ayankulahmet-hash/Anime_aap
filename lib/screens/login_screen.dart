import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../services/auth_service.dart';
import '../utils/platform_layout.dart';
import '../widgets/arigato_sso_components.dart';
import 'main_shell.dart';
import 'onboarding_emotion_screen.dart';
import 'onboarding_register_screen.dart';

/// Тіркелген қолданушыларға арналған кіру экраны (Login Screen)
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.fromWelcome = false,
  });

  final bool fromWelcome;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _isPasswordObscured = true;
  bool _rememberMe = true;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: GoogleFonts.lato(color: Colors.white),
          ),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<Map<String, String>?> _promptGoogleAccount() async {
    final emailCtrl = TextEditingController(
      text: _emailController.text.trim().isNotEmpty
          ? _emailController.text.trim()
          : 'google.user@gmail.com',
    );
    final nameCtrl = TextEditingController(text: 'Google User');
    final avatarCtrl = TextEditingController();

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogCtx) {
        final theme = Theme.of(dialogCtx);
        final colors = AppColors.of(dialogCtx);
        return AlertDialog(
          backgroundColor: theme.cardColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: colors.border),
          ),
          title: Text(
            AppLocalizations.t('login_google_btn'),
            style: GoogleFonts.lato(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: GoogleFonts.lato(color: theme.colorScheme.onSurface),
                  decoration: InputDecoration(
                    labelText: AppLocalizations.t('register_username_label'),
                    filled: true,
                    fillColor: colors.secondarySurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  style: GoogleFonts.lato(color: theme.colorScheme.onSurface),
                  decoration: InputDecoration(
                    labelText: AppLocalizations.t('login_email_label'),
                    filled: true,
                    fillColor: colors.secondarySurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: avatarCtrl,
                  keyboardType: TextInputType.url,
                  style: GoogleFonts.lato(color: theme.colorScheme.onSurface),
                  decoration: InputDecoration(
                    labelText: AppLocalizations.t('avatar_url_optional'),
                    hintText: 'https://...',
                    filled: true,
                    fillColor: colors.secondarySurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: Text(
                AppLocalizations.t('cancel'),
                style: GoogleFonts.lato(color: colors.secondaryText),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(dialogCtx).pop({
                  'name': nameCtrl.text.trim(),
                  'email': emailCtrl.text.trim().toLowerCase(),
                  'avatarUrl': avatarCtrl.text.trim(),
                });
              },
              child: Text(AppLocalizations.t('onboarding_continue')),
            ),
          ],
        );
      },
    );

    emailCtrl.dispose();
    nameCtrl.dispose();
    avatarCtrl.dispose();
    return result;
  }

  Future<void> _onSocialLogin(String provider) async {
    if (_isSubmitting) return;
    final String slug = provider.trim().toLowerCase();

    String email = _emailController.text.trim().isNotEmpty
        ? _emailController.text.trim().toLowerCase()
        : '$slug.user@arigato.app';
    String username = '$provider User';
    String avatarUrl = authService.avatarUrlNotifier.value;

    if (slug == 'google') {
      final picked = await _promptGoogleAccount();
      if (picked == null || !mounted) return;
      if ((picked['email'] ?? '').isNotEmpty) {
        email = picked['email']!;
      }
      if ((picked['name'] ?? '').isNotEmpty) {
        username = picked['name']!;
      }
      if ((picked['avatarUrl'] ?? '').isNotEmpty) {
        avatarUrl = picked['avatarUrl']!;
      }
    }

    setState(() => _isSubmitting = true);
    try {
      final AuthApiResult authRes = slug == 'google'
          ? await ApiService.loginWithGoogle(
              email: email,
              name: username,
              avatarUrl: avatarUrl,
            )
          : await ApiService.registerWithEmail(
              name: username,
              email: email,
              avatarUrl: avatarUrl,
            );

      if (!mounted) return;

      if (authRes.isBanned) {
        _showErrorSnackBar(
          authRes.message.isNotEmpty
              ? authRes.message
              : AppLocalizations.t('auth_account_blocked'),
        );
        return;
      }

      if (!authRes.success && !authRes.offline) {
        _showErrorSnackBar(authRes.message);
        return;
      }

      final String serverName =
          (authRes.user?['name'] ?? username).toString().trim();
      final String serverAvatar =
          (authRes.user?['avatarUrl'] ?? avatarUrl).toString().trim();

      await authService.signInWithSession(
        username: serverName.isNotEmpty ? serverName : username,
        email: email,
        avatarUrl: serverAvatar.isNotEmpty ? serverAvatar : null,
        serverUser: authRes.user,
      );
      if (!mounted) return;

      final theme = Theme.of(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.tp('login_social_toast', {'provider': provider}),
              style: GoogleFonts.lato(color: theme.colorScheme.onSurface),
            ),
            backgroundColor: theme.cardColor,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(milliseconds: 1400),
          ),
        );

      _navigateToHome();
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _onForgotPassword() {
    final theme = Theme.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.t('login_forgot_toast'),
            style: GoogleFonts.lato(color: theme.colorScheme.onSurface),
          ),
          backgroundColor: theme.cardColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _submitLogin() async {
    if (_isSubmitting) return;
    final String rawEmail = _emailController.text.trim().toLowerCase();
    final String resolvedEmail =
        rawEmail.isNotEmpty ? rawEmail : 'member@arigato.app';
    final String derivedName = resolvedEmail.contains('@')
        ? resolvedEmail.split('@').first
        : resolvedEmail;
    final String resolvedName = derivedName.trim().isNotEmpty
        ? derivedName.trim()
        : 'Arigato Member';
    final String password = _passwordController.text;

    setState(() => _isSubmitting = true);
    try {
      AuthApiResult authRes = await ApiService.loginWithEmail(
        email: resolvedEmail,
        password: password,
      );

      if (!authRes.offline && authRes.statusCode == 404) {
        // Егер жаңа серверде әлі тіркелмеген локалды қолданушы болса, автоматты тіркеп кіргіземіз
        authRes = await ApiService.registerWithEmail(
          name: resolvedName,
          email: resolvedEmail,
          password: password,
          avatarUrl: authService.avatarUrlNotifier.value,
        );
      }

      if (!mounted) return;

      if (authRes.isBanned) {
        _showErrorSnackBar(
          authRes.message.isNotEmpty
              ? authRes.message
              : AppLocalizations.t('auth_account_blocked'),
        );
        return;
      }

      if (!authRes.success && !authRes.offline) {
        _showErrorSnackBar(
          authRes.message.isNotEmpty
              ? authRes.message
              : AppLocalizations.t('auth_error_wrong_credentials'),
        );
        return;
      }

      final String serverName =
          (authRes.user?['name'] ?? resolvedName).toString().trim();
      final String serverAvatar =
          (authRes.user?['avatarUrl'] ?? '').toString().trim();

      await authService.signInWithSession(
        username: serverName.isNotEmpty ? serverName : resolvedName,
        email: resolvedEmail,
        avatarUrl: serverAvatar.isNotEmpty ? serverAvatar : null,
        serverUser: authRes.user,
      );
      if (!mounted) return;

      final theme = Theme.of(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.t('login_success_toast'),
              style: GoogleFonts.lato(color: theme.colorScheme.onSurface),
            ),
            backgroundColor: theme.cardColor,
            behavior: SnackBarBehavior.floating,
          ),
        );

      _navigateToHome();
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _navigateToHome() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MainShell()),
      (route) => false,
    );
  }

  void _navigateToRegister() {
    if (!PlatformLayout.isMobileLayout(context)) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const OnboardingRegisterScreen()),
      );
      return;
    }
    if (widget.fromWelcome) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const OnboardingEmotionScreen()),
      );
    } else {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const OnboardingRegisterScreen()),
        );
      }
    }
  }

  Widget _buildWideSsoLoginScaffold(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: SafeArea(
        child: Column(
          children: [
            const ArigatoSsoBrandHeader(),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 20,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          AppLocalizations.t('auth_title_sign_in'),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 36),
                        ArigatoSsoUnderlineField(
                          controller: _emailController,
                          label: AppLocalizations.t('auth_label_email'),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: 22),
                        ArigatoSsoUnderlineField(
                          controller: _passwordController,
                          label: AppLocalizations.t('auth_label_password'),
                          obscureText: _isPasswordObscured,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submitLogin(),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => _isPasswordObscured = !_isPasswordObscured,
                            ),
                            splashRadius: 18,
                            icon: Icon(
                              _isPasswordObscured
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: const Color(0xFF9A9AA4),
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(height: 32),
                        ArigatoSsoPrimaryButton(
                          label: AppLocalizations.t('sso_login_upper'),
                          isLoading: _isSubmitting,
                          onTap: _submitLogin,
                        ),
                        const SizedBox(height: 26),
                        const ArigatoSsoOrDivider(),
                        const SizedBox(height: 22),
                        ArigatoSsoSocialButton(
                          label: AppLocalizations.t('login_google_btn'),
                          leading: const ArigatoGoogleGLogo(size: 19),
                          enabled: !_isSubmitting,
                          onTap: () => _onSocialLogin('Google'),
                        ),
                        const SizedBox(height: 12),
                        ArigatoSsoSocialButton(
                          label: AppLocalizations.t('login_apple_btn'),
                          leading: const Icon(
                            Icons.apple,
                            color: Colors.white,
                            size: 21,
                          ),
                          enabled: !_isSubmitting,
                          onTap: () => _onSocialLogin('Apple'),
                        ),
                        const SizedBox(height: 28),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                onTap: _onForgotPassword,
                                child: Text(
                                  AppLocalizations.t('sso_forgot_upper'),
                                  style: GoogleFonts.montserrat(
                                    color: const Color(0xFF910029),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ),
                            const Text(
                              '|',
                              style: TextStyle(color: Colors.white24),
                            ),
                            MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                onTap: _navigateToRegister,
                                child: Text(
                                  AppLocalizations.t(
                                    'sso_create_account_upper',
                                  ),
                                  style: GoogleFonts.montserrat(
                                    color: const Color(0xFF910029),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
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
            ArigatoSsoFooter(
              onTermsTap: () =>
                  _showErrorSnackBar(AppLocalizations.t('welcome_terms_toast')),
              onPrivacyTap: () => _showErrorSnackBar(
                AppLocalizations.t('welcome_privacy_toast'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!PlatformLayout.isMobileLayout(context)) {
      return _buildWideSsoLoginScaffold(context);
    }

    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            // 1. Жоғарғы артқа қайту тақтасы (Top Bar)
            _buildTopBar(context),

            // 2. Айналдырмалы мазмұн
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  children: [
                    const SizedBox(height: 12),

                    // Қосымша логотипі (App Icon Centerpiece)
                    _buildAppIconHero(),

                    const SizedBox(height: 20),

                    // Негізгі тақырып: "Қайта оралуыңызбен!"
                    Text(
                      AppLocalizations.t('login_title'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.lato(
                        color: theme.colorScheme.onSurface,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),

                    const SizedBox(height: 8),

                    // Қосалқы сипаттама
                    Text(
                      AppLocalizations.t('login_hero_subtitle'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.lato(
                        color: colors.secondaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        height: 1.4,
                      ),
                    ),

                    const SizedBox(height: 28),

                    // Әлеуметтік желілермен кіру (Google, Apple)
                    _buildSocialLoginButtons(),

                    const SizedBox(height: 26),

                    // "НЕМЕСЕ E-MAIL АРҚЫЛЫ" бөлгіші
                    _buildOrDivider(),

                    const SizedBox(height: 24),

                    // E-mail және Құпия сөз өрістері
                    _buildInputFields(),

                    const SizedBox(height: 16),

                    // "Мені есте сақтау" және "Құпия сөзді ұмыттыңыз ба?"
                    _buildRememberAndForgotRow(),

                    const SizedBox(height: 28),

                    // "Кіру →" негізгі батырмасы
                    _buildSubmitButton(),

                    const SizedBox(height: 22),

                    // Төменгі сілтеме: "Аккаунтыңыз жоқ па? Тіркелу"
                    _buildRegisterFooter(),

                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 1. Жоғарғы артқа қайту тақтасы
  Widget _buildTopBar(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      child: IconButton(
        onPressed: () => Navigator.of(context).pop(),
        icon: Icon(
          Icons.arrow_back_rounded,
          color: Theme.of(context).colorScheme.onSurface,
          size: 22,
        ),
        splashRadius: 20,
      ),
    );
  }

  /// 2. Қосымша логотипі (App Icon Centerpiece with Japanese "あ" Badge)
  Widget _buildAppIconHero() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Center(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Негізгі шаршы иконка (76x76, borderRadius: 20)
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: AppColors.accent.withValues(alpha: 0.4),
                  blurRadius: 24,
                  spreadRadius: 2,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(
                'assets/images/app_icon.png',
                width: 76,
                height: 76,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Center(
                  child: Text(
                    'め',
                    style: GoogleFonts.notoSansJp(
                      color: Colors.white,
                      fontSize: 40,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Оң жақ төменгі мини белгі (26x26, Japanese "あ")
          Positioned(
            bottom: -4,
            right: -4,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: colors.secondarySurface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: theme.scaffoldBackgroundColor,
                  width: 2,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                'あ',
                style: GoogleFonts.notoSansJp(
                  color: theme.colorScheme.onSurface,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 3. Әлеуметтік желілермен кіру батырмалары
  Widget _buildSocialLoginButtons() {
    return Column(
      children: [
        // Google арқылы кіру
        InkWell(
          onTap: () => _onSocialLogin('Google'),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 52,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.of(context).secondarySurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.of(context).border,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.onSurface,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'G',
                    style: GoogleFonts.lato(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  AppLocalizations.t('login_google_btn'),
                  style: GoogleFonts.lato(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Apple арқылы кіру
        InkWell(
          onTap: () => _onSocialLogin('Apple'),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 52,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.of(context).secondarySurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.of(context).border,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.apple,
                  color: Theme.of(context).colorScheme.onSurface,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Text(
                  AppLocalizations.t('login_apple_btn'),
                  style: GoogleFonts.lato(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 4. "НЕМЕСЕ E-MAIL АРҚЫЛЫ" бөлгіші
  Widget _buildOrDivider() {
    final colors = AppColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Divider(
            color: colors.navDivider,
            thickness: 1,
            height: 1,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            AppLocalizations.t('login_or_email'),
            style: GoogleFonts.lato(
              color: colors.secondaryText,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
        ),
        Expanded(
          child: Divider(
            color: colors.navDivider,
            thickness: 1,
            height: 1,
          ),
        ),
      ],
    );
  }

  /// 5. E-mail және Құпия сөз өрістері
  Widget _buildInputFields() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Электрондық пошта
        Text(
          AppLocalizations.t('login_email_label'),
          style: GoogleFonts.lato(
            color: theme.colorScheme.onSurface,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 54,
          child: TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            style: GoogleFonts.lato(
              color: theme.colorScheme.onSurface,
              fontSize: 14,
            ),
            cursorColor: AppColors.accent,
            decoration: InputDecoration(
              filled: true,
              fillColor: colors.secondarySurface,
              hintText: 'email@example.com',
              hintStyle: GoogleFonts.lato(
                color: colors.secondaryText,
                fontSize: 14,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              prefixIcon: Icon(
                Icons.mail_outline_rounded,
                color: colors.secondaryText,
                size: 20,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: colors.border, width: 1),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: colors.border, width: 1),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
              ),
            ),
          ),
        ),

        const SizedBox(height: 18),

        // Құпия сөз (ұ әрпі дұрыс шығуы қамтамасыз етілген)
        Text(
          AppLocalizations.t('login_password_label'),
          style: GoogleFonts.lato(
            color: theme.colorScheme.onSurface,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 54,
          child: TextField(
            controller: _passwordController,
            obscureText: _isPasswordObscured,
            style: GoogleFonts.lato(
              color: theme.colorScheme.onSurface,
              fontSize: 14,
            ),
            cursorColor: AppColors.accent,
            decoration: InputDecoration(
              filled: true,
              fillColor: colors.secondarySurface,
              hintText: AppLocalizations.t('login_password_hint'),
              hintStyle: GoogleFonts.lato(
                color: colors.secondaryText,
                fontSize: 14,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              prefixIcon: Icon(
                Icons.lock_outline_rounded,
                color: colors.secondaryText,
                size: 20,
              ),
              suffixIcon: IconButton(
                icon: Icon(
                  _isPasswordObscured
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: colors.secondaryText,
                  size: 20,
                ),
                onPressed: () {
                  setState(() {
                    _isPasswordObscured = !_isPasswordObscured;
                  });
                },
                splashRadius: 20,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: colors.border, width: 1),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: colors.border, width: 1),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 6. "Мені есте сақтау" және "Құпия сөзді ұмыттыңыз ба?"
  Widget _buildRememberAndForgotRow() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Сол жақ: "Мені есте сақтау"
        InkWell(
          onTap: () {
            setState(() {
              _rememberMe = !_rememberMe;
            });
          },
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: _rememberMe
                        ? AppColors.accent
                        : colors.secondarySurface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: _rememberMe
                          ? AppColors.accent
                          : colors.border,
                      width: 1.5,
                    ),
                  ),
                  child: _rememberMe
                      ? const Center(
                          child: Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 10),
                Text(
                  AppLocalizations.t('login_remember_me'),
                  style: GoogleFonts.lato(
                    color: theme.colorScheme.onSurface,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),

        // Оң жақ: "Құпия сөзді ұмыттыңыз ба?" (ұ әрпі толық қолдау табады)
        InkWell(
          onTap: _onForgotPassword,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              AppLocalizations.t('login_forgot_password'),
              style: GoogleFonts.lato(
                color: AppColors.softAccent,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 7. "Кіру →" негізгі батырмасы
  Widget _buildSubmitButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: _submitLogin,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              AppLocalizations.t('login_submit_btn'),
              style: GoogleFonts.lato(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.arrow_forward_rounded,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  /// 8. Төменгі сілтеме: "Аккаунтыңыз жоқ па? Тіркелу"
  Widget _buildRegisterFooter() {
    return Center(
      child: InkWell(
        onTap: _navigateToRegister,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppLocalizations.t('login_no_account_prompt'),
                style: GoogleFonts.lato(
                  color: AppColors.of(context).secondaryText,
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                ),
              ),
              Text(
                AppLocalizations.t('login_register_link'),
                style: GoogleFonts.lato(
                  color: AppColors.softAccent,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
