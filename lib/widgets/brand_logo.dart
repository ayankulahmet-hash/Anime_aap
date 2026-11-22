import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_dimens.dart';

/// "あrigato Play" логотипі.
///
/// Егер `assets/images/header_3_final.svg` бар болса — соны шығарады.
/// Әйтпесе дизайнға сай кодпен салынған нұсқаны көрсетеді:
/// бургунди шаршыдағы "あ" + Poppins Bold "rigato Play".
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.height = 32});

  static const String svgAsset = 'assets/images/header_3_final.svg';

  final double height;

  static final Future<String?> _svgFuture =
      rootBundle.loadString(svgAsset).then<String?>((s) => s).catchError(
            (Object _) => null,
          );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Arigato Play',
      child: FutureBuilder<String?>(
        future: _svgFuture,
        builder: (context, snapshot) {
          final svg = snapshot.data;
          if (svg != null) {
            return SvgPicture.string(svg, height: height);
          }
          return _CodeLogo(size: height);
        },
      ),
    );
  }
}

class _CodeLogo extends StatelessWidget {
  const _CodeLogo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final textColor = Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppColors.accent,
            borderRadius:
                BorderRadius.all(Radius.circular(AppDimens.radiusLogo)),
          ),
          // Poppins-те жапон глифтері жоқ, сондықтан "あ" үшін Noto Sans JP.
          child: Text(
            'あ',
            style: GoogleFonts.notoSansJp(
              color: Colors.white,
              fontSize: size * 0.68,
              fontWeight: FontWeight.w900,
              height: 1,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          'rigato Play',
          style: GoogleFonts.montserrat(
            color: textColor,
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            height: 1,
          ),
        ),
      ],
    );
  }
}
