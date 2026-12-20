import 'package:flutter/foundation.dart';

class AudioFocusSession {
  final String id;
  final String title;
  final String subtitle;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback? onStop;
  final VoidCallback? onOpen;

  const AudioFocusSession({
    required this.id,
    required this.title,
    this.subtitle = '',
    required this.isPlaying,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    required this.onPause,
    required this.onResume,
    this.onStop,
    this.onOpen,
  });

  AudioFocusSession copyWith({
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    String? title,
    String? subtitle,
  }) {
    return AudioFocusSession(
      id: id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      onPause: onPause,
      onResume: onResume,
      onStop: onStop,
      onOpen: onOpen,
    );
  }
}

class AudioFocusCoordinator extends ChangeNotifier {
  static final AudioFocusCoordinator instance = AudioFocusCoordinator._();

  AudioFocusCoordinator._();

  AudioFocusSession? _active;
  final Set<VoidCallback> _externalPausers = {};

  AudioFocusSession? get active => _active;

  void registerExternalPauser(VoidCallback fn) {
    _externalPausers.add(fn);
  }

  void unregisterExternalPauser(VoidCallback fn) {
    _externalPausers.remove(fn);
  }

  void claimFocus(AudioFocusSession session) {
    final prev = _active;
    if (prev != null && prev.id != session.id && prev.isPlaying) {
      try {
        prev.onPause();
      } catch (_) {}
    }
    _active = session;
    notifyListeners();
  }

  void updatePlayback(
    String id, {
    bool? isPlaying,
    Duration? position,
    Duration? duration,
  }) {
    final cur = _active;
    if (cur == null || cur.id != id) return;
    final nextPlaying = isPlaying ?? cur.isPlaying;
    final nextPos = position ?? cur.position;
    final nextDur = duration ?? cur.duration;
    if (nextPlaying == cur.isPlaying &&
        (nextPos.inSeconds == cur.position.inSeconds) &&
        nextDur.inSeconds == cur.duration.inSeconds) {
      return;
    }
    _active = cur.copyWith(
      isPlaying: nextPlaying,
      position: nextPos,
      duration: nextDur,
    );
    notifyListeners();
  }

  void pauseAll() {
    final cur = _active;
    if (cur != null && cur.isPlaying) {
      try {
        cur.onPause();
      } catch (_) {}
      _active = cur.copyWith(isPlaying: false);
      notifyListeners();
    }
    for (final fn in List<VoidCallback>.from(_externalPausers)) {
      try {
        fn();
      } catch (_) {}
    }
  }

  void release(String id) {
    if (_active?.id == id) {
      _active = null;
      notifyListeners();
    }
  }

  @visibleForTesting
  void resetForTest() {
    _active = null;
    _externalPausers.clear();
    notifyListeners();
  }
}
