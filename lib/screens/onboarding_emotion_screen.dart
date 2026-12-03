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
import 'onboarding_register_screen.dart';

/// Эмоция және жанр таңдау экраны (Onboarding Step 2/3)
class OnboardingEmotionScreen extends StatefulWidget {
  const OnboardingEmotionScreen({
    super.key,
    this.alreadyRegistered = false,
    this.pendingName,
    this.pendingEmail,
    this.pendingPassword,
  });

  /// 1-қадамда аккаунт тіркеліп, сессия сақталған ба (true болса `POST /api/auth/register` қайта шақырылмайды)
  final bool alreadyRegistered;

  /// Үлкен экрандағы (`shortestSide >= 600`) тіркелу ағымынан келген деректер
  final String? pendingName;
  final String? pendingEmail;
  final String? pendingPassword;

  @override
  State<OnboardingEmotionScreen> createState() =>
      _OnboardingEmotionScreenState();
}

class _OnboardingEmotionScreenState extends State<OnboardingEmotionScreen> {
  // Бастапқыда 3 жанр таңдаулы тұрады (скриншот бойынша)
  final Set<String> _selected = {
    'onboarding_chip_action_shonen',
    'onboarding_chip_samurai',
    'onboarding_chip_isekai',
  };
  bool _isFinishingRegistration = false;

  static const List<_ChipData> _allWideGenreChips = [
    _ChipData(
      icon: Icons.bolt_rounded,
      labelKey: 'onboarding_chip_action_shonen',
    ),
    _ChipData(
      icon: Icons.sports_martial_arts_rounded,
      labelKey: 'onboarding_chip_samurai',
    ),
    _ChipData(
      icon: Icons.shield_outlined,
      labelKey: 'onboarding_chip_superheroes',
    ),
    _ChipData(
      icon: Icons.sports_score_rounded,
      labelKey: 'onboarding_chip_sports',
    ),
    _ChipData(
      icon: Icons.auto_fix_high_rounded,
      labelKey: 'onboarding_chip_fantasy',
    ),
    _ChipData(
      icon: Icons.public_rounded,
      labelKey: 'onboarding_chip_isekai',
    ),
    _ChipData(
      icon: Icons.menu_book_rounded,
      labelKey: 'onboarding_chip_mythology',
    ),
    _ChipData(
      icon: Icons.hourglass_empty_rounded,
      labelKey: 'onboarding_chip_time_travel',
    ),
    _ChipData(
      icon: Icons.favorite_border_rounded,
      labelKey: 'onboarding_chip_romance',
    ),
    _ChipData(
      icon: Icons.psychology_outlined,
      labelKey: 'onboarding_chip_psych_thriller',
    ),
    _ChipData(
      icon: Icons.search_rounded,
      labelKey: 'onboarding_chip_detective',
    ),
    _ChipData(
      icon: Icons.sentiment_satisfied_alt_rounded,
      labelKey: 'onboarding_chip_comedy_slice',
    ),
  ];

  void _toggle(String genre) {
    setState(() {
      if (_selected.contains(genre)) {
        _selected.remove(genre);
      } else {
        _selected.add(genre);
      }
    });
  }

