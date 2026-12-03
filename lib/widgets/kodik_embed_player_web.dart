// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';

int _kodikViewCounter = 0;

Widget buildPlatformKodikEmbed({
  required BuildContext context,
  required String embedUrl,
  required String studioName,
}) {
  return _WebKodikIframeView(
    key: ValueKey<String>(embedUrl),
    embedUrl: embedUrl,
    studioName: studioName,
  );
}

class _WebKodikIframeView extends StatefulWidget {
  const _WebKodikIframeView({
    super.key,
    required this.embedUrl,
    required this.studioName,
  });

  final String embedUrl;
  final String studioName;

  @override
  State<_WebKodikIframeView> createState() => _WebKodikIframeViewState();
}

class _WebKodikIframeViewState extends State<_WebKodikIframeView> {
  late final String _viewType;

  @override
  void initState() {
    super.initState();
    _kodikViewCounter += 1;
    _viewType = 'arigato-kodik-iframe-$_kodikViewCounter';
    final String targetUrl = widget.embedUrl;

    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final iframe = html.IFrameElement()
        ..src = targetUrl
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.backgroundColor = '#000000'
        // Strict sandbox: blocks popups, top-level ad redirects, and modals
        ..setAttribute('sandbox', 'allow-scripts allow-same-origin allow-forms')
        ..setAttribute('allow', 'autoplay; fullscreen; encrypted-media')
        ..setAttribute('allowfullscreen', 'true')
        ..setAttribute('referrerpolicy', 'no-referrer');
      return iframe;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: HtmlElementView(viewType: _viewType),
    );
  }
}
