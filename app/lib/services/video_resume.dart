import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class VideoResume {
  static const String _prefKey = 'hue_video_resume_v1';
  static final latest = ValueNotifier<String?>(null);
  static final _positions = <String, int>{};
  static Timer? _saveTimer;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      _positions.clear();
      for (final entry in decoded.entries) {
        final v = entry.value;
        if (v is num && v >= 1) {
          _positions[entry.key.toString()] = v.toInt();
        }
      }
      latest.value = _positions.isEmpty ? null : _positions.keys.last;
    } catch (_) {}
  }

  static void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_persistNow());
    });
  }

  static Future<void> _persistNow() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_positions.isEmpty) {
        await prefs.remove(_prefKey);
      } else {
        await prefs.setString(_prefKey, jsonEncode(_positions));
      }
    } catch (_) {}
  }

  static int position(String id) => _positions[id] ?? 0;

  static void update(String id, int seconds) {
    if (seconds < 1) return;
    _positions.remove(id);
    _positions[id] = seconds;
    if (_positions.length > 50) _positions.remove(_positions.keys.first);
    latest.value = id;
    _scheduleSave();
  }

  static void finish(String id) {
    _positions.remove(id);
    if (latest.value == id) {
      latest.value = _positions.isEmpty ? null : _positions.keys.last;
    }
    _scheduleSave();
  }

  static void clear() {
    _saveTimer?.cancel();
    _positions.clear();
    latest.value = null;
    unawaited(_persistNow());
  }
}
