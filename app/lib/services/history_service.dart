import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
      );
}

class HistoryService extends ChangeNotifier {
  static const String _key = 'task_history';
  static const int _maxEntries = 200;
  static int _idSeq = 0;

  static String newId() => '${DateTime.now().microsecondsSinceEpoch}_${_idSeq++}';
  List<HistoryEntry> _entries = [];
  Future<void> _saveChain = Future<void>.value();

  List<HistoryEntry> get entries => List.unmodifiable(_entries);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      final parsed = <HistoryEntry>[];
      for (final item in list) {
        if (item is Map) {
          try {
            parsed.add(HistoryEntry.fromJson(Map<String, dynamic>.from(item)));
          } catch (_) {}
        }
      }
      _entries = parsed;
      notifyListeners();
    } catch (_) {
      _entries = [];
    }
  }

  Future<void> add(HistoryEntry entry) async {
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

  Future<void> _persist() {
    final payload = jsonEncode(_entries.map((e) => e.toJson()).toList());
    _saveChain = _saveChain.catchError((_) {}).then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_key, payload);
      } catch (_) {}
    });
    return _saveChain;
  }
}
