import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../services/server_config.dart';
import 'hue_icons.dart';

class AvatarView extends StatefulWidget {
  const AvatarView({
    super.key,
    required this.url,
    this.size = 36,
    this.icon = HueIcons.accountCircle,
    this.iconColor,
  });

  final String url;
  final double size;
  final IconData icon;
  final Color? iconColor;

  static const int _maxCacheEntries = 100;
  static final Map<String, Uint8List> _cache = <String, Uint8List>{};
  static final Map<String, DateTime> _negativeAt = <String, DateTime>{};
  static final Map<String, DateTime> _transientErrAt = <String, DateTime>{};
  static final Map<String, Future<Uint8List?>> _inflight = <String, Future<Uint8List?>>{};

  static int _generation = 0;
  static int _revision = 0;

  static String _key(Dio dio, String url) =>
      (url.startsWith('http://') || url.startsWith('https://')) ? url : '${dio.options.baseUrl}$url';

  static void _putCache(String key, Uint8List bytes) {
    _cache.remove(key);
    _cache[key] = bytes;
    while (_cache.length > _maxCacheEntries) {
      final oldest = _cache.keys.first;
      _cache.remove(oldest);
      _negativeAt.remove(oldest);
    }
  }

  static Future<Uint8List?> _fetch(String key, Dio dio, String url) {
    final generation = _generation;
    final errAt = _transientErrAt[key];
    if (errAt != null && DateTime.now().difference(errAt).inSeconds < 15) {
      return Future<Uint8List?>.value(null);
    }
    return _inflight.putIfAbsent(key, () async {
      try {
        final res = await dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
        );
        final data = res.data;
        final bytes = (data == null || data.isEmpty) ? Uint8List(0) : Uint8List.fromList(data);
        if (generation != _generation || bytes.isEmpty) return null;
        _transientErrAt.remove(key);
        _putCache(key, bytes);
        return bytes;
      } catch (error) {
        if (generation == _generation) {
          if (error is DioException && error.response?.statusCode == 404) {
            _putCache(key, Uint8List(0));
            _negativeAt[key] = DateTime.now();
          } else {
            _transientErrAt[key] = DateTime.now();
          }
        }
        return null;
      } finally {
        if (generation == _generation) _inflight.remove(key);
      }
    });
  }

  static void evict(String url) {
    final dead = <String>[];
    _cache.forEach((key, _) {
      if (key.endsWith(url)) dead.add(key);
    });
    for (final key in dead) {
      _cache.remove(key);
      _negativeAt.remove(key);
      _transientErrAt.remove(key);
    }
  }

  static void clearCache() {
    _generation++;
    _cache.clear();
    _negativeAt.clear();
    _transientErrAt.clear();
    _inflight.clear();
  }

  @override
  State<AvatarView> createState() => _AvatarViewState();
}

class _AvatarViewState extends State<AvatarView> {
  @override
  Widget build(BuildContext context) {
    context.select<AuthService?, String?>((auth) => auth?.token);
    if (AvatarView._revision != AuthService.sessionRevision) {
      AvatarView.clearCache();
      AvatarView._revision = AuthService.sessionRevision;
    }
    if (widget.url.isEmpty) {
      return _fallback(context);
    }
    final dio = context.read<ServerConfig>().api.dio;
    final key = AvatarView._key(dio, widget.url);
    final cached = AvatarView._cache[key];
    if (cached != null) {
      if (cached.isEmpty) {
        final at = AvatarView._negativeAt[key];
        final fresh = at != null && DateTime.now().difference(at).inSeconds < 60;
        if (fresh) {
          return _fallback(context);
        }
        AvatarView._cache.remove(key);
        AvatarView._negativeAt.remove(key);
      } else {
        return _image(cached);
      }
    }
    return FutureBuilder<Uint8List?>(
      key: ValueKey((AvatarView._generation, key)),
      future: AvatarView._fetch(key, dio, widget.url),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes != null && bytes.isNotEmpty) {
          return _image(bytes);
        }
        return _fallback(context);
      },
    );
  }

  Widget _image(Uint8List bytes) {
    return ClipOval(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, _, __) => _fallback(context),
        ),
      ),
    );
  }

  Widget _fallback(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: widget.size / 2,
      backgroundColor: scheme.primaryContainer,
      child: HueIcon(
        widget.icon,
        size: widget.size * 0.55,
        color: widget.iconColor ?? scheme.onPrimaryContainer,
        decorative: true,
      ),
    );
  }
}
