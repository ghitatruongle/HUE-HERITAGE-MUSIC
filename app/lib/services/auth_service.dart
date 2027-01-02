import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../core/localization/app_strings.dart';
import 'locale_provider.dart';
import 'server_config.dart';

class AuthService extends ChangeNotifier {
  static const String _tokenKey = 'hue_auth_token';
  static const String _originKey = 'hue_auth_origin';
  static const String _userKey = 'hue_auth_user';
  static const String _emailKey = 'hue_auth_email';
  static const String _roleKey = 'hue_auth_role';
  static const String _betaKey = 'hue_auth_is_beta';
  static const String _avatarKey = 'hue_auth_avatar';
  static const String _mcpKey = 'hue_auth_mcp';
  static const String _legacyFileName = '.hue_auth.json';
  static const String _probeKey = 'hue_storage_probe';

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static AuthService? _instance;
  static String? _activeToken;
  static String? _activeTokenOrigin;
  static int _sessionRevision = 0;
  static int get sessionRevision => _sessionRevision;
  static set _currentToken(String? value) {
    if (_activeToken != value) _sessionRevision++;
    _activeToken = value;
  }

  String? _token;
  String? _tokenOrigin;
  String? _username;
  String? _email;
  String _role = 'user';
  bool _isBeta = false;
  String _avatar = '';
  bool _isGuest = false;
  bool _loaded = false;
  bool _secureStorageBroken = false;
  bool _mustChangePassword = false;
  bool _sessionExpiredNotice = false;
  int? _storageUsedBytes;
  int? _storageQuotaBytes;
  int _stateSeq = 0;

  AuthService() {
    _instance = this;
    _currentToken = _token;
    _activeTokenOrigin = _tokenOrigin;
  }

  static String? get currentToken => _activeToken;
  static String? get currentTokenOrigin => _activeTokenOrigin;
  static AuthService? get instance => _instance;

  String? get token => _token;
  String? get tokenOrigin => _tokenOrigin;
  String? get username => _username;
  String? get email => _email;
  String get role => _role;
  bool get isBeta => !_isGuest && _isBeta;
  bool get canUseBetaFeatures => isAdmin || isStaff || isBeta;
  String get avatar => _avatar;
  bool get isAdmin => _role == 'admin' && !_isGuest;
  bool get isStaff => !_isGuest && (_role == 'admin' || _role == 'worker');
  bool get isGuest => _isGuest;
  bool get isLoggedIn => _token != null && _token!.isNotEmpty && !_isGuest;
  bool get needsEntryChoice => !isLoggedIn && !_isGuest;
  bool get isLoaded => _loaded;
  bool get secureStorageBroken => _secureStorageBroken;
  bool get mustChangePassword => _mustChangePassword;
  bool get sessionExpiredNotice => _sessionExpiredNotice;
  int? get storageUsedBytes => _storageUsedBytes;
  int? get storageQuotaBytes => _storageQuotaBytes;

  void consumeSessionExpiredNotice() {
    _sessionExpiredNotice = false;
  }

  Future<void> _probeSecureStorage() async {
    if (kIsWeb) {
      return;
    }
    try {
      await _storage.write(key: _probeKey, value: 'ok');
      final check = await _storage.read(key: _probeKey);
      await _storage.delete(key: _probeKey);
      if (check != 'ok') {
        _secureStorageBroken = true;
      }
    } on PlatformException {
      _secureStorageBroken = true;
    } catch (_) {}
  }

  Future<void> load() async {
    final seq = _stateSeq;
    String? token;
    String? origin;
    String? username;
    String? email;
    String role = 'user';
    String beta = '0';
    String mcp = '0';
    try {
      token = await _storage.read(key: _tokenKey);
      origin = await _storage.read(key: _originKey);
      username = await _storage.read(key: _userKey);
      email = await _storage.read(key: _emailKey);
      role = await _storage.read(key: _roleKey) ?? 'user';
      beta = await _storage.read(key: _betaKey) ?? '0';
      _avatar = await _storage.read(key: _avatarKey) ?? '';
      mcp = await _storage.read(key: _mcpKey) ?? '0';
      if (token == null || token.isEmpty) {
        await _probeSecureStorage();
        await _migrateLegacyFile(token: token, username: username, email: email, role: role, seq: seq);
        return;
      }
    } catch (_) {
      token = null;
      origin = null;
      username = null;
      email = null;
      role = 'user';
      beta = '0';
      _avatar = '';
      mcp = '0';
      _secureStorageBroken = true;
    }
    if (seq != _stateSeq) {
      return;
    }
    _token = token;
    _tokenOrigin = (origin != null && origin.trim().isNotEmpty) ? ServerConfig.originOf(origin) : '';
    _username = username;
    _email = email;
    _role = role;
    _isBeta = beta == '1';
    _mustChangePassword = mcp == '1';
    await _probeSecureStorage();
    if (seq != _stateSeq) {
      return;
    }
    _isGuest = false;
    _loaded = true;
    _currentToken = _token;
    _activeTokenOrigin = _tokenOrigin;
    notifyListeners();
  }

