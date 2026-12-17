import 'package:flutter/foundation.dart';

import 'web_url_sync_stub.dart'
    if (dart.library.js_interop) 'web_url_sync_web.dart';

class ParsedDeepLink {
  const ParsedDeepLink({
    this.tabIndex,
    this.animeId,
    this.episode,
    this.openSubscriptions = false,
    this.openAiAssistant = false,
  });

  final int? tabIndex;
  final String? animeId;
  final int? episode;
  final bool openSubscriptions;
  final bool openAiAssistant;
}

/// Веб-браузерде ағымдағы URL жолын бетті қайта жүктемей жаңартады (F5 қорғанысы).
void syncBrowserUrl(String path) {
  if (!kIsWeb) return;
  replaceBrowserUrl(path);
}

/// Досыңа Telegram/WhatsApp арқылы жіберуге арналған толық сілтеме құрастырады.
String buildShareUrl(String path) {
  final cleanPath = path.startsWith('/') ? path : '/$path';
  final origin = kIsWeb
      ? readBrowserOrigin().replaceAll(RegExp(r'/+$'), '')
      : 'https://arigato-anime.onrender.com';
  return '$origin$cleanPath';
}

/// Бастапқы URL жолын (`/anime/16498?ep=5`, `/catalog`, `/new`, `/saved`, `/profile`, `/ai`, `/subscriptions`) талдайды.
ParsedDeepLink parseInitialBrowserDeepLink() {
  if (!kIsWeb) return const ParsedDeepLink();
  return parseDeepLinkPath(readBrowserPathAndQuery());
}

ParsedDeepLink parseDeepLinkPath(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return const ParsedDeepLink();
  final segments =
      uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
  if (segments.isEmpty) return const ParsedDeepLink(tabIndex: 0);

  final first = segments.first.toLowerCase();
  if (first == 'anime' && segments.length >= 2) {
    final animeId = segments[1].trim();
    int? ep = int.tryParse((uri.queryParameters['ep'] ?? '').trim());
    if (ep == null &&
        segments.length >= 4 &&
        segments[2].toLowerCase() == 'episode') {
      ep = int.tryParse(segments[3].trim());
    }
    if (ep != null && ep < 1) ep = 1;
    if (animeId.isNotEmpty) {
      return ParsedDeepLink(animeId: animeId, episode: ep);
    }
  }
  if (first == 'saved' || first == 'bookmarks') {
    return const ParsedDeepLink(tabIndex: 1);
  }
  if (first == 'catalog' || first == 'search' || first == 'popular') {
    return const ParsedDeepLink(tabIndex: 2);
  }
  if (first == 'profile') {
    return const ParsedDeepLink(tabIndex: 3);
  }
  if (first == 'new' || first == 'releases') {
    return const ParsedDeepLink(tabIndex: 4);
  }
  if (first == 'subscriptions' || first == 'pricing' || first == 'plans') {
    return const ParsedDeepLink(openSubscriptions: true);
  }
  if (first == 'ai' || first == 'assistant') {
    return const ParsedDeepLink(openAiAssistant: true);
  }
  return const ParsedDeepLink(tabIndex: 0);
}
