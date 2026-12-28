import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:record/record.dart';

import 'audio_focus_coordinator.dart';
import 'audio_wav_utils.dart';

Future<Uint8List> readRecordingWav(String? path) async {
  if (path == null || path.isEmpty) throw const FormatException('empty file');
  final raw = await XFile(path).readAsBytes();
  if (raw.isEmpty) throw const FormatException('empty file');
  final wav = AudioWavUtils.ensureWavBytes(raw);
  if (wav.length <= 44) throw const FormatException('empty file');
  if (!kIsWeb && wav.length != raw.length) {
    await File(path).writeAsBytes(wav, flush: true);
  }
  return wav;
}

enum RecordingMode { section, scale, pitch }

class RecordingStopResult {
  final RecordingMode mode;
  final int sectionIndex;
  final String? path;
  final bool started;

  const RecordingStopResult({
    required this.mode,
    required this.sectionIndex,
    required this.path,
    required this.started,
  });
}

class RecordingController {
  static final Set<RecordingController> _instances = {};

  RecordingController(this._recorder) {
    _instances.add(this);
  }

  static bool get anyBusy => _instances.any((c) =>
      c._active != null || c._starting || c.arming || c._stopLock != null);

  final AudioRecorder _recorder;
  int epoch = 0;
  int _beginSeq = 0;
  bool _disposed = false;
  bool _starting = false;
  String? _sourcePath;

  static bool shouldStopAfterRest(
          int quietMs, double elapsed, double duration, double speed) =>
      quietMs > 3800 &&
      speed.isFinite &&
      speed > 0 &&
      elapsed >= duration / speed;
  bool arming = false;
  RecordingMode? _active;
  int _activeSection = -1;
  Future<RecordingStopResult>? _stopLock;

  bool get isSectionRecording => _active == RecordingMode.section;
  bool get isScaleRecording => _active == RecordingMode.scale;
  int? get activeSection => isSectionRecording ? _activeSection : null;
  bool get stopping => _stopLock != null;

  Future<bool> hasPermission() async {
    try {
      return await _recorder.hasPermission();
    } catch (_) {
      return false;
    }
  }

  Future<double> currentAmplitude() async {
    try {
      final level = (await _recorder.getAmplitude()).current;
      return level.isFinite ? level.clamp(-90.0, 0.0) : -90;
    } catch (_) {
      return -60;
    }
  }

  Future<bool> begin({
    required RecordingMode mode,
    required String path,
    int sectionIndex = -1,
    bool permissionGranted = false,
  }) async {
    if (_disposed || _active != null || _starting || stopping) return false;
    _starting = true;
    try {
      final seq = ++_beginSeq;
      if (!permissionGranted && !(await hasPermission())) {
        return false;
      }
      if (_disposed || seq != _beginSeq) {
        return false;
      }
      AudioFocusCoordinator.instance.pauseAll();
      try {
        await _recorder.start(
          const RecordConfig(
              encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1),
          path: path,
        );
      } catch (_) {
        return false;
      }
      if (_disposed || seq != _beginSeq) {
        try {
          await _recorder.stop();
        } catch (_) {}
        return false;
      }
      epoch++;
      _sourcePath = path;
      _active = mode;
      _activeSection = sectionIndex;
      return true;
    } finally {
      _starting = false;
    }
  }

  Future<RecordingStopResult> stop() {
    _beginSeq++;
    final existing = _stopLock;
    if (existing != null) {
      return existing;
    }
    final done = Completer<RecordingStopResult>();
    _stopLock = done.future;
    epoch++;
    arming = false;
    final mode = _active ?? RecordingMode.section;
    final section = _activeSection;
    final wasActive = _active != null;
    final source = _sourcePath;
    _sourcePath = null;
    _active = null;
    _activeSection = -1;
    unawaited(Future<void>(() async {
      String? p;
      if (wasActive) {
        try {
          p = await _recorder.stop();
        } catch (_) {
          p = null;
        }
      }
      if (wasActive && !kIsWeb && (p == null || p.isEmpty) && source != null) {
        try {
          if (await File(source).length() > 44) p = source;
        } catch (_) {}
      }
      _stopLock = null;
      done.complete(RecordingStopResult(
        mode: mode,
        sectionIndex: section,
        path: p,
        started: wasActive,
      ));
    }));
    return done.future;
  }

  Future<void> dispose() async {
    _disposed = true;
    _beginSeq++;
    final pendingStop = _stopLock;
    if (pendingStop != null) {
      try {
        await pendingStop;
      } catch (_) {}
    }
    if (_active != null) {
      try {
        await _recorder.stop();
      } catch (_) {}
      _active = null;
    }
    try {
      await _recorder.dispose();
    } catch (_) {}
    _instances.remove(this);
  }
}
