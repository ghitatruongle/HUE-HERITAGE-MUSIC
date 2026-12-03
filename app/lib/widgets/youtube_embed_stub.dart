import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Widget buildYoutubeIframeView(String videoId) {
  return const SizedBox.shrink();
}

Future<bool> openExternalYoutubeUrl(String url) async {
  await Clipboard.setData(ClipboardData(text: url));
  try {
    if (Platform.isMacOS) {
      await Process.run('open', [url]);
      return true;
    }
    if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', url]);
      return true;
    }
    if (Platform.isLinux) {
      await Process.run('xdg-open', [url]);
      return true;
    }
  } catch (_) {}
  return false;
}
