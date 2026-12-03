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
import 'login_screen.dart';
import 'onboarding_emotion_screen.dart';

/// Onboarding Step 3/3: Аккаунт тіркеу экраны
class OnboardingRegisterScreen extends StatefulWidget {
  const OnboardingRegisterScreen({
    super.key,
    this.selectedGenresCount = 3,
    this.selectedAnimeCount = 5,
  });

  final int selectedGenresCount;
  final int selectedAnimeCount;

  @override
  State<OnboardingRegisterScreen> createState() =>
      _OnboardingRegisterScreenState();
}

class _OnboardingRegisterScreenState extends State<OnboardingRegisterScreen> {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _isPasswordObscured = true;
  bool _isConfirmPasswordObscured = true;
  bool _termsAgreed = true;
  String? _errorText;

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<Map<String, String>?> _promptGoogleSignUp() async {
    final emailCtrl = TextEditingController(
      text: _emailController.text.trim().isNotEmpty
          ? _emailController.text.trim()
          : 'google.user@gmail.com',
    );
    final nameCtrl = TextEditingController(
      text: _usernameController.text.trim().isNotEmpty
          ? _usernameController.text.trim()
          : 'Google User',
    );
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
            AppLocalizations.t('register_google_btn'),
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

  Future<void> _onSocialSignUp(String provider) async {
    final String slug = provider.trim().toLowerCase();
    String email = _emailController.text.trim().isNotEmpty
        ? _emailController.text.trim().toLowerCase()
        : '$slug.user@arigato.app';
    String name = _usernameController.text.trim().isNotEmpty
        ? _usernameController.text.trim()
        : '$provider User';
    String avatarUrl = authService.avatarUrlNotifier.value;

    if (slug == 'google') {
      final picked = await _promptGoogleSignUp();
      if (picked == null || !mounted) return;
      if ((picked['email'] ?? '').isNotEmpty) email = picked['email']!;
      if ((picked['name'] ?? '').isNotEmpty) name = picked['name']!;
      if ((picked['avatarUrl'] ?? '').isNotEmpty) avatarUrl = picked['avatarUrl']!;
    }

    final favoriteGenres = await ApiService.loadFavoriteGenres();
    final AuthApiResult authRes = slug == 'google'
        ? await ApiService.loginWithGoogle(
            email: email,
            name: name,
            avatarUrl: avatarUrl,
            favoriteGenres: favoriteGenres,
          )
        : await ApiService.registerWithEmail(
            name: name,
            email: email,
            favoriteGenres: favoriteGenres,
            avatarUrl: avatarUrl,
          );

    if (!mounted) return;

    if (authRes.isBanned) {
      _showValidationError(
        authRes.message.isNotEmpty
            ? authRes.message
            : AppLocalizations.t('auth_account_blocked'),
      );
      return;
    }

    if (!authRes.success && !authRes.offline) {
      _showValidationError(authRes.message);
      return;
    }

    final String serverName =
        (authRes.user?['name'] ?? name).toString().trim();
    final String serverAvatar =
        (authRes.user?['avatarUrl'] ?? avatarUrl).toString().trim();

    await authService.signInWithSession(
      username: serverName.isNotEmpty ? serverName : name,
      email: email,
      avatarUrl: serverAvatar.isNotEmpty ? serverAvatar : null,
      serverUser: authRes.user,
    );
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.tp(
              'register_social_toast',
              {'provider': provider},
            ),
            style: GoogleFonts.lato(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          backgroundColor: Theme.of(context).cardColor,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1400),
        ),
      );

