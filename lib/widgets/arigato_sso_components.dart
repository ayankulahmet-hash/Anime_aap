import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';
import '../screens/main_shell.dart';
import 'premium_bounce_button.dart';

/// Үлкен экрандарға (`shortestSide >= 600`) арналған Arigato SSO (Кіру / Тіркелу / Жанр таңдау)
/// ортақ визуалды компоненттері:
/// - `#000000` таза OLED фон
/// - Жоғарғы орталанған `あ ARIGATO` бренд логотипі (`#910029` акцентпен)
/// - Асты сызылған (`UnderlineInputBorder`) минималистік өрістер
/// - `#910029` негізгі батырма және Google / Apple кіру батырмалары
/// - Төменгі футер (`Пайдалану шарттары | Құпиялылық саясаты | © Arigato Play`)
class ArigatoSsoBrandHeader extends StatelessWidget {
  const ArigatoSsoBrandHeader({
    super.key,
    this.onLogoTap,
  });

  final VoidCallback? onLogoTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 32, bottom: 16),
      child: Center(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onLogoTap ??
                () {
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const MainShell()),
                    (route) => false,
                  );
                },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFF910029),
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF910029).withValues(alpha: 0.45),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'あ',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Text(
                  'ARIGATO',
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Минималистік асты сызылған (`UnderlineInputBorder`) енгізу өрісі (қорапшасыз)
class ArigatoSsoUnderlineField extends StatelessWidget {
  const ArigatoSsoUnderlineField({
    super.key,
    required this.controller,
    required this.label,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.suffixIcon,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Widget? suffixIcon;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      cursorColor: const Color(0xFF910029),
      style: GoogleFonts.lato(
        color: Colors.white,
        fontSize: 15.5,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.lato(
          color: const Color(0xFF9A9AA4),
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
        ),
        floatingLabelStyle: GoogleFonts.lato(
          color: const Color(0xFF910029),
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
        filled: false,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        suffixIcon: suffixIcon,
        enabledBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: Colors.white24, width: 1.0),
        ),
        focusedBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: Color(0xFF910029), width: 2.0),
        ),
        border: const UnderlineInputBorder(
          borderSide: BorderSide(color: Colors.white24, width: 1.0),
        ),
      ),
    );
  }
}

/// Негізгі `#910029` шие-қызыл капсула/сопақша батырма (`height: 48`)
class ArigatoSsoPrimaryButton extends StatefulWidget {
  const ArigatoSsoPrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.isLoading = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onTap;
  final bool isLoading;
  final bool enabled;

  @override
  State<ArigatoSsoPrimaryButton> createState() =>
      _ArigatoSsoPrimaryButtonState();
}

class _ArigatoSsoPrimaryButtonState extends State<ArigatoSsoPrimaryButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final bool canTap = widget.enabled && !widget.isLoading;
    return MouseRegion(
      cursor: canTap ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: PremiumBounceButton(
        enabled: canTap,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: double.infinity,
          height: 48,
          decoration: BoxDecoration(
            color: !widget.enabled
                ? const Color(0xFF23232A)
                : (_isHovered
                    ? const Color(0xFFA80030)
                    : const Color(0xFF910029)),
            borderRadius: BorderRadius.circular(24),
            boxShadow: widget.enabled
                ? [
                    BoxShadow(
                      color: const Color(0xFF910029)
                          .withValues(alpha: _isHovered ? 0.52 : 0.36),
                      blurRadius: _isHovered ? 20 : 14,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: widget.isLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  widget.label,
                  style: GoogleFonts.montserrat(
                    color: widget.enabled
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.45),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
        ),
      ),
    );
  }
}

/// `——— немесе ———` бөлгіш сызығы
class ArigatoSsoOrDivider extends StatelessWidget {
  const ArigatoSsoOrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider(color: Colors.white12, height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            AppLocalizations.t('sso_or'),
            style: GoogleFonts.lato(
              color: const Color(0xFF8A8A93),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const Expanded(child: Divider(color: Colors.white12, height: 1)),
      ],
    );
  }
}

/// Әлеуметтік кіру батырмасы (Google түрлі-түсті G логотипі / Apple иконкасы)
class ArigatoSsoSocialButton extends StatefulWidget {
  const ArigatoSsoSocialButton({
    super.key,
    required this.label,
    required this.leading,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final Widget leading;
  final VoidCallback onTap;
  final bool enabled;

  @override
  State<ArigatoSsoSocialButton> createState() => _ArigatoSsoSocialButtonState();
}

class _ArigatoSsoSocialButtonState extends State<ArigatoSsoSocialButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: PremiumBounceButton(
        enabled: widget.enabled,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: double.infinity,
          height: 48,
          decoration: BoxDecoration(
            color: _isHovered
                ? const Color(0xFF1D1D24)
                : const Color(0xFF141418),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: _isHovered
                  ? Colors.white.withValues(alpha: 0.28)
                  : Colors.white.withValues(alpha: 0.15),
              width: 1,
            ),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              widget.leading,
              const SizedBox(width: 11),
              Text(
                widget.label,
                style: GoogleFonts.lato(
                  color: Colors.white,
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

/// Түрлі-түсті Google «G» векторлық логотипі
class ArigatoGoogleGLogo extends StatelessWidget {
  const ArigatoGoogleGLogo({super.key, this.size = 19});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GoogleGPainter()),
    );
  }
}

class _GoogleGPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double stroke = w * 0.20;
    final Rect rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      w - stroke,
      h - stroke,
    );

    final Paint p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Red top-left
    p.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -math.pi * 0.85, math.pi * 0.65, false, p);
    // Yellow bottom-left
    p.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, math.pi * 0.72, math.pi * 0.45, false, p);
    // Green bottom
    p.color = const Color(0xFF34A853);
    canvas.drawArc(rect, math.pi * 0.14, math.pi * 0.60, false, p);
    // Blue right
    p.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -math.pi * 0.05, math.pi * 0.24, false, p);

    // Horizontal blue bar
    final Paint bar = Paint()
      ..color = const Color(0xFF4285F4)
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    canvas.drawLine(
      Offset(w * 0.50, h * 0.50),
      Offset(w - stroke * 0.15, h * 0.50),
      bar,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Ең астыңғы футер: `Пайдалану шарттары | Құпиялылық саясаты | © Arigato Play`
class ArigatoSsoFooter extends StatelessWidget {
  const ArigatoSsoFooter({
    super.key,
    this.onTermsTap,
    this.onPrivacyTap,
  });

  final VoidCallback? onTermsTap;
  final VoidCallback? onPrivacyTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Colors.white12, width: 1)),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 14,
        runSpacing: 6,
        children: [
          _footerLink(AppLocalizations.t('sso_terms'), onTermsTap),
          Text('|', style: GoogleFonts.lato(color: Colors.white24, fontSize: 12)),
          _footerLink(AppLocalizations.t('sso_privacy'), onPrivacyTap),
          Text('|', style: GoogleFonts.lato(color: Colors.white24, fontSize: 12)),
          Text(
            '© Arigato Play',
            style: GoogleFonts.lato(
              color: const Color(0xFF7A7A84),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _footerLink(String text, VoidCallback? onTap) {
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        child: Text(
          text,
          style: GoogleFonts.lato(
            color: const Color(0xFF9A9AA4),
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
