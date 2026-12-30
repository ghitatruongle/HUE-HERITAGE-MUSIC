import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'legacy_import.dart';

class HistoryEntry {
  final String id;
  final String kind;
  final String title;
  final String status;
  final DateTime at;
  final double? score;
  final int? sectionIndex;
  final String detail;
  final String localFilePath;
  final String engine;
  final String engineVersion;
  final String mode;
  final String takeId;

  HistoryEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.status,
    required this.at,
    this.score,
    this.sectionIndex,
    this.detail = '',
    this.localFilePath = '',
    this.engine = 'classic',
    this.engineVersion = '',
    this.mode = '',
    this.takeId = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'status': status,
        'at': at.toIso8601String(),
        if (score != null) 'score': score,
        if (sectionIndex != null) 'sectionIndex': sectionIndex,
        'detail': detail,
        if (localFilePath.isNotEmpty) 'localFilePath': localFilePath,
        if (engine != 'classic') 'engine': engine,
        if (engineVersion.isNotEmpty) 'engineVersion': engineVersion,
        if (mode.isNotEmpty) 'mode': mode,
        if (takeId.isNotEmpty) 'takeId': takeId,
      };

  static HistoryEntry fromJson(Map<String, dynamic> j) => HistoryEntry(
        id: j['id']?.toString() ?? '',
        kind: j['kind']?.toString() ?? '',
        title: j['title']?.toString() ?? '',
        status: j['status']?.toString() ?? '',
        at: DateTime.tryParse(j['at']?.toString() ?? '') ?? DateTime.now(),
        score: double.tryParse(j['score']?.toString() ?? ''),
        sectionIndex: int.tryParse(j['sectionIndex']?.toString() ?? ''),
        detail: j['detail']?.toString() ?? '',
        localFilePath: j['localFilePath']?.toString() ?? '',
        engine: j['engine']?.toString().isNotEmpty == true ? j['engine'].toString() : 'classic',
        engineVersion: j['engineVersion']?.toString() ?? '',
        mode: j['mode']?.toString() ?? '',
        takeId: j['takeId']?.toString() ?? '',
      );
}

class HistoryService extends ChangeNotifier {
  static const String legacyKey = 'task_history';
  static const int _maxEntries = 200;
  static int _idSeq = 0;

  String _key = legacyKey;
  bool _hasLegacyData = false;
  int _legacyCount = 0;

  static String newId() => '${DateTime.now().microsecondsSinceEpoch}_${_idSeq++}';
  List<HistoryEntry> _entries = [];
  Future<void> _saveChain = Future<void>.value();

  List<HistoryEntry> get entries => List.unmodifiable(_entries);
  bool get hasLegacyData => _hasLegacyData;
  int get legacyCount => _legacyCount;

  String? _recipient;
  int _generation = 0;
  Future<int>? _importing;
  bool get legacyFull => _hasLegacyData && _entries.length >= _maxEntries;

  Future<void> selectAccount(String host, String? user, {bool verified = false}) async {
    final account = LegacyImport.scope(host, user);
    final key = 'history_$account';
    final recipient = verified && user != null && user.isNotEmpty ? account : null;
    if (key == _key && recipient == _recipient) return;
    _recipient = recipient;
    _generation++;
    _key = key;
    _entries = [];
    _hasLegacyData = false;
    _legacyCount = 0;
    notifyListeners();
    await _saveChain;
    if (key == _key) await load();
  }

  List<HistoryEntry> _parseEntries(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    final parsed = <HistoryEntry>[];
    for (final item in list) {
      if (item is Map) {
        try {
          parsed.add(HistoryEntry.fromJson(Map<String, dynamic>.from(item)));
        } catch (_) {}
      }
    }
    return parsed;
  }

  List<HistoryEntry> _remaining(SharedPreferences prefs, String key) {
    if (!LegacyImport.ownsSource(prefs, _recipient) || prefs.getBool('${key}_legacy_done') == true) {
      return [];
    }
    final seen = {
      ...?prefs.getStringList('${key}_legacy_imported'),
      for (final entry in _entries) entry.id,
    };
    return _parseEntries(prefs.getString(legacyKey))
        .where((entry) => entry.id.isNotEmpty && seen.add(entry.id))
        .toList();
  }

