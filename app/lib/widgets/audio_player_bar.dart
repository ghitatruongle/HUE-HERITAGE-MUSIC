import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'media_visibility.dart';

import '../core/theme/app_theme.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import 'skeleton_loader.dart';

import '../services/locale_provider.dart';
import 'error_panel.dart';
import 'hue_icons.dart';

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
  int _loadGen = 0;
  bool _ready = false;
  bool _dragging = false;
  double _dragValue = 0;
  String? _error;
  String? _lastTempPlayPath;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.pauseSignal?.addListener(_onPauseSignal);
    widget.playSignal?.addListener(_onPlaySignal);
    _load();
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
      await _player.seek(Duration.zero);
      await _player.play();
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
    if (oldWidget.url != widget.url ||
        oldWidget.filePath != widget.filePath ||
        oldWidget.bytes != widget.bytes) {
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
    final alreadySigned = parsedRaw != null &&
        parsedRaw.queryParameters.containsKey('e') &&
        parsedRaw.queryParameters.containsKey('s');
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
    if (forceResign && query.isNotEmpty) {
      final kept = <String>[];
      for (final part in query.split('&')) {
        final key = part.split('=').first;
        if (key == 'e' || key == 's') continue;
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
        await _player.setUrl(finalUrl);
      } else if (widget.filePath != null && widget.filePath!.isNotEmpty) {
        await _player.setFilePath(widget.filePath!);
      } else if (widget.bytes != null) {
        final src = await _bytesSource(widget.bytes!);
        if (gen != _loadGen || !mounted) {
          await _cleanupTempPlayFile();
          return;
        }
        await _player.setAudioSource(src);
      } else {
        throw StateError('no audio source');
      }
      if (gen != _loadGen || !mounted) return;
      setState(() => _ready = true);
      if (widget.autoPlay && MediaVisibility.of(context)) {
        await _player.play();
      }
    } catch (e) {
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

  Future<AudioSource> _bytesSource(Uint8List bytes) async {
    final fmt = _detectBytesFormat(bytes);
    if (kIsWeb) {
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
    widget.pauseSignal?.removeListener(_onPauseSignal);
    widget.playSignal?.removeListener(_onPlaySignal);
    WidgetsBinding.instance.removeObserver(this);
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
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: ErrorPanel(
          message: _error!,
          onRetry: () => _load(forceResign: true),
        ),
      );
    }
    if (!_ready) {
      return const SizedBox(
        height: 56,
        child: Center(child: SkeletonLoader(height: 44, width: 260, radius: 10)),
      );
    }
    final strings = context.read<LocaleProvider>().strings;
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
        return Row(
          children: [
            Text(_fmt(pos)),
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
                  _player.seek(Duration(milliseconds: v.toInt()));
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
        playButton,
        sliderRow,
      ],
    );
  }
}
