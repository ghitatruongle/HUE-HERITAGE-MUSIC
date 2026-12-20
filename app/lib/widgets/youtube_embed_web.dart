import 'package:web/web.dart' as web;

Future<Future<void> Function()> openVideoWindow(String url) => throw UnsupportedError('web');

Future<bool> openExternalYoutubeUrl(String url) async {
  final win = web.window.open(url, '_blank', 'noopener,noreferrer');
  return win != null;
}
