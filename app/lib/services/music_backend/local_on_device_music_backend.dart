import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:path_provider/path_provider.dart';

import '../../models/heritage_item.dart';
import '../../models/music_task.dart';
import '../learning/offline_lesson_store.dart';
import '../local_ai/hardware_probe_models.dart';
import '../local_ai/local_ai_controller.dart';
import '../local_ai/local_ai_native_channel.dart';
import '../local_ai/local_creations_store.dart';
import '../local_ai/local_heritage_presets.dart';
import 'music_generation_backend.dart';

class _PendingCreationMeta {
  final String title;
  final String tuneTitle;
  final String kind;
  final String lyrics;
  final String vocal;
  final String tempo;
  final int durationSec;
  final String modelId;
  final String quant;
  final int seed;

  const _PendingCreationMeta({
    required this.title,
    required this.tuneTitle,
    required this.kind,
    required this.lyrics,
    required this.vocal,
    required this.tempo,
    required this.durationSec,
    this.modelId = '',
    this.quant = '',
    this.seed = 0,
  });
}

class LocalOnDeviceMusicBackend implements MusicGenerationBackend {
  final LocalAiController _controller;
  OfflineLessonStore sourceStore = OfflineLessonStore();
  HeritageItem? Function(String heritageId)? _tuneResolver;
  String? Function()? _srcAudioResolver;
  Future<Uint8List?> Function(String heritageId)? _remoteSourceFetcher;
  final LocalAiNativeChannel _channel;
  final Future<Directory> Function()? _outputDirProvider;
  final LocalCreationsStore? _creationsStore;
  final Duration _cancelTimeout;

