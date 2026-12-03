import 'package:flutter/material.dart';

import 'kodik_embed_player_stub.dart'
    if (dart.library.html) 'kodik_embed_player_web.dart' as platform_impl;

/// Allowed Kodik player domain suffixes + blocked ad/popup domain fragments.
class KodikSecurityFilter {
  static const List<String> allowedEmbedDomains = <String>[
    'kodik.info',
    'kodik.cc',
    'kodik.biz',
    'kodikplayer.com',
    'aniqit.com',
    'anivod.com',
    'kodik-storage.com',
    'kodik-add.com',
  ];

  static const List<String> blockedAdPatterns = <String>[
    'doubleclick',
    'googlesyndication',
    'googleadservices',
    'adservice',
    'an.yandex.ru',
    'mc.yandex.ru',
    '1xbet',
    'fonbet',
    'melbet',
    'mostbet',
    'pinup',
    'vulkan',
    'casino',
    'popunder',
    'clickunder',
    'propellerads',
    'exoclick',
    'adsterra',
    'mgid',
    'traforet',
    'adfox',
    'adriver',
    'videoroll',
    'moevideo',
  ];

  static String? sanitizeEmbedUrl(String rawUrl) {
    String clean = rawUrl.trim();
    if (clean.startsWith('//')) clean = 'https:$clean';
    final uri = Uri.tryParse(clean);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }
    final host = uri.host.toLowerCase();
    final fullLower = clean.toLowerCase();

    for (final blocked in blockedAdPatterns) {
      if (host.contains(blocked) || fullLower.contains(blocked)) {
        return null;
      }
    }

    final bool isAllowedHost = allowedEmbedDomains.any(
      (domain) => host == domain || host.endsWith('.$domain'),
    );
    if (!isAllowedHost) return null;

    return uri.toString();
  }
}

/// Sandboxed Kodik embed player:
/// - Flutter Web: `<iframe>` with `sandbox="allow-scripts allow-same-origin allow-forms"`
/// - Android: native `AndroidView` (`arigato_kodik_webview`) with ad/popup domain blocker
class KodikEmbedPlayer extends StatelessWidget {
  const KodikEmbedPlayer({
    super.key,
    required this.embedUrl,
    required this.studioName,
  });

  final String embedUrl;
  final String studioName;

  @override
  Widget build(BuildContext context) {
    final String? safeUrl = KodikSecurityFilter.sanitizeEmbedUrl(embedUrl);
    if (safeUrl == null) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Icon(
            Icons.shield_outlined,
            color: Colors.white54,
            size: 40,
          ),
        ),
      );
    }

    return platform_impl.buildPlatformKodikEmbed(
      context: context,
      embedUrl: safeUrl,
      studioName: studioName,
    );
  }
}
