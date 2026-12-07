import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

Widget buildYoutubeIframeView(String videoId) {
  return const SizedBox.shrink();
}

Future<bool> openExternalYoutubeUrl(String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return false;
  }
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (launched) {
      return true;
    }
  } catch (_) {}
  await Clipboard.setData(ClipboardData(text: url));
  return false;
}