  Future<void> _finishWideRegistration() async {
    if (_selected.length < 3 || _isFinishingRegistration) return;
    final selectedGenres =
        _selected.map((key) => AppLocalizations.t(key)).toList();
    await ApiService.saveFavoriteGenres(selectedGenres);

    final AuthUser? activeUser = authService.currentUser.value;
    final bool isAlreadySignedIn =
        widget.alreadyRegistered ||
        (activeUser != null && activeUser.isLoggedIn && activeUser.email.isNotEmpty);

    // 2-қадамда аккаунт бұрын тіркелген болса, POST /api/auth/register ҚАЙТА ШАҚЫРЫЛМАЙДЫ!
    // Тек PUT /api/users/:id/profile арқылы таңдалған жанрлар сақталып, бірден MainShell ашылады.
    if (isAlreadySignedIn) {
      setState(() => _isFinishingRegistration = true);
      try {
        final String resolvedEmail = (activeUser?.email ?? '').trim().isNotEmpty
            ? activeUser!.email
            : (widget.pendingEmail ?? '').trim().toLowerCase();
        final String resolvedName = (activeUser?.username ?? '').trim().isNotEmpty
            ? activeUser!.username
            : (widget.pendingName ?? '').trim();
        final String resolvedId = (activeUser?.id ?? '').trim();

        if (resolvedEmail.isNotEmpty || resolvedId.isNotEmpty) {
          await ApiService.updateUserProfile(
            id: resolvedId.isNotEmpty ? resolvedId : null,
            email: resolvedEmail,
            favoriteGenres: selectedGenres,
          );
          await authService.signInWithSession(
            id: resolvedId.isNotEmpty ? resolvedId : null,
            username: resolvedName,
            email: resolvedEmail,
            avatarUrl: activeUser?.avatarUrl,
            language: activeUser?.language,
            favoriteGenres: selectedGenres,
            kodikEnabled: activeUser?.kodikEnabled,
            role: activeUser?.role,
          );
        }
        if (!mounted) return;

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.t('register_welcome_toast'),
                style: GoogleFonts.lato(color: Colors.white),
              ),
              backgroundColor: const Color(0xFF141418),
              behavior: SnackBarBehavior.floating,
            ),
          );

        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const MainShell()),
          (route) => false,
        );
      } finally {
        if (mounted) setState(() => _isFinishingRegistration = false);
      }
      return;
    }

    final String pendingEmail = (widget.pendingEmail ?? '').trim();
    if (pendingEmail.isEmpty) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => OnboardingRegisterScreen(
            selectedGenresCount: _selected.length,
          ),
        ),
      );
      return;
    }

    setState(() => _isFinishingRegistration = true);
    try {
      final String resolvedName = (widget.pendingName ?? '').trim();
      if (resolvedName.isEmpty ||
          resolvedName.contains('@') ||
          resolvedName.toLowerCase() == pendingEmail.toLowerCase()) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.t('auth_name_required'),
                style: GoogleFonts.lato(color: Colors.white),
              ),
              backgroundColor: AppColors.error,
              behavior: SnackBarBehavior.floating,
            ),
          );
        return;
      }

      final AuthApiResult regRes = await ApiService.registerWithEmail(
        name: resolvedName,
        email: pendingEmail,
        password: widget.pendingPassword ?? '',
        favoriteGenres: selectedGenres,
        avatarUrl: authService.avatarUrlNotifier.value,
      );
      if (!mounted) return;

      if (regRes.isBanned || !regRes.success) {
        final String errMsg = regRes.statusCode == 409
            ? AppLocalizations.t('auth_email_already_registered')
            : (regRes.message.isNotEmpty
                ? regRes.message
                : AppLocalizations.t('error_load_data'));
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                errMsg,
                style: GoogleFonts.lato(color: Colors.white),
              ),
              backgroundColor: AppColors.error,
              behavior: SnackBarBehavior.floating,
            ),
          );
        return;
      }

      await authService.signInWithSession(
        username: resolvedName,
        email: pendingEmail,
        favoriteGenres: selectedGenres,
        serverUser: regRes.user,
      );
      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.t('register_welcome_toast'),
              style: GoogleFonts.lato(color: Colors.white),
            ),
            backgroundColor: const Color(0xFF141418),
            behavior: SnackBarBehavior.floating,
          ),
        );

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MainShell()),
        (route) => false,
      );
    } finally {
      if (mounted) setState(() => _isFinishingRegistration = false);
    }
  }

  Widget _buildWideGenreSelectionScaffold(BuildContext context, bool isReady) {
    final double screenW = MediaQuery.sizeOf(context).width;
    final int crossAxisCount = screenW >= 780 ? 4 : 3;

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
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          AppLocalizations.t('onboarding_emotion_title'),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          AppLocalizations.t('onboarding_emotion_subtitle'),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.lato(
                            color: const Color(0xFFA0A0AA),
                            fontSize: 14,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 28),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _allWideGenreChips.length,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                            childAspectRatio: 1.65,
                          ),
                          itemBuilder: (context, index) {
                            final chip = _allWideGenreChips[index];
                            final bool selected =
                                _selected.contains(chip.labelKey);
                            return MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                onTap: () => _toggle(chip.labelKey),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? const Color(0xFF910029)
                                            .withValues(alpha: 0.22)
                                        : const Color(0xFF121216),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: selected
                                          ? const Color(0xFF910029)
                                          : Colors.white
                                              .withValues(alpha: 0.12),
                                      width: selected ? 1.8 : 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        chip.icon,
                                        color: selected
                                            ? const Color(0xFFFF4D79)
                                            : Colors.white
                                                .withValues(alpha: 0.78),
                                        size: 24,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        AppLocalizations.t(chip.labelKey),
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.lato(
                                          color: Colors.white,
                                          fontSize: 12.5,
                                          fontWeight: selected
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 28),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: ArigatoSsoPrimaryButton(
                              label: isReady
                                  ? AppLocalizations.t(
                                      'sso_finish_register_upper',
                                    )
                                  : AppLocalizations.tp(
                                      'sso_select_min_genres_upper',
                                      {'count': '${_selected.length}'},
                                    ),
                              enabled: isReady,
                              isLoading: _isFinishingRegistration,
                              onTap: _finishWideRegistration,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const ArigatoSsoFooter(),
          ],
        ),
      ),
    );
  }


  void _continueNext() {
    if (_selected.length < 3) return;

    final selectedGenres =
        _selected.map((key) => AppLocalizations.t(key)).toList();
    unawaited(ApiService.saveFavoriteGenres(selectedGenres));

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OnboardingRegisterScreen(
          selectedGenresCount: _selected.length,
        ),
      ),
    );
  }

  // Таңдалған чиптер санына қарай динамикалық сәйкестік пайызы
  int get _matchPercentage {
    final count = _selected.length;
    if (count == 0) return 0;
    if (count == 1) return 65;
    if (count == 2) return 82;
    if (count == 3) return 94;
    if (count == 4) return 96;
    return 98;
  }

  String get _matchCountLabel {
    final count = _selected.length;
    if (count == 0) return '0';
    if (count == 1) return '90+';
    if (count == 2) return '170+';
    if (count == 3) return '250+';
    if (count == 4) return '330+';
    return '420+';
  }

  @override
  Widget build(BuildContext context) {
    final isReady = _selected.length >= 3;
    if (!PlatformLayout.isMobileLayout(context)) {
      return _buildWideGenreSelectionScaffold(context, isReady);
    }

    final theme = Theme.of(context);
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            // 1. Жоғарғы навигация тақтасы (Header)
            _buildHeader(context),
            Divider(color: colors.navDivider, height: 1, thickness: 1),

            // 2. Негізгі айналдырмалы мазмұн
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 18),

                    // Тақырып және фондық "感情" су таңбасы (Hero Title & Watermark)
                    _buildHeroTitleSection(),

                    const SizedBox(height: 24),

                    // 1-санат: Адреналин мен Шайқас
                    _buildCategorySection(
                      icon: Icons.local_fire_department_outlined,
                      iconColor: AppColors.softAccent,
                      title: AppLocalizations.t('onboarding_cat_adrenaline'),
                      subtitle: AppLocalizations.t(
                        'onboarding_cat_adrenaline_sub',
                      ),
                      chips: const [
                        _ChipData(
                          icon: Icons.bolt_rounded,
                          labelKey: 'onboarding_chip_action_shonen',
                        ),
                        _ChipData(
                          icon: Icons.sports_martial_arts_rounded,
                          labelKey: 'onboarding_chip_samurai',
                        ),
                        _ChipData(
                          icon: Icons.shield_outlined,
                          labelKey: 'onboarding_chip_superheroes',
                        ),
                        _ChipData(
                          icon: Icons.sports_score_rounded,
                          labelKey: 'onboarding_chip_sports',
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),

                    // 2-санат: Сиқыр мен Қиял
                    _buildCategorySection(
                      icon: Icons.auto_awesome_outlined,
                      iconColor: AppColors.softAccent,
                      title: AppLocalizations.t('onboarding_cat_magic'),
                      subtitle: AppLocalizations.t('onboarding_cat_magic_sub'),
                      chips: const [
                        _ChipData(
                          icon: Icons.auto_fix_high_rounded,
                          labelKey: 'onboarding_chip_fantasy',
                        ),
                        _ChipData(
                          icon: Icons.public_rounded,
                          labelKey: 'onboarding_chip_isekai',
                        ),
                        _ChipData(
                          icon: Icons.menu_book_rounded,
                          labelKey: 'onboarding_chip_mythology',
                        ),
                        _ChipData(
                          icon: Icons.hourglass_empty_rounded,
                          labelKey: 'onboarding_chip_time_travel',
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),

                    // 3-санат: Сезім мен Тереңдік
                    _buildCategorySection(
                      icon: Icons.theater_comedy_outlined,
                      iconColor: AppColors.softAccent,
                      title: AppLocalizations.t('onboarding_cat_emotion'),
                      subtitle: AppLocalizations.t(
                        'onboarding_cat_emotion_sub',
                      ),
                      chips: const [
                        _ChipData(
                          icon: Icons.favorite_border_rounded,
                          labelKey: 'onboarding_chip_romance',
                        ),
                        _ChipData(
                          icon: Icons.psychology_outlined,
                          labelKey: 'onboarding_chip_psych_thriller',
                        ),
                        _ChipData(
                          icon: Icons.search_rounded,
                          labelKey: 'onboarding_chip_detective',
                        ),
                        _ChipData(
                          icon: Icons.sentiment_satisfied_alt_rounded,
                          labelKey: 'onboarding_chip_comedy_slice',
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),

                    // Динамикалық сәйкестік карточкасы ("ТАҢДАУЛЫ ЖИНАҚ")
                    _buildMatchSummaryCard(),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),

            // 3. Төменгі бекітілген батырма және күй жолағы
            _buildBottomActionBar(isReady),
          ],
        ),
      ),
    );
  }

  /// 1. Жоғарғы навигациялық тақта (Header)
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

          // Ортаңғы қадам көрсеткіші капсуласы (Қадам 2 / 3)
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
                  AppLocalizations.t('onboarding_step_2_3'),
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
                // 2-белсенді қадам
                Container(
                  width: 14,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(width: 4),
                // 3-белсенді емес қадам
                Container(
                  width: 10,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.shimmerHighlight,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ],
            ),
          ),

          // Орталықты теңестіру (Өткізу батырмасы алынды)
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  /// 2. Тақырып пен фондық "感情" су таңбасы (Watermark)
  Widget _buildHeroTitleSection() {
    return Stack(
      children: [
        // Оң жақ фондық үлкен жапон канжи "感情" су таңбасы (Watermark)
        Positioned(
          top: -10,
          right: 0,
          child: IgnorePointer(
            child: Text(
              '感情',
              style: GoogleFonts.notoSansJp(
                fontSize: 66,
                fontWeight: FontWeight.w900,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.04),
                height: 1,
              ),
            ),
          ),
        ),

        // Негізгі мәтіндер
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ЖЕКЕ ҰСЫНЫСТАР белгісі
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.accent.withValues(alpha: 0.35),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.auto_awesome,
                    size: 13,
                    color: AppColors.softAccent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    AppLocalizations.t('onboarding_personal_recs'),
                    style: GoogleFonts.lato(
                      color: AppColors.softAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Негізгі сұрақ
            Text(
              AppLocalizations.t('onboarding_emotion_title'),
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
              AppLocalizations.t('onboarding_emotion_subtitle'),
              style: GoogleFonts.lato(
                color: AppColors.of(context).secondaryText,
                fontSize: 13.5,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Санат бөлімі (Section Header + Wrap Chips)
  Widget _buildCategorySection({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required List<_ChipData> chips,
  }) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Санат тақырыбы қатары
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: iconColor),
                const SizedBox(width: 7),
                Text(
                  title,
                  style: GoogleFonts.lato(
                    color: theme.colorScheme.onSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
            Text(
              subtitle,
              style: GoogleFonts.lato(
                color: colors.secondaryText,
                fontSize: 12,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Интерактивті чиптер
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: chips.map((data) {
            final isSelected = _selected.contains(data.labelKey);
            return _buildChip(data: data, isSelected: isSelected);
          }).toList(),
        ),
      ],
    );
  }

  /// Жеке интерактивті чип
  Widget _buildChip({
    required _ChipData data,
    required bool isSelected,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _toggle(data.labelKey),
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.accent
                : AppColors.of(context).secondarySurface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isSelected
                  ? AppColors.accent
                  : AppColors.of(context).border,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                data.icon,
                size: 16,
                color: isSelected
                    ? Colors.white
                    : AppColors.of(context).secondaryText,
              ),
              const SizedBox(width: 8),
              Text(
                AppLocalizations.t(data.labelKey),
                style: GoogleFonts.lato(
                  color: isSelected
                      ? Colors.white
                      : Theme.of(context).colorScheme.onSurface,
                  fontSize: 13.5,
                  fontWeight:
                      isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              if (isSelected) ...[
                const SizedBox(width: 8),
                const Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: Colors.white,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 4. Динамикалық сәйкестік карточкасы ("ТАҢДАУЛЫ ЖИНАҚ")
  Widget _buildMatchSummaryCard() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Сол жақ белгі қорабы (Thumb up icon box)
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Center(
              child: Icon(
                Icons.thumb_up_alt_rounded,
                color: AppColors.softAccent,
                size: 20,
              ),
            ),
          ),

          const SizedBox(width: 14),

          // Оң жақ мазмұны
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Жоғарғы қатар (Атауы мен Сәйкестік пайызы)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      AppLocalizations.t('onboarding_curated_set'),
                      style: GoogleFonts.lato(
                        color: theme.colorScheme.onSurface,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        AppLocalizations.tp(
                          'onboarding_match_pct',
                          {'pct': '$_matchPercentage'},
                        ),
                        style: GoogleFonts.lato(
                          color: AppColors.softAccent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 6),

                // Төменгі сипаттама
                Text(
                  AppLocalizations.tp(
                    'onboarding_match_desc',
                    {'count': _matchCountLabel},
                  ),
                  style: GoogleFonts.lato(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 5. Төменгі бекітілген батырма және күй жолағы (Footer)
  Widget _buildBottomActionBar(bool isReady) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          top: BorderSide(color: colors.navDivider, width: 1),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Таңдау күйі (Status Row)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    isReady
                        ? Icons.check_circle_outline_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 16,
                    color: isReady
                        ? AppColors.softAccent
                        : colors.secondaryText,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    isReady
                        ? AppLocalizations.tp(
                            'onboarding_min_genres_ready',
                            {'count': '${_selected.length}'},
                          )
                        : AppLocalizations.tp(
                            'onboarding_min_genres_needed',
                            {'count': '${_selected.length}'},
                          ),
                    style: GoogleFonts.lato(
                      color: isReady
                          ? theme.colorScheme.onSurface
                          : colors.secondaryText,
                      fontSize: 13,
                      fontWeight:
                          isReady ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
              Text(
                AppLocalizations.tp(
                  'onboarding_selected_count',
                  {'count': '${_selected.length}'},
                ),
                style: GoogleFonts.lato(
                  color: colors.secondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // "Жалғастыру" батырмасы
          SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton(
              onPressed: isReady ? _continueNext : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                disabledBackgroundColor: colors.secondarySurface,
                foregroundColor: Colors.white,
                disabledForegroundColor: colors.secondaryText,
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
                    AppLocalizations.t('onboarding_continue'),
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
          ),
        ],
      ),
    );
  }
}

/// Чиптердің дерек моделі
class _ChipData {
  const _ChipData({
    required this.icon,
    required this.labelKey,
  });

  final IconData icon;
  final String labelKey;
}
