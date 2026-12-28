import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/endpoints/about_api.dart';
import '../core/localization/about_content.dart';

class AboutContentProvider extends ChangeNotifier {
  AboutCatalog _catalog = AboutCatalog.builtIn;
  bool _loading = false;
  bool _loaded = false;
  bool _serverSupported = false;
  bool _syncFailed = false;
  bool _pendingSync = false;
  String? _loadedServer;
  String? _loadingServer;
  int _reqSeq = 0;

  AboutCatalog get catalog => _catalog;
  List<AboutCardData> get traditions => _catalog.traditions;
  List<AboutCardData> get instruments => _catalog.instruments;
  List<AboutCardData> get artisans => _catalog.artisans;
  int get maxImageBytes => _catalog.maxImageBytes;
  String get updatedAt => _catalog.updatedAt;
  bool get isLoading => _loading;
  bool get isLoaded => _loaded;
  bool get syncFailed => _syncFailed;
  bool get hasPendingSync => _pendingSync;
  bool get serverSupported => _serverSupported;
  String? get loadedServer => _loadedServer;

  List<AboutCardData> cardsForIndex(int index) => _catalog.cardsForIndex(index);

  static AboutContentProvider? maybeOf(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<AboutContentProvider>(context, listen: listen);
    } on ProviderNotFoundException {
      return null;
    }
  }

  static String _cacheKey(String serverUrl) {
    final hash = sha256.convert(utf8.encode(serverUrl.trim())).toString().substring(0, 16);
    return 'hue_about_cache_$hash';
  }

  void resetForServerSwitch() {
    _reqSeq++;
    _loading = false;
    _loadingServer = null;
    _loaded = false;
    _serverSupported = false;
    _syncFailed = false;
    _pendingSync = false;
    _loadedServer = null;
    _catalog = AboutCatalog.builtIn;
    notifyListeners();
  }

  Future<void> loadCache(String serverUrl) async {
    if (serverUrl.trim().isEmpty) return;
    final seq = _reqSeq;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (seq != _reqSeq) return;
      final raw = prefs.getString(_cacheKey(serverUrl));
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _catalog = AboutCatalog.fromJson(Map<String, dynamic>.from(decoded));
        _loadedServer = serverUrl;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _saveCache(String serverUrl, AboutCatalog catalog) async {
    if (serverUrl.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey(serverUrl), jsonEncode(catalog.toJson()));
    } catch (_) {}
  }

  Future<bool> refresh(
    Dio dio, {
    required String serverUrl,
    bool silent = false,
    bool force = false,
  }) async {
    if (serverUrl.trim().isEmpty) return false;
    if (!force && _loading && _loadingServer == serverUrl) return false;
    final seq = ++_reqSeq;
    final serverChanged = _loadedServer != serverUrl;
    if (serverChanged) {
      _serverSupported = false;
      _loaded = false;
      _pendingSync = false;
      _catalog = AboutCatalog.builtIn;
    }
    _loading = true;
    _loadingServer = serverUrl;
    if (!silent || _syncFailed || _pendingSync) {
      notifyListeners();
    }
    if (serverChanged) {
      await loadCache(serverUrl);
      if (seq != _reqSeq) return false;
    }
    var ok = false;
    try {
      final next = await AboutApi(dio).fetchCatalog();
      if (seq != _reqSeq) return false;
      _syncFailed = false;
      _pendingSync = false;
      _catalog = next;
      _serverSupported = true;
      _loaded = true;
      _loadedServer = serverUrl;
      await _saveCache(serverUrl, next);
      ok = true;
    } on DioException catch (e) {
      if (seq != _reqSeq) return false;
      _syncFailed = true;
      if (e.response?.statusCode == 404) {
        _serverSupported = false;
        _pendingSync = false;
        _catalog = AboutCatalog.builtIn;
        _loadedServer = serverUrl;
        _loaded = true;
      }
    } catch (_) {
      if (seq == _reqSeq) _syncFailed = true;
    } finally {
      if (seq == _reqSeq) {
        _loading = false;
        _loadingServer = null;
        notifyListeners();
      }
    }
    return ok;
  }

  List<AboutCardData> _reindex(List<AboutCardData> items) {
    return [
      for (var i = 0; i < items.length; i++)
        AboutCardData.fromJson({
          ...items[i].toJson(),
          'sort_order': i + 1,
          'index_label': (i + 1).toString().padLeft(2, '0'),
        }, position: i + 1),
    ];
  }

  Future<void> applyServerEntry(String serverUrl, AboutCardData entry) async {
    List<AboutCardData> mergeTopic(String topic, List<AboutCardData> current) {
      if (entry.topic != topic) return current;
      final idx = current.indexWhere((c) => c.id == entry.id);
      if (idx >= 0) {
        final copy = List<AboutCardData>.from(current);
        copy[idx] = entry;
        return _reindex(copy);
      }
      return _reindex([...current, entry]);
    }

    _reqSeq++;
    final next = AboutCatalog(
      traditions: mergeTopic('traditions', _catalog.traditions),
      instruments: mergeTopic('instruments', _catalog.instruments),
      artisans: mergeTopic('artisans', _catalog.artisans),
      maxImageBytes: _catalog.maxImageBytes,
      updatedAt: entry.updatedAt.isNotEmpty ? entry.updatedAt : _catalog.updatedAt,
    );
    _catalog = next;
    _serverSupported = true;
    _loaded = true;
    _loadedServer = serverUrl;
    _loading = false;
    _loadingServer = null;
    await _saveCache(serverUrl, next);
    notifyListeners();
  }

  Future<void> _removeLocalEntry(String serverUrl, String id) async {
    List<AboutCardData> dropTopic(List<AboutCardData> current) {
      final filtered = current.where((c) => c.id != id).toList();
      if (filtered.length == current.length) return current;
      return _reindex(filtered);
    }

    _reqSeq++;
    final next = AboutCatalog(
      traditions: dropTopic(_catalog.traditions),
      instruments: dropTopic(_catalog.instruments),
      artisans: dropTopic(_catalog.artisans),
      maxImageBytes: _catalog.maxImageBytes,
      updatedAt: _catalog.updatedAt,
    );
    _catalog = next;
    _serverSupported = true;
    _loaded = true;
    _loadedServer = serverUrl;
    _loading = false;
    _loadingServer = null;
    await _saveCache(serverUrl, next);
    notifyListeners();
  }

  Future<void> _applyCatalog(String serverUrl, AboutCatalog next) async {
    _reqSeq++;
    _syncFailed = false;
    _pendingSync = false;
    _catalog = next;
    _serverSupported = true;
    _loaded = true;
    _loadedServer = serverUrl;
    _loading = false;
    _loadingServer = null;
    await _saveCache(serverUrl, next);
    notifyListeners();
  }

  Future<void> _postSaveRefresh(Dio dio, String serverUrl) async {
    final synced = await refresh(dio, serverUrl: serverUrl, silent: true, force: true);
    if (!synced) {
      _pendingSync = true;
      _syncFailed = true;
      notifyListeners();
    }
  }

  Future<AboutCardData> createEntry(
    Dio dio, {
    required String serverUrl,
    required Map<String, dynamic> payload,
  }) async {
    final created = await AboutApi(dio).createEntry(payload);
    await applyServerEntry(serverUrl, created);
    await _postSaveRefresh(dio, serverUrl);
    return created;
  }

  Future<AboutCardData> updateEntry(
    Dio dio, {
    required String serverUrl,
    required String id,
    required Map<String, dynamic> payload,
  }) async {
    final updated = await AboutApi(dio).updateEntry(id, payload);
    await applyServerEntry(serverUrl, updated);
    await _postSaveRefresh(dio, serverUrl);
    return updated;
  }

  Future<AboutCardData> uploadImage(
    Dio dio, {
    required String serverUrl,
    required String id,
    required List<int> bytes,
    required String filename,
    required String contentType,
  }) async {
    final updated = await AboutApi(dio).uploadImage(
      id: id,
      bytes: bytes,
      filename: filename,
      contentType: contentType,
    );
    await applyServerEntry(serverUrl, updated);
    await _postSaveRefresh(dio, serverUrl);
    return updated;
  }

  Future<AboutCardData> deleteImage(
    Dio dio, {
    required String serverUrl,
    required String id,
  }) async {
    final updated = await AboutApi(dio).deleteImage(id);
    await applyServerEntry(serverUrl, updated);
    await _postSaveRefresh(dio, serverUrl);
    return updated;
  }

  Future<void> reorder(
    Dio dio, {
    required String serverUrl,
    required String topic,
    required List<String> ids,
  }) async {
    final next = await AboutApi(dio).reorder(topic, ids);
    await _applyCatalog(serverUrl, next);
  }

  Future<void> deleteEntry(
    Dio dio, {
    required String serverUrl,
    required String id,
  }) async {
    await AboutApi(dio).deleteEntry(id);
    await _removeLocalEntry(serverUrl, id);
    await _postSaveRefresh(dio, serverUrl);
  }
}
