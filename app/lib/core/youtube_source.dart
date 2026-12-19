class YoutubeSource {
  static final RegExp _idRegExp = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static String extractVideoId(String url) {
    final raw = url.trim();
    if (raw.isEmpty) return '';
    final normalized = (!raw.contains('://') &&
            (raw.startsWith('youtube.com/') ||
                raw.startsWith('www.youtube.com/') ||
                raw.startsWith('m.youtube.com/') ||
                raw.startsWith('music.youtube.com/') ||
                raw.startsWith('youtu.be/')))
        ? 'https://$raw'
        : raw;
    final uri = Uri.tryParse(normalized);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '';
    }
    final host = uri.host.toLowerCase();
    const hosts = {
      'youtube.com',
      'www.youtube.com',
      'm.youtube.com',
      'music.youtube.com',
      'youtu.be',
      'youtube-nocookie.com',
      'www.youtube-nocookie.com',
    };
    if (!hosts.contains(host)) return '';
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    String candidate = '';
    if (host == 'youtu.be') {
      if (segs.isNotEmpty) candidate = segs.first;
    } else if (segs.isNotEmpty && segs.first == 'watch') {
      candidate = uri.queryParameters['v'] ?? '';
    } else if (segs.length >= 2 &&
        (segs.first == 'embed' ||
            segs.first == 'shorts' ||
            segs.first == 'live' ||
            segs.first == 'v')) {
      candidate = segs[1];
    } else if (segs.isEmpty) {
      candidate = uri.queryParameters['v'] ?? '';
    }
    return _idRegExp.hasMatch(candidate) ? candidate : '';
  }

  static String resolve(String id, String url) {
    final fromUrl = extractVideoId(url);
    return fromUrl.isNotEmpty ? fromUrl : _idRegExp.hasMatch(id) ? id : '';
  }
}