  Future<void> load() async {
    try {
      final key = _key;
      final prefs = await SharedPreferences.getInstance();
      if (key != _key) return;
      final raw = prefs.getString(key);
      _entries = raw == null ? [] : _parseEntries(raw);
      _legacyCount = _remaining(prefs, key).length;
      _hasLegacyData = _legacyCount > 0;
      if (key != _key) return;
      notifyListeners();
    } catch (_) {
      _entries = [];
      _hasLegacyData = false;
      _legacyCount = 0;
    }
  }

  Future<int> importLegacyData() async {
    if (!_hasLegacyData || legacyFull || _importing != null) return 0;
    try {
      return await (_importing = _importLegacyInternal());
    } finally {
      _importing = null;
    }
  }

  Future<int> _importLegacyInternal() async {
    final key = _key;
    final generation = _generation;
    if (!_hasLegacyData || legacyFull) return 0;
    final prefs = await SharedPreferences.getInstance();
    if (generation != _generation) return 0;
    final remaining = _remaining(prefs, key);
    final available = _maxEntries - _entries.length;
    if (available <= 0 || remaining.isEmpty) return 0;
    final added = remaining.take(available).toList();
    final previous = _entries;
    final merged = [...previous, ...added]..sort((a, b) => b.at.compareTo(a.at));
    _entries = merged;
    if (!await _persist()) {
      if (generation == _generation && identical(_entries, merged)) _entries = previous;
      return 0;
    }
    if (generation != _generation) return 0;
    final done = added.length == remaining.length;
    if (done) {
      await prefs.setBool('${key}_legacy_done', true);
    } else {
      await prefs.setStringList('${key}_legacy_imported', [
        ...?prefs.getStringList('${key}_legacy_imported'),
        ...added.map((entry) => entry.id),
      ]);
    }
    if (generation != _generation) return 0;
    _legacyCount = remaining.length - added.length;
    _hasLegacyData = !done;
    notifyListeners();
    return added.length;
  }

  Future<void> dismissLegacyImport() async {
    final key = _key;
    final generation = _generation;
    if (key == legacyKey) return;
    final prefs = await SharedPreferences.getInstance();
    if (generation != _generation) return;
    await prefs.setBool('${key}_legacy_done', true);
    if (generation == _generation) {
      _hasLegacyData = false;
      _legacyCount = 0;
      notifyListeners();
    }
  }

  Future<void> add(HistoryEntry entry) async {
    _entries.removeWhere((e) => e.id == entry.id);
    _entries.insert(0, entry);
    if (_entries.length > _maxEntries) {
      _entries = _entries.sublist(0, _maxEntries);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> updateStatus(String id, String status, {String? localFilePath}) async {
    final idx = _entries.indexWhere((e) => e.id == id);
    if (idx >= 0) {
      _entries[idx] = HistoryEntry(
        id: _entries[idx].id,
        kind: _entries[idx].kind,
        title: _entries[idx].title,
        status: status,
        at: _entries[idx].at,
        score: _entries[idx].score,
        sectionIndex: _entries[idx].sectionIndex,
        detail: _entries[idx].detail,
        localFilePath: (localFilePath != null && localFilePath.isNotEmpty)
            ? localFilePath
            : _entries[idx].localFilePath,
        engine: _entries[idx].engine,
        engineVersion: _entries[idx].engineVersion,
        mode: _entries[idx].mode,
        takeId: _entries[idx].takeId,
      );
      notifyListeners();
      await _persist();
    }
  }

  Future<void> remove(String id) async {
    final before = _entries.length;
    _entries.removeWhere((e) => e.id == id);
    if (_entries.length != before) {
      notifyListeners();
      await _persist();
    }
  }

  Future<void> clear() async {
    _entries = [];
    notifyListeners();
    await _persist();
  }

  Future<bool> _persist() {
    final key = _key;
    final payload = jsonEncode(_entries.map((e) => e.toJson()).toList());
    final saved = _saveChain.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        return await prefs.setString(key, payload);
      } catch (_) {
        return false;
      }
    });
    _saveChain = saved.then((_) {});
    return saved;
  }
}