    _navigateToHome();
  }

  void _showValidationError(String message) {
    setState(() {
      _errorText = message;
    });
    final theme = Theme.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: GoogleFonts.lato(color: theme.colorScheme.onSurface),
          ),
          backgroundColor: theme.cardColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _submitRegistration() async {
    if (!_termsAgreed) {
      _showValidationError(AppLocalizations.t('register_terms_required_toast'));
      return;
    }

    final String rawEmail = _emailController.text.trim().toLowerCase();
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (rawEmail.isEmpty || !emailRegex.hasMatch(rawEmail)) {
      _showValidationError(AppLocalizations.t('register_email_invalid'));
      return;
    }

    final String password = _passwordController.text;
    if (password.length < 6) {
      _showValidationError(AppLocalizations.t('register_password_short'));
      return;
    }

    final String confirmPassword = _confirmPasswordController.text;
    if (password != confirmPassword) {
      _showValidationError(AppLocalizations.t('register_passwords_mismatch'));
      return;
    }

    setState(() {
      _errorText = null;
    });

    final String rawName = _usernameController.text.trim();
    final String resolvedName = rawName.isNotEmpty
        ? rawName
        : (rawEmail.contains('@')
            ? rawEmail.split('@').first
            : 'Arigato Member');

    final favoriteGenres = await ApiService.loadFavoriteGenres();
    final AuthApiResult regRes = await ApiService.registerWithEmail(
      name: resolvedName,
      email: rawEmail,
      password: password,
      favoriteGenres: favoriteGenres,
      avatarUrl: authService.avatarUrlNotifier.value,
    );

    if (!mounted) return;

    if (regRes.isBanned) {
      _showValidationError(
        regRes.message.isNotEmpty
            ? regRes.message
            : AppLocalizations.t('auth_account_blocked'),
      );
      return;
    }

    if (!regRes.success && !regRes.offline) {
      _showValidationError(regRes.message);
      return;
    }

    await authService.signInWithSession(
      username: resolvedName,
      email: rawEmail,
      serverUser: regRes.user,
    );
    if (!mounted) return;

    final theme = Theme.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.t('register_welcome_toast'),
            style: GoogleFonts.lato(color: theme.colorScheme.onSurface),
          ),
          backgroundColor: theme.cardColor,
          behavior: SnackBarBehavior.floating,
        ),
      );

    _navigateToHome();
  }

  void _navigateToHome() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MainShell()),
      (route) => false,
    );
  }

  void _navigateToLogin() {
    if (!PlatformLayout.isMobileLayout(context)) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginScreen(fromWelcome: true)),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  void _continueWideRegistrationToGenres() {
    final String rawEmail = _emailController.text.trim().toLowerCase();
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (rawEmail.isEmpty || !emailRegex.hasMatch(rawEmail)) {
      _showValidationError(AppLocalizations.t('register_email_invalid'));
      return;
    }
    final String password = _passwordController.text;
    if (password.length < 6) {
      _showValidationError(AppLocalizations.t('register_password_short'));
      return;
    }
    final String rawName = _usernameController.text.trim();
    final String resolvedName = rawName.isNotEmpty
        ? rawName
        : (rawEmail.contains('@')
            ? rawEmail.split('@').first
            : 'Arigato Member');

    setState(() => _errorText = null);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OnboardingEmotionScreen(
          pendingName: resolvedName,
          pendingEmail: rawEmail,
          pendingPassword: password,
        ),
      ),
    );
  }

  Widget _buildWideSsoRegisterScaffold(BuildContext context) {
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
                          AppLocalizations.t('sso_register_title'),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 32),
                        ArigatoSsoUnderlineField(
                          controller: _usernameController,
                          label: AppLocalizations.t('sso_name_label'),
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: 20),
                        ArigatoSsoUnderlineField(
                          controller: _emailController,
                          label: AppLocalizations.t('auth_label_email'),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: 20),
                        ArigatoSsoUnderlineField(
                          controller: _passwordController,
                          label: AppLocalizations.t('auth_label_password'),
                          obscureText: _isPasswordObscured,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) =>
                              _continueWideRegistrationToGenres(),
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
                        if (_errorText != null && _errorText!.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            _errorText!,
                            style: GoogleFonts.lato(
                              color: const Color(0xFFFF4D79),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 32),
                        ArigatoSsoPrimaryButton(
                          label: AppLocalizations.t(
                            'sso_register_continue_upper',
                          ),
                          onTap: _continueWideRegistrationToGenres,
                        ),
                        const SizedBox(height: 26),
                        const ArigatoSsoOrDivider(),
                        const SizedBox(height: 22),
                        ArigatoSsoSocialButton(
                          label: AppLocalizations.t('login_google_btn'),
                          leading: const ArigatoGoogleGLogo(size: 19),
                          onTap: () => _onSocialSignUp('Google'),
                        ),
                        const SizedBox(height: 12),
                        ArigatoSsoSocialButton(
                          label: AppLocalizations.t('login_apple_btn'),
                          leading: const Icon(
                            Icons.apple,
                            color: Colors.white,
                            size: 21,
                          ),
                          onTap: () => _onSocialSignUp('Apple'),
                        ),
                        const SizedBox(height: 28),
                        Center(
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              onTap: _navigateToLogin,
                              child: RichText(
                                textAlign: TextAlign.center,
                                text: TextSpan(
                                  style: GoogleFonts.montserrat(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.4,
                                  ),
                                  children: [
                                    TextSpan(
                                      text:
                                          '${AppLocalizations.t('sso_have_account_upper')} ',
                                      style: const TextStyle(
                                        color: Color(0xFF9A9AA4),
                                      ),
                                    ),
                                    TextSpan(
                                      text:
                                          AppLocalizations.t('sso_login_upper'),
                                      style: const TextStyle(
                                        color: Color(0xFF910029),
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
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
              ),
            ),
            ArigatoSsoFooter(
              onTermsTap: () => _showValidationError(
                AppLocalizations.t('welcome_terms_toast'),
              ),
              onPrivacyTap: () => _showValidationError(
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
      return _buildWideSsoRegisterScaffold(context);
    }

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            // 1. Бірыңғай жоғарғы навигация тақтасы (Қадам 3 / 3)
            _buildHeader(context),
            Divider(color: AppColors.of(context).navDivider, height: 1, thickness: 1),

            // 2. Негізгі айналдырмалы мазмұн
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 24),

                    // Басты тақырып
                    Text(
                      AppLocalizations.t('register_hero_title'),
                      style: GoogleFonts.lato(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),

                    const SizedBox(height: 8),

                    // Сипаттама
                    Text(
                      AppLocalizations.t('register_hero_subtitle'),
                      style: GoogleFonts.lato(
                        color: AppColors.textSecondary,
                        fontSize: 13.5,
                        height: 1.4,
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Таңдалған жинақ карточкасы (Summary Card)
                    _buildSummaryCard(),

                    const SizedBox(height: 20),

                    // Google & Apple арқылы тіркелу батырмалары
                    _buildSocialButtons(),

                    const SizedBox(height: 22),

                    // Бөлгіш сызық ("НЕМЕСЕ E-MAIL АРҚЫЛЫ")
                    _buildOrDivider(),

                    const SizedBox(height: 22),

                    // Тіркелу формасы (Username, Email, Password)
                    _buildRegistrationForm(),

                    const SizedBox(height: 18),

                    // Қолдану шарттарымен келісу (Checkbox + RichText)
                    _buildTermsCheckbox(),

                    const SizedBox(height: 24),

                    // Басты батырма: "Тіркелу және бастау →"
                    _buildSubmitButton(),

                    const SizedBox(height: 18),

                    // Төменгі сілтеме: "Тіркелгенсіз бе? Кіру"
                    _buildLoginFooter(),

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

  /// 1. Бірыңғай жоғарғы навигация тақтасы (Қадам 3 / 3)
  Widget _buildHeader(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Артқа қайту батырмасы
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(
              Icons.arrow_back_rounded,
              color: Theme.of(context).colorScheme.onSurface,
              size: 22,
            ),
            splashRadius: 20,
          ),

          // Ортаңғы қадам көрсеткіші капсуласы (Қадам 3 / 3)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.of(context).secondarySurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.of(context).border, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Кішкентай қызыл нүкте (#910029)
                Container(
                  width: 4,
                  height: 4,
                  decoration: const BoxDecoration(
                    color: AppColors.accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  AppLocalizations.t('onboarding_step_3_3'),
                  style: GoogleFonts.lato(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 1,
                  height: 12,
                  color: AppColors.of(context).border,
                ),
                const SizedBox(width: 10),
                // 1-қадам (аяқталған)
                Container(
                  width: 10,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(width: 4),
                // 2-қадам (аяқталған)
                Container(
                  width: 10,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(width: 4),
                // 3-қадам (белсенді)
                Container(
                  width: 14,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ],
            ),
          ),

          // Орталықты теңестіру (Өткізу батырмасы алынып тасталды)
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  /// 2. Таңдалған жинақ карточкасы (Summary Card)
  Widget _buildSummaryCard() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        children: [
          // Сол жақтағы белгіше контейнері (42x42)
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: colors.secondarySurface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Icon(
                Icons.auto_awesome_outlined,
                color: theme.colorScheme.onSurface,
                size: 20,
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Ортаңғы сипаттама
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.t('register_summary_ready'),
                  style: GoogleFonts.lato(
                    color: theme.colorScheme.onSurface,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  AppLocalizations.tp(
                    'register_summary_counts',
                    {
                      'genres': '${widget.selectedGenresCount}',
                    },
                  ),
                  style: GoogleFonts.lato(
                    color: AppColors.softAccent,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          // Оң жақтағы расталған белгісі
          Icon(
            Icons.verified_outlined,
            color: theme.colorScheme.onSurface,
            size: 20,
          ),
        ],
      ),
    );
  }

  /// 3. Әлеуметтік желілер арқылы тіркелу батырмалары
  Widget _buildSocialButtons() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Column(
      children: [
        // Google батырмасы
        InkWell(
          onTap: () => _onSocialSignUp('Google'),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 50,
            width: double.infinity,
            decoration: BoxDecoration(
              color: colors.secondarySurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border, width: 1),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'G',
                    style: GoogleFonts.lato(
                      color: theme.scaffoldBackgroundColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  AppLocalizations.t('register_google_btn'),
                  style: GoogleFonts.lato(
                    color: theme.colorScheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Apple батырмасы
        InkWell(
          onTap: () => _onSocialSignUp('Apple'),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 50,
            width: double.infinity,
            decoration: BoxDecoration(
              color: colors.secondarySurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border, width: 1),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.apple,
                  color: theme.colorScheme.onSurface,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Text(
                  AppLocalizations.t('register_apple_btn'),
                  style: GoogleFonts.lato(
                    color: theme.colorScheme.onSurface,
                    fontSize: 14,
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
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            AppLocalizations.t('login_or_email'),
            style: GoogleFonts.lato(
              color: colors.secondaryText,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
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

  /// 5. Тіркелу формасы (Email, Password, Confirm Password, Name + Strength bar)
  Widget _buildRegistrationForm() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final int pwdLen = _passwordController.text.length;
    final int strengthLevel =
        pwdLen >= 10 ? 3 : (pwdLen >= 6 ? 2 : (pwdLen > 0 ? 1 : 0));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Электрондық пошта (Email)
        _buildFieldLabel(
          title: AppLocalizations.t('login_email_label'),
          badge: AppLocalizations.t('register_badge_verify'),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 52,
          child: TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
            style: GoogleFonts.lato(
              color: theme.colorScheme.onSurface,
              fontSize: 14,
            ),
            cursorColor: AppColors.accent,
            decoration: _buildInputDecoration(
              hintText: 'email@example.com',
              suffixIcon: Icon(
                Icons.mail_outline_rounded,
                color: colors.secondaryText,
                size: 20,
              ),
            ),
          ),
        ),

        const SizedBox(height: 16),

        // 2. Құпия сөз
        _buildFieldLabel(
          title: AppLocalizations.t('login_password_label'),
          badge: AppLocalizations.t('register_badge_min_chars'),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 52,
          child: TextField(
            controller: _passwordController,
            obscureText: _isPasswordObscured,
            onChanged: (_) => setState(() => _errorText = null),
            style: GoogleFonts.lato(
              color: theme.colorScheme.onSurface,
              fontSize: 14,
            ),
            cursorColor: AppColors.accent,
            decoration: _buildInputDecoration(
              hintText: AppLocalizations.t('register_badge_min_chars'),
              suffixIcon: IconButton(
                icon: Icon(
                  _isPasswordObscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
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
            ),
          ),
        ),

        const SizedBox(height: 16),

        // 3. Құпиясөзді қайта теру (Confirm Password)
        _buildFieldLabel(
          title: AppLocalizations.t('register_confirm_password_label'),
          badge: AppLocalizations.t('register_badge_match'),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 52,
          child: TextField(
            controller: _confirmPasswordController,
            obscureText: _isConfirmPasswordObscured,
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
            style: GoogleFonts.lato(
              color: theme.colorScheme.onSurface,
              fontSize: 14,
            ),
            cursorColor: AppColors.accent,
            decoration: _buildInputDecoration(
              hintText: AppLocalizations.t('register_confirm_password_hint'),
              suffixIcon: IconButton(
                icon: Icon(
                  _isConfirmPasswordObscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: colors.secondaryText,
                  size: 20,
                ),
                onPressed: () {
                  setState(() {
                    _isConfirmPasswordObscured = !_isConfirmPasswordObscured;
                  });
                },
                splashRadius: 20,
              ),
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Құпия сөз сенімділік индикаторы (Password Strength Bar)
        Row(
          children: List.generate(3, (index) {
            final bool active = index < strengthLevel;
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: index < 2 ? 8 : 0),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 4,
                  decoration: BoxDecoration(
                    color: active
                        ? AppColors.accent
                        : colors.shimmerHighlight,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            );
          }),
        ),

        const SizedBox(height: 16),

        // 4. Аты-жөні немесе лақап аты (міндетті емес)
        _buildFieldLabel(
          title: AppLocalizations.t('register_username_label'),
          badge: '',
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 52,
          child: TextField(
            controller: _usernameController,
            style: GoogleFonts.lato(
              color: theme.colorScheme.onSurface,
              fontSize: 14,
            ),
            cursorColor: AppColors.accent,
            decoration: _buildInputDecoration(
              hintText: AppLocalizations.t('register_username_hint'),
              suffixIcon: Icon(
                Icons.badge_outlined,
                color: colors.secondaryText,
                size: 20,
              ),
            ),
          ),
        ),

        if (_errorText != null) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.error.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.error.withValues(alpha: 0.55),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppColors.error,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _errorText!,
                    style: GoogleFonts.lato(
                      color: theme.colorScheme.onSurface,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFieldLabel({required String title, required String badge}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: GoogleFonts.lato(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          badge,
          style: GoogleFonts.lato(
            color: AppColors.softAccent,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  InputDecoration _buildInputDecoration({
    required String hintText,
    Widget? suffixIcon,
  }) {
    final colors = AppColors.of(context);
    return InputDecoration(
      filled: true,
      fillColor: colors.secondarySurface,
      hintText: hintText,
      hintStyle: GoogleFonts.lato(
        color: colors.secondaryText,
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.border, width: 1),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.border, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
      ),
    );
  }

  /// 6. Қолдану шарттарымен келісу (Checkbox + RichText)
  Widget _buildTermsCheckbox() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return InkWell(
      onTap: () {
        setState(() {
          _termsAgreed = !_termsAgreed;
        });
      },
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Интерактивті шаршы белгі (20x20)
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: _termsAgreed ? AppColors.accent : colors.secondarySurface,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _termsAgreed ? AppColors.accent : colors.border,
                  width: 1.5,
                ),
              ),
              child: _termsAgreed
                  ? const Center(
                      child: Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            // Мәтін
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: GoogleFonts.lato(
                    fontSize: 13,
                    height: 1.35,
                  ),
                  children: [
                    TextSpan(
                      text: AppLocalizations.t('register_terms_1'),
                      style: TextStyle(
                        color: theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextSpan(
                      text: AppLocalizations.t('register_terms_2'),
                      style: const TextStyle(
                        color: AppColors.softAccent,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    TextSpan(
                      text: AppLocalizations.t('register_terms_3'),
                      style: TextStyle(
                        color: theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextSpan(
                      text: AppLocalizations.t('register_terms_4'),
                      style: const TextStyle(
                        color: AppColors.softAccent,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 7. "Тіркелу және бастау →" негізгі батырмасы
  Widget _buildSubmitButton() {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: _submitRegistration,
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
              AppLocalizations.t('register_submit_btn'),
              style: GoogleFonts.lato(
                fontSize: 16,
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

  /// 8. Төменгі сілтеме: "Тіркелгенсіз бе? Кіру"
  Widget _buildLoginFooter() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Center(
      child: InkWell(
        onTap: _navigateToLogin,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppLocalizations.t('register_have_account_prompt'),
                style: GoogleFonts.lato(
                  color: colors.secondaryText,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                ),
              ),
              Text(
                AppLocalizations.t('login_submit_btn'),
                style: GoogleFonts.lato(
                  color: theme.colorScheme.onSurface,
                  fontSize: 13.5,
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
