import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../services/audio_focus_coordinator.dart';
import '../services/locale_provider.dart';
import 'audio_blob_stub.dart' if (dart.library.js_interop) 'audio_blob_web.dart';
import 'error_panel.dart';
import 'hue_icons.dart';
import 'media_visibility.dart';
import 'skeleton_loader.dart';

class AudioPlayerBar extends StatefulWidget {
  final String? url;
  final String? filePath;
  final Uint8List? bytes;
  final String label;
  final bool autoPlay;
  final bool compact;
  final Dio? dio;
  final ValueNotifier<bool>? pauseSignal;
  final ValueNotifier<int>? playSignal;

  const AudioPlayerBar({
    super.key,
    this.url,
    this.filePath,
    this.bytes,
    this.label = '',
    this.autoPlay = false,
    this.compact = false,
    this.dio,
    this.pauseSignal,
    this.playSignal,
  });

  @override
  State<AudioPlayerBar> createState() => _AudioPlayerBarState();
}

class _AudioPlayerBarState extends State<AudioPlayerBar> with WidgetsBindingObserver {
  final AudioPlayer _player = AudioPlayer();
  late final String _focusId = 'apb_${identityHashCode(this)}';
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlaybackEvent>? _eventSub;
  int _loadGen = 0;
  bool _ready = false;
  bool _dragging = false;
  double _dragValue = 0;
  double _speed = 1.0;
  bool _loop = false;
  bool _resignedOnPlaybackError = false;
  String? _error;
  String? _lastTempPlayPath;
  String? _lastBlobUrl;
  Duration _lastKnownPosition = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.pauseSignal?.addListener(_onPauseSignal);
    widget.playSignal?.addListener(_onPlaySignal);
    _stateSub = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      if (state.playing) {
        _claimFocus();
        _posSub ??= _player.positionStream.listen((pos) {
          if (pos > Duration.zero) _lastKnownPosition = pos;
          if (!mounted || !_player.playing) return;
          AudioFocusCoordinator.instance.updatePlayback(
            _focusId,
            isPlaying: true,
            position: pos,
            duration: _player.duration ?? Duration.zero,
          );
        });
      } else {
        unawaited(_posSub?.cancel());
        _posSub = null;
        AudioFocusCoordinator.instance.updatePlayback(
          _focusId,
          isPlaying: false,
          position: _player.position,
          duration: _player.duration ?? Duration.zero,
        );
      }
    });
    _eventSub = _player.playbackEventStream.listen(
      (_) {},
      onError: (Object _, StackTrace __) {
        if (!mounted || _resignedOnPlaybackError) return;
        final raw = widget.url ?? '';
        if (raw.contains('/api/')) {
          _resignedOnPlaybackError = true;
          unawaited(_load(forceResign: true));
        }
      },
    );
    _load();
  }

  void _claimFocus() {
    AudioFocusCoordinator.instance.claimFocus(
      AudioFocusSession(
        id: _focusId,
        title: widget.label,
        isPlaying: true,
        position: _player.position,
        duration: _player.duration ?? Duration.zero,
        onPause: () {
          try {
            _player.pause();
          } catch (_) {}
        },
        onResume: () {
          try {
            _player.play();
          } catch (_) {}
        },
        onStop: () {
          try {
            _player.stop();
          } catch (_) {}
        },
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaVisibility.of(context) && _player.playing) {
      unawaited(_player.pause());
    }
  }

  void _onPauseSignal() {
    if (widget.pauseSignal?.value == true) {
      try {
        _player.pause();
      } catch (_) {}
    }
  }

  void _onPlaySignal() {
    if (_ready && mounted) {
      unawaited(_replayFromStart());
    }
  }

  Future<void> _replayFromStart() async {
    try {
      _lastKnownPosition = Duration.zero;
      _claimFocus();
      await _player.seek(Duration.zero);
      await _player.play();
    } catch (_) {}
  }

  Future<void> _seekBy(int deltaSeconds) async {
    try {
      final total = _player.duration ?? Duration.zero;
      final targetMs = (_player.position.inMilliseconds + deltaSeconds * 1000)
          .clamp(0, total.inMilliseconds > 0 ? total.inMilliseconds : 1 << 30);
      final target = Duration(milliseconds: targetMs);
      _lastKnownPosition = target;
      await _player.seek(target);
    } catch (_) {}
  }

  Future<void> _cycleSpeed() async {
    const speeds = [0.75, 1.0, 1.25, 1.5];
    final idx = speeds.indexWhere((s) => (s - _speed).abs() < 0.01);
    final next = speeds[(idx + 1) % speeds.length];
    setState(() => _speed = next);
    try {
      await _player.setSpeed(next);
    } catch (_) {}
  }

  Future<void> _toggleLoop() async {
    final next = !_loop;
    setState(() => _loop = next);
    try {
      await _player.setLoopMode(next ? LoopMode.one : LoopMode.off);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      try {
        _player.pause();
      } catch (_) {}
    }
  }

  static String _canonicalUrl(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final parsed = Uri.tryParse(raw);
    if (parsed == null) return raw;
    if (!parsed.queryParameters.containsKey('e') && !parsed.queryParameters.containsKey('s')) {
      return raw;
    }
    final kept = Map<String, String>.from(parsed.queryParameters)
      ..remove('e')
      ..remove('s');
    if (kept.isEmpty) {
      return parsed.replace(query: '').toString().replaceFirst(RegExp(r'\?$'), '');
    }
    return parsed.replace(queryParameters: kept).toString();
  }

  @override
  void didUpdateWidget(covariant AudioPlayerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pauseSignal != widget.pauseSignal) {
      oldWidget.pauseSignal?.removeListener(_onPauseSignal);
      widget.pauseSignal?.addListener(_onPauseSignal);
    }
    if (oldWidget.playSignal != widget.playSignal) {
      oldWidget.playSignal?.removeListener(_onPlaySignal);
      widget.playSignal?.addListener(_onPlaySignal);
    }
    final sourceChanged = oldWidget.filePath != widget.filePath ||
        oldWidget.bytes != widget.bytes ||
        (oldWidget.url != widget.url &&
            (_canonicalUrl(oldWidget.url) != _canonicalUrl(widget.url) || !_ready || _error != null));
    if (sourceChanged) {
      _resignedOnPlaybackError = false;
      _lastKnownPosition = Duration.zero;
      unawaited(_cleanupTempPlayFile());
      _revokeBlob();
      _load();
    }
  }

  String _normalizeUrl(String rawUrl) {
    if (!kIsWeb) return rawUrl;
    final parsed = Uri.tryParse(rawUrl);
    if (parsed == null) return rawUrl;
    if (parsed.scheme == 'blob' || parsed.scheme == 'data') {
      return rawUrl;
    }
    if (!parsed.hasScheme) {
      return Uri.base.resolve(rawUrl).toString();
    }
    if ((parsed.host == '127.0.0.1' || parsed.host == 'localhost') &&
        (Uri.base.host == '127.0.0.1' || Uri.base.host == 'localhost')) {
      return parsed.replace(host: Uri.base.host, port: Uri.base.port).toString();
    }
    return rawUrl;
  }

  Future<String?> _signedUrl(String rawUrl, {bool forceResign = false}) async {
    final dio = widget.dio;
    if (dio == null || rawUrl.startsWith('blob:') || rawUrl.startsWith('data:')) {
      return null;
    }
    final parsedRaw = Uri.tryParse(rawUrl);
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final exp = int.tryParse(parsedRaw?.queryParameters['e'] ?? '');
    final alreadySigned = parsedRaw != null &&
        parsedRaw.queryParameters.containsKey('e') &&
        parsedRaw.queryParameters.containsKey('s') &&
        exp != null &&
        exp > nowSec + 60;
    if (alreadySigned && !forceResign) {
      return null;
    }
    final idx = rawUrl.indexOf('/api/');
    if (idx < 0) {
      return null;
    }
    final pathAndQuery = rawUrl.substring(idx);
    final qIdx = pathAndQuery.indexOf('?');
    final path = qIdx >= 0 ? pathAndQuery.substring(0, qIdx) : pathAndQuery;
    var query = qIdx >= 0 ? pathAndQuery.substring(qIdx + 1) : '';
    if (query.isNotEmpty) {
      final kept = <String>[];
      for (final part in query.split('&')) {
        final key = part.split('=').first;
        if (key == 'e' || key == 's' || key.isEmpty) continue;
        kept.add(part);
      }
      query = kept.join('&');
    }
    try {
      final res = await dio.get('/api/music/play-url', queryParameters: {'path': path});
      final data = res.data;
      if (data is Map && data['url'] is String && (data['url'] as String).isNotEmpty) {
        final signed = data['url'] as String;
        var finalUrl = signed.startsWith('http') ? signed : '${dio.options.baseUrl}$signed';
        if (query.isNotEmpty) {
          finalUrl = finalUrl.contains('?') ? '$finalUrl&$query' : '$finalUrl?$query';
        }
        return finalUrl;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _load({bool forceResign = false}) async {
    final gen = ++_loadGen;
    final currentPos = _player.position;
    final resumePosition = forceResign
        ? (currentPos > Duration.zero ? currentPos : _lastKnownPosition)
        : Duration.zero;
    final resumePlaying = forceResign && _player.playing;
    try {
      if (mounted) {
        setState(() {
          _ready = false;
          _dragging = false;
          _dragValue = 0;
          _error = null;
        });
      }
      await _player.stop();
      if (gen != _loadGen || !mounted) return;
      if (widget.url != null && widget.url!.isNotEmpty) {
        var finalUrl = _normalizeUrl(widget.url!);
        final signed = await _signedUrl(finalUrl, forceResign: forceResign);
        if (gen != _loadGen || !mounted) return;
        if (signed != null) {
          finalUrl = _normalizeUrl(signed);
        }
        try {
          await _player.setUrl(finalUrl);
        } catch (_) {
          if (forceResign || widget.dio == null || !finalUrl.contains('/api/')) {
            rethrow;
          }
          final retrySigned = await _signedUrl(finalUrl, forceResign: true);
          if (gen != _loadGen || !mounted) return;
          if (retrySigned == null) rethrow;
          await _player.setUrl(_normalizeUrl(retrySigned));
        }
      } else if (widget.filePath != null && widget.filePath!.isNotEmpty) {
        await _player.setFilePath(widget.filePath!);
      } else if (widget.bytes != null) {
        final src = await _bytesSource(widget.bytes!);
        if (gen != _loadGen || !mounted) {
          await _cleanupTempPlayFile();
          _revokeBlob();
          return;
        }
        await _player.setAudioSource(src);
      } else {
        throw StateError('no audio source');
      }
      if (gen != _loadGen || !mounted) return;
      if ((_speed - 1.0).abs() > 0.01) {
        try {
          await _player.setSpeed(_speed);
        } catch (_) {}
      }
      if (_loop) {
        try {
          await _player.setLoopMode(LoopMode.one);
        } catch (_) {}
      }
      if (resumePosition > Duration.zero) {
        try {
          await _player.seek(resumePosition);
        } catch (_) {}
      }
      if (gen != _loadGen || !mounted) return;
      setState(() => _ready = true);
      final allowResume = resumePlaying && MediaVisibility.of(context);
      final allowAutoPlay = widget.autoPlay && MediaVisibility.of(context);
      if (allowResume || allowAutoPlay) {
        _claimFocus();
        await _player.play();
      }
    } catch (_) {
      if (gen != _loadGen || !mounted) return;
      if (mounted) {
        setState(() => _error = context.read<LocaleProvider>().strings.audioLoadFail);
      }
    }
  }

  ({String mime, String ext}) _detectBytesFormat(Uint8List b) {
    if (b.length >= 4 && b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46) {
      return (mime: 'audio/wav', ext: '.wav');
    }
    if ((b.length >= 3 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) ||
        (b.length >= 2 && b[0] == 0xFF && (b[1] & 0xE0) == 0xE0)) {
      return (mime: 'audio/mpeg', ext: '.mp3');
    }
    if (b.length >= 4 && b[0] == 0x66 && b[1] == 0x4C && b[2] == 0x61 && b[3] == 0x43) {
      return (mime: 'audio/flac', ext: '.flac');
    }
    if (b.length >= 4 && b[0] == 0x4F && b[1] == 0x67 && b[2] == 0x67 && b[3] == 0x53) {
      return (mime: 'audio/ogg', ext: '.ogg');
    }
    if (b.length >= 8 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70) {
      return (mime: 'audio/mp4', ext: '.m4a');
    }
    if (b.length >= 4 && b[0] == 0x1A && b[1] == 0x45 && b[2] == 0xDF && b[3] == 0xA3) {
      return (mime: 'audio/webm', ext: '.webm');
    }
    return (mime: 'audio/wav', ext: '.wav');
  }

  void _revokeBlob() {
    final prev = _lastBlobUrl;
    _lastBlobUrl = null;
    if (prev != null) {
      revokeAudioBlobUrl(prev);
    }
  }

  Future<AudioSource> _bytesSource(Uint8List bytes) async {
    final fmt = _detectBytesFormat(bytes);
    if (kIsWeb) {
      _revokeBlob();
      final blob = createAudioBlobUrl(bytes, fmt.mime);
      if (blob != null) {
        _lastBlobUrl = blob;
        return AudioSource.uri(Uri.parse(blob));
      }
      return AudioSource.uri(Uri.dataFromBytes(bytes, mimeType: fmt.mime));
    }
    final file = File('${Directory.systemTemp.path}/hue_play_${identityHashCode(this)}_${DateTime.now().millisecondsSinceEpoch}${fmt.ext}');
    await file.writeAsBytes(bytes);
    final previous = _lastTempPlayPath;
    _lastTempPlayPath = file.path;
    if (previous != null && previous != file.path) {
      try {
        final prevFile = File(previous);
        if (await prevFile.exists()) {
          await prevFile.delete();
        }
      } catch (_) {}
    }
    return AudioSource.uri(Uri.file(file.path));
  }

  Future<void> _cleanupTempPlayFile() async {
    final path = _lastTempPlayPath;
    _lastTempPlayPath = null;
    if (path == null) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    unawaited(_stateSub?.cancel());
    unawaited(_posSub?.cancel());
    _posSub = null;
    unawaited(_eventSub?.cancel());
    AudioFocusCoordinator.instance.release(_focusId);
    widget.pauseSignal?.removeListener(_onPauseSignal);
    widget.playSignal?.removeListener(_onPlaySignal);
    WidgetsBinding.instance.removeObserver(this);
    _revokeBlob();
    final stale = _lastTempPlayPath;
    if (stale != null) {
      () async {
        try {
          final f = File(stale);
          if (await f.exists()) {
            await f.delete();
          }
        } catch (_) {}
      }();
    }
    _player.dispose();
    super.dispose();
  }

  String _fmt(Duration? d) {
    if (d == null) {
      return '--:--';
    }
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (h > 0) {
      return '$h:$m:$s';
    }
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: ErrorPanel(
          message: _error!,
          onRetry: () {
            _resignedOnPlaybackError = false;
            _load(forceResign: true);
          },
        ),
      );
    }
    if (!_ready) {
      return const SizedBox(
        height: 56,
        child: Center(child: SkeletonLoader(height: 44, width: 260, radius: 10)),
      );
    }
    final playButton = StreamBuilder<PlayerState>(
      stream: _player.playerStateStream,
      builder: (context, snap) {
        final state = snap.data?.processingState ?? ProcessingState.idle;
        final playing = snap.data?.playing ?? false;
        final buffering = state == ProcessingState.loading || state == ProcessingState.buffering;
        return IconButton(
          iconSize: 48,
          tooltip: playing ? strings.audioPause : strings.playBtn,
          icon: buffering
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : HueIcon(playing ? HueIcons.pauseCircle : HueIcons.playCircle, decorative: true),
          onPressed: () {
            if (playing) {
              _player.pause();
            } else if (state == ProcessingState.completed) {
              unawaited(_replayFromStart());
            } else {
              _claimFocus();
              _player.play();
            }
          },
        );
      },
    );
    final sliderRow = StreamBuilder<Duration>(
      stream: _player.positionStream,
      builder: (context, snap) {
        final pos = snap.data ?? Duration.zero;
        final total = _player.duration ?? Duration.zero;
        final maxMs = total.inMilliseconds.toDouble();
        final cap = maxMs > 0 ? maxMs : 1.0;
        final cur = _dragging
            ? _dragValue.clamp(0.0, cap).toDouble()
            : pos.inMilliseconds.toDouble().clamp(0.0, cap).toDouble();
        final shownPos = _dragging ? Duration(milliseconds: _dragValue.toInt()) : pos;
        return Row(
          children: [
            Text(_fmt(shownPos)),
            Expanded(
              child: Slider(
                value: cur,
                max: cap,
                onChangeStart: (v) {
                  setState(() {
                    _dragging = true;
                    _dragValue = v;
                  });
                },
                onChanged: (v) {
                  setState(() => _dragValue = v);
                },
                onChangeEnd: (v) {
                  final target = Duration(milliseconds: v.toInt());
                  _lastKnownPosition = target;
                  _player.seek(target);
                  setState(() => _dragging = false);
                },
              ),
            ),
            Text(_fmt(total)),
          ],
        );
      },
    );
    if (widget.compact) {
      return Row(
        children: [
          playButton,
          Expanded(child: sliderRow),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text(widget.label, style: Theme.of(context).textTheme.bodySmall),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          children: [
            IconButton(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: strings.playerBack10,
              icon: const HueIcon(HueIcons.replay10, decorative: true),
              onPressed: () => unawaited(_seekBy(-10)),
            ),
            playButton,
            IconButton(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: strings.playerFwd10,
              icon: const HueIcon(HueIcons.forward10, decorative: true),
              onPressed: () => unawaited(_seekBy(10)),
            ),
            TextButton(
              onPressed: () => unawaited(_cycleSpeed()),
              child: Text('${_speed.toStringAsFixed(_speed == _speed.roundToDouble() ? 1 : 2)}x'),
            ),
            IconButton(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: _loop ? strings.playerLoopOn : strings.playerLoopOff,
              icon: HueIcon(
                HueIcons.repeat,
                color: _loop ? Theme.of(context).colorScheme.primary : null,
                decorative: true,
              ),
              onPressed: () => unawaited(_toggleLoop()),
            ),
          ],
        ),
        sliderRow,
      ],
    );
  }
}
