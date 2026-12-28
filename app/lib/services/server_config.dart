import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import '../api/api_client.dart';
import 'auth_service.dart';

class ServerConfig extends ChangeNotifier {
  static const String _configAsset = 'GHITA_API.json';
  static const String _exampleAsset = 'GHITA_API.example.json';
  static const String _placeholderUrl = 'http://192.0.2.10:8000';

  String _baseUrl = '';
  ApiClient _api = ApiClient();

  String get baseUrl => _baseUrl;
  ApiClient get api => _api;
  bool get hasServer => _baseUrl.isNotEmpty;

  static String originOf(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty || RegExp(r'\s').hasMatch(trimmed)) {
      return '';
    }
    var candidate = trimmed;
    final hasHttpScheme = RegExp(r'^https?://', caseSensitive: false).hasMatch(candidate);
    if (!hasHttpScheme) {
      if (RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*:').hasMatch(candidate)) {
        return '';
      }
      candidate = 'http://$candidate';
    }
    final parsed = Uri.tryParse(candidate);
    if (parsed == null ||
        (parsed.scheme != 'http' && parsed.scheme != 'https') ||
        parsed.host.isEmpty) {
      return '';
    }
    final host = parsed.host.toLowerCase();
    if (!RegExp(r'^[a-z0-9.\-:\[\]]+$').hasMatch(host)) {
      return '';
    }
    final scheme = parsed.scheme.toLowerCase();
    final port = parsed.hasPort ? parsed.port : (scheme == 'https' ? 443 : 80);
    if (port <= 0 || port > 65535) {
      return '';
    }
    return '$scheme://$host:$port';
  }

  static String normalize(String raw) {
    var cleaned = raw.trim();
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    if (cleaned.isEmpty || RegExp(r'\s').hasMatch(cleaned)) {
      return '';
    }
    final hasHttpScheme = RegExp(r'^https?://', caseSensitive: false).hasMatch(cleaned);
    if (RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*:').hasMatch(cleaned) && !hasHttpScheme) {
      return '';
    }
    if (!hasHttpScheme) {
      cleaned = 'http://$cleaned';
    }
    while (cleaned.endsWith('/api')) {
      cleaned = cleaned.substring(0, cleaned.length - 4);
    }
    final parsed = Uri.tryParse(cleaned);
    if (parsed == null ||
        (parsed.scheme != 'http' && parsed.scheme != 'https') ||
        parsed.host.isEmpty) {
      return '';
    }
    final host = parsed.host.toLowerCase();
    if (!RegExp(r'^[a-z0-9.\-:\[\]]+$').hasMatch(host) ||
        host.startsWith('.') ||
        host.endsWith('.') ||
        host.contains('..')) {
      return '';
    }
    if (parsed.hasPort && (parsed.port <= 0 || parsed.port > 65535)) {
      return '';
    }
    return parsed.replace(scheme: parsed.scheme.toLowerCase(), host: host).toString();
  }

  Future<void> _detachSessionIfOriginChanged(String nextUrl) async {
    final prevOrigin = originOf(_baseUrl);
    final nextOrigin = originOf(nextUrl);
    if (prevOrigin == nextOrigin) {
      return;
    }
    _api.cancelPending('server_changed');
    final auth = AuthService.instance;
    if (auth != null && auth.isLoggedIn) {
      final tokenOrigin = auth.tokenOrigin ?? '';
      final mismatch = prevOrigin.isNotEmpty ||
          (tokenOrigin.isNotEmpty && tokenOrigin != nextOrigin);
      if (mismatch) {
        await auth.clearToken();
      }
    }
  }

  Future<void> clearServerUrl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('hue_server_url');
    } catch (_) {}
    final nextUrl = kIsWeb ? normalize(Uri.base.origin) : '';
    await _detachSessionIfOriginChanged(nextUrl);
    _baseUrl = nextUrl;
    _api = ApiClient(baseUrl: _baseUrl);
    notifyListeners();
  }

  Future<bool> saveServerUrl(String rawUrl) async {
    final normalized = normalize(rawUrl);
    if (normalized.isEmpty) {
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('hue_server_url', normalized);
    await _detachSessionIfOriginChanged(normalized);
    _baseUrl = normalized;
    _api = ApiClient(baseUrl: _baseUrl);
    notifyListeners();
    return true;
  }

  Future<void> load() async {
    var manual = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      manual = prefs.getString('hue_server_url') ?? '';
    } catch (_) {}
    if (manual.isNotEmpty) {
      _baseUrl = normalize(manual);
      _api = ApiClient(baseUrl: _baseUrl);
      notifyListeners();
      return;
    }
    if (kIsWeb) {
      _baseUrl = normalize(Uri.base.origin);
      _api = ApiClient(baseUrl: _baseUrl);
      notifyListeners();
      return;
    }
    final url = await _readConfigUrl();
    final normalized = normalize(url ?? '');
    _baseUrl = normalized;
    _api = ApiClient(baseUrl: _baseUrl);
    notifyListeners();
  }

  Future<String?> _readConfigUrl() async {
    if (!kIsWeb) {
      final localUrl = await _readLocalFileUrl();
      if (localUrl != null) {
        return localUrl;
      }
    }
    for (final asset in [_configAsset, _exampleAsset]) {
      try {
        final raw = await _readAsset(asset);
        if (raw == null) continue;
        final url = _extractUrl(raw);
        if (url != null) {
          return url;
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  Future<String?> _readLocalFileUrl() async {
    final dirs = <String>[
      File(Platform.resolvedExecutable).parent.path,
      Directory.current.path,
    ];
    try {
      final support = await getApplicationSupportDirectory();
      dirs.add(support.path);
    } catch (_) {}
    for (final dir in dirs) {
      try {
        final file = File('$dir/$_configAsset');
        if (!file.existsSync()) {
          continue;
        }
        final url = _extractUrl(await file.readAsString());
        if (url != null) {
          return url;
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  String? _extractUrl(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is Map) {
        final url = data['server_url']?.toString();
        if (url != null && url.trim().isNotEmpty && url != _placeholderUrl) {
          return url;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _readAsset(String asset) async {
    if (kIsWeb) {
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
        responseType: ResponseType.plain,
      ));
      final res = await dio.get(asset);
      return res.data?.toString();
    }
    return rootBundle.loadString(asset);
  }
}
