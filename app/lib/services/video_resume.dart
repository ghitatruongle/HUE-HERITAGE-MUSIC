import 'package:flutter/foundation.dart';

class VideoResume {
  static final latest = ValueNotifier<String?>(null);
  static final _positions = <String, int>{};

  static int position(String id) => _positions[id] ?? 0;

  static void update(String id, int seconds) {
    if (seconds < 1) return;
    _positions.remove(id);
    _positions[id] = seconds;
    if (_positions.length > 50) _positions.remove(_positions.keys.first);
    latest.value = id;
  }

  static void finish(String id) {
    _positions.remove(id);
    if (latest.value == id) latest.value = null;
  }

  static void clear() {
    _positions.clear();
    latest.value = null;
  }
}
