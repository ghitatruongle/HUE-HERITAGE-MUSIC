import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

String? createAudioBlobUrl(Uint8List bytes, String mimeType) {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  return web.URL.createObjectURL(blob);
}

void revokeAudioBlobUrl(String? url) {
  if (url != null && url.startsWith('blob:')) {
    web.URL.revokeObjectURL(url);
  }
}
