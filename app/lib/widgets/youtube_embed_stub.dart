import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

Future<Future<void> Function()> openVideoWindow(String url) async {
  if (!await WebviewWindow.isWebviewAvailable()) throw StateError('WebView');
  final window = await WebviewWindow.create(
    configuration: const CreateConfiguration(title: 'Hue Heritage Music · YouTube', windowWidth: 960, windowHeight: 640),
  );
  try {
    await window.launch(url);
  } catch (_) {
    await window.close();
    rethrow;
  }
  var closed = false;
  window.onClose.then((_) => closed = true);
  return () async {
    if (!closed) await window.close();
  };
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
