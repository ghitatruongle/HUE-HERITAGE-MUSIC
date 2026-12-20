import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';

class LocalAiNativeChannel {
  LocalAiNativeChannel._();

  static final LocalAiNativeChannel instance = LocalAiNativeChannel._();

  static const MethodChannel _method = MethodChannel('com.ghita.hueheritagemusic/local_ai');
  static const EventChannel _events = EventChannel('com.ghita.hueheritagemusic/local_ai_events');
  int _idleLockCount = 0;

  @visibleForTesting
  void resetIdleLockCount() {
    _idleLockCount = 0;
  }

  Future<Map<String, dynamic>?> probeHardware() async {
    if (kIsWeb) return null;
    try {
      final raw = await _method.invokeMethod<Object?>('probeHardware').timeout(const Duration(seconds: 4));
      if (raw is Map) {
        return raw.map((k, v) => MapEntry(k.toString(), v));
      }
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {}
    return null;
  }

  Future<bool> isEngineAvailable() async {
    if (kIsWeb) return false;
    try {
      final ok = await _method.invokeMethod<bool>('isEngineAvailable').timeout(const Duration(seconds: 2));
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> excludeFromBackup(String path) async {
    if (kIsWeb || path.isEmpty) return false;
    try {
      final ok = await _method.invokeMethod<bool>('excludeFromBackup', {'path': path});
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> setIdleTimerDisabled(bool disabled) async {
    if (kIsWeb) return;
    if (disabled) {
      _idleLockCount++;
      if (_idleLockCount > 1) return;
    } else {
      if (_idleLockCount <= 0) {
        _idleLockCount = 0;
        return;
      }
      _idleLockCount--;
      if (_idleLockCount > 0) return;
    }
    try {
      await _method.invokeMethod<bool>('setIdleTimerDisabled', {'disabled': disabled});
    } catch (_) {}
  }

  Future<void> startGeneration(Map<String, dynamic> args) async {
    await _method.invokeMethod<bool>('startGeneration', args);
  }

  Future<bool> cancelGeneration(String taskId) async {
    if (kIsWeb) return false;
    try {
      final ok = await _method.invokeMethod<bool>('cancelGeneration', {'taskId': taskId});
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> releaseCache() async {
    if (kIsWeb) return false;
    try {
      final ok = await _method.invokeMethod<bool>('releaseCache').timeout(const Duration(seconds: 2));
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Stream<Map<String, dynamic>> events() {
    if (kIsWeb) return const Stream.empty();
    return _events.receiveBroadcastStream().map((event) {
      if (event is Map) {
        return event.map((k, v) => MapEntry(k.toString(), v));
      }
      return <String, dynamic>{};
    });
  }
}
