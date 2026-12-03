import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/localization/app_localizations.dart';

Widget buildPlatformKodikEmbed({
  required BuildContext context,
  required String embedUrl,
  required String studioName,
}) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return ColoredBox(
      color: Colors.black,
      child: AndroidView(
        key: ValueKey<String>(embedUrl),
        viewType: 'arigato_kodik_webview',
        creationParams: <String, dynamic>{
          'url': embedUrl,
        },
        creationParamsCodec: const StandardMessageCodec(),
      ),
    );
  }

  // Fallback informational view for native Windows/macOS/Linux desktop builds
  return ColoredBox(
    color: Colors.black,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.layers_rounded,
              color: Color(0xFF910029),
              size: 42,
            ),
            const SizedBox(height: 12),
            Text(
              'Kodik • $studioName',
              textAlign: TextAlign.center,
              style: GoogleFonts.montserrat(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              AppLocalizations.t('player_kodik_desktop_hint'),
              textAlign: TextAlign.center,
              style: GoogleFonts.lato(
                color: Colors.white70,
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