  Dio? _validateDio;

  Dio _ensureValidateDio() {
    final cached = _validateDio ??= Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
    ));
    cached.options.validateStatus = (code) => code != null && code < 500;
    return cached;
  }

  Future<void> validateSession(String serverUrl, {Dio? dio}) async {
    final token = _token;
    if (token == null || token.isEmpty || _isGuest || serverUrl.isEmpty) {
      return;
    }
    final targetOrigin = ServerConfig.originOf(serverUrl);
    if (_tokenOrigin != null &&
        _tokenOrigin!.isNotEmpty &&
        targetOrigin.isNotEmpty &&
        _tokenOrigin != targetOrigin) {
      await clearToken();
      return;
    }
    final seq = _stateSeq;
    try {
      final client = dio ?? _ensureValidateDio();
      final res = await client.get(
        '$serverUrl/api/auth/me',
        options: Options(
          headers: {
            'Authorization': 'Bearer $token',
            if (!kIsWeb) 'X-Hue-Client': 'native-app',
          },
          extra: const {'__retry': 99},
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      if (seq != _stateSeq) {
        return;
      }
      if (res.statusCode == 200 && res.data is Map) {
        final data = Map<String, dynamic>.from(res.data as Map);
        _username = (data['username'] ?? _username ?? '').toString();
        _email = (data['email'] ?? _email ?? '').toString();
        final freshRole = (data['role'] ?? _role).toString();
        _role = (freshRole == 'admin' || freshRole == 'worker') ? freshRole : 'user';
        _isBeta = data['is_beta'] == true;
        _avatar = (data['avatar'] ?? '').toString();
        _mustChangePassword = data['must_change_password'] == true;
        final usedRaw = data['storage_used_bytes'];
        final quotaRaw = data['storage_quota_bytes'];
        _storageUsedBytes = usedRaw is num ? usedRaw.toInt() : null;
        _storageQuotaBytes = quotaRaw is num ? quotaRaw.toInt() : null;
        final fresh = (data['token'] ?? '').toString();
        if (fresh.isNotEmpty) {
          _token = fresh;
        }
        _tokenOrigin = targetOrigin;
        _currentToken = _token;
        _activeTokenOrigin = _tokenOrigin;
        notifyListeners();
        try {
          if (seq != _stateSeq) {
            return;
          }
          if (fresh.isNotEmpty) {
            await _storage.write(key: _tokenKey, value: fresh);
          }
          if (seq != _stateSeq) {
            return;
          }
          await _storage.write(key: _originKey, value: _tokenOrigin ?? '');
          await _storage.write(key: _userKey, value: _username ?? '');
          await _storage.write(key: _emailKey, value: _email ?? '');
          await _storage.write(key: _roleKey, value: _role);
          await _storage.write(key: _betaKey, value: _isBeta ? '1' : '0');
          await _storage.write(key: _avatarKey, value: _avatar);
          await _storage.write(key: _mcpKey, value: _mustChangePassword ? '1' : '0');
        } on PlatformException {
          _secureStorageBroken = true;
        } catch (_) {}
      } else if (res.statusCode == 401 || res.statusCode == 403) {
        await clearToken(expired: true);
      }
    } catch (_) {}
  }

  Future<void> _migrateLegacyFile({String? token, String? username, String? email, String? role, int? seq}) async {
    if (kIsWeb) {
      _finishLoad(seq: seq, token: null, username: null, email: null, role: role);
      return;
    }
    for (final path in await _legacyPaths()) {
      try {
        final f = File(path);
        if (!f.existsSync()) {
          continue;
        }
        final data = jsonDecode(f.readAsStringSync());
        final legacyToken = data['token'] as String?;
        if (legacyToken != null && legacyToken.isNotEmpty) {
          token = legacyToken;
          username = data['username'] as String? ?? username;
          email = data['email'] as String? ?? email;
          await _storage.write(key: _tokenKey, value: legacyToken);
          await _storage.write(key: _userKey, value: username ?? '');
          await _storage.write(key: _emailKey, value: email ?? '');
        }
        f.deleteSync();
      } catch (_) {
        continue;
      }
    }
    _finishLoad(seq: seq, token: token, username: username, email: email, role: role);
  }

  void _finishLoad({int? seq, String? token, String? username, String? email, String? role}) {
    if (seq != null && seq != _stateSeq) {
      return;
    }
    _token = token;
    _tokenOrigin = '';
    _username = username;
    _email = email;
    _role = role ?? 'user';
    _isBeta = false;
    _mustChangePassword = false;
    _isGuest = false;
    _loaded = true;
    _currentToken = _token;
    _activeTokenOrigin = _tokenOrigin;
    notifyListeners();
  }

  Future<List<String>> _legacyPaths() async {
    final paths = <String>['./$_legacyFileName'];
    try {
      final dir = await getApplicationSupportDirectory();
      paths.insert(0, '${dir.path}/$_legacyFileName');
    } catch (_) {}
    return paths;
  }

  void continueAsGuest({String? displayName, String? languageCode}) {
    _stateSeq++;
    _sessionRevision++;
    _token = null;
    _tokenOrigin = null;
    final lang = languageCode ?? LocaleProvider.currentLanguageCode;
    _username = displayName ?? AppStrings(lang).authGuestUsername;
    _email = null;
    _role = 'user';
    _isBeta = false;
    _avatar = '';
    _isGuest = true;
    _mustChangePassword = false;
    _sessionExpiredNotice = false;
    _storageUsedBytes = null;
    _storageQuotaBytes = null;
    _currentToken = null;
    _activeTokenOrigin = null;
    notifyListeners();
    unawaited(_wipePersistedAuth());
  }

  Future<void> _wipePersistedAuth() async {
    try {
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _originKey);
      await _storage.delete(key: _userKey);
      await _storage.delete(key: _emailKey);
      await _storage.delete(key: _roleKey);
      await _storage.delete(key: _betaKey);
      await _storage.delete(key: _avatarKey);
      await _storage.delete(key: _mcpKey);
    } catch (_) {}
  }

  Future<void> save({
    required String token,
    required String username,
    String? email,
    String role = 'user',
    bool isBeta = false,
    bool mustChangePassword = false,
    String avatar = '',
    String? serverUrl,
  }) async {
    _stateSeq++;
    final nextOrigin = (serverUrl != null && serverUrl.trim().isNotEmpty)
        ? ServerConfig.originOf(serverUrl)
        : '';
    final identityChanged = _token != token || _username != username || _tokenOrigin != nextOrigin || _isGuest;
    _token = token;
    _tokenOrigin = nextOrigin;
    _username = username;
    _email = email ?? '';
    _role = (role == 'admin' || role == 'worker') ? role : 'user';
    _isBeta = isBeta;
    _avatar = avatar;
    _isGuest = false;
    _mustChangePassword = mustChangePassword;
    _storageUsedBytes = null;
    _storageQuotaBytes = null;
    _sessionExpiredNotice = false;
    final prevActive = _activeToken;
    _currentToken = token;
    if (identityChanged && prevActive == token) {
      _sessionRevision++;
    }
    _activeTokenOrigin = _tokenOrigin;
    try {
      await _storage.write(key: _tokenKey, value: token);
      await _storage.write(key: _originKey, value: _tokenOrigin ?? '');
      await _storage.write(key: _userKey, value: username);
      await _storage.write(key: _emailKey, value: email ?? '');
      await _storage.write(key: _roleKey, value: _role);
      await _storage.write(key: _betaKey, value: _isBeta ? '1' : '0');
      await _storage.write(key: _avatarKey, value: _avatar);
      await _storage.write(key: _mcpKey, value: _mustChangePassword ? '1' : '0');
    } on PlatformException {
      _secureStorageBroken = true;
    } catch (_) {}
    notifyListeners();
  }

  void setAvatar(String url) {
    _avatar = url;
    _storage.write(key: _avatarKey, value: _avatar).catchError((_) {});
    notifyListeners();
  }

  Future<void> clearToken({bool expired = false}) async {
    _stateSeq++;
    final wasGuest = _isGuest;
    final prevActive = _activeToken;
    _token = null;
    _tokenOrigin = null;
    _username = null;
    _email = null;
    _role = 'user';
    _isBeta = false;
    _avatar = '';
    _isGuest = false;
    _mustChangePassword = false;
    _sessionExpiredNotice = expired;
    _storageUsedBytes = null;
    _storageQuotaBytes = null;
    _currentToken = null;
    if (wasGuest && prevActive == null) {
      _sessionRevision++;
    }
    _activeTokenOrigin = null;
    try {
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _originKey);
      await _storage.delete(key: _userKey);
      await _storage.delete(key: _emailKey);
      await _storage.delete(key: _roleKey);
      await _storage.delete(key: _betaKey);
      await _storage.delete(key: _avatarKey);
      await _storage.delete(key: _mcpKey);
    } catch (_) {}
    if (!kIsWeb) {
      for (final path in await _legacyPaths()) {
        try {
          final f = File(path);
          if (f.existsSync()) {
            f.deleteSync();
          }
        } catch (_) {}
      }
    }
    notifyListeners();
  }
}
