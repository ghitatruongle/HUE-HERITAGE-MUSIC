import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

final Set<String> _registeredYoutubeViews = <String>{};

Widget buildYoutubeIframeView(String videoId) {
  final viewType = 'hue-yt-$videoId';
  if (_registeredYoutubeViews.add(viewType)) {
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
      final iframe = web.HTMLIFrameElement()
        ..src = 'https://www.youtube-nocookie.com/embed/$videoId?rel=0'
        ..allow =
            'accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share'
        ..allowFullscreen = true
        ..referrerPolicy = 'strict-origin-when-cross-origin'
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%';
      return iframe;
    });
  }
  return HtmlElementView(viewType: viewType);
}

Future<bool> openExternalYoutubeUrl(String url) async {
  await Clipboard.setData(ClipboardData(text: url));
  web.window.open(url, '_blank', 'noopener,noreferrer');
  return true;
}