  static String _detectAudioExtension(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46) {
      return '.wav';
    }
    if ((bytes.length >= 3 && bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) ||
        (bytes.length >= 2 && bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0)) {
      return '.mp3';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x66 &&
        bytes[1] == 0x4C &&
        bytes[2] == 0x61 &&
        bytes[3] == 0x43) {
      return '.flac';
    }
    if (bytes.length >= 8 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      return '.m4a';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x4F &&
        bytes[1] == 0x67 &&
        bytes[2] == 0x67 &&
        bytes[3] == 0x53) {
      return '.ogg';
    }
    return '.wav';
  }

  static int _seq = 0;
  final Map<String, MusicTask> _tasks = {};
  final Map<String, _PendingCreationMeta> _pendingMeta = {};
  final Map<String, String> _tempSrcFiles = {};
  final Map<String, Completer<MusicTask>> _terminalCompleters = {};

  void _cleanupTempSrc(String id) {
    final p = _tempSrcFiles.remove(id);
    if (p == null || p.isEmpty) return;
    try {
      final f = File(p);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
  final Set<String> _cancellingIds = {};
  final Set<String> _idleHeldTasks = {};
  final StreamController<MusicTask> _bus = StreamController<MusicTask>.broadcast();
  StreamSubscription<Map<String, dynamic>>? _nativeSub;
  String? _activeTaskId;
  bool _startingTask = false;

  Future<void> _acquireIdle(String id) async {
    if (_idleHeldTasks.add(id)) {
      await _channel.setIdleTimerDisabled(true);
    }
  }

  Future<void> _releaseIdle(String id) async {
    if (_idleHeldTasks.remove(id)) {
      await _channel.setIdleTimerDisabled(false);
    }
  }

  bool get hasActiveTask => _activeTaskId != null;
  String? get activeTaskId => _activeTaskId;
  MusicTask? get activeTask => _activeTaskId != null ? _tasks[_activeTaskId] : null;
  bool isCancelling(String id) => _cancellingIds.contains(id);

  void bindResolvers({
    HeritageItem? Function(String heritageId)? tuneResolver,
    String? Function()? srcAudioResolver,
    Future<Uint8List?> Function(String heritageId)? remoteSourceFetcher,
  }) {
    if (tuneResolver != null) _tuneResolver = tuneResolver;
    if (srcAudioResolver != null) _srcAudioResolver = srcAudioResolver;
    if (remoteSourceFetcher != null) _remoteSourceFetcher = remoteSourceFetcher;
  }

  LocalOnDeviceMusicBackend(
    this._controller, {
    HeritageItem? Function(String heritageId)? tuneResolver,
    String? Function()? srcAudioResolver,
    Future<Uint8List?> Function(String heritageId)? remoteSourceFetcher,
    LocalAiNativeChannel? channel,
    Future<Directory> Function()? outputDirProvider,
    LocalCreationsStore? creationsStore,
    Duration cancelTimeout = const Duration(seconds: 60),
  })  : _tuneResolver = tuneResolver,
        _srcAudioResolver = srcAudioResolver,
        _remoteSourceFetcher = remoteSourceFetcher,
        _channel = channel ?? LocalAiNativeChannel.instance,
        _outputDirProvider = outputDirProvider,
        _creationsStore = creationsStore,
        _cancelTimeout = cancelTimeout;

  @override
  MusicBackendCapabilities capabilities() {
    return MusicBackendCapabilities(
      kind: MusicBackendKind.localOnDevice,
      available: !kIsWeb && _controller.isLocalModeReady,
      supportsCover: true,
      supportsLocalFiles: true,
      label: 'local-on-device',
    );
  }

  @override
  Future<List<LoraAdapter>> listAdapters() async {
    final out = <LoraAdapter>[];
    for (final b in _controller.manifest.bundles) {
      final ready = _controller.bundleStatuses[b.id]?.state.name == 'installed';
      if (ready) {
        out.add(LoraAdapter(name: b.quant, ready: true));
      }
    }
    return out;
  }

  Future<Directory> _resolveOutputDir() async {
    if (_outputDirProvider != null) {
      final dir = await _outputDirProvider();
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return dir;
    }
    final support = await getApplicationSupportDirectory();
    final name = _creationsStore?.directoryName ?? 'local_ai_outputs';
    final dir = Directory('${support.path}/$name');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  Future<MusicTask> _startLocalTask({
    required String kind,
    required String heritageId,
    required String vocal,
    required String tempo,
    required String mood,
    String style = '',
    required String newLyrics,
    required int duration,
    required int seed,
    String styleMode = 'hue',
    String vocalLanguage = 'vi',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
    String srcAudioOverride = '',
    Uint8List? srcBytes,
    String srcFileName = '',
    bool requireCoverSource = false,
  }) async {
    if (kIsWeb) {
      throw StateError('local_unsupported_web');
    }
    if (!_controller.nativeEngineAvailable) {
      throw StateError('local_engine_unavailable');
    }
    if (_activeTaskId != null || _startingTask) {
      throw StateError('local_busy');
    }
    _startingTask = true;
    final owner = _creationsStore?.directoryName;
    try {
    final paths = await _controller.resolveActiveBundlePaths();
    if (paths == null) {
      throw StateError('local_model_not_installed');
    }
    final liveFreeGb = await _controller.measureFreeDiskGb();
    if (liveFreeGb != null && liveFreeGb > 0 && liveFreeGb < 0.125) {
      throw StateError('insufficient_disk_space');
    }

    final id = 'local_${DateTime.now().millisecondsSinceEpoch}_${++_seq}';
    final tune = _tuneResolver?.call(heritageId) ??
        LocalHeritagePresets.defaultTunes.where((t) => t.id == heritageId).firstOrNull;
    var srcPath = srcAudioOverride.trim();
    if (srcPath.isEmpty && srcBytes != null && srcBytes.isNotEmpty) {
      final extMatch = RegExp(r'\.[A-Za-z0-9]+$').firstMatch(srcFileName.toLowerCase());
      final ext = extMatch?.group(0) ?? '.wav';
      final tmp = File('${Directory.systemTemp.path}/ghm_cov_in_$id$ext');
      await tmp.writeAsBytes(srcBytes, flush: true);
      srcPath = tmp.path;
      _tempSrcFiles[id] = srcPath;
    }
    if (srcPath.isEmpty) {
      srcPath = (_srcAudioResolver?.call() ?? '').trim();
    }
    if (srcPath.isEmpty && tune != null && tune.localAudioPath.trim().isNotEmpty) {
      srcPath = tune.localAudioPath.trim();
    }
    if (srcPath.isEmpty && heritageId.trim().isNotEmpty) {
      final trimmedId = heritageId.trim();
      final store = sourceStore;
      var cachedAudio = await store.loadFullAudio(trimmedId);
      if ((cachedAudio == null || cachedAudio.isEmpty) && _remoteSourceFetcher != null) {
        try {
          final fetched = await _remoteSourceFetcher!(trimmedId);
          if (fetched != null && fetched.isNotEmpty) {
            await store.saveFullAudio(trimmedId, fetched);
            cachedAudio = fetched;
          }
        } catch (_) {}
      }
      if (cachedAudio != null && cachedAudio.isNotEmpty) {
        final ext = _detectAudioExtension(cachedAudio);
        final tmp = File('${Directory.systemTemp.path}/ghm_cov_cache_$id$ext');
        await tmp.writeAsBytes(cachedAudio, flush: true);
        srcPath = tmp.path;
        _tempSrcFiles[id] = srcPath;
      }
    }
    if (srcPath.isNotEmpty && !File(srcPath).existsSync()) {
      _cleanupTempSrc(id);
      throw StateError('cover_file_unreadable');
    }
    if (requireCoverSource && srcPath.isEmpty) {
      _cleanupTempSrc(id);
      throw StateError('cover_source_missing');
    }
    final effectiveKind = (kind == 'cover' || srcPath.isNotEmpty) ? 'cover' : kind;

    final probe = _controller.probeResult;
    final isCpuSlow = probe?.tier == LocalAiTier.cpuSlow;
    final fastMode = _controller.fastMode || isCpuSlow;
    final os = probe?.osName.toLowerCase() ?? '';
    final activeQuant = _controller.selectedBundle?.quant ?? 'Q4_K_M';
    final isCompactQuant = activeQuant == 'Q3_K_M' || activeQuant == 'Q4_K_M';
    final availMb = probe?.availableMemoryMb ?? 0.0;
    final isMobile = os == 'ios' || os == 'android';
    final hasRamHeadroom = isMobile ? availMb >= 2400.0 : (availMb <= 0.0 || availMb >= 2400.0);
    final hasHighRamHeadroom = isMobile ? availMb >= 3800.0 : (availMb <= 0.0 || availMb >= 3800.0);
    final vramGb = probe?.vramGb ?? 0.0;
    final desktopGpuCanSkip = probe != null &&
        (os == 'windows' || os == 'linux') &&
        probe.vulkanAvailable &&
        (!probe.isIntegratedGpu
            ? vramGb >= (isCompactQuant ? 4.0 : 5.5)
            : (probe.ramGb >= 15.5 && isCompactQuant));
    final canSkipStream = probe != null &&
        probe.tier != LocalAiTier.unsupported &&
        ((os == 'macos' && (probe.ramGb >= 15.5 || (probe.ramGb >= 7.5 && isCompactQuant))) ||
            desktopGpuCanSkip ||
            (os == 'ios' && probe.ramGb >= 7.5 && isCompactQuant && hasRamHeadroom) ||
            (os == 'android' &&
                ((probe.ramGb >= 11.0 && hasHighRamHeadroom) ||
                    (probe.ramGb >= 7.5 && isCompactQuant && hasRamHeadroom))));
    final streamGroupSize = canSkipStream
        ? 1
        : (probe == null || probe.ramGb < 5.0 ? 1 : (probe.ramGb < 7.5 ? 2 : 4));
    final keepWarm = canSkipStream &&
        ((os == 'macos' && probe.ramGb >= 15.5) ||
            ((os == 'windows' || os == 'linux') &&
                !probe.isIntegratedGpu &&
                vramGb >= 11.5 &&
                probe.ramGb >= 15.5));
    final isHighEndDesktop = canSkipStream &&
        (os == 'macos' ||
            ((os == 'windows' || os == 'linux') &&
                !probe.isIntegratedGpu &&
                vramGb >= 7.5));
    final vaeChunk = isCpuSlow
        ? 128
        : (isHighEndDesktop
            ? (effectiveKind == 'cover' ? 512 : 768)
            : (canSkipStream ? 384 : 256));
    final vaeOverlap = (fastMode || isCpuSlow) ? 32 : 64;
    final inferenceSteps = isCpuSlow ? 16 : (fastMode ? 20 : 32);
    final cfgEndRatio = (fastMode || isCpuSlow) ? 0.75 : 1.0;
    final payload = LocalHeritagePresets.buildLocalPrompt(
      tune: tune,
      kind: effectiveKind,
      vocal: vocal,
      tempo: tempo,
      mood: mood,
      style: style,
      customLyrics: newLyrics,
      srcAudioPath: srcPath,
      durationSeconds: duration,
      inferenceSteps: inferenceSteps,
      vaeChunk: vaeChunk,
      vaeOverlap: vaeOverlap,
      streamLayers: !canSkipStream,
      streamGroupSize: streamGroupSize,
      cfgEndRatio: cfgEndRatio,
      keepWarm: keepWarm,
      styleMode: styleMode,
      vocalLanguage: vocalLanguage,
      bpm: bpm,
      keyscale: keyscale,
      timesignature: timesignature,
    );

    final activeBundle = _controller.selectedBundle;
    final tuneTitle = tune?.title.trim().isNotEmpty == true
        ? tune!.title.trim()
        : (srcFileName.trim().isNotEmpty ? srcFileName.trim() : heritageId);
    final entryTitle = effectiveKind == 'cover'
        ? 'Cover: $tuneTitle'
        : (effectiveKind == 'sing_new_lyrics' ? '$tuneTitle (Lời mới)' : tuneTitle);
    _pendingMeta[id] = _PendingCreationMeta(
      title: entryTitle,
      tuneTitle: tuneTitle,
      kind: effectiveKind,
      lyrics: payload.lyrics,
      vocal: vocal,
      tempo: tempo,
      durationSec: payload.durationSec.round(),
      modelId: activeBundle?.modelId ?? _controller.manifest.modelId,
      quant: activeBundle?.quant ?? '',
      seed: seed > 0 ? seed : 0,
    );
    final outDir = await _resolveOutputDir();
    if (_creationsStore?.directoryName != owner) throw StateError('session_changed');
    final outWavPath = '${outDir.path}/$id.wav';

    _ensureNativeListener();
    final initial = MusicTask(
      id: id,
      kind: effectiveKind,
      status: 'running',
      reason: 'loading_models',
      info: payload.taskType,
      progress: 0.02,
    );
    _tasks[id] = initial;
    _activeTaskId = id;
    _bus.add(initial);

    await _acquireIdle(id);
    try {
      await _channel.startGeneration({
        'taskId': id,
        'ditPath': paths.ditPath,
        'textEncoderPath': paths.textEncoderPath,
        'vaePath': paths.vaePath,
        'srcAudioPath': srcPath,
        'outWavPath': outWavPath,
        'caption': payload.caption,
        'lyrics': payload.lyrics,
        'vocalLanguage': payload.vocalLanguage,
        'taskType': payload.taskType,
        'solver': payload.solver,
        'durationSec': payload.durationSec,
        'inferenceSteps': payload.inferenceSteps,
        'guidanceScale': payload.guidanceScale,
        'shift': payload.shift,
        'audioCoverStrength': payload.audioCoverStrength,
        'coverNoiseStrength': payload.coverNoiseStrength,
        'seed': seed > 0 ? seed : -1,
        'vaeChunk': payload.vaeChunk,
        'vaeOverlap': payload.vaeOverlap,
        'streamLayers': payload.streamLayers,
        'streamNocache': false,
        'streamGroupSize': payload.streamGroupSize,
        'cfgEndRatio': payload.cfgEndRatio,
        'keepWarm': payload.keepWarm,
        'bpm': payload.bpm,
        'keyscale': payload.keyscale,
        'timesignature': payload.timesignature,
        'allowCpuFallback': payload.allowCpuFallback,
      });
    } catch (e) {
      if (_activeTaskId == id) {
        _activeTaskId = null;
      }
      await _releaseIdle(id);
      _pendingMeta.remove(id);
      _terminalCompleters.remove(id);
      _cleanupTempSrc(id);
      final failed = MusicTask(
        id: id,
        kind: effectiveKind,
        status: 'failed',
        reason: e is PlatformException ? (e.message ?? e.code) : e.toString(),
      );
      _tasks[id] = failed;
      _bus.add(failed);
      return failed;
    }

    return initial;
    } finally {
      _startingTask = false;
    }
  }

  void _ensureNativeListener() {
    if (_nativeSub != null) return;
    _nativeSub = _channel.events().listen((event) {
      final id = event['taskId']?.toString() ?? _activeTaskId ?? '';
      if (id.isEmpty) return;
      final prev = _tasks[id];
      final kind = prev?.kind ?? 'sing_original';
      final status = event['status']?.toString() ?? 'running';
      final phase = event['phase']?.toString() ?? '';
      final localPath = event['localFilePath']?.toString() ?? '';
      final progress = (event['progress'] as num?)?.toDouble();
      final message = event['message']?.toString() ?? '';
      final reason = message.isNotEmpty
          ? message
          : (event['reason']?.toString() ?? phase);
      final next = MusicTask(
        id: id,
        kind: kind,
        status: status,
        reason: reason,
        localFilePath: localPath,
        info: phase,
        progress: status == 'done' ? 1.0 : (progress ?? prev?.progress),
      );
      _tasks[id] = next;
      _bus.add(next);

      if (status == 'done' && localPath.isNotEmpty) {
        final meta = _pendingMeta.remove(id);
        var sizeBytes = 0;
        try {
          final f = File(localPath);
          if (f.existsSync()) {
            sizeBytes = f.lengthSync();
          }
        } catch (_) {}
        unawaited(
          _creationsStore?.registerCreation(
            LocalCreationEntry(
              id: id,
              title: meta?.title ?? id,
              tuneTitle: meta?.tuneTitle ?? '',
              kind: meta?.kind ?? kind,
              filePath: localPath,
              lyrics: meta?.lyrics ?? '',
              vocal: meta?.vocal ?? '',
              tempo: meta?.tempo ?? '',
              durationSec: meta?.durationSec ?? 0,
              createdAt: DateTime.now(),
              sizeBytes: sizeBytes,
              modelId: meta?.modelId ?? '',
              quant: meta?.quant ?? '',
              seed: meta?.seed ?? 0,
            ),
          ),
        );
      }

      if (status != 'running' && status != 'pending' && status != 'queued') {
        _pendingMeta.remove(id);
        _cancellingIds.remove(id);
        _cleanupTempSrc(id);
        if (_activeTaskId == id) {
          _activeTaskId = null;
        }
        unawaited(_releaseIdle(id));
        final completer = _terminalCompleters.remove(id);
        if (completer != null && !completer.isCompleted) {
          completer.complete(next);
        }
      }
    });
  }

  @override
  Future<MusicTask> singOriginal({
    required String heritageId,
    String vocal = 'Nữ',
    String tempo = 'Vừa',
    String lora = '',
    double strength = 0.8,
    int duration = 60,
    int seed = 0,
    String styleMode = 'hue',
    String vocalLanguage = 'vi',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
  }) {
    return _startLocalTask(
      kind: 'sing_original',
      heritageId: heritageId,
      vocal: vocal,
      tempo: tempo,
      mood: '',
      newLyrics: '',
      duration: duration,
      seed: seed,
      styleMode: styleMode,
      vocalLanguage: vocalLanguage,
      bpm: bpm,
      keyscale: keyscale,
      timesignature: timesignature,
    );
  }

  @override
  Future<MusicTask> singNewLyrics({
    required String heritageId,
    required String newLyrics,
    String vocal = 'Nữ',
    String tempo = 'Vừa',
    String mood = 'Trữ tình',
    String lora = '',
    double strength = 0.8,
    int duration = 60,
    int seed = 0,
    String styleMode = 'hue',
    String vocalLanguage = 'vi',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
  }) {
    return _startLocalTask(
      kind: 'sing_new_lyrics',
      heritageId: heritageId,
      vocal: vocal,
      tempo: tempo,
      mood: mood,
      newLyrics: newLyrics,
      duration: duration,
      seed: seed,
      styleMode: styleMode,
      vocalLanguage: vocalLanguage,
      bpm: bpm,
      keyscale: keyscale,
      timesignature: timesignature,
    );
  }

  @override
  Future<MusicTask> coverHeritage({
    required String heritageId,
    required String style,
    String lyrics = '',
    String vocal = 'Nữ',
    String tempo = 'Vừa',
    String mood = 'Trữ tình',
    String lora = '',
    double strength = 0.8,
    int duration = 60,
    int seed = 0,
    String styleMode = 'hue',
    String vocalLanguage = 'vi',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
  }) {
    return _startLocalTask(
      kind: 'cover',
      heritageId: heritageId,
      vocal: vocal,
      tempo: tempo,
      mood: mood,
      style: style,
      newLyrics: lyrics,
      duration: duration,
      seed: seed,
      styleMode: styleMode,
      vocalLanguage: vocalLanguage,
      bpm: bpm,
      keyscale: keyscale,
      timesignature: timesignature,
      requireCoverSource: true,
    );
  }

  @override
  Future<MusicTask> coverAudio({
    String? filePath,
    Uint8List? bytes,
    String fileName = 'cover_source.wav',
    String heritageId = '',
    required String style,
    String lyrics = '',
    String vocal = 'Nữ',
    String tempo = 'Vừa',
    String mood = 'Trữ tình',
    String lora = '',
    double strength = 0.8,
    int duration = 60,
    int seed = 0,
    String styleMode = 'hue',
    String vocalLanguage = 'vi',
    int? bpm,
    String keyscale = '',
    String timesignature = '',
  }) {
    return _startLocalTask(
      kind: 'cover',
      heritageId: heritageId,
      vocal: vocal,
      tempo: tempo,
      mood: mood,
      style: style,
      newLyrics: lyrics,
      duration: duration,
      seed: seed,
      styleMode: styleMode,
      vocalLanguage: vocalLanguage,
      bpm: bpm,
      keyscale: keyscale,
      timesignature: timesignature,
      srcAudioOverride: filePath ?? '',
      srcBytes: bytes,
      srcFileName: fileName,
      requireCoverSource: true,
    );
  }

  @override
  Future<MusicTask> getTask(String id) async {
    return _tasks[id] ??
        MusicTask(
          id: id,
          kind: 'sing_original',
          status: 'failed',
          reason: 'task_not_found',
        );
  }

  @override
  Future<MusicTask> cancelTask(String id) async {
    final accepted = await _channel.cancelGeneration(id);
    if (_activeTaskId != id || !accepted) {
      _pendingMeta.remove(id);
      _cancellingIds.remove(id);
      _cleanupTempSrc(id);
      if (_activeTaskId == id) {
        _activeTaskId = null;
        unawaited(_releaseIdle(id));
      }
      final prev = _tasks[id];
      final cancelled = MusicTask(
        id: id,
        kind: prev?.kind ?? 'sing_original',
        status: 'cancelled',
        reason: 'cancelled',
      );
      _tasks[id] = cancelled;
      _bus.add(cancelled);
      final completer = _terminalCompleters.remove(id);
      if (completer != null && !completer.isCompleted) {
        completer.complete(cancelled);
      }
      return cancelled;
    }

    _cancellingIds.add(id);
    final prev = _tasks[id];
    final cancellingTask = MusicTask(
      id: id,
      kind: prev?.kind ?? 'sing_original',
      status: 'running',
      reason: 'cancelling',
      info: 'cancelling',
      progress: prev?.progress,
    );
    _tasks[id] = cancellingTask;
    _bus.add(cancellingTask);

    final completer = _terminalCompleters.putIfAbsent(id, () => Completer<MusicTask>());
    return completer.future.timeout(
      _cancelTimeout,
      onTimeout: () {
        _terminalCompleters.remove(id);
        _cancellingIds.remove(id);
        _pendingMeta.remove(id);
        _cleanupTempSrc(id);
        if (_activeTaskId == id) {
          _activeTaskId = null;
          unawaited(_releaseIdle(id));
        }
        unawaited(_channel.releaseCache());
        final timedOut = MusicTask(
          id: id,
          kind: prev?.kind ?? 'sing_original',
          status: 'cancelled',
          reason: 'cancelled',
        );
        _tasks[id] = timedOut;
        _bus.add(timedOut);
        return timedOut;
      },
    );
  }

  @override
  Stream<MusicTask> watchTask(String id) async* {
    final current = _tasks[id];
    if (current != null) {
      yield current;
      if (current.status != 'running' && current.status != 'pending' && current.status != 'queued') {
        return;
      }
    }
    await for (final evt in _bus.stream) {
      if (evt.id != id) continue;
      yield evt;
      if (evt.status != 'running' && evt.status != 'pending' && evt.status != 'queued') {
        return;
      }
    }
  }

  Future<void> dispose() async {
    for (final k in List<String>.from(_tempSrcFiles.keys)) {
      _cleanupTempSrc(k);
    }
    await _nativeSub?.cancel();
    _nativeSub = null;
    await _bus.close();
  }
}
