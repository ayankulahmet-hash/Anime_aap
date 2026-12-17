import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../data/api_service.dart';
import '../services/auth_service.dart';
import '../utils/platform_layout.dart';
import '../utils/web_url_sync.dart';
import '../widgets/micro_feedback.dart';
import '../widgets/premium_bounce_button.dart';
import '../widgets/screen_skeletons.dart';

/// Жазылымдар (Подписка) беті — Тегін / Arigato Plus / Arigato Pro (Демо-төлем).
class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  bool _isYearly = false;
  bool _isLoading = true;
  bool _isSubmitting = false;
  List<Map<String, dynamic>> _transactions = const [];

  @override
  void initState() {
    super.initState();
    syncBrowserUrl('/subscriptions');
    _loadSubscriptionState();
  }

  Future<void> _loadSubscriptionState() async {
    if (!AuthService.instance.isLoggedIn) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    final data = await ApiService.fetchSubscriptionMe();
    if (!mounted) return;
    if (data != null) {
      if (data['user'] is Map<String, dynamic>) {
        await AuthService.instance.applyServerUserProfile(
          data['user'] as Map<String, dynamic>,
        );
      }
      final rawTx = data['transactions'];
      if (rawTx is List) {
        _transactions = rawTx
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    }
    if (mounted) setState(() => _isLoading = false);
  }

  String _formatDate(String? iso) {
    if (iso == null || iso.trim().isEmpty) return '';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    return '$d.$m.${dt.year}';
  }

  Future<void> _confirmDemoCheckout({
    required String planId,
    required String planTitle,
    required String priceLabel,
  }) async {
    if (!AuthService.instance.isLoggedIn) {
      ArigatoTopNotice.show(
        context,
        message: context.tr('sub_login_required'),
        isError: false,
      );
      return;
    }
    final colors = AppColors.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.border),
        ),
        title: Row(
          children: [
            const Icon(Icons.verified_outlined, color: Color(0xFF910029)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('sub_demo_confirm_title'),
                style: GoogleFonts.montserrat(
                  color: colors.primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          AppLocalizations.tp('sub_demo_confirm_desc', {
            'plan': planTitle,
            'price': priceLabel,
          }),
          style: GoogleFonts.lato(
            color: colors.secondaryText,
            fontSize: 14,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              context.tr('cancel'),
              style: GoogleFonts.montserrat(color: colors.secondaryText),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF910029),
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              context.tr('sub_demo_pay_btn'),
              style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _isSubmitting = true);
    try {
      final res = await ApiService.demoCheckoutSubscription(
        plan: planId,
        billingCycle: _isYearly ? 'yearly' : 'monthly',
      );
      if (!mounted) return;
      if (res != null && res['success'] == true) {
        if (res['user'] is Map<String, dynamic>) {
          await AuthService.instance.applyServerUserProfile(
            res['user'] as Map<String, dynamic>,
          );
        }
        if (!mounted) return;
        await _loadSubscriptionState();
      } else {
        final msg = (res?['message'] ?? res?['error'] ?? context.tr('error_state_generic')).toString();
        ArigatoTopNotice.show(context, message: msg, isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bool isMobile = PlatformLayout.isMobileLayout(context);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: colors.primaryText, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          context.tr('sub_title'),
          style: GoogleFonts.montserrat(
            color: colors.primaryText,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(right: 14),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF910029).withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0xFF910029)),
              ),
              child: Text(
                context.tr('sub_demo_badge'),
                style: GoogleFonts.montserrat(
                  color: const Color(0xFFFF6B8B),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
      body: ValueListenableBuilder<AuthUser?>(
        valueListenable: AuthService.instance.currentUser,
        builder: (context, user, _) {
          final String currentPlan = user?.plan ?? 'free';
          final String expDate = _formatDate(user?.planExpiresAt);

          final plans = [
            (
              id: 'free',
              title: context.tr('sub_plan_free'),
              price: '0 ₸',
              accent: false,
              features: [
                context.tr('sub_feat_catalog'),
                context.tr('sub_feat_ai_5'),
              ],
            ),
            (
              id: 'plus',
              title: context.tr('sub_plan_plus'),
              price: _isYearly ? '9 500 ₸ / ${context.tr('sub_yearly').toLowerCase()}' : '990 ₸ / ${context.tr('sub_monthly').toLowerCase()}',
              accent: true,
              features: [
                context.tr('sub_feat_catalog'),
                context.tr('sub_feat_ai_30'),
                context.tr('sub_feat_stats'),
                context.tr('sub_feat_frame'),
              ],
            ),
            (
              id: 'pro',
              title: context.tr('sub_plan_pro'),
              price: _isYearly ? '19 100 ₸ / ${context.tr('sub_yearly').toLowerCase()}' : '1 990 ₸ / ${context.tr('sub_monthly').toLowerCase()}',
              accent: false,
              features: [
                context.tr('sub_feat_catalog'),
                context.tr('sub_feat_ai_100'),
                context.tr('sub_feat_stats'),
                context.tr('sub_feat_frame'),
                context.tr('sub_feat_clean'),
                context.tr('sub_feat_early'),
              ],
            ),
          ];

          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 16 : 36,
              vertical: 20,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('sub_subtitle'),
                      style: GoogleFonts.lato(
                        color: colors.secondaryText,
                        fontSize: 14.5,
                        height: 1.45,
                      ),
                    ),
                    if (currentPlan != 'free' && expDate.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF910029).withValues(alpha: 0.14),
                          border: Border.all(color: const Color(0xFF910029).withValues(alpha: 0.5)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${currentPlan.toUpperCase()} • ${AppLocalizations.tp('sub_active_until', {'date': expDate})}',
                          style: GoogleFonts.montserrat(
                            color: colors.primaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),

                    // Айлық / Жылдық ауыстырғыш
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: colors.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _BillingPill(
                              label: context.tr('sub_monthly'),
                              active: !_isYearly,
                              onTap: () => setState(() => _isYearly = false),
                            ),
                            _BillingPill(
                              label: '${context.tr('sub_yearly')} (${context.tr('sub_save_20')})',
                              active: _isYearly,
                              onTap: () => setState(() => _isYearly = true),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    if (_isLoading)
                      SubscriptionSkeleton(
                        isDesktop: MediaQuery.sizeOf(context).width >= 780,
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final bool useRow = constraints.maxWidth >= 780;
                          if (useRow) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (int i = 0; i < plans.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 16),
                                  Expanded(
                                    child: _buildPlanCard(
                                      colors: colors,
                                      planId: plans[i].id,
                                      title: plans[i].title,
                                      price: plans[i].price,
                                      features: plans[i].features,
                                      isCurrent: currentPlan == plans[i].id,
                                      isHighlighted: plans[i].accent,
                                    ),
                                  ),
                                ],
                              ],
                            );
                          }
                          return Column(
                            children: [
                              for (int i = 0; i < plans.length; i++) ...[
                                if (i > 0) const SizedBox(height: 14),
                                _buildPlanCard(
                                  colors: colors,
                                  planId: plans[i].id,
                                  title: plans[i].title,
                                  price: plans[i].price,
                                  features: plans[i].features,
                                  isCurrent: currentPlan == plans[i].id,
                                  isHighlighted: plans[i].accent,
                                ),
                              ],
                            ],
                          );
                        },
                      ),

                    if (_transactions.isNotEmpty) ...[
                      const SizedBox(height: 32),
                      Text(
                        context.tr('sub_tx_history'),
                        style: GoogleFonts.montserrat(
                          color: colors.primaryText,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ..._transactions.take(8).map((tx) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: colors.card,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${(tx['plan'] ?? '').toString().toUpperCase()} • ${tx['receiptCode'] ?? ''}',
                                      style: GoogleFonts.montserrat(
                                        color: colors.primaryText,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _formatDate(tx['createdAt']?.toString()),
                                      style: GoogleFonts.lato(
                                        color: colors.secondaryText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '${tx['amountKzt'] ?? 0} ₸',
                                style: GoogleFonts.montserrat(
                                  color: const Color(0xFF910029),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPlanCard({
    required AppPalette colors,
    required String planId,
    required String title,
    required String price,
    required List<String> features,
    required bool isCurrent,
    required bool isHighlighted,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isHighlighted || isCurrent
              ? const Color(0xFF910029)
              : colors.border,
          width: isHighlighted || isCurrent ? 1.6 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.montserrat(
                    color: colors.primaryText,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (isCurrent)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF910029),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    context.tr('sub_current_plan'),
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            price,
            style: GoogleFonts.montserrat(
              color: isHighlighted ? const Color(0xFFD91E4B) : colors.primaryText,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 16),
          ...features.map(
            (f) => Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.check_circle_rounded,
                      color: Color(0xFF910029),
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      f,
                      style: GoogleFonts.lato(
                        color: colors.secondaryText,
                        fontSize: 13.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton(
              onPressed: (isCurrent || _isSubmitting)
                  ? null
                  : () => _confirmDemoCheckout(
                        planId: planId,
                        planTitle: title,
                        priceLabel: price,
                      ),
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isCurrent ? colors.border : const Color(0xFF910029),
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
              ),
              child: Text(
                isCurrent
                    ? context.tr('sub_current_plan')
                    : context.tr('sub_choose_plan'),
                style: GoogleFonts.montserrat(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BillingPill extends StatelessWidget {
  const _BillingPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return PremiumBounceButton(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF910029) : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: GoogleFonts.montserrat(
            color: active ? Colors.white : colors.secondaryText,
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
