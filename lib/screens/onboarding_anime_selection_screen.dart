import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/anime_repository.dart';
import '../data/api_service.dart';
import '../services/auth_service.dart';
import 'main_shell.dart';

/// Onboarding Step 2/3: Аниме таңдау және жекелендіру экраны
class OnboardingAnimeSelectionScreen extends StatefulWidget {
  const OnboardingAnimeSelectionScreen({
    super.key,
    this.selectedGenresCount = 3,
  });

  final int selectedGenresCount;

  @override
  State<OnboardingAnimeSelectionScreen> createState() =>
      _OnboardingAnimeSelectionScreenState();
}

class _OnboardingAnimeSelectionScreenState
    extends State<OnboardingAnimeSelectionScreen> {
  final Set<String> _selectedIds = {};

  String _selectedCategory = 'ALL';
  String _searchQuery = '';

  static const List<String> _categories = [
    'ALL',
    'Action',
    'Fantasy',
    'Drama',
  ];

  List<_AnimeItem> _allAnime = const [];

  @override
  void initState() {
    super.initState();
    _loadApiAnime();
  }

  Future<void> _loadApiAnime() async {
    try {
      final list = await AnimeRepository.fetchTopAnime(1);
      if (!mounted) return;
      final mapped = list.map((a) {
        return _AnimeItem(
          id: a.id,
          title: a.displayTitle(),
          subtitle: a.subtitle.isNotEmpty ? a.subtitle : a.studio,
          meta: '${a.episodes} • ${a.year}',
          rating: a.rating,
          imageUrl: a.imageUrl,
          categories: a.genres,
        );
      }).toList();
      setState(() {
        _allAnime = mapped;
        if (_selectedIds.isEmpty && mapped.length >= 3) {
          _selectedIds.addAll(mapped.take(3).map((e) => e.id));
        }
      });
    } catch (_) {}
  }

  List<_AnimeItem> get _filteredAnime {
    return _allAnime.where((anime) {
      final matchesCategory = _selectedCategory == 'ALL' ||
          anime.categories.contains(_selectedCategory);
      final matchesSearch = _searchQuery.isEmpty ||
          anime.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          anime.subtitle.toLowerCase().contains(_searchQuery.toLowerCase());
      return matchesCategory && matchesSearch;
    }).toList();
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _skipToHome() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MainShell()),
    );
  }

  Future<void> _syncOnboardingInterests() async {
    final existingGenres = await ApiService.loadFavoriteGenres();
    final selectedGenres = <String>{...existingGenres};
    for (final item in _allAnime) {
      if (_selectedIds.contains(item.id)) {
        selectedGenres.addAll(item.categories);
      }
    }
    final genresList = selectedGenres.toList();
    await ApiService.saveFavoriteGenres(genresList);

    final user = authService.currentUser.value;
    if (user != null && user.email.trim().isNotEmpty) {
      await ApiService.registerUser(
        name: user.username,
        email: user.email,
        favoriteGenres: genresList,
      );
    }
  }

  void _continueNext() {
    if (_selectedIds.length < 3) return;

    unawaited(_syncOnboardingInterests());

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.tp(
              'onboarding_anime_added_toast',
              {'count': '${_selectedIds.length}'},
            ),
            style: GoogleFonts.lato(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          backgroundColor: Theme.of(context).cardColor,
          behavior: SnackBarBehavior.floating,
        ),
      );

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MainShell()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final isReady = _selectedIds.length >= 3;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            // 1. Айналдырмалы негізгі мазмұн
            CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                // Жоғарғы навигация және тақырып бөлігі
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Жоғарғы қатар (Артқа қайту және Өткізу)
                        _buildTopNavRow(),

                        const SizedBox(height: 16),

                        // Статус белгісі: "Сәйкестендіру"
                        Row(
                          children: [
                            const Icon(
                              Icons.check_circle_outline_rounded,
                              size: 15,
                              color: AppColors.success,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              AppLocalizations.t('onboarding_matching_badge'),
                              style: GoogleFonts.lato(
                                color: colors.secondaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 8),

                        // Қызыл белгі: ЖЕКЕ ҰСЫНЫСТАР
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.accent.withValues(alpha: 0.35),
                              width: 1,
                            ),
                          ),
                          child: Text(
                            AppLocalizations.t('onboarding_personal_recs'),
                            style: GoogleFonts.lato(
                              color: AppColors.softAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),

                        const SizedBox(height: 12),

                        // Негізгі тақырып
                        Text(
                          AppLocalizations.t('onboarding_anime_title'),
                          style: GoogleFonts.lato(
                            color: theme.colorScheme.onSurface,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),

                        const SizedBox(height: 8),

                        // Сипаттама
                        Text(
                          AppLocalizations.t('onboarding_anime_subtitle'),
                          style: GoogleFonts.lato(
                            color: colors.secondaryText,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Іздеу жолағы (Search Bar)
                        _buildSearchBar(),

                        const SizedBox(height: 14),

                        // Санат сүзгілері (Filter Chips)
                        _buildFilterChips(),

                        const SizedBox(height: 14),

                        // Талдау баннері (Analysis Info Banner)
                        _buildAnalysisBanner(),

                        const SizedBox(height: 18),
                      ],
                    ),
                  ),
                ),

                // 2 бағанды аниме карточкаларының торы
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 20,
                      childAspectRatio: 0.56,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final anime = _filteredAnime[index];
                        final isSelected = _selectedIds.contains(anime.id);
                        return _buildAnimeCard(anime, isSelected);
                      },
                      childCount: _filteredAnime.length,
                    ),
                  ),
                ),

                // Төменгі жабысып тұрған панель астындағы бос орын
                const SliverToBoxAdapter(
                  child: SizedBox(height: 140),
                ),
              ],
            ),

            // 2. Төменгі бекітілген қалқымалы батырма мен статус жолағы
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildFloatingBottomBar(isReady),
            ),
          ],
        ),
      ),
    );
  }

  /// Жоғарғы навигация жолы
  Widget _buildTopNavRow() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        InkWell(
          onTap: () => Navigator.of(context).pop(),
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.secondarySurface,
              shape: BoxShape.circle,
              border: Border.all(color: colors.border, width: 1),
            ),
            child: Icon(
              Icons.arrow_back_rounded,
              color: theme.colorScheme.onSurface,
              size: 20,
            ),
          ),
        ),
        TextButton(
          onPressed: _skipToHome,
          style: TextButton.styleFrom(
            foregroundColor: colors.secondaryText,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            textStyle: GoogleFonts.lato(
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          child: Text(AppLocalizations.t('onboarding_skip')),
        ),
      ],
    );
  }

  /// Іздеу жолағы
  Widget _buildSearchBar() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: colors.secondarySurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        children: [
          Icon(
            Icons.search_rounded,
            color: colors.secondaryText,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val),
              style: GoogleFonts.lato(
                color: theme.colorScheme.onSurface,
                fontSize: 13.5,
              ),
              cursorColor: AppColors.accent,
              decoration: InputDecoration(
                hintText: AppLocalizations.t('search_hint'),
                hintStyle: GoogleFonts.lato(
                  color: colors.secondaryText,
                  fontSize: 13.5,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (_searchQuery.isNotEmpty)
            GestureDetector(
              onTap: () => setState(() => _searchQuery = ''),
              child: Icon(
                Icons.close_rounded,
                size: 18,
                color: colors.secondaryText,
              ),
            ),
        ],
      ),
    );
  }

  /// Санат сүзгілері
  Widget _buildFilterChips() {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final theme = Theme.of(context);
          final colors = AppColors.of(context);
          final cat = _categories[index];
          final isActive = _selectedCategory == cat;
          final displayLabel = cat == 'ALL'
              ? AppLocalizations.t('filter_all')
              : AppLocalizations.displayGenre(cat);
          return InkWell(
            onTap: () => setState(() => _selectedCategory = cat),
            borderRadius: BorderRadius.circular(999),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isActive ? AppColors.accent : colors.secondarySurface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: isActive ? AppColors.accent : colors.border,
                  width: 1,
                ),
              ),
              child: Text(
                displayLabel,
                style: GoogleFonts.lato(
                  color: isActive ? Colors.white : theme.colorScheme.onSurface,
                  fontSize: 13,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Талдау баннері
  Widget _buildAnalysisBanner() {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
              Icons.auto_awesome,
              size: 16,
              color: AppColors.softAccent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      AppLocalizations.t('onboarding_analysis_title'),
                      style: GoogleFonts.lato(
                        color: colors.secondaryText,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        AppLocalizations.tp(
                          'onboarding_match_pct',
                          {'pct': '98'},
                        ),
                        style: GoogleFonts.lato(
                          color: AppColors.softAccent,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  AppLocalizations.t('onboarding_analysis_desc'),
                  style: GoogleFonts.lato(
                    color: theme.colorScheme.onSurface,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Жеке аниме карточкасы
  Widget _buildAnimeCard(_AnimeItem anime, bool isSelected) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return InkWell(
      onTap: () => _toggleSelection(anime.id),
      borderRadius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Постер карточкасы
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: theme.cardColor,
                borderRadius: BorderRadius.circular(16),
                border: isSelected
                    ? Border.all(
                        color: AppColors.accent,
                        width: 1.5,
                      )
                    : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Сурет
                  Image.network(
                    anime.imageUrl,
                    fit: BoxFit.cover,
                    loadingBuilder: (_, child, progress) {
                      if (progress == null) return child;
                      return ColoredBox(color: colors.shimmerBase);
                    },
                    errorBuilder: (_, __, ___) => ColoredBox(
                      color: colors.shimmerBase,
                      child: Center(
                        child: Icon(
                          Icons.movie_creation_outlined,
                          color: colors.secondaryText,
                          size: 28,
                        ),
                      ),
                    ),
                  ),

                  // Төменгі градиентті қараңғылау
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.5, 1.0],
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.87),
                        ],
                      ),
                    ),
                  ),

                  // Жоғарғы сол жақ: Рейтинг белгісі (★ 9.8)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            size: 12,
                            color: AppColors.ratingStar,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            anime.rating.toStringAsFixed(1),
                            style: GoogleFonts.lato(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Жоғарғы оң жақ: Таңдау индикаторы (Checkbox)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.accent
                            : Colors.black.withValues(alpha: 0.58),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected
                              ? AppColors.softAccent
                              : Colors.white.withValues(alpha: 0.55),
                          width: 1.5,
                        ),
                      ),
                      child: isSelected
                          ? const Center(
                              child: Icon(
                                Icons.check_rounded,
                                size: 15,
                                color: Colors.white,
                              ),
                            )
                          : null,
                    ),
                  ),

                  // Постердің төменгі ішкі мәтіні (Маусым/Серия деректері)
                  Positioned(
                    left: 10,
                    bottom: 8,
                    right: 10,
                    child: Text(
                      anime.meta,
                      style: GoogleFonts.lato(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          // Аниме атауы
          Text(
            anime.title,
            style: GoogleFonts.lato(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),

          const SizedBox(height: 2),

          // Субтитр (түпнұсқа атауы)
          Text(
            anime.subtitle,
            style: GoogleFonts.lato(
              color: AppColors.of(context).secondaryText,
              fontSize: 12,
              fontWeight: FontWeight.w400,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  /// 3. Төменгі бекітілген батырма және күй жолағы (Footer)
  Widget _buildFloatingBottomBar(bool isReady) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      isReady
                          ? Icons.check_circle_outline_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: isReady
                          ? AppColors.softAccent
                          : colors.secondaryText,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        isReady
                            ? AppLocalizations.tp(
                                'onboarding_min_anime_ready',
                                {'count': '${_selectedIds.length}'},
                              )
                            : AppLocalizations.tp(
                                'onboarding_min_anime_needed',
                                {'count': '${_selectedIds.length}'},
                              ),
                        style: GoogleFonts.lato(
                          color: isReady
                              ? theme.colorScheme.onSurface
                              : colors.secondaryText,
                          fontSize: 13,
                          fontWeight:
                              isReady ? FontWeight.w600 : FontWeight.w400,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                AppLocalizations.tp(
                  'onboarding_selected_count',
                  {'count': '${_selectedIds.length}'},
                ),
                style: GoogleFonts.lato(
                  color: colors.secondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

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

/// Аниме моделі
class _AnimeItem {
  final String id;
  final String title;
  final String subtitle;
  final String meta;
  final double rating;
  final String imageUrl;
  final List<String> categories;

  const _AnimeItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.meta,
    required this.rating,
    required this.imageUrl,
    required this.categories,
  });
}
