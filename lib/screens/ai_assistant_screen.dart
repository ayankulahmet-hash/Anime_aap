import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/localization/locale_provider.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../models/anime_model.dart';
import '../services/auth_service.dart';
import '../utils/web_url_sync.dart';
import '../widgets/screen_skeletons.dart';
import 'anime_detail_screen.dart';
import 'subscription_screen.dart';

class _AiChatMessage {
  const _AiChatMessage({
    required this.isUser,
    required this.text,
    this.recommendations = const [],
  });

  final bool isUser;
  final String text;
  final List<AnimeModel> recommendations;
}

/// Профиль ішіндегі «AI көмекші» беті — нақты каталог карточкалары + JWT лимит бақылауы.
class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_AiChatMessage> _messages = [];

  int _remaining = 5;
  int _limit = 5;
  bool _isSending = false;
  bool _limitReached = false;

  @override
  void initState() {
    super.initState();
    syncBrowserUrl('/ai');
    final user = AuthService.instance.currentUser.value;
    _limit = user?.aiDailyLimit ?? 5;
    _remaining = user?.aiRemainingToday ?? _limit;
    _limitReached = _remaining <= 0;
    _messages.add(
      _AiChatMessage(
        isUser: false,
        text: AppLocalizations.t('ai_welcome_msg'),
      ),
    );
    _refreshQuota();
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _refreshQuota() async {
    if (!AuthService.instance.isLoggedIn) return;
    final quota = await ApiService.fetchAiQuota();
    if (!mounted || quota == null) return;
    setState(() {
      _limit = (quota['limit'] is num) ? (quota['limit'] as num).toInt() : _limit;
      _remaining = (quota['remaining'] is num)
          ? (quota['remaining'] as num).toInt()
          : _remaining;
      _limitReached = _remaining <= 0;
    });
  }

  Future<void> _sendPrompt(String rawPrompt) async {
    final prompt = rawPrompt.trim();
    if (prompt.isEmpty || _isSending) return;
    if (!AuthService.instance.isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('ai_login_required'))),
      );
      return;
    }

    _inputController.clear();
    setState(() {
      _messages.add(_AiChatMessage(isUser: true, text: prompt));
      _isSending = true;
    });
    _scrollToBottom();

    try {
      final res = await ApiService.askAiAssistant(
        prompt: prompt,
        lang: localeNotifier.currentLanguage,
      );
      if (!mounted) return;
      if (res == null) {
        setState(() {
          _messages.add(
            _AiChatMessage(
              isUser: false,
              text: context.tr('error_state_server_unreachable'),
            ),
          );
        });
        return;
      }

      if (res['quota'] is Map) {
        final q = res['quota'] as Map;
        _limit = (q['limit'] is num) ? (q['limit'] as num).toInt() : _limit;
        _remaining = (q['remaining'] is num)
            ? (q['remaining'] as num).toInt()
            : _remaining;
        _limitReached = _remaining <= 0;
      }

      if (res['code'] == 'AI_LIMIT_REACHED' || res['statusCode'] == 429) {
        setState(() {
          _limitReached = true;
          _remaining = 0;
          _messages.add(
            _AiChatMessage(
              isUser: false,
              text: context.tr('ai_limit_reached'),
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
          _AiChatMessage(
            isUser: false,
            text: (res['reply'] ?? '').toString().trim().isNotEmpty
                ? res['reply'].toString().trim()
                : context.tr('error_state_generic'),
            recommendations: recs,
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
        _scrollToBottom();
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _openAnime(AnimeModel anime) {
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

  Future<void> _openSubscriptions() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SubscriptionScreen()),
    );
    await _refreshQuota();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final quickPrompts = [
      context.tr('ai_quick_mood'),
      context.tr('ai_quick_short'),
      context.tr('ai_quick_similar'),
      context.tr('ai_quick_classic'),
    ];

    final bgColor = Theme.of(context).scaffoldBackgroundColor;
    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: colors.primaryText, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Row(
          children: [
            const Icon(Icons.auto_awesome_rounded, color: Color(0xFF910029), size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('ai_title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.montserrat(
                  color: colors.primaryText,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        actions: [
          Center(
            child: GestureDetector(
              onTap: _openSubscriptions,
              child: Container(
                margin: const EdgeInsets.only(right: 12),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: _limitReached ? const Color(0xFF910029) : colors.border,
                  ),
                ),
                child: Text(
                  AppLocalizations.tp('ai_remaining_today', {
                    'rem': '$_remaining',
                    'lim': '$_limit',
                  }),
                  style: GoogleFonts.montserrat(
                    color: _limitReached ? const Color(0xFFFF6B8B) : colors.primaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_limitReached)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: const Color(0xFF910029).withValues(alpha: 0.16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('ai_limit_reached'),
                      style: GoogleFonts.lato(
                        color: colors.primaryText,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: _openSubscriptions,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF910029),
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    child: Text(
                      context.tr('ai_upgrade_plan'),
                      style: GoogleFonts.montserrat(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Жылдам сұрақ-түймелер
          SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              itemCount: quickPrompts.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final text = quickPrompts[idx];
                return GestureDetector(
                  onTap: _isSending ? null : () => _sendPrompt(text),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: colors.border),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      text,
                      style: GoogleFonts.lato(
                        color: colors.primaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Чат аймағы
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              itemCount: _messages.length + (_isSending ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _messages.length) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: const AiThinkingSkeleton(),
                      ),
                    ),
                  );
                }
                final msg = _messages[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: msg.isUser
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.start,
                    children: [
                      Container(
                        constraints: const BoxConstraints(maxWidth: 620),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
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
                            color: msg.isUser ? Colors.white : colors.primaryText,
                            fontSize: 14,
                            height: 1.45,
                          ),
                        ),
                      ),
                      if (msg.recommendations.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 210,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: msg.recommendations.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 12),
                            itemBuilder: (context, rIdx) {
                              final anime = msg.recommendations[rIdx];
                              final imgUrl = ApiService.webSafeImageUrl(
                                anime.posterUrl.trim(),
                              );
                              return GestureDetector(
                                onTap: () => _openAnime(anime),
                                child: SizedBox(
                                  width: 112,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 112,
                                        height: 162,
                                        color: const Color(0xFF141418),
                                        child: imgUrl.isNotEmpty
                                            ? CachedNetworkImage(
                                                imageUrl: imgUrl,
                                                fit: BoxFit.cover,
                                                memCacheWidth: 280,
                                                filterQuality: FilterQuality.medium,
                                                placeholder: (_, __) =>
                                                    const ColoredBox(
                                                  color: Color(0xFF141418),
                                                ),
                                                errorWidget: (_, __, ___) =>
                                                    const ColoredBox(
                                                  color: Color(0xFF141418),
                                                ),
                                              )
                                            : const ColoredBox(
                                                color: Color(0xFF141418),
                                              ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        anime.displayTitle(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.montserrat(
                                          color: colors.primaryText,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (anime.rating > 0)
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.star_rounded,
                                              color: Color(0xFFF5C518),
                                              size: 12,
                                            ),
                                            const SizedBox(width: 3),
                                            Text(
                                              anime.rating.toStringAsFixed(1),
                                              style: GoogleFonts.lato(
                                                color: colors.secondaryText,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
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

          // Хабарлама енгізу жолағы
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              decoration: BoxDecoration(
                color: bgColor,
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      enabled: !_isSending && !_limitReached,
                      style: GoogleFonts.lato(color: colors.primaryText, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: context.tr('ai_input_hint'),
                        hintStyle: GoogleFonts.lato(color: colors.secondaryText),
                        filled: true,
                        fillColor: colors.card,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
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
                          borderSide: const BorderSide(color: Color(0xFF910029)),
                        ),
                      ),
                      onSubmitted: _sendPrompt,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 46,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: (_isSending || _limitReached)
                          ? null
                          : () => _sendPrompt(_inputController.text),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF910029),
                        foregroundColor: Colors.white,
                        shape: const CircleBorder(),
                        padding: EdgeInsets.zero,
                      ),
                      child: const Icon(Icons.send_rounded, size: 20),
                    ),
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
