import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/lesson_api.dart';
import '../../models/lesson.dart';
import 'scale_practice_card.dart';
import '../../services/app_lifecycle_service.dart';
import '../../services/audio_focus_coordinator.dart';
import '../../services/audio_wav_utils.dart';
import '../../services/connectivity_guard.dart';
import '../../services/download_helper.dart';
import '../../services/feature_flags_provider.dart';
import '../../services/file_saver.dart';
import '../../services/learning/local_lesson_engine.dart';
import '../../services/learning/local_scale_engine.dart';
import '../../services/learning/offline_lesson_store.dart';
import '../../services/learning/practice_audio.dart';
import '../../services/learning/progress_sync.dart';
import '../../services/local_pitch.dart';
import '../../services/practice_resume.dart';
import '../../services/teaching_utils.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../services/history_service.dart';
import '../../services/recording_controller.dart';
import '../../services/locale_provider.dart';
import '../../services/server_config.dart';
import '../../services/auth_service.dart';
import '../../widgets/media_visibility.dart';
import '../../widgets/youtube_embed_player.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/audio_blob_stub.dart' if (dart.library.js_interop) '../../widgets/audio_blob_web.dart';
import '../../widgets/common_button.dart';
import '../../widgets/chart_palette.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/overlay_pitch_chart.dart';
import '../../widgets/skeleton_loader.dart';
import '../../widgets/hue_icons.dart';

class LessonPracticeView extends StatelessWidget {
  @visibleForTesting
  final Uint8List? initialTakeBytes;

  const LessonPracticeView({super.key, this.initialTakeBytes});

  @override
  Widget build(BuildContext context) {
    final host = context.select<ServerConfig,String>((c) => c.baseUrl);
    final user = context.select<AuthService?,String?>((a) => a?.isGuest == true ? null : a?.username);
    return _PracticeSession(
      key: ValueKey((host, user)),
      store: OfflineLessonStore.scoped(host, user),
      initialTakeBytes: initialTakeBytes,
    );
  }
}

class _PracticeSession extends StatefulWidget {
  final OfflineLessonStore store;
  final Uint8List? initialTakeBytes;
  const _PracticeSession({super.key, required this.store, this.initialTakeBytes});
  @override
  State<_PracticeSession> createState() => _LessonPracticeViewState();
}

class _TakeRec {
  final Uint8List bytes;
  final int no;
  final double speed;
  final String id = ProgressSync.takeId();
  _TakeRec(this.bytes, this.no, {this.speed = 1.0});
}

class _LessonPracticeViewState extends State<_PracticeSession> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  double _lyricSize = AppFontSize.heading;
  int _phrase = 0;
  bool _activeTab = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = MediaVisibility.of(context);
    if (_activeTab && !active) {
      unawaited(_stopEverything());
    }
    if (!_activeTab && active) {
      unawaited(_refreshAiAvailability());
    }
    _activeTab = active;
  }

  final RecordingController _rec = RecordingController(AudioRecorder());
  final AudioPlayer _samplePlayer = AudioPlayer();
  final AudioPlayer _metronomePlayer = AudioPlayer();
  Future<void> _metroChain = Future.value();
  String? _lastTempBeepPath;
  String? _lastTempSamplePath;
  late AppLifecycleHooks _lifecycleHooks;
  List<Lesson> _lessons = [];
  Lesson? _selected;
  LessonDetail? _detail;
  bool _loadingLessons = false;
  bool _loadingDetail = false;
  String? _error;
  String? _loadError;
  bool _countIn = true;
  bool _offlineMode = false;
  bool _loadedOfflineFallback = false;
  bool _downloadingOffline = false;
  int _offlineDownDone = 0;
  int _offlineDownTotal = 0;
  int _offlineCachedSections = 0;
  bool _needsUpdate = false;
  late final OfflineLessonStore _offlineStore = widget.store;
  late AppStrings strings;

  static const String _classicEngine = 'classic';
  static const String _aiEngine = 'ghm_vocal_v1_preview';

  String _practiceMode = 'standard';
  String _lastClassicMode = 'standard';
  String _scoringEngine = _classicEngine;
  bool _aiAvailable = false;
  int _availabilityRequest = 0;
  int? _selectedAnchorIndex;
  bool _errorCanRetry = false;
  bool _errorOfferClassic = false;
  LessonSection? _errorSection;
  final Map<int, List<FlSpot>> _guideSpotCache = {};
  final Map<int, String> _recordPaths = {};
  int? _practicingSection;
  int? _countInSection;
  int _detailEpoch = 0;
  Future<bool>? _detailCacheWrite;
  int _cacheCheck = 0;
  Timer? _countInBeatTimer;
  Completer<void>? _countInDone;
  final Map<int, PracticeResult> _results = {};
  final Map<int, bool> _looping = {};
  final Map<int, List<_TakeRec>> _takes = {};
  final Map<int, int> _selectedTake = {};
  final Map<int, Map<int, Map<String, PracticeResult>>> _takeResults = {};
  Future<void>? _stopUiLock;

  double _speed = 1.0;
  double _recordSpeed = 1.0;
  int _playGen = 0;
  String? _signedRefUrl;
  final Map<int, String> _signedSampleUrls = {};
  final Map<int, bool> _playingSample = {};

  Timer? _vuTimer;
  Timer? _autoStopTimer;
  Timer? _scaleAutoStop;
  final ValueNotifier<double> _vuLevel = ValueNotifier<double>(-60);
  final ValueNotifier<double> _recElapsed = ValueNotifier<double>(0);
  final ValueNotifier<double> _samplePos = ValueNotifier<double>(0);
  final ValueNotifier<double?> _uploadProgress = ValueNotifier<double?>(null);
  final ValueNotifier<int> _countInLeft = ValueNotifier<int>(0);
  final ValueNotifier<({double hz, String? note, int? centsDelta})?> _livePitch = ValueNotifier(null);
  DateTime? _recStartAt;
  String? _activeRecordPath;
  bool _autoGrade = false;
  bool _heardVoice = false;
  DateTime? _lastVoiceAt;
  int _takeCounter = 0;
  LocalPitchResult? _takePreview;
  int? _takePreviewNo;
  int? _analyzingPreviewSection;
  bool _vuTickBusy = false;

  List<ProgressEntry> _serverProgress = [];
  List<ProgressEntry> _allProgress = [];
  bool _serverProgressAvailable = false;
  DateTime? _serverToday;

  List<ScaleInfo> _scales = [];
  ScaleInfo? _selectedScale;
  String? _scalePath;
  Uint8List? _scaleBytes;
  bool _scaleBusy = false;
  bool _downloadingMidi = false;
  ScalePractice? _scaleResult;
  String? _scaleError;
  bool _scaleCanRetry = false;
  int _scaleTranspose = 0;
  String? _offlineScaleCacheKey;
  Uint8List? _offlineScaleRefBytes;
  StreamSubscription? _sampleSub;
  late final ProgressSync _sync = ProgressSync(_offlineStore);
  StreamSubscription<Duration>? _samplePosSub;
  int? _activePlaySection;

  @override
  void initState() {
    super.initState();
    _loadLessons();
    ConnectivityGuard.instance.reconnected.addListener(_reconnected);
    unawaited(_syncScores());
    PracticeResume.lessonId.addListener(_flushPendingResume);
    _sampleSub = _samplePlayer.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed && mounted) {
        _releaseSampleBlob();
        _activePlaySection = null;
        _samplePos.value = 0;
        setState(() {
          _looping.clear();
          _playingSample.clear();
        });
      }
    });
    _samplePosSub = _samplePlayer.positionStream.listen((pos) {
      if (_activePlaySection != null) {
        _samplePos.value = pos.inMilliseconds / 1000.0;
      }
    });
    _lifecycleHooks = AppLifecycleHooks(
      onPause: () {
        final interrupted = _rec.isSectionRecording || _rec.isScaleRecording;
        unawaited(_stopEverything().then((_) {
          if (interrupted && mounted && _error == null) {
            setState(() => _error = strings.takeInterrupted);
          }
        }));
      },
    );
    AppLifecycleService.instance.register(_lifecycleHooks);
  }

  @override
  void dispose() {
    ConnectivityGuard.instance.reconnected.removeListener(_reconnected);
    PracticeResume.lessonId.removeListener(_flushPendingResume);
    AppLifecycleService.instance.unregister(_lifecycleHooks);
    _vuTimer?.cancel();
    _autoStopTimer?.cancel();
    _scaleAutoStop?.cancel();
    _countInBeatTimer?.cancel();
    _countInBeatTimer = null;
    if (_countInDone != null && !_countInDone!.isCompleted) {
      _countInDone!.complete();
    }
    _countInDone = null;
    _sampleSub?.cancel();
    _samplePosSub?.cancel();
    _vuLevel.dispose();
    _recElapsed.dispose();
    _samplePos.dispose();
    _uploadProgress.dispose();
    _countInLeft.dispose();
    _livePitch.dispose();
    _rec.dispose();
    if (!kIsWeb) {
      for (final p in _recordPaths.values) {
        unawaited(Future(() async {
          try {
            await File(p).delete();
          } catch (_) {}
        }));
      }
    }
    final staleBeep = _lastTempBeepPath;
    final staleSample = _lastTempSamplePath;
    final metroDrain = _metroChain.catchError((_) {});
    _metroChain = Future.value();
    metroDrain.whenComplete(() {
      try {
        _metronomePlayer.dispose();
      } catch (_) {}
      for (final stale in [staleBeep, staleSample]) {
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
      }
    });
    _samplePlayer.dispose();
    _releaseSampleBlob();
    super.dispose();
  }

  String? _sampleBlob;

  void _releaseSampleBlob() {
    revokeAudioBlobUrl(_sampleBlob);
    _sampleBlob = null;
  }

  Future<void> _stopSampleSource() async {
    final previous = _sampleBlob;
    try {
      await _samplePlayer.stop();
    } finally {
      if (_sampleBlob == previous) _releaseSampleBlob();
    }
  }

  Future<AudioSource> _bytesSource(Uint8List bytes, {bool isSample = false}) async {
    if (kIsWeb) {
      if (isSample && mounted) {
        _releaseSampleBlob();
        final url = createAudioBlobUrl(bytes, 'audio/wav');
        _sampleBlob = url;
        if (url != null) return AudioSource.uri(Uri.parse(url));
      }
      return AudioSource.uri(Uri.dataFromBytes(bytes, mimeType: 'audio/wav'));
    }
    final prefix = isSample ? 'hue_sample' : 'hue_beep';
    final file = File('${Directory.systemTemp.path}/${prefix}_${identityHashCode(this)}_${DateTime.now().millisecondsSinceEpoch}.wav');
    await file.writeAsBytes(bytes);
    final previous = isSample ? _lastTempSamplePath : _lastTempBeepPath;
    if (isSample) {
      _lastTempSamplePath = file.path;
    } else {
      _lastTempBeepPath = file.path;
    }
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

  Future<List<Lesson>> _offlineLessonCatalog() async {
    final cached = await _offlineStore.loadCachedLessons();
    final builtIn = LocalLessonEngine.builtInLessons();
    final seen = <String>{};
    final merged = <Lesson>[];
    for (final l in cached) {
      if (seen.add(l.id)) merged.add(l);
    }
    for (final l in builtIn) {
      if (seen.add(l.id)) merged.add(l);
    }
    return merged;
  }

  Future<void> _loadLessons() async {
    if (_loadingLessons) return;
    setState(() {
      _loadingLessons = true;
      _loadError = null;
    });
    final server = context.read<ServerConfig>();
    final dio = server.api.dio;
    final api = LessonApi(dio);
    try {
      final scaleRequest = api.scales().catchError((_) => LocalScaleEngine.listScales());
      final lessons = await api.list();
      final scales = await scaleRequest;
      if (!mounted) return;
      final useBuiltIn = lessons.isEmpty;
      if (!useBuiltIn) unawaited(_offlineStore.saveLessons(lessons));
      final resolvedScales = scales.isNotEmpty ? scales : LocalScaleEngine.listScales();
      setState(() {
        _lessons = useBuiltIn ? LocalLessonEngine.builtInLessons() : lessons;
        _scales = resolvedScales;
        _selectedScale = resolvedScales.isNotEmpty ? resolvedScales.first : null;
        _offlineMode = useBuiltIn;
        _loadedOfflineFallback = useBuiltIn;
        _loadingLessons = false;
      });
      _flushPendingResume(afterLoad: true);
    } catch (e) {
      final isOfflineErr = !server.hasServer ||
          !(await ConnectivityGuard.instance.isOnline) ||
          (e is DioException &&
              (e.type == DioExceptionType.connectionError ||
                  e.type == DioExceptionType.connectionTimeout ||
                  e.type == DioExceptionType.receiveTimeout ||
                  e.type == DioExceptionType.unknown));
      if (!mounted) return;
      if (isOfflineErr) {
        final offlineLessons = await _offlineLessonCatalog();
        final offlineScales = LocalScaleEngine.listScales();
        if (!mounted) return;
        setState(() {
          _lessons = offlineLessons;
          _scales = offlineScales;
          _selectedScale = offlineScales.isNotEmpty ? offlineScales.first : null;
          _offlineMode = true;
          _loadedOfflineFallback = true;
          _loadingLessons = false;
        });
        _flushPendingResume(afterLoad: true);
        return;
      }
      if (mounted) {
        setState(() {
          _loadError = _localizedError(e);
          _loadedOfflineFallback = true;
        });
      }
    } finally {
      if (mounted && _loadingLessons) setState(() => _loadingLessons = false);
    }
  }

  void _flushPendingResume({bool afterLoad = false}) {
    final id = PracticeResume.lessonId.value;
    if (id == null || id.isEmpty || !mounted) return;
    if (id.startsWith('scale:')) {
      PracticeResume.lessonId.value = null;
      return;
    }
    if (_loadingLessons) return;
    final hasTarget = _lessons.any((l) => l.id == id);
    if (!afterLoad && (_lessons.isEmpty || (_loadedOfflineFallback && !hasTarget))) {
      unawaited(_loadLessons());
      return;
    }
    final index = PracticeResume.sectionIndex;
    PracticeResume.clear();
    unawaited(_openLessonById(id, index));
  }

  bool _canUseAiPreview(BuildContext context, {bool listen = true}) {
    final auth = listen ? context.watch<AuthService?>() : context.read<AuthService?>();
    final d = _detail;
    return auth?.canUseBetaFeatures == true && d != null && !LocalLessonEngine.isBuiltInLesson(d.id);
  }

  Future<void> _refreshAiAvailability() async {
    if (!_canUseAiPreview(context, listen: false)) return;
    final request = ++_availabilityRequest;
    final epoch = _detailEpoch;
    final api = LessonApi(context.read<ServerConfig>().api.dio);
    final engines = await api.availableEngines();
    if (!mounted || epoch != _detailEpoch || request != _availabilityRequest) return;
    setState(() => _aiAvailable = engines?.contains(_aiEngine) ?? false);
  }

  String _effectiveEngine(BuildContext context, {bool listen = false}) {
    if (_canUseAiPreview(context, listen: listen)) {
      return _scoringEngine;
    }
    return _classicEngine;
  }

  void _syncSelectedResult(int sectionIndex, String engine) {
    final take = _selectedTakeRec(sectionIndex);
    final stored = take == null ? null : _takeResults[sectionIndex]?[take.no]?[engine];
    if (stored != null) {
      _results[sectionIndex] = stored;
    } else if (_results[sectionIndex]?.metrics.engine != engine) {
      _results.remove(sectionIndex);
    } else if (take != null) {
      _results.remove(sectionIndex);
    }
    _selectedAnchorIndex = null;
  }

  void _selectScoringEngine(String engine, {LessonSection? section, bool clearError = true}) {
    if (_phraseLocked || (engine == _aiEngine && !_aiAvailable)) return;
    setState(() {
      if (engine == _aiEngine && _scoringEngine != _aiEngine) {
        _lastClassicMode = _practiceMode;
        _scoringEngine = _aiEngine;
        _practiceMode = 'freestyle';
      } else if (engine == _classicEngine && _scoringEngine != _classicEngine) {
        _scoringEngine = _classicEngine;
        _practiceMode = _lastClassicMode;
      }
      if (clearError) {
        _error = null;
        _errorCanRetry = false;
        _errorOfferClassic = false;
        _errorSection = null;
      }
      final target = section?.index ??
          (_detail != null && _detail!.sections.isNotEmpty
              ? _detail!.sections[_phrase.clamp(0, _detail!.sections.length - 1)].index
              : null);
      if (target != null) {
        _syncSelectedResult(target, _scoringEngine);
      }
    });
  }

  void _regradeWithEngine(LessonSection section, String targetEngine) {
    if (_phraseLocked || (targetEngine == _aiEngine && !_aiAvailable)) return;
    _selectScoringEngine(targetEngine, section: section);
    unawaited(_submitPractice(section));
  }

  void _seedInitialTakeIfNeeded(LessonDetail detail) {
    final seed = widget.initialTakeBytes;
    if (seed == null || seed.isEmpty || detail.sections.isEmpty) return;
    final idx = detail.sections.first.index;
    if (_takes[idx]?.isNotEmpty == true) return;
    _takeCounter++;
    _takes[idx] = [_TakeRec(seed, _takeCounter, speed: _speed)];
    _selectedTake[idx] = 0;
  }

  String _localizedError(Object e) {
    if (e is FormatException) {
      if (e.message == 'too_short') return strings.practiceErrTooShort;
      if (e.message == 'reference_invalid') return strings.practiceErrRefInvalid;
      if (e.message.contains('empty pitch contour')) return strings.practiceErrNoVoice;
    }
    final code = ApiClient.errorCode(e);
    switch (code) {
      case 'too_quiet':
        return strings.practiceErrTooQuiet;
      case 'no_voice':
        return strings.practiceErrNoVoice;
      case 'too_short':
        return strings.practiceErrTooShort;
      case 'reference_invalid':
        return strings.practiceErrRefInvalid;
      default:
        return ApiClient.describe(e);
    }
  }

  Future<void> _stopEverything() async {
    _playGen++;
    _countInBeatTimer?.cancel();
    _countInBeatTimer = null;
    if (_countInDone != null && !_countInDone!.isCompleted) {
      _countInDone!.complete();
    }
    _countInDone = null;
    if (mounted) _countInLeft.value = 0;
    await _stopActiveRecording();
    if (!mounted) return;
    try {
      await _metronomePlayer.stop();
    } catch (_) {}
    try {
      await _stopSampleSource();
    } catch (_) {}
    if (!mounted) return;
    _vuLevel.value = -60;
    _livePitch.value = null;
    _activeRecordPath = null;
    _recStartAt = null;
    _recElapsed.value = 0;
    _activePlaySection = null;
    _samplePos.value = 0;
    _looping.clear();
    _playingSample.clear();
    _countInSection = null;
    if (mounted) setState(() {});
  }

  Future<void> _stopSamplePlayback() async {
    _playGen++;
    _activePlaySection = null;
    _samplePos.value = 0;
    try {
      await _stopSampleSource();
    } catch (_) {}
    if (!mounted) return;
    if (_looping.isNotEmpty || _playingSample.isNotEmpty) {
      setState(() {
        _looping.clear();
        _playingSample.clear();
      });
    }
  }

  Future<void> _stopActiveRecording() {
    final existing = _stopUiLock;
    if (existing != null) {
      return existing;
    }
    final recordedSpeed = _recordSpeed;
    final done = Completer<void>();
    _stopUiLock = done.future;
    _vuTimer?.cancel();
    _autoStopTimer?.cancel();
    _scaleAutoStop?.cancel();
    _rec.stop().then((result) async {
      try {
        if (!mounted || !result.started) return;
        final p = result.path;
        Uint8List bytes;
        try {
          bytes = await readRecordingWav(p);
        } catch (_) {
          if (!mounted) return;
          setState(() {
            _activeRecordPath = null;
            _recStartAt = null;
            _vuLevel.value = -60;
            _livePitch.value = null;
            _recElapsed.value = 0;
            if (result.mode == RecordingMode.scale) {
              _scaleError = strings.recordingReadFailed;
              _scaleCanRetry = false;
            } else {
              _error = strings.recordingReadFailed;
            }
          });
          return;
        }
        if (!mounted) return;
        final takeBytes = result.mode == RecordingMode.section ? bytes : null;
        LocalPitchResult? preview;
        int newTakeNo = 0;
        if (takeBytes != null && !kIsWeb) {
          try {
            preview = await LocalPitch.analyzeAsync(takeBytes, secondsLimit: 10);
          } catch (_) {}
        }
        if (!mounted) return;
        var webAnalyze = false;
        setState(() {
          _vuLevel.value = -60;
          _livePitch.value = null;
          _activeRecordPath = null;
          _recStartAt = null;
          _recElapsed.value = 0;
          if (result.started && result.mode == RecordingMode.section) {
            if (p != null) {
              final stale = _recordPaths[result.sectionIndex];
              _recordPaths[result.sectionIndex] = p;
              if (stale != null && stale != p && takeBytes != null && !kIsWeb) {
                unawaited(Future(() async {
                  try {
                    await File(stale).delete();
                  } catch (_) {}
                }));
              }
            }
            if (takeBytes != null) {
              final takes = _takes[result.sectionIndex] ?? <_TakeRec>[];
              _takeCounter++;
              takes.add(_TakeRec(takeBytes, _takeCounter, speed: recordedSpeed));
              newTakeNo = _takeCounter;
              while (takes.length > 3) {
                final removed = takes.removeAt(0);
                _takeResults[result.sectionIndex]?.remove(removed.no);
              }
              _takes[result.sectionIndex] = takes;
              _selectedTake[result.sectionIndex] = takes.length - 1;
              _results.remove(result.sectionIndex);
            }
            if (preview != null && newTakeNo > 0) {
              _takePreview = preview;
              _takePreviewNo = newTakeNo;
            }
            if (kIsWeb && takeBytes != null && preview == null && newTakeNo > 0) {
              _analyzingPreviewSection = result.sectionIndex;
              webAnalyze = true;
            }
          }
          if (result.started && result.mode == RecordingMode.scale) {
            _scalePath = p;
            _scaleResult = null;
            _scaleError = null;
            _scaleCanRetry = false;
            _scaleBytes = bytes;
          }
        });
        if (webAnalyze && takeBytes != null) {
          final epoch = _rec.epoch;
          final bytes = takeBytes;
          final no = newTakeNo;
          Future(() async {
            LocalPitchResult? p2;
            try {
              p2 = await LocalPitch.analyzeChunked(bytes, secondsLimit: 10);
            } catch (_) {}
            if (!mounted) {
              return;
            }
            if (epoch != _rec.epoch) {
              setState(() => _analyzingPreviewSection = null);
              return;
            }
            setState(() {
              _analyzingPreviewSection = null;
              if (p2 != null) {
                _takePreview = p2;
                _takePreviewNo = no;
              }
            });
          });
        }
        if (_autoGrade &&
            result.started &&
            result.mode == RecordingMode.section &&
            takeBytes != null &&
            takeBytes.length >= 16000 * 2 * 2 &&
            _selected != null &&
            _detail != null) {
          LessonSection? target;
          for (final s in _detail!.sections) {
            if (s.index == result.sectionIndex) target = s;
          }
          if (target != null) {
            unawaited(_submitPractice(target));
          }
        }
      } finally {
        _stopUiLock = null;
        done.complete();
      }
    });
    return done.future;
  }

  Future<void> _openLessonById(String lessonId, [int? index]) async {
    if (lessonId.isEmpty || lessonId.startsWith('scale:')) return;
    final matches = _lessons.where((l) => l.id == lessonId).toList();
    if (matches.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.practiceLessonGone)));
      }
      return;
    }
    if (_detail?.id != lessonId) await _openLesson(matches.first);
    if (!mounted || _detail?.id != lessonId || index == null) return;
    final offset = _detail!.sections.indexWhere((s) => s.index == index);
    if (offset >= 0) await _choosePhrase(offset);
  }

  Future<void> _openLesson(Lesson lesson) async {
    final epoch = ++_detailEpoch;
    await _stopEverything();
    if (!mounted || epoch != _detailEpoch) return;
    _rec.epoch++;
    final stalePaths = kIsWeb ? const <String>[] : List<String>.from(_recordPaths.values);
    if (stalePaths.isNotEmpty) {
      unawaited(Future(() async {
        for (final p in stalePaths) {
          try {
            await File(p).delete();
          } catch (_) {}
        }
      }));
    }
    setState(() {
      _phrase = 0;
      _selected = lesson;
      _aiAvailable = false;
      if (_scoringEngine == _aiEngine) {
        _scoringEngine = _classicEngine;
        _practiceMode = _lastClassicMode;
      }
      _detailCacheWrite = null;
      _practicingSection = null;
      _uploadProgress.value = null;
      _scaleBusy = false;
      _scaleError = null;
      _scaleCanRetry = false;
      _loadingDetail = true;
      _error = null;
      _errorCanRetry = false;
      _errorOfferClassic = false;
      _errorSection = null;
      _selectedAnchorIndex = null;
      _detail = null;
      _guideSpotCache.clear();
      _results.clear();
      _recordPaths.clear();
      _takes.clear();
      _selectedTake.clear();
      _signedSampleUrls.clear();
      _signedRefUrl = null;
      _takePreview = null;
      _takePreviewNo = null;
      _analyzingPreviewSection = null;
      _serverProgress = [];
      _allProgress = [];
      _takeResults.clear();
      _takeCounter = 0;
      _scalePath = null;
      _scaleResult = null;
      _scaleBytes = null;
      _downloadingOffline = false;
      _offlineDownDone = 0;
      _offlineDownTotal = 0;
      _offlineCachedSections = 0;
      _needsUpdate = false;
    });
    final server = context.read<ServerConfig>();
    final dio = server.api.dio;
    final api = LessonApi(dio);
    final isBuiltIn = LocalLessonEngine.isBuiltInLesson(lesson.id);
    final guest = context.read<AuthService?>()?.isGuest == true;

    Future<void> applyOfflineDetail() async {
      final cached = await _offlineStore.loadLessonDetail(lesson.id);
      final localDetail = cached ?? LocalLessonEngine.builtInDetail(lesson.id);
      if (localDetail == null) {
        if (mounted && epoch == _detailEpoch) {
          setState(() => _error = strings.offlineMessage);
        }
        return;
      }
      final offlineAll = guest ? <ProgressEntry>[] : await _offlineStore.loadProgress();
      final offlineLesson = offlineAll.where((e) => e.lessonId == lesson.id).toList();
      if (!mounted || epoch != _detailEpoch) return;
      setState(() {
        _detail = localDetail;
        _aiAvailable = false;
        _guideSpotCache.clear();
        _offlineMode = true;
        _serverProgress = offlineLesson;
        _allProgress = offlineAll;
        _serverProgressAvailable = offlineAll.isNotEmpty;
        _seedInitialTakeIfNeeded(localDetail);
      });
      unawaited(_refreshOfflineAudioStatus(localDetail, epoch));
    }

    if (isBuiltIn) {
      try {
        await applyOfflineDetail();
      } finally {
        if (mounted && epoch == _detailEpoch) setState(() => _loadingDetail = false);
      }
      return;
    }

    try {
      final detail = await api.detail(lesson.id);
      if (!mounted || epoch != _detailEpoch) return;
      setState(() {
        _detail = detail;
        _guideSpotCache.clear();
        _offlineMode = false;
        _serverProgressAvailable = false;
        _serverToday = null;
        _seedInitialTakeIfNeeded(detail);
      });
      if (!guest && detail.sections.isNotEmpty) {
        unawaited(_refreshAiAvailability());
        unawaited(_loadProgress(api, lesson.id, epoch));
      }
      {
        final write = _offlineStore.saveLessonDetail(detail);
        _detailCacheWrite = write;
        unawaited(
          write.then((_) {
            if (mounted && epoch == _detailEpoch) {
              return _refreshOfflineAudioStatus(detail, epoch);
            }
          }),
        );
      }
    } catch (e) {
      if (!mounted || epoch != _detailEpoch) return;
      if (e is DioException && e.response?.statusCode == 400) {
        try {
          final response = await dio.get('/api/heritage/${Uri.encodeComponent(lesson.id)}');
          if (!mounted || epoch != _detailEpoch) return;
          final data = response.data;
          if (data is Map && data['id'] == lesson.id) {
            final text = LessonDetail.fromJson({
              'id': lesson.id,
              'title': lesson.title,
              'lyrics_plain': data['lyrics'],
              'lyrics_with_ornaments': data['lyrics_with_ornaments'],
            });
            if (text.plainLyrics.trim().isNotEmpty || text.ornamentedLyrics.trim().isNotEmpty) {
              setState(() {
                _detail = text;
                _guideSpotCache.clear();
              });
              return;
            }
          }
        } catch (_) {}
      }
      final cached = await _offlineStore.loadLessonDetail(lesson.id);
      if (cached != null || LocalLessonEngine.isBuiltInLesson(lesson.id)) {
        await applyOfflineDetail();
      } else if (mounted && epoch == _detailEpoch) {
        setState(() => _error = _localizedError(e));
      }
    } finally {
      if (mounted && epoch == _detailEpoch) setState(() => _loadingDetail = false);
    }
  }

  void _reconnected() {
    if (!mounted) return;
    unawaited(_refreshAiAvailability());
      final detail = _detail;
      if (detail != null && !LocalLessonEngine.isBuiltInLesson(detail.id)) {
        unawaited(_loadProgress(LessonApi(context.read<ServerConfig>().api.dio),detail.id,_detailEpoch));
      } else {
        unawaited(_syncScores());
      }
  }

  Future<void> _syncScores() async {
    if(!mounted) return;
    final auth = context.read<AuthService?>();
    if(auth?.isLoggedIn != true) return;
    final server = context.read<ServerConfig>();
    final host = server.baseUrl;
    final revision = AuthService.sessionRevision;
    await _sync.flush(LessonApi(server.api.dio).sendOfflineScores,
      active:()=> mounted && auth!.isLoggedIn && revision == AuthService.sessionRevision && host == server.baseUrl);
  }

  int _progressRequest = 0;

  Future<void> _loadProgress(LessonApi api, String lessonId, int epoch) async {
    final request = ++_progressRequest;
    try {
      await _syncScores();
      if (!mounted || request != _progressRequest || epoch != _detailEpoch) return;
      final page = await api.myProgress(limit: 400);
      final merged = ProgressSync.merge(page.items,await _offlineStore.loadProgress());
      if (!mounted || epoch != _detailEpoch || request != _progressRequest) return;
      setState(() {
        _offlineMode = false;
        _allProgress = merged;
        _serverProgress = merged.where((e) => e.lessonId == lessonId).toList();
        _serverToday = parsePracticeDate(
          page.serverUtcNow.isNotEmpty ? page.serverUtcNow : page.serverToday,
          utcOffset: page.serverUtcNow.isNotEmpty ? DateTime.now().timeZoneOffset : null,
        );
        _serverProgressAvailable = true;
      });
    } catch (_) {}
  }

  Future<void> _refreshOfflineAudioStatus(LessonDetail detail, int epoch) async {
    if (LocalLessonEngine.isBuiltInLesson(detail.id) || detail.sections.isEmpty) {
      return;
    }
    if (_downloadingOffline) return;
    final check = ++_cacheCheck;
    final count = await _offlineStore.cachedSectionAudioCount(
      detail.id,
      detail.sections.map((s) => s.index), expected:detail,
    );
    if (!mounted || epoch != _detailEpoch) return;
    if (check != _cacheCheck || _downloadingOffline) return;
    final needsUpdate = _offlineStore.needsUpdate && count < detail.sections.length;
    if (_offlineCachedSections != count || _needsUpdate != needsUpdate) {
      setState(() { _offlineCachedSections = count; _needsUpdate = needsUpdate; });
    }
  }

  bool _hasPublicPracticeClip(LessonSection section) =>
      _detail != null && PracticeAudio.publicClip(_detail!.id,section);

  Future<void> _removeDownload(LessonDetail detail) async {
    final ok = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
      title:Text(detail.title),
      content: Text(strings.removeSavedPhrases),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(strings.cancelBtn)),
        TextButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(strings.deleteBtn)),
      ],
    ));
    if(ok != true || !mounted || _detail != detail) return;
    await _offlineStore.removeLesson(detail.id);
    if(!mounted || _detail != detail) return;
    _detailCacheWrite = null;
    await _refreshOfflineAudioStatus(detail,_detailEpoch);
  }

  Future<void> _downloadLessonOffline() async {
    final detail = _detail;
    if (detail == null || _downloadingOffline || LocalLessonEngine.isBuiltInLesson(detail.id)) {
      return;
    }
    final guest = context.read<AuthService?>()?.isGuest == true;
    final guestCanDownload = detail.sections.isNotEmpty && detail.sections.every(_hasPublicPracticeClip);
    if ((guest || kIsWeb) && !guestCanDownload) return;
    final epoch = _detailEpoch;
    final dio = context.read<ServerConfig>().api.dio;
    final flags = FeatureFlagsProvider.maybeOf(context, listen: false);
    if (flags != null && !flags.isLoaded) {
      try {
        await flags.refresh(dio, serverUrl: context.read<ServerConfig>().baseUrl);
      } catch (_) {}
    }
    final allowRefAudio = flags?.heritageAudioPublic ?? true;
    if (!mounted || epoch != _detailEpoch || _downloadingOffline) return;
    final total = detail.sections.length;
    if (total == 0) return;

    setState(() {
      _cacheCheck++;
      _downloadingOffline = true;
      _offlineDownDone = 0;
      _offlineDownTotal = total;
    });

    var saved = 0;
    var failed = false;
    var lastError = '';
    try {
      if (await _detailCacheWrite != true) {
        _detailCacheWrite = _offlineStore.saveLessonDetail(detail);
        if (await _detailCacheWrite != true) { failed = true; return; }
      }
      for (final section in detail.sections) {
        if (!mounted || epoch != _detailEpoch) return;
        if (await _offlineStore.hasSectionAudio(detail.id, section.index,expected:detail)) {
          saved++;
          if (mounted && epoch == _detailEpoch) {
            setState(() => _offlineDownDone = saved);
          }
          continue;
        }
        final useSample = !guest && !kIsWeb && section.hasSample && section.sampleUrl.isNotEmpty;
        final usePractice = !useSample && section.practiceUrl.isNotEmpty;
        final localAudioPath = '/api/lessons/${detail.id}/sections/${section.index}/local-audio.wav';
        final useNativeDirect = !useSample && !usePractice && !allowRefAudio;
        final targetPath = useSample
            ? section.sampleUrl
            : (usePractice
                ? section.practiceUrl
                : (allowRefAudio
                    ? (section.audioUrl.isNotEmpty
                        ? section.audioUrl
                        : '/api/lessons/${detail.id}/sections/${section.index}/audio.wav')
                    : localAudioPath));
        try {
          List<int>? data;
          if (usePractice) {
            final url = targetPath.startsWith('http') ? targetPath : '${dio.options.baseUrl}$targetPath';
            final res = await dio.get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
            data = res.data;
          } else if (useNativeDirect) {
            final url = '${dio.options.baseUrl}$localAudioPath';
            final res = await dio.get<List<int>>(
              url,
              options: Options(
                responseType: ResponseType.bytes,
                headers: const {'X-Hue-Client': 'native-app'},
              ),
            );
            data = res.data;
          } else {
            var url = _signedSampleUrls[section.index] ?? (await _signPath(dio, targetPath));
            url ??= targetPath.startsWith('http') ? targetPath : '${dio.options.baseUrl}$targetPath';
            try {
              final res = await dio.get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
              data = res.data;
            } on DioException catch (e) {
              final code = e.response?.statusCode;
              if (!useSample && (code == 401 || code == 403)) {
                final fallbackUrl = '${dio.options.baseUrl}$localAudioPath';
                final res = await dio.get<List<int>>(
                  fallbackUrl,
                  options: Options(
                    responseType: ResponseType.bytes,
                    headers: const {'X-Hue-Client': 'native-app'},
                  ),
                );
                data = res.data;
              } else {
                rethrow;
              }
            }
          }
          if (data != null && data.isNotEmpty) {
            if(!mounted || epoch != _detailEpoch) return;
            final wrote = await _offlineStore.saveSectionAudio(detail.id, section.index, Uint8List.fromList(data),expected:detail);
            if (wrote) {
              saved++;
            } else {
              failed = true;
            }
          } else {
            failed = true;
          }
        } catch (e) {
          failed = true;
          lastError = ApiClient.describe(e);
        }
        if (mounted && epoch == _detailEpoch) {
          setState(() => _offlineDownDone = saved);
        }
      }
    } finally {
      if (mounted && epoch == _detailEpoch) {
        setState(() {
          _downloadingOffline = false;
          _offlineCachedSections = saved;
          if (saved == total) _needsUpdate = false;
        });
        final msg = failed
            ? (lastError.isNotEmpty
                ? '${strings.practiceOfflineDownloadFailed} ($lastError)'
                : strings.practiceOfflineDownloadFailed)
            : strings.practiceOfflineDownloadDone;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<Uint8List?> _fetchNativeSectionWav(Dio dio, LessonDetail detail, LessonSection section, int epoch) async {
    final isGuest = context.read<AuthService?>()?.isGuest == true;
    await _detailCacheWrite;
    if (!mounted || epoch != _detailEpoch) return null;
    final localWav = await _offlineStore.loadSectionAudio(detail.id, section.index,expected:detail);
    if (localWav != null && localWav.isNotEmpty) {
      return localWav;
    }
    if (kIsWeb || _offlineMode) {
      return null;
    }
    if (PracticeAudio.publicClip(detail.id,section)) {
      try {
        final url = section.practiceUrl.startsWith('http')
            ? section.practiceUrl
            : '${dio.options.baseUrl}${section.practiceUrl}';
        final res = await dio.get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
        final data = res.data;
        if (data != null && data.isNotEmpty) {
          final bytes = Uint8List.fromList(data);
          if (!PracticeAudio.valid(bytes, section.practiceSha256)) return null;
          final wrote = await _offlineStore.saveSectionAudio(detail.id, section.index, bytes, expected:detail);
          if (wrote && mounted && epoch == _detailEpoch) {
            unawaited(_refreshOfflineAudioStatus(detail, epoch));
          }
          return bytes;
        }
      } catch (_) {}
    }
    if (isGuest || section.practiceSha256.isNotEmpty) {
      return null;
    }
    try {
      final res = await dio.get<List<int>>(
        '/api/lessons/${detail.id}/sections/${section.index}/local-audio.wav',
        options: Options(
          responseType: ResponseType.bytes,
          headers: const {'X-Hue-Client': 'native-app'},
        ),
      );
      final data = res.data;
      if (data != null && data.isNotEmpty) {
        final bytes = Uint8List.fromList(data);
        final wrote = await _offlineStore.saveSectionAudio(detail.id, section.index, bytes, expected:detail);
        if (wrote && mounted && epoch == _detailEpoch) {
          unawaited(_refreshOfflineAudioStatus(detail, epoch));
        }
        return bytes;
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _signPath(Dio dio, String path) async {
    try {
      final res = await dio.get('/api/music/play-url', queryParameters: {'path': path});
      final data = res.data;
      if (data is Map && data['url'] is String) {
        final signed = data['url'] as String;
        return signed.startsWith('http') ? signed : '${dio.options.baseUrl}$signed';
      }
    } catch (_) {}
    return null;
  }

  Future<void> _playLocalWav(
    Uint8List wavBytes, {
    required bool loop,
    int? gen,
    double? clipStartSec,
    double? clipEndSec,
    double? playbackSpeed,
  }) async {
    await _stopSampleSource();
    if (gen != null && gen != _playGen) return;
    AudioFocusCoordinator.instance.pauseAll();
    final effectiveBytes = (clipStartSec != null && clipEndSec != null && clipEndSec > clipStartSec)
        ? AudioWavUtils.sliceWavBytes(wavBytes, clipStartSec, clipEndSec)
        : wavBytes;
    final src = await _bytesSource(effectiveBytes, isSample: true);
    if (gen != null && gen != _playGen) return;
    await _samplePlayer.setAudioSource(src);
    if (gen != null && gen != _playGen) return;
    await _samplePlayer.setLoopMode(loop ? LoopMode.one : LoopMode.off);
    await _samplePlayer.setSpeed(playbackSpeed ?? _speed);
    if (gen != null && gen != _playGen) return;
    unawaited(_samplePlayer.play());
  }

  Future<void> _playTakeSegment(double centerSec, LessonSection section) async {
    if (_phraseLocked) return;
    final take = _selectedTakeRec(section.index);
    if (take == null || take.bytes.isEmpty) return;
    final gen = ++_playGen;
    _activePlaySection = null;
    _samplePos.value = 0;
    try {
      final wavBytes = AudioWavUtils.ensureWavBytes(take.bytes);
      final start = math.max(0.0, centerSec - 1.1);
      final end = centerSec + 1.2;
      await _playLocalWav(
        wavBytes,
        loop: false,
        gen: gen,
        clipStartSec: start,
        clipEndSec: end,
        playbackSpeed: 1.0,
      );
      if (gen != _playGen || !mounted) return;
      setState(() {
        _looping.clear();
        _playingSample.clear();
      });
    } catch (e) {
      if (gen != _playGen || !mounted) return;
      setState(() => _error = ApiClient.describe(e));
    }
  }

  Future<void> _playSegment(String url, {Duration? clipStart, Duration? clipEnd, required bool loop, int? gen}) async {
    await _stopSampleSource();
    if (gen != null && gen != _playGen) return;
    AudioFocusCoordinator.instance.pauseAll();
    if (clipStart != null && clipEnd != null) {
      await _samplePlayer.setAudioSource(
        ClippingAudioSource(
          child: AudioSource.uri(Uri.parse(url)),
          start: clipStart,
          end: clipEnd,
        ),
      );
    } else {
      await _samplePlayer.setUrl(url);
    }
    if (gen != null && gen != _playGen) return;
    await _samplePlayer.setLoopMode(loop ? LoopMode.one : LoopMode.off);
    await _samplePlayer.setSpeed(_speed);
    if (gen != null && gen != _playGen) return;
    unawaited(_samplePlayer.play());
  }

  bool _needsVideoFor(LessonSection section) {
    if (kIsWeb || _offlineMode || _offlineCachedSections == _detail?.sections.length || LocalLessonEngine.isBuiltInLesson(_detail?.id ?? "") || context.read<AuthService?>()?.isGuest != true) {
      return false;
    }
    final detail = _detail;
    if (detail != null &&
        detail.practiceVideoId.isEmpty &&
        detail.referenceVideoId.isEmpty &&
        section.practiceUrl.endsWith('/practice.wav')) {
      return false;
    }
    return true;
  }

  String _webPhrasePath(LessonSection section) {
    if (section.hasSample && section.sampleUrl.isNotEmpty) return section.sampleUrl;
    if (section.practiceUrl.isNotEmpty) return section.practiceUrl;
    final enabled = FeatureFlagsProvider.maybeOf(context, listen: false)?.heritageAudioPublic ?? true;
    return enabled ? section.audioUrl : '';
  }

  Future<Uint8List?> _phraseAudio(Dio dio,LessonDetail detail, LessonSection section) async {
    if(LocalLessonEngine.isBuiltInLesson(detail.id)) return LocalLessonEngine.synthesizeSectionWav(detail,section);
    await _detailCacheWrite;
    if (!mounted || _detail != detail) return null;
    final cached = await _offlineStore.loadSectionAudio(detail.id,section.index,expected:detail);
    if(cached != null || !kIsWeb || _offlineMode || !mounted || _detail != detail) return cached;
    final path = _webPhrasePath(section);
    if (path.isEmpty) return null;
    final response = await dio.get<List<int>>(path, options: Options(responseType: ResponseType.bytes));
    final data = response.data;
    if (data == null || data.isEmpty) return null;
    final bytes = Uint8List.fromList(data);
    return PracticeAudio.valid(bytes, section.practiceSha256) ? bytes : null;
  }

  void _missingPhrase() {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(strings.practiceNoRecording)));
  }

  Future<void> _openPhraseVideo(LessonSection section, {double start = 0, double? end}) async {
    final detail = _detail;
    if (detail == null || _phraseLocked) return;
    final matched = detail.practiceVideoId.isNotEmpty;
    final videoId = matched ? detail.practiceVideoId : detail.referenceVideoId;
    if (videoId.isEmpty || (!matched && end != null)) {
      _missingPhrase();
      return;
    }
    await _stopSamplePlayback();
    if (!mounted || detail != _detail || !_activeTab || _phraseLocked) return;
    final from = (section.start + start).clamp(section.start, section.end).toDouble();
    final to = end == null ? section.end : (section.start + end).clamp(from, section.end).toDouble();
    if (to <= from) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(detail.title, style: Theme.of(ctx).textTheme.titleMedium)),
                IconButton(onPressed: () => Navigator.of(ctx).pop(), tooltip: strings.closeBtn, icon: const HueIcon(HueIcons.close, decorative: true)),
              ]),
              if (!matched) Text(strings.practiceDifferentRecording),
              if (matched) Text(section.lyrics, style: TextStyle(fontSize: _lyricSize, height: 1.5)),
              const SizedBox(height: 12),
              YoutubeEmbedPlayer(
                youtubeUrl: '',
                youtubeId: videoId,
                playRequest: 1,
                startSeconds: matched ? from : 0,
                endSeconds: matched ? to : null,
                playbackRate: matched ? _speed : 1,
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleSample(LessonSection section) async {
    final detail = _detail;
    if (detail == null) return;
    if (_needsVideoFor(section)) return _openPhraseVideo(section);
    final gen = ++_playGen;
    final dio = context.read<ServerConfig>().api.dio;
    final basePath = '/api/heritage/${detail.id}/audio';
    final looping = _looping[section.index] ?? false;
    try {
      if (looping) {
        await _stopSampleSource();
        if (gen != _playGen || !mounted) return;
        _activePlaySection = null;
        _samplePos.value = 0;
        setState(() => _looping.remove(section.index));
        return;
      }
      _activePlaySection = null;
      _samplePos.value = 0;
      final guest = context.read<AuthService?>()?.isGuest == true;
      final useSample = section.hasSample && section.sampleUrl.isNotEmpty;
      final usePractice = !useSample && section.practiceUrl.isNotEmpty;
      if (kIsWeb || _offlineMode || LocalLessonEngine.isBuiltInLesson(detail.id) || (guest && !usePractice)) {
        final wavBytes = await _phraseAudio(dio, detail, section);
        if (gen != _playGen || !mounted) return;
        if (wavBytes == null) return _missingPhrase();
        _activePlaySection = section.index;
        _samplePos.value = 0;
        await _playLocalWav(wavBytes, loop: true, gen: gen);
        if (gen != _playGen || !mounted) return;
        setState(() {
          _looping.clear();
          _playingSample.clear();
          _looping[section.index] = true;
        });
        return;
      }
      final allowRefAudio =
          FeatureFlagsProvider.maybeOf(context, listen: false)?.heritageAudioPublic ?? true;
      final useSectionAudio = !useSample && !usePractice && allowRefAudio && section.audioUrl.isNotEmpty;
      if (usePractice || (!useSample && !allowRefAudio)) {
        final localWav = await _fetchNativeSectionWav(dio, detail, section, _detailEpoch);
        if (gen != _playGen || !mounted) return;
        if (localWav == null) return _missingPhrase();
        _activePlaySection = section.index;
        _samplePos.value = 0;
        await _playLocalWav(localWav, loop: true, gen: gen);
        if (gen != _playGen || !mounted) return;
        setState(() {
          _looping.clear();
          _playingSample.clear();
          _looping[section.index] = true;
        });
        return;
      }
      final targetPath = useSample
          ? section.sampleUrl
          : (useSectionAudio ? section.audioUrl : basePath);
      var url = (useSample || useSectionAudio)
          ? (_signedSampleUrls[section.index] ?? (await _signPath(dio, targetPath)))
          : (_signedRefUrl ?? (await _signPath(dio, targetPath)));
      if (gen != _playGen || !mounted) return;
      if (url != null) {
        if (useSample || useSectionAudio) {
          _signedSampleUrls[section.index] = url;
        } else {
          _signedRefUrl = url;
        }
      }
      url ??= '${dio.options.baseUrl}$targetPath';
      final needsClip = !useSample && !useSectionAudio;
      final clipStart = needsClip ? Duration(milliseconds: (section.start * 1000).round()) : null;
      final clipEnd = needsClip ? Duration(milliseconds: (section.end * 1000).round()) : null;
      _activePlaySection = section.index;
      _samplePos.value = 0;
      try {
        await _playSegment(url, clipStart: clipStart, clipEnd: clipEnd, loop: true, gen: gen);
      } catch (_) {
        if (gen != _playGen || !mounted) return;
        final resigned = await _signPath(dio, targetPath);
        if (gen != _playGen || !mounted) return;
        if (resigned != null && resigned != url) {
          if (useSample || useSectionAudio) {
            _signedSampleUrls[section.index] = resigned;
          } else {
            _signedRefUrl = resigned;
          }
          _activePlaySection = section.index;
          _samplePos.value = 0;
          await _playSegment(resigned, clipStart: clipStart, clipEnd: clipEnd, loop: true, gen: gen);
        } else {
          final fallbackWav = await _fetchNativeSectionWav(dio, detail, section, _detailEpoch);
          if (gen != _playGen || !mounted) return;
          if (fallbackWav == null) return _missingPhrase();
          _activePlaySection = section.index;
          _samplePos.value = 0;
          await _playLocalWav(fallbackWav, loop: true, gen: gen);
        }
      }
      if (gen != _playGen || !mounted) return;
      setState(() {
        _looping.clear();
        _playingSample.clear();
        _looping[section.index] = true;
      });
    } catch (e) {
      if (gen != _playGen || !mounted) return;
      setState(() => _error = ApiClient.describe(e));
    }
  }

  Future<void> _toggleMasterSample(LessonSection section) async {
    final playing = _playingSample[section.index] ?? false;
    final dio = context.read<ServerConfig>().api.dio;
    final gen = ++_playGen;
    try {
      if (playing) {
        await _stopSampleSource();
        if (gen != _playGen || !mounted) return;
        _activePlaySection = null;
        _samplePos.value = 0;
        setState(() => _playingSample.remove(section.index));
        return;
      }
      _activePlaySection = null;
      _samplePos.value = 0;
      if (_offlineMode && _detail != null) {
        final cachedBytes = await _offlineStore.loadSectionAudio(_detail!.id, section.index);
        if (gen != _playGen || !mounted) return;
        if (cachedBytes != null && cachedBytes.isNotEmpty) {
          _activePlaySection = section.index;
          _samplePos.value = 0;
          await _playLocalWav(cachedBytes, loop: true, gen: gen);
          if (gen != _playGen || !mounted) return;
          setState(() {
            _looping.clear();
            _playingSample.clear();
            _playingSample[section.index] = true;
          });
          return;
        }
      }
      var url = _signedSampleUrls[section.index];
      if (url == null || url.isEmpty) {
        url = await _signPath(dio, section.sampleUrl);
      }
      if (gen != _playGen || !mounted) return;
      if (url == null || url.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.practiceSampleUnavailable), duration: const Duration(seconds: 4)),
          );
        }
        return;
      }
      _activePlaySection = section.index;
      _samplePos.value = 0;
      try {
        await _playSegment(url, loop: true, gen: gen);
      } catch (_) {
        if (gen != _playGen || !mounted) return;
        final resigned = await _signPath(dio, section.sampleUrl);
        if (gen != _playGen || !mounted) return;
        if (resigned == null || resigned == url) rethrow;
        _signedSampleUrls[section.index] = resigned;
        _activePlaySection = section.index;
        _samplePos.value = 0;
        await _playSegment(resigned, loop: true, gen: gen);
      }
      if (gen != _playGen || !mounted) return;
      setState(() {
        _looping.clear();
        _playingSample.clear();
        _playingSample[section.index] = true;
      });
    } catch (e) {
      if (gen != _playGen || !mounted) return;
      setState(() => _error = ApiClient.describe(e));
    }
  }

  Future<void> _playRefSegment(double start, double end, LessonSection section, {double leadIn = 0.25}) async {
    final detail = _detail;
    if (detail == null || end <= start || _phraseLocked) return;
    if (_needsVideoFor(section)) return _openPhraseVideo(section, start: math.max(0, start - leadIn), end: end);
    final gen = ++_playGen;
    _activePlaySection = null;
    _samplePos.value = 0;
    final dio = context.read<ServerConfig>().api.dio;
    final basePath = '/api/heritage/${detail.id}/audio';
    try {
      final clipStartSec = math.max(0.0, start - leadIn);
      final clipEndSec = end;
      final guest = context.read<AuthService?>()?.isGuest == true;
      final useSample = section.hasSample && section.sampleUrl.isNotEmpty;
      final usePractice = !useSample && section.practiceUrl.isNotEmpty;
      if (kIsWeb || _offlineMode || LocalLessonEngine.isBuiltInLesson(detail.id) || (guest && !usePractice)) {
        final wavBytes = await _phraseAudio(dio, detail, section);
        if (gen != _playGen || !mounted) return;
        if (wavBytes == null) return _missingPhrase();
        await _playLocalWav(
          wavBytes,
          loop: false,
          gen: gen,
          clipStartSec: clipStartSec,
          clipEndSec: clipEndSec,
        );
        if (gen != _playGen || !mounted) return;
        setState(() {
          _looping.clear();
          _playingSample.clear();
        });
        return;
      }
      if (usePractice) {
        final localWav = await _fetchNativeSectionWav(dio, detail, section, _detailEpoch);
        if (gen != _playGen || !mounted) return;
        if (localWav == null) return _missingPhrase();
        await _playLocalWav(
          localWav,
          loop: false,
          gen: gen,
          clipStartSec: clipStartSec,
          clipEndSec: clipEndSec,
        );
        if (gen != _playGen || !mounted) return;
        setState(() {
          _looping.clear();
          _playingSample.clear();
        });
        return;
      }
      final allowRefAudio =
          FeatureFlagsProvider.maybeOf(context, listen: false)?.heritageAudioPublic ?? true;
      var useSectionScoped = useSample;
      var targetPath = section.sampleUrl;
      if (!useSectionScoped && allowRefAudio && section.audioUrl.isNotEmpty) {
        useSectionScoped = true;
        targetPath = section.audioUrl;
      }
      var url = useSectionScoped
          ? (_signedSampleUrls[section.index] ?? (await _signPath(dio, targetPath)))
          : null;
      if (gen != _playGen || !mounted) return;
      if (url == null) {
        if (!allowRefAudio) {
          final localWav = await _fetchNativeSectionWav(dio, detail, section, _detailEpoch);
          if (gen != _playGen || !mounted) return;
          if (localWav == null) return _missingPhrase();
          await _playLocalWav(
            localWav,
            loop: false,
            gen: gen,
            clipStartSec: clipStartSec,
            clipEndSec: clipEndSec,
          );
          if (gen != _playGen || !mounted) return;
          setState(() {
            _looping.clear();
            _playingSample.clear();
          });
          return;
        }
        useSectionScoped = false;
        targetPath = basePath;
        url = _signedRefUrl ?? (await _signPath(dio, basePath));
        if (gen != _playGen || !mounted) return;
        url ??= '${dio.options.baseUrl}$basePath';
      }
      final base = useSectionScoped ? 0.0 : section.start;
      final clipStart = Duration(milliseconds: (math.max(0, base + start - leadIn) * 1000).round());
      final clipEnd = Duration(milliseconds: ((base + end) * 1000).round());
      try {
        await _playSegment(url, clipStart: clipStart, clipEnd: clipEnd, loop: false, gen: gen);
      } catch (_) {
        if (gen != _playGen || !mounted) return;
        final resigned = await _signPath(dio, targetPath);
        if (gen != _playGen || !mounted) return;
        if (resigned == null || resigned == url) {
          final fallbackWav = await _fetchNativeSectionWav(dio, detail, section, _detailEpoch);
          if (gen != _playGen || !mounted) return;
          if (fallbackWav == null) rethrow;
          await _playLocalWav(
            fallbackWav,
            loop: false,
            gen: gen,
            clipStartSec: clipStartSec,
            clipEndSec: clipEndSec,
          );
        } else {
          if (useSectionScoped) {
            _signedSampleUrls[section.index] = resigned;
          } else {
            _signedRefUrl = resigned;
          }
          await _playSegment(resigned, clipStart: clipStart, clipEnd: clipEnd, loop: false, gen: gen);
        }
      }
      if (gen != _playGen || !mounted) return;
      setState(() {
        _looping.clear();
        _playingSample.clear();
      });
    } catch (e) {
      if (gen != _playGen || !mounted) return;
      setState(() => _error = ApiClient.describe(e));
    }
  }

  Future<void> _setSpeed(double v) async {
    setState(() => _speed = v);
    try {
      await _samplePlayer.setSpeed(v);
    } catch (_) {}
  }

  String _practicePath(int sectionIndex) {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    return kIsWeb ? 'hue_practice_$sectionIndex.wav' : '${Directory.systemTemp.path}/hue_practice_${sectionIndex}_$stamp.wav';
  }

  Uint8List _metronomeWav(int bpm, {int beats = 4}) {
    const sr = 22050;
    final beatLen = (sr * 60 / (bpm > 0 ? bpm : 60)).round();
    final total = beatLen * beats;
    final data = Int16List(total);
    final tickLen = (sr * 0.07).round();
    for (var b = 0; b < beats; b++) {
      final start = b * beatLen;
      final amp = b == 0 ? 12000 : 9000;
      for (var i = 0; i < tickLen && start + i < total; i++) {
        final env = (1.0 - i / tickLen);
        data[start + i] = (amp * env * math.sin(2 * math.pi * (b == 0 ? 1320.0 : 880.0) * i / sr)).toInt();
      }
    }
    final header = ByteData(44);
    header.setUint32(0, 0x46464952, Endian.little);
    header.setUint32(4, 36 + total * 2, Endian.little);
    header.setUint32(8, 0x45564157, Endian.little);
    header.setUint32(12, 0x20746D66, Endian.little);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, sr, Endian.little);
    header.setUint32(28, sr * 2, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    header.setUint32(36, 0x61746164, Endian.little);
    header.setUint32(40, total * 2, Endian.little);
    final out = BytesBuilder();
    out.add(header.buffer.asUint8List());
    out.add(data.buffer.asUint8List(0, total * 2));
    return out.toBytes();
  }

  double _refF0AtElapsed(LessonSection section, double elapsed) {
    final detail = _detail;
    if (detail == null || detail.contourTimes.isEmpty || detail.contourF0.isEmpty) return 0;
    final targetT = section.start + elapsed;
    var bestDist = 0.25;
    var bestF0 = 0.0;
    final n = math.min(detail.contourTimes.length, detail.contourF0.length);
    for (var i = 0; i < n; i++) {
      final f = detail.contourF0[i];
      if (f <= 0) continue;
      final d = (detail.contourTimes[i] - targetT).abs();
      if (d < bestDist) {
        bestDist = d;
        bestF0 = f;
      }
    }
    return bestF0;
  }

  Future<double?> _readLiveTailF0(String path) async {
    const needBytes = LocalPitch.frameSize * 2;
    RandomAccessFile? raf;
    try {
      raf = await File(path).open();
      final len = await raf.length();
      if (len < 44 + needBytes) return null;
      final raw = len - needBytes;
      final start = raw <= 44 ? 44 : 44 + (((raw - 44) ~/ 2) * 2);
      final readLen = ((len - start) ~/ 2) * 2;
      if (readLen < needBytes) return null;
      await raf.setPosition(start);
      final tail = await raf.read(readLen);
      return LocalPitch.estimateLiveF0(tail);
    } catch (_) {
      return null;
    } finally {
      try {
        await raf?.close();
      } catch (_) {}
    }
  }

  void _startVuPolling([LessonSection? section]) {
    _vuTimer?.cancel();
    _vuTickBusy = false;
    _heardVoice = false;
    _lastVoiceAt = null;
    _livePitch.value = null;
    final epoch = _rec.epoch;
    const period = kIsWeb ? Duration(milliseconds: 200) : Duration(milliseconds: 120);
    _vuTimer = Timer.periodic(period, (_) async {
      if (_vuTickBusy) return;
      _vuTickBusy = true;
      try {
        final amp = await _rec.currentAmplitude();
        if (!mounted || epoch != _rec.epoch) return;
        _vuLevel.value = amp;
        if (_recStartAt != null) {
          _recElapsed.value = DateTime.now().difference(_recStartAt!).inMilliseconds / 1000.0;
        }
        if (section != null && !kIsWeb && _activeRecordPath != null && amp > -42) {
          final hz = await _readLiveTailF0(_activeRecordPath!);
          if (!mounted || epoch != _rec.epoch) return;
          if (hz != null && hz > 0) {
            final refHz = _refF0AtElapsed(section, _recElapsed.value * _recordSpeed);
            final note = LocalPitch.noteLabel(hz);
            final delta = refHz > 0 ? LocalPitch.foldOctaveDiffCents(hz, refHz)?.round() : null;
            _livePitch.value = (hz: hz, note: note, centsDelta: delta);
          } else {
            _livePitch.value = null;
          }
        } else {
          _livePitch.value = null;
        }
        if (_vuLevel.value > -35) {
          _heardVoice = true;
          _lastVoiceAt = DateTime.now();
        } else if (_heardVoice && _lastVoiceAt != null && _recElapsed.value >= 1.2) {
          final quietFor = DateTime.now().difference(_lastVoiceAt!).inMilliseconds;
          if (RecordingController.shouldStopAfterRest(quietFor, _recElapsed.value, section?.duration ?? 0, _recordSpeed) && mounted && _rec.isSectionRecording && epoch == _rec.epoch) {
            _vuTimer?.cancel();
            _livePitch.value = null;
            _activeRecordPath = null;
            _stopActiveRecording();
          }
        }
      } catch (_) {
      } finally {
        _vuTickBusy = false;
      }
    });
  }

  Future<bool> _runCountIn({
    required int bpmVal,
    required int epochAtStart,
    String? lessonAtStart,
  }) async {
    if (!_countIn) return true;
    try {
      final chain = _metroChain.then((_) async {
        try {
          await _metronomePlayer.stop();
          await _metronomePlayer.setAudioSource(await _bytesSource(_metronomeWav(bpmVal)));
        } catch (_) {}
      });
      _metroChain = chain;
      await chain;
      if (!mounted || _rec.epoch != epochAtStart || (lessonAtStart != null && _selected?.id != lessonAtStart)) {
        return false;
      }
      final done = Completer<void>();
      _countInDone = done;
      final sub = _metronomePlayer.playerStateStream.listen((st) {
        if (st.processingState == ProcessingState.completed && !done.isCompleted) {
          done.complete();
        }
      });
      try {
        final safeBpm = bpmVal > 0 ? bpmVal : 60;
        final beatMs = (60000 / safeBpm).round().clamp(100, 2000);
        const beats = 4;
        _countInLeft.value = beats;
        var beatIdx = 0;
        _countInBeatTimer?.cancel();
        _countInBeatTimer = Timer.periodic(Duration(milliseconds: beatMs), (t) {
          if (!mounted || _rec.epoch != epochAtStart) {
            t.cancel();
            if (!done.isCompleted) done.complete();
            return;
          }
          beatIdx++;
          _countInLeft.value = beats - beatIdx > 0 ? beats - beatIdx : 0;
        });
        unawaited(_metronomePlayer.play());
        final est = (240 * 1000 / safeBpm).ceil() + 1500;
        await done.future.timeout(Duration(milliseconds: est), onTimeout: () {});
      } finally {
        _countInBeatTimer?.cancel();
        _countInBeatTimer = null;
        _countInDone = null;
        if (mounted) _countInLeft.value = 0;
        await sub.cancel();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.practiceCountInFail)));
      }
    } finally {
      try {
        await _metronomePlayer.stop();
      } catch (_) {}
    }
    return mounted && _rec.epoch == epochAtStart && (lessonAtStart == null || _selected?.id == lessonAtStart);
  }

  Future<void> _toggleRecord(LessonSection section) async {
    if (_rec.isSectionRecording && _rec.activeSection == section.index) {
      await _stopActiveRecording();
      return;
    }
    if (_rec.isSectionRecording) {
      await _stopActiveRecording();
      if (!mounted) return;
    }
    if (_rec.isScaleRecording) {
      setState(() => _error = strings.practiceBusyScale);
      return;
    }
    if (!_activeTab || RecordingController.anyBusy || _stopUiLock != null) return;
    final epochAtStart = _rec.epoch;
    _rec.arming = true;
    await _stopSamplePlayback();
    if (!mounted || !_activeTab || epochAtStart != _rec.epoch) return;
    final lessonAtStart = _selected?.id;
    setState(() => _countInSection = section.index);
    final granted = await _rec.hasPermission();
    if (!mounted || !_activeTab || epochAtStart != _rec.epoch) return;
    if (!granted) {
      _rec.arming = false;
      if (!mounted) return;
      setState(() {
        _countInSection = null;
        _error = strings.practiceMicDenied;
      });
      return;
    }
    if (!mounted || _selected?.id != lessonAtStart) {
      _rec.arming = false;
      if (mounted) setState(() => _countInSection = null);
      return;
    }
    _recordSpeed = _speed;
    final bpmVal = (((_detail?.bpm ?? 60) * _recordSpeed).round()).clamp(30, 200);
    final ok = await _runCountIn(bpmVal: bpmVal, epochAtStart: epochAtStart, lessonAtStart: lessonAtStart);
    if (epochAtStart != _rec.epoch || !mounted || !_activeTab) return;
    if (!ok) {
      _rec.arming = false;
      if (mounted) setState(() => _countInSection = null);
      return;
    }
    final recPath = _practicePath(section.index);
    final started = await _rec.begin(
      permissionGranted: true,
      mode: RecordingMode.section,
      path: recPath,
      sectionIndex: section.index,
    );
    _rec.arming = false;
    if (!mounted) return;
    if (!started || _selected?.id != lessonAtStart) {
      setState(() => _countInSection = null);
      if (!started) {
        setState(() => _error = strings.practiceMicStartFail);
        return;
      }
      await _rec.stop();
      return;
    }
    _activeRecordPath = recPath;
    setState(() {
      _error = null;
      _takePreview = null;
      _takePreviewNo = null;
      _analyzingPreviewSection = null;
      _countInSection = null;
    });
    _recStartAt = DateTime.now();
    _recElapsed.value = 0;
    _startVuPolling(section);
    final waitSeconds = (section.duration / _recordSpeed) + 12.0;
    final epochForTimer = _rec.epoch;
    _autoStopTimer?.cancel();
    _autoStopTimer = Timer(Duration(seconds: waitSeconds.ceil()), () {
      if (mounted && _rec.isSectionRecording && _rec.activeSection == section.index && _rec.epoch == epochForTimer) {
        _stopActiveRecording();
      }
    });
  }

  _TakeRec? _selectedTakeRec(int sectionIndex) {
    final takes = _takes[sectionIndex];
    if (takes == null || takes.isEmpty) return null;
    final idx = (_selectedTake[sectionIndex] ?? takes.length - 1).clamp(0, takes.length - 1);
    return takes[idx];
  }

  Future<void> _submitPractice(LessonSection section) async {
    if (_phraseLocked) return;
    final epoch = _detailEpoch;
    final detail = _detail;
    if (detail == null) return;
    final selectedTake = _selectedTakeRec(section.index);
    final auth = context.read<AuthService?>();
    final guest = auth?.isGuest == true;
    final history = context.read<HistoryService>();
    final server = context.read<ServerConfig>();
    final takeId = selectedTake?.id ?? ProgressSync.takeId();
    final rawTakeBytes = selectedTake?.bytes;
    final takeNo = selectedTake?.no;
    final path = _recordPaths[section.index];
    if (rawTakeBytes == null && path == null) return;
    final requestedEngine = _effectiveEngine(context);
    final isAi = requestedEngine == _aiEngine;
    final requestedMode = isAi ? 'freestyle' : _practiceMode;
    setState(() {
      _practicingSection = section.index;
      _error = null;
      _errorCanRetry = false;
      _errorOfferClassic = false;
      _errorSection = null;
    });
    try {
      Uint8List bytes;
      if (rawTakeBytes != null) {
        bytes = AudioWavUtils.ensureWavBytes(rawTakeBytes);
      } else if (kIsWeb) {
        bytes = AudioWavUtils.ensureWavBytes(await XFile(path!).readAsBytes());
      } else {
        bytes = AudioWavUtils.ensureWavBytes(await File(path!).readAsBytes());
      }
      final effectiveSpeed = selectedTake?.speed ?? _speed;
      final dio = server.api.dio;
      final api = LessonApi(dio);
      final isBuiltIn = LocalLessonEngine.isBuiltInLesson(detail.id);
      final useOnline = !guest &&
          !isBuiltIn &&
          await ConnectivityGuard.instance.isOnline;

      if (!mounted || epoch != _detailEpoch) return;
      PracticeResult result;
      bool gradedOffline = false;
      if (isAi) {
        if (useOnline && !_aiAvailable) {
          await _refreshAiAvailability();
          if (!mounted || epoch != _detailEpoch) return;
        }
        if (!useOnline || !_aiAvailable) {
          setState(() {
            _aiAvailable = false;
            _error = useOnline ? strings.practiceAiUnavailable : strings.offlineMessage;
            _errorCanRetry = true;
            _errorOfferClassic = true;
            _errorSection = section;
          });
          return;
        }
        try {
          _uploadProgress.value = 0.0;
          result = await api.practiceBytes(
            detail.id,
            section.index,
            bytes,
            speed: effectiveSpeed,
            mode: 'freestyle',
            engine: _aiEngine,
            takeId: takeId,
            onProgress: (sent, total) {
              if (!mounted || epoch != _detailEpoch) return;
              if (total > 0) _uploadProgress.value = (sent / total).clamp(0.0, 1.0);
            },
          );
        } on DioException catch (e) {
          if (!mounted || epoch != _detailEpoch) return;
          if (e.response?.statusCode == 403) {
            await auth?.validateSession(server.baseUrl, dio: dio);
            if (!mounted || epoch != _detailEpoch) return;
            if (auth?.canUseBetaFeatures != true) {
              setState(() {
                _scoringEngine = _classicEngine;
                _practiceMode = _lastClassicMode;
                _syncSelectedResult(section.index, _classicEngine);
                _error = strings.practiceAiBetaRevoked;
                _errorCanRetry = false;
                _errorOfferClassic = false;
                _errorSection = null;
              });
              return;
            }
          }
          setState(() {
            if (e.response?.statusCode == 503 || e.type == DioExceptionType.connectionError) {
              _availabilityRequest++;
              _aiAvailable = false;
            }
            _error = e.response?.statusCode == 429 ? strings.practiceAiBusy : _localizedError(e);
            _errorCanRetry = true;
            _errorOfferClassic = true;
            _errorSection = section;
          });
          return;
        }
      } else if (!useOnline) {
        gradedOffline = true;
        result = await LocalLessonEngine.gradeSection(
          lesson: detail,
          section: section,
          rawBytes: bytes,
          speed: effectiveSpeed,
          mode: requestedMode,
        );
      } else {
        try {
          _uploadProgress.value = 0.0;
          result = await api.practiceBytes(
            detail.id,
            section.index,
            bytes,
            speed: effectiveSpeed,
            mode: requestedMode,
            engine: _classicEngine,
            takeId: takeId,
            onProgress: (sent, total) {
              if (!mounted || epoch != _detailEpoch) return;
              if (total > 0) _uploadProgress.value = (sent / total).clamp(0.0, 1.0);
            },
          );
        } on DioException catch (e) {
          final isNetwork = e.type == DioExceptionType.connectionError ||
              e.type == DioExceptionType.connectionTimeout ||
              e.type == DioExceptionType.receiveTimeout;
          if (!isNetwork) rethrow;
          gradedOffline = true;
          result = await LocalLessonEngine.gradeSection(
            lesson: detail,
            section: section,
            rawBytes: bytes,
            speed: effectiveSpeed,
            mode: requestedMode,
          );
        }
      }
      if (!mounted || epoch != _detailEpoch) return;
      final stillSelectedTake = _selectedTakeRec(section.index)?.no == takeNo;
      setState(() {
        if (!gradedOffline) _offlineMode = false;
        if (takeNo != null) {
          final takeMap = _takeResults[section.index] ?? <int, Map<String, PracticeResult>>{};
          final engMap = takeMap[takeNo] ?? <String, PracticeResult>{};
          engMap[requestedEngine] = result;
          takeMap[takeNo] = engMap;
          _takeResults[section.index] = takeMap;
        }
        if (stillSelectedTake && _effectiveEngine(context) == requestedEngine) {
          _results[section.index] = result;
          _selectedAnchorIndex = null;
        }
      });
      if (guest || isBuiltIn) return;
      if (isAi) {
        if (result.metrics.scoreValid) {
          history.add(
            HistoryEntry(
              id: '${takeId}_${result.metrics.engine}_${result.metrics.engineVersion}_${result.metrics.mode}',
              kind: 'practice',
              title: strings.practiceHistoryPhrase(detail.title, section.index + 1),
              status: 'done',
              at: DateTime.now(),
              score: result.metrics.score,
              sectionIndex: section.index,
              detail: detail.id,
              engine: result.metrics.engine,
              engineVersion: result.metrics.engineVersion,
              mode: result.metrics.mode,
              takeId: takeId,
            ),
          );
          if (result.progressSaved) {
            await _loadProgress(api, detail.id, epoch);
          }
        }
        return;
      }
      history.add(
        HistoryEntry(
          id: takeId,
          kind: 'practice',
          title: strings.practiceHistoryPhrase(detail.title, section.index + 1),
          status: 'done',
          at: DateTime.now(),
          score: result.metrics.score,
          sectionIndex: section.index,
          detail: detail.id,
          engine: _classicEngine,
          engineVersion: result.metrics.engineVersion,
          mode: result.metrics.mode,
          takeId: takeId,
        ),
      );
      if (gradedOffline || !result.progressSaved) {
        final nowIso = DateTime.now().toUtc().toIso8601String();
        await _offlineStore.appendProgress(ProgressEntry(
          takeId: takeId,
          pending: true,
          lessonId: detail.id,
          section: section.index,
          score: result.metrics.score,
          pitchScore: result.metrics.pitchScore,
          rhythmScore: result.metrics.rhythmScore,
          stabilityScore: result.metrics.stabilityScore,
          createdAt: nowIso,
          engine: _classicEngine,
          engineVersion: result.metrics.engineVersion,
          mode: result.metrics.mode,
          scoreValid: result.metrics.scoreValid,
        ));
        final offlineAll = await _offlineStore.loadProgress();
        if (mounted && epoch == _detailEpoch) {
          final merged = ProgressSync.merge(_allProgress, offlineAll);
          setState(() {
            _allProgress = merged;
            _serverProgress = merged.where((e) => e.lessonId == detail.id).toList();
            _serverProgressAvailable = merged.isNotEmpty;
          });
          if (!gradedOffline && !result.progressSaved) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(strings.practiceGradedNotSaved)),
            );
          }
        }
      } else {
        await _loadProgress(api, detail.id, epoch);
      }
    } catch (e) {
      if (mounted && epoch == _detailEpoch) setState(() => _error = _localizedError(e));
    } finally {
      if (mounted && epoch == _detailEpoch) {
        _uploadProgress.value = null;
        setState(() => _practicingSection = null);
      }
    }
  }

  Future<void> _downloadPracticeMidi(PracticeResult result) async {
    if (_downloadingMidi) return;
    setState(() => _downloadingMidi = true);
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final url = '${dio.options.baseUrl}/api/lessons/practice-midi/${result.userMidi}';
      final name = 'luyen_tap_cau${result.sectionIndex + 1}.mid';
      var dl = url;
      try {
        final raw = url.substring(url.indexOf('/api/'));
        final res = await dio.get('/api/music/play-url', queryParameters: {'path': raw});
        final data = res.data;
        if (data is Map && data['url'] is String && (data['url'] as String).isNotEmpty) {
          final signed = data['url'] as String;
          dl = signed.startsWith('http') ? signed : '${dio.options.baseUrl}$signed';
        }
      } catch (_) {}
      if (kIsWeb) {
        triggerDownload(dl, name);
        return;
      }
      var savePath = '${Directory.systemTemp.path}/$name';
      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        try {
          final picked = await FilePicker.platform.saveFile(dialogTitle: strings.saveFileDialog(name), fileName: name);
          if (picked == null) return;
          savePath = picked;
        } catch (_) {}
      }
      await dio.download(dl, savePath);
      final shared = Platform.isAndroid || Platform.isIOS;
      if (shared) {
        await shareDownloadedFile(savePath, name);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(shared ? strings.practiceShared(name) : '${strings.practiceSaved} $savePath')));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = ApiClient.describe(e));
      }
    } finally {
      if (mounted) {
        setState(() => _downloadingMidi = false);
      }
    }
  }

  List<HistoryEntry> _practiceHistory() {
    final detail = _detail;
    final entries = context.watch<HistoryService>().entries;
    return entries.where((e) => e.kind == 'practice' && (detail == null || e.detail == detail.id)).toList();
  }

  String _scalePathTmp() {
    return kIsWeb ? 'hue_scale.wav' : '${Directory.systemTemp.path}/hue_scale.wav';
  }

  Future<void> _toggleScaleRecord() async {
    if (_scaleBusy) return;
    if (_rec.isScaleRecording) {
      await _stopActiveRecording();
      return;
    }
    if (_rec.isSectionRecording) {
      setState(() {
        _scaleError = strings.practiceBusySection;
        _scaleCanRetry = false;
      });
      return;
    }
    if (!_activeTab || RecordingController.anyBusy || _stopUiLock != null) return;
    final epochAtStart = _rec.epoch;
    _rec.arming = true;
    await _stopSamplePlayback();
    if (!mounted || !_activeTab || epochAtStart != _rec.epoch) return;
    setState(() {
      _scaleError = null;
      _scaleCanRetry = false;
    });
    final granted = await _rec.hasPermission();
    if (!mounted || !_activeTab || epochAtStart != _rec.epoch) return;
    if (!granted) {
      _rec.arming = false;
      if (!mounted) return;
      setState(() {
        _scaleError = strings.practiceMicDenied;
        _scaleCanRetry = false;
      });
      return;
    }
    if (!mounted) {
      _rec.arming = false;
      return;
    }
    final ok = await _runCountIn(bpmVal: 60, epochAtStart: epochAtStart);
    if (epochAtStart != _rec.epoch || !mounted || !_activeTab) return;
    if (!ok) {
      _rec.arming = false;
      if (mounted) setState(() {});
      return;
    }
    final started = await _rec.begin(
      permissionGranted: true,
      mode: RecordingMode.scale,
      path: _scalePathTmp(),
    );
    _rec.arming = false;
    if (!mounted) return;
    if (!started) {
      setState(() {
        _scaleError = strings.practiceMicStartFail;
        _scaleCanRetry = false;
      });
      return;
    }
    setState(() {
      _scaleError = null;
      _scaleCanRetry = false;
      _scaleResult = null;
    });
    final recordingEpoch = _rec.epoch;
    _scaleAutoStop = Timer(const Duration(seconds: 18), () {
      if (mounted && _rec.isScaleRecording && _rec.epoch == recordingEpoch) {
        _stopActiveRecording();
      }
    });
  }

  Future<void> _submitScalePractice() async {
    if (_scaleBusy || RecordingController.anyBusy) return;
    final epoch = _detailEpoch;
    final scale = _selectedScale;
    final path = _scalePath;
    if (scale == null || (path == null && _scaleBytes == null)) return;
    final guest = context.read<AuthService?>()?.isGuest == true;
    final history = context.read<HistoryService>();
    final server = context.read<ServerConfig>();
    setState(() {
      _scaleBusy = true;
      _scaleError = null;
      _scaleCanRetry = false;
    });
    try {
      final rawBytes = _scaleBytes ??
          (kIsWeb ? await XFile(path!).readAsBytes() : await File(path!).readAsBytes());
      final bytes = AudioWavUtils.ensureWavBytes(rawBytes);
      final dio = server.api.dio;
      final api = LessonApi(dio);
      final useOnline = !guest &&
          await ConnectivityGuard.instance.isOnline;

      if (!mounted || epoch != _detailEpoch) return;
      ScalePractice result;
      if (!useOnline) {
        result = await LocalScaleEngine.practiceScale(
          scale.id,
          bytes,
          transpose: _scaleTranspose,
        );
      } else {
        try {
          result = await api.scalePracticeBytes(scale.id, bytes, transpose: _scaleTranspose);
        } on DioException catch (e) {
          final isNetwork = e.type == DioExceptionType.connectionError ||
              e.type == DioExceptionType.connectionTimeout ||
              e.type == DioExceptionType.receiveTimeout;
          if (!isNetwork) rethrow;
          result = await LocalScaleEngine.practiceScale(
            scale.id,
            bytes,
            transpose: _scaleTranspose,
          );

        }
      }
      if (!mounted || epoch != _detailEpoch) return;
      setState(() => _scaleResult = result);
      if (guest) return;
      history.add(
            HistoryEntry(
              id: HistoryService.newId(),
              kind: 'practice',
              title: strings.practiceHistoryScale(scale.name),
              status: 'done',
              at: DateTime.now(),
              score: result.score,
              detail: 'scale:${scale.id}',
            ),
          );
    } catch (e) {
      if (mounted && epoch == _detailEpoch) {
        setState(() {
          _scaleError = _localizedError(e);
          _scaleCanRetry = true;
        });
      }
    } finally {
      if (mounted && epoch == _detailEpoch) setState(() => _scaleBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    strings = context.watch<LocaleProvider>().strings;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_loadingLessons)
          const Column(
            children: [
              SkeletonLoader(height: 88, margin: EdgeInsets.only(bottom: AppSpacing.sm)),
              SkeletonLoader(height: 88, margin: EdgeInsets.only(bottom: AppSpacing.sm)),
              SkeletonLoader(height: 88, margin: EdgeInsets.only(bottom: AppSpacing.sm)),
            ],
          )
        else if (_lessons.isEmpty)
          EmptyState(
            icon: HueIcons.school,
            title: strings.practiceNoLessons,
          )
        else ...[
          DropdownButtonFormField<Lesson>(
            key: ValueKey(_selected?.id ?? ''),
            initialValue: _lessons.where((l) => l.id == _selected?.id).firstOrNull,
            isExpanded: true,
            decoration: InputDecoration(labelText: strings.practicePickLesson, border: const OutlineInputBorder()),
            items: [
              for (final l in _lessons)
                DropdownMenuItem(value: l, child: Text(
                  l.lyricsOnly ? '${strings.lyricsOnlyLabel} · ${l.title}' : l.title,
                  overflow: TextOverflow.ellipsis,
                )),
            ],
            onChanged: _phraseLocked || _scaleBusy ? null : (l) {
              if (l != null) _openLesson(l);
            },
          ),
          if (_selected == null) ...[
            const SizedBox(height:AppSpacing.sm),
            Text(strings.learningTip),
            for(final candidate in _lessons.where((lesson)=>!lesson.lyricsOnly).take(1))
              Align(alignment:Alignment.centerLeft,child:TextButton.icon(
                icon:const HueIcon(HueIcons.headphones,size:18),
                label:Text('${strings.startFirstPhrase} · ${candidate.title}',maxLines:2,overflow:TextOverflow.ellipsis),
                onPressed:_phraseLocked ? null : ()=>_listenFirst(candidate),
              )),
          ],
          if (_offlineMode)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                strings.practiceOfflineModeBadge,
                style: TextStyle(fontSize: AppFontSize.xs, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          if (_selected != null) _buildLessonHeader(),
        ],
        if (_loadError != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: ErrorPanel(message: _loadError!, onRetry: _loadLessons),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ErrorPanel(message: _error!),
                if (_errorCanRetry || _errorOfferClassic) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      if (_errorCanRetry && _errorSection != null)
                        OutlinedButton.icon(
                          icon: const HueIcon(HueIcons.refresh, size: 16),
                          label: Text(strings.practiceRetryBtn),
                          onPressed: _phraseLocked ? null : () => _submitPractice(_errorSection!),
                        ),
                      if (_errorOfferClassic)
                        TextButton(
                          onPressed: _phraseLocked
                              ? null
                              : () => _selectScoringEngine(_classicEngine, section: _errorSection),
                          child: Text(strings.practiceSwitchToClassic),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        if (_loadingDetail)
          const Padding(padding: EdgeInsets.all(AppSpacing.lg), child: Center(child: CircularProgressIndicator())),
        if (_detail != null) ...[
          if (_detail!.sections.isEmpty)
            _textOnlyLesson(_detail!)
          else ...[
            _buildPracticeToolbar(),
            _buildSectionCard(_detail!.sections[_phrase.clamp(0, _detail!.sections.length - 1)]),
            const SizedBox(height: 12),
            _buildProgressCard(),
          ],
        ],
        if (_scales.isNotEmpty) ...[
          const SizedBox(height: 12),
          ScalePracticeCard(
            scales: _scales,
            selected: _selectedScale,
            onChanged: (s) => setState(() {
              _selectedScale = s;
              _scaleResult = null;
              _scaleError = null;
              _scaleCanRetry = false;
              _scalePath = null;
              _scaleBytes = null;
            }),
            recording: _rec.isScaleRecording,
            onToggleRecord: _toggleScaleRecord,
            busy: _scaleBusy,
            arming: _rec.arming || _rec.isSectionRecording,
            countInLeft: _countInLeft,
            errorMessage: _scaleError,
            onRetryError: (_scaleCanRetry && _scalePath != null && !_scaleBusy && !_rec.isScaleRecording && !_rec.arming)
                ? _submitScalePractice
                : null,
            onSubmit: _submitScalePractice,
            recordPath: _scalePath,
            result: _scaleResult,
            transpose: _scaleTranspose,
            isOffline: _offlineMode,
            scaleReferenceBytes: _cachedScaleRefBytes(),
            onTransposeChanged: (v) => setState(() {
                _scaleTranspose = v;
                _scaleResult = null;
                _scaleError = null;
                _scaleCanRetry = false;
              }),
            ),
            if (!_rec.isScaleRecording && !_rec.isSectionRecording && !_rec.arming && _scaleResult != null && _scaleBytes != null) ...[
              const SizedBox(height: 8),
              AudioPlayerBar(bytes: _scaleBytes),
            ],
          ],
        ]),
    );
  }

  Uint8List? _cachedScaleRefBytes() {
    if (_selectedScale == null) return null;
    if (!_offlineMode && context.read<AuthService?>()?.isGuest != true) return null;
    if (!LocalScaleEngine.listScales().any((s) => s.id == _selectedScale!.id)) return null;
    final key = '${_selectedScale!.id}_$_scaleTranspose';
    if (_offlineScaleCacheKey == key && _offlineScaleRefBytes != null) {
      return _offlineScaleRefBytes;
    }
    _offlineScaleCacheKey = key;
    _offlineScaleRefBytes = LocalScaleEngine.referenceWav(
      _selectedScale!.id,
      transpose: _scaleTranspose,
    );
    return _offlineScaleRefBytes;
  }

  Widget _textOnlyLesson(LessonDetail detail) {
    final text = [detail.ornamentedLyrics, detail.plainLyrics, detail.lyrics]
        .map((line) => line.trim()).where((line) => line.isNotEmpty).firstOrNull;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(text == null ? strings.noLyricsYet : strings.practiceTextOnly),
        if (text != null) ...[
          TextButton.icon(onPressed: _showSongText, icon: const HueIcon(HueIcons.menuBook), label: Text(strings.allLyrics)),
          SelectableText(text, style: TextStyle(height: 1.65, fontSize: _lyricSize)),
        ],
      ]),
    );
  }

  Widget _buildPracticeToolbar() {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(strings.practiceSlowSpeed, style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant)),
            for (final v in const [0.5, 0.75, 1.0])
              ChoiceChip(
                materialTapTargetSize: MaterialTapTargetSize.padded,
                visualDensity: VisualDensity.standard,
                label: Text('${v}x', style: const TextStyle(fontSize: AppFontSize.xs)),
                selected: _speed == v,
                onSelected: _phraseLocked ? null : (_) => _setSpeed(v),
              ),
            Switch(
              value: _countIn,
              onChanged: (v) => setState(() => _countIn = v),
            ),
            Text(
              strings.practiceCountInLabel(_detail?.bpm != null ? "(${_detail!.bpm!.toStringAsFixed(0)} BPM)" : ""),
              style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
            ),
            Text(
              strings.practiceSilenceStopHint,
              style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
            ),
            Switch(
              value: _autoGrade,
              onChanged: (v) => setState(() => _autoGrade = v),
            ),
            Text(
              strings.practiceAutoGrade,
              style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _listenFirst(Lesson lesson) async {
    if (_phraseLocked || _loadingDetail) return;
    await _openLesson(lesson);
    final d = _detail;
    if (!mounted || d == null || d.id != lesson.id || d.sections.isEmpty || _phraseLocked || !_activeTab) return;
    await _toggleSample(d.sections.first);
  }

  Widget _buildLessonHeader() {
    final d = _detail;
    final sel = _selected!;
    final guest = context.read<AuthService?>()?.isGuest == true;
    final guestCanDownload =
        d != null && d.sections.isNotEmpty && d.sections.every(_hasPublicPracticeClip);
    final canDownloadOffline = (!kIsWeb || guestCanDownload) &&
        d != null &&
        !LocalLessonEngine.isBuiltInLesson(d.id) &&
        !_offlineMode &&
        d.sections.isNotEmpty;
    final allCached =
        d != null &&
        !LocalLessonEngine.isBuiltInLesson(d.id) &&
        d.sections.isNotEmpty &&
        _offlineCachedSections >= d.sections.length;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (sel.type.isNotEmpty) Chip(label: Text(sel.type, style: const TextStyle(fontSize: AppFontSize.xs))),
          if (sel.modeSystem.isNotEmpty) Chip(label: Text(strings.lessonModeChip(sel.modeSystem), style: const TextStyle(fontSize: AppFontSize.xs))),
          if (sel.bpm != null) Chip(label: Text('${sel.bpm!.toStringAsFixed(0)} BPM', style: const TextStyle(fontSize: AppFontSize.xs))),
          if (d != null && d.sections.isNotEmpty) Chip(label: Text(strings.lessonSectionCount(d.sections.length), style: const TextStyle(fontSize: AppFontSize.xs))),
          if (d != null && d.sections.isNotEmpty) Text(sel.hasOrnaments ? strings.ornamentSkill : strings.pitchBasics),
          if (d != null && LocalLessonEngine.isBuiltInLesson(d.id))
            Text(strings.simulatedGuide)
          else if (d != null && guestCanDownload) Text(strings.phraseRecording)
          else if (d != null && d.sections.isNotEmpty && d.sections.every((s)=>s.hasSample)) Text(strings.sampleRecording),
          if(d?.pitchSource == 'vocal') Text(strings.referenceVocal),
          if(d?.pitchSource == 'mix') Text(strings.referenceMix),
          if (d != null && _offlineCachedSections > 0 && !allCached)
            Text(strings.savedPhraseCount(_offlineCachedSections,d.sections.length)),
          if (d != null && _offlineCachedSections > 0 && !_downloadingOffline)
            TextButton(onPressed: _phraseLocked ? null : () => _removeDownload(d), child: Text(strings.removeLessonDownload)),
          if (d != null && !LocalLessonEngine.isBuiltInLesson(d.id))
            if (guest && !guestCanDownload && canDownloadOffline)
              Text(strings.signInForLessonDownload, style: Theme.of(context).textTheme.bodySmall)
            else if (_downloadingOffline)
              Chip(
                avatar: const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                label: Text(
                  strings.practiceDownloadingOffline(_offlineDownDone, _offlineDownTotal),
                  style: const TextStyle(fontSize: AppFontSize.xs),
                ),
              )
            else if (allCached)
              Chip(
                avatar: HueIcon(HueIcons.checkCircle, size: 16, color: AppTheme.statusReadable(context, AppStatusKind.success)),
                label: Text(
                  strings.practiceOfflineAudioReady(d.sections.length),
                  style: const TextStyle(fontSize: AppFontSize.xs),
                ),
              )
            else if (canDownloadOffline)
              OutlinedButton.icon(
                icon: const HueIcon(HueIcons.download, size: 16, decorative: true),
                label: Text(_needsUpdate ? strings.savedLessonUpdate : strings.practiceDownloadOfflineBtn, style: const TextStyle(fontSize: AppFontSize.xs)),
                onPressed: _downloadLessonOffline,
              ),
        ],
      ),
    );
  }

  bool get _phraseLocked => _rec.isScaleRecording || _rec.isSectionRecording || _rec.arming || _countInSection != null || _practicingSection != null;

  Future<void> _choosePhrase(int index) async {
    final detail = _detail;
    if (_phraseLocked || detail == null || index < 0 || index >= detail.sections.length || index == _phrase) return;
    await _stopSamplePlayback();
    if (!mounted || detail != _detail || _phraseLocked) return;
    setState(() {
      _phrase = index;
      _takePreview = null;
      _selectedAnchorIndex = null;
    });
  }

  Widget _phrasePicker(LessonSection section) {
    final sections = _detail!.sections;
    return Row(children: [
      IconButton(
        tooltip: MaterialLocalizations.of(context).previousPageTooltip,
        icon: const HueIcon(HueIcons.chevronLeft, decorative: true),
        onPressed: _phraseLocked || _phrase == 0 ? null : () => _choosePhrase(_phrase - 1),
      ),
      Expanded(
        child: DropdownButton<int>(
          value: _phrase,
          isExpanded: true,
          alignment: Alignment.center,
          items: [
            for (final (index, item) in sections.indexed)
              DropdownMenuItem(
                value: index,
                child: Text('${strings.practiceSentence} ${item.index + 1} / ${sections.length}   ·   ${item.start.round()}–${item.end.round()} s',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _phraseLocked ? null : (i) { if (i != null) _choosePhrase(i); },
        ),
      ),
      if (section.hasSample) HueIcon(HueIcons.recordVoiceOver, size: 18, color: AppTheme.goldReadable(context)),
      IconButton(
        tooltip: MaterialLocalizations.of(context).nextPageTooltip,
        icon: const HueIcon(HueIcons.chevronRight, decorative: true),
        onPressed: _phraseLocked || _phrase + 1 == sections.length ? null : () => _choosePhrase(_phrase + 1),
      ),
    ]);
  }

  void _showSongText() {
    final detail = _detail!;
    final plain = detail.plainLyrics.trim();
    final ornamented = detail.ornamentedLyrics.trim();
    final both = plain.isNotEmpty && ornamented.isNotEmpty && plain != ornamented;
    var useOrnaments = ornamented.isNotEmpty;
    final fallback = detail.lyrics.trim().isNotEmpty ? detail.lyrics : detail.sections.map((s) => s.lyrics).join('\n');
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(builder: (context, refresh) {
        final text = useOrnaments ? ornamented : plain.isNotEmpty ? plain : fallback;
        return Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(detail.title, style: Theme.of(context).textTheme.headlineSmall)),
              const CloseButton(),
            ]),
            if (both)
              Wrap(spacing: AppSpacing.sm, children: [
                for (final use in [false, true])
                  ChoiceChip(label: Text(use ? strings.lyricsTabOrnament : strings.lyricsTabPlain),
                    selected: use == useOrnaments, onSelected: (_) => refresh(() => useOrnaments = use)),
              ]),
            Flexible(child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: SelectableText(text.trim().isEmpty ? strings.noLyricsYet : text,
                style: TextStyle(height: 1.7, fontSize: _lyricSize)),
            )),
          ]),
        );
      }),
    );
  }

  Widget _phraseLyrics(LessonSection section) {
    final scheme = Theme.of(context).colorScheme;
    final sections = _detail!.sections;
    final lines = section.lyrics.split('\n').where((line) => line.trim().isNotEmpty).toList();
    final recording = _rec.isSectionRecording && _rec.activeSection == section.index;
    final playing = _playingSample[section.index] == true || _looping[section.index] == true;
    final synced = lines.length == section.lineTimes.length && lines.isNotEmpty;
    final neighbors = <int>[_phrase - 1, _phrase + 1];
    Widget neighbor(int index) {
      if (index < 0 || index >= sections.length) return const SizedBox.shrink();
      final label = sections[index].lyrics.trim();
      if (label.isEmpty) return const SizedBox.shrink();
      return Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
        style: TextStyle(fontSize: AppFontSize.lg, color: scheme.onSurfaceVariant, height: 1.7));
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(color: AppTheme.lyricsSurface(context), borderRadius: BorderRadius.circular(AppRadius.sm)),
      child: Column(children: [
        neighbor(neighbors.first),
        AnimatedBuilder(
          animation: Listenable.merge([_recElapsed, _samplePos]),
          builder: (context, _) {
            final pos = (recording ? _recElapsed.value * _recordSpeed : _samplePos.value) + section.start;
            final active = synced && (recording || playing)
                ? section.lineTimes.indexWhere((t) => t.start <= pos && pos < t.end)
                : -1;
            return Column(children: [
              if (lines.isEmpty) Text(strings.noLyricsYet),
              for (final (i, line) in lines.indexed)
                Text(line,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    height: 1.65, fontSize: _lyricSize,
                    color: i == active ? scheme.primary : scheme.onSurface,
                    fontWeight: i == active ? FontWeight.w700 : FontWeight.w500,
                    decoration: i == active ? TextDecoration.underline : null,
                  )),
            ]);
          },
        ),
        neighbor(neighbors.last),
        Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            TextButton.icon(onPressed: recording ? null : _showSongText, icon: const HueIcon(HueIcons.menuBook, decorative: true), label: Text(strings.allLyrics)),
            for (final delta in [-2, 2])
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _lyricSize + delta < 15 || _lyricSize + delta > 27 ? null : () => setState(() => _lyricSize += delta),
                child: Text(delta < 0 ? 'A−' : 'A+', semanticsLabel: delta < 0 ? strings.lyricsFontDecrease : strings.lyricsFontIncrease),
              ),
          ]),
      ]),
    );
  }

  Widget _buildSectionCard(LessonSection section) {
    final video = _needsVideoFor(section);
    final matchedVideo = video && _detail!.practiceVideoId.isNotEmpty;
    final canPlay = kIsWeb
        ? LocalLessonEngine.isBuiltInLesson(_detail!.id) || _webPhrasePath(section).isNotEmpty
        : !video || matchedVideo || _detail!.referenceVideoId.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;
    final canUseAi = _canUseAiPreview(context);
    final effectiveEngine = _effectiveEngine(context, listen: true);
    final isAiSelected = effectiveEngine == _aiEngine;
    final selectedRec = _selectedTakeRec(section.index);
    final storedForEngine = selectedRec == null
        ? null
        : _takeResults[section.index]?[selectedRec.no]?[effectiveEngine];
    final fallbackResult = _results[section.index];
    final result = storedForEngine ??
        (selectedRec == null && fallbackResult?.metrics.engine == effectiveEngine ? fallbackResult : null);
    final recorded = _takes[section.index]?.isNotEmpty == true || _recordPaths.containsKey(section.index);
    return Card(
      margin: const EdgeInsets.only(top: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            _phrasePicker(section),
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(builder: (context, bounds) {
              final actions = Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ValueListenableBuilder<int>(
                  valueListenable: _countInLeft,
                  builder: (context, countLeft, _) {
                    final sectionRecording = _rec.isSectionRecording && _rec.activeSection == section.index;
                    final counting = countLeft > 0;
                    return FilledButton.icon(
                      icon: HueIcon(sectionRecording ? HueIcons.stop : HueIcons.mic, size: 16, decorative: true),
                      label: Text(
                        sectionRecording
                            ? strings.practiceStopRecord
                            : counting
                                ? strings.practiceCountingIn(countLeft)
                                : strings.practiceRecord,
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: sectionRecording ? AppTheme.statusReadable(context, AppStatusKind.danger) : null,
                        foregroundColor: sectionRecording ? scheme.onError : null,
                      ),
                      onPressed: !sectionRecording && (counting || _phraseLocked) ? null : () => _toggleRecord(section),
                    );
                  },
                ),
                if (canPlay)
                  OutlinedButton.icon(
                    icon: HueIcon(video ? HueIcons.smartDisplay : (_looping[section.index] == true ? HueIcons.stop : HueIcons.headphones),
                        size: 16, decorative: true),
                    label: Text(video
                        ? (matchedVideo ? strings.practiceVideo : strings.practiceOtherVideo)
                        : (_looping[section.index] == true ? strings.practiceStopSample : strings.practiceListenLoop)),
                    onPressed: _phraseLocked ? null : () => _toggleSample(section),
                  ),
                if (kIsWeb && !canPlay)
                  Text(strings.practiceWebUnavailable, style: Theme.of(context).textTheme.bodySmall),
                if (video && !matchedVideo)
                  Text(strings.practiceNativeLogin, style: Theme.of(context).textTheme.bodySmall),
                if (section.hasSample && context.read<AuthService?>()?.isGuest != true)
                  OutlinedButton.icon(
                    icon: HueIcon(_playingSample[section.index] == true ? HueIcons.stop : HueIcons.recordVoiceOver, size: 16, decorative: true),
                    label: Text(_playingSample[section.index] == true ? strings.practiceStopSample : strings.practiceListenSample),
                    style: OutlinedButton.styleFrom(foregroundColor: AppTheme.goldReadable(context)),
                    onPressed: _phraseLocked ? null : () => _toggleMasterSample(section),
                  ),
                ValueListenableBuilder<int>(
                  valueListenable: _countInLeft,
                  builder: (context, countLeft, _) {
                    return CommonButton(
                      label: strings.practiceGrade,
                      loading: _practicingSection == section.index,
                      onPressed: recorded && !_phraseLocked && countLeft == 0
                          ? () => _submitPractice(section)
                          : null,
                    );
                  },
                ),
                if (recorded && result != null)
                  OutlinedButton.icon(
                    icon: const HueIcon(HueIcons.refresh, size: 16),
                    label: Text(strings.practiceRegrade),
                    onPressed: _phraseLocked ? null : () => _submitPractice(section),
                  ),
                if (recorded && result != null && canUseAi && (isAiSelected || _aiAvailable))
                  OutlinedButton.icon(
                    icon: const HueIcon(HueIcons.autoAwesome, size: 16),
                    label: Text(isAiSelected ? strings.practiceRegradeWithClassic : strings.practiceRegradeWithAi),
                    onPressed: _phraseLocked
                        ? null
                        : () => _regradeWithEngine(section, isAiSelected ? _classicEngine : _aiEngine),
                  ),
                if (result?.userMidi.isNotEmpty == true)
                  OutlinedButton.icon(
                    icon: const HueIcon(HueIcons.musicNote, size: 16),
                    label: Text(strings.practiceMidiBtn),
                    onPressed: _downloadingMidi ? null : () => _downloadPracticeMidi(result!),
                  ),
                if (canUseAi) ...[
                  const SizedBox(width: 4),
                  Text(strings.practiceEngineLabel, style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant)),
                  ChoiceChip(
                    label: Text(strings.practiceEngineClassic, style: const TextStyle(fontSize: AppFontSize.xs)),
                    selected: effectiveEngine == _classicEngine,
                    onSelected: _phraseLocked ? null : (_) => _selectScoringEngine(_classicEngine, section: section),
                  ),
                  ChoiceChip(
                    label: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: math.max(120.0, bounds.maxWidth - 48.0)),
                      child: Text(
                        strings.practiceEngineAi,
                        style: const TextStyle(fontSize: AppFontSize.xs),
                        softWrap: true,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    selected: isAiSelected,
                    onSelected: _phraseLocked || !_aiAvailable
                        ? null
                        : (_) => _selectScoringEngine(_aiEngine, section: section),
                  ),
                  if (!_aiAvailable) ...[
                    Text(strings.practiceAiUnavailable, style: const TextStyle(fontSize: AppFontSize.xs)),
                    IconButton(
                      tooltip: strings.practiceCheckEngine,
                      icon: const HueIcon(HueIcons.refresh, size: 18),
                      onPressed: _phraseLocked ? null : _refreshAiAvailability,
                    ),
                  ],
                ],
                const SizedBox(width: 4),
                if (isAiSelected)
                  Chip(
                    avatar: const HueIcon(HueIcons.autoAwesome, size: 14),
                    label: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: math.max(120.0, bounds.maxWidth - 72.0)),
                      child: Text(
                        strings.practiceEngineAiMeta,
                        style: const TextStyle(fontSize: AppFontSize.xs),
                        softWrap: true,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                else ...[
                  ChoiceChip(
                    label: Text(strings.practiceModeStandard,
                        style: const TextStyle(fontSize: AppFontSize.xs)),
                    selected: _practiceMode == 'standard',
                    onSelected: _phraseLocked ? null : (_) => setState(() => _practiceMode = 'standard'),
                  ),
                  ChoiceChip(
                    label: Text(strings.practiceModeFreestyle,
                        style: const TextStyle(fontSize: AppFontSize.xs)),
                    selected: _practiceMode == 'freestyle',
                    onSelected: _phraseLocked ? null : (_) => setState(() => _practiceMode = 'freestyle'),
                  ),
                ],
              ],
            );
              final lyrics = _phraseLyrics(section);
              if (bounds.maxWidth >= 520 && MediaQuery.textScalerOf(context).scale(16) <= 20) {
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 3, child: lyrics),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(flex: 2, child: actions),
                ]);
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                lyrics, const SizedBox(height: AppSpacing.md), actions,
              ]);
            }),
            if (_practicingSection == section.index)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: ValueListenableBuilder<double?>(
                  valueListenable: _uploadProgress,
                  builder: (context, prog, _) => LinearProgressIndicator(
                    value: prog,
                    minHeight: 6,
                    color: scheme.primary,
                    backgroundColor: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                ),
              ),
            if (_detail?.contourF0.isNotEmpty ?? false) ...[
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(strings.practiceGuideTitle, style: Theme.of(context).textTheme.labelLarge),
                leading: const HueIcon(HueIcons.musicNote, decorative: true),
                initiallyExpanded: MediaQuery.sizeOf(context).height >= 600,
                children: [_buildSectionGuide(section)],
              ),
              const SizedBox(height: 8),
            ],
            if (_rec.isSectionRecording && _rec.activeSection == section.index) ...[
            RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: _vuLevel,
                builder: (context, vu, _) => Row(
                  children: [
                    HueIcon(HueIcons.recordDot, color: AppTheme.statusReadable(context, AppStatusKind.danger), size: 12),
                    const SizedBox(width: 6),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: ((vu + 60) / 60).clamp(0.0, 1.0),
                        minHeight: 8,
                        color: scheme.primary,
                        backgroundColor: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(child:Text(vu > -2 ? (strings.micTooLoud) :
                        vu < -45 && _recElapsed.value > 1.5 ? (strings.micTooQuiet) : '${vu.toStringAsFixed(0)} dB', style: const TextStyle(fontSize: AppFontSize.xs))),
                  ],
                ),
              ),
            ),
            if (!kIsWeb) ...[
              const SizedBox(height: 6),
              ValueListenableBuilder<({double hz, String? note, int? centsDelta})?>(
                valueListenable: _livePitch,
                builder: (context, live, _) {
                  final Color toneColor;
                  final String msg;
                  if (live == null || live.note == null) {
                    toneColor = scheme.onSurfaceVariant;
                    msg = strings.practiceLiveCoachListening;
                  } else {
                    final delta = live.centsDelta;
                    if (delta != null) {
                      final absDelta = delta.abs();
                      toneColor = absDelta <= 35
                          ? AppTheme.statusReadable(context, AppStatusKind.success)
                          : absDelta <= 75
                              ? AppTheme.statusReadable(context, AppStatusKind.warning)
                              : AppTheme.statusReadable(context, AppStatusKind.danger);
                      msg = strings.practiceLiveCoachInTune(live.note!, live.hz, delta);
                    } else {
                      toneColor = AppTheme.goldReadable(context);
                      msg = strings.practiceLiveCoachNoteOnly(live.note!, live.hz);
                    }
                  }
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: toneColor.withAlpha(24),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Row(
                      children: [
                        HueIcon(HueIcons.waves, size: 14, color: toneColor),
                        const SizedBox(width: 6),
                        Text(
                          '${strings.practiceLiveCoachLabel}: ',
                          style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
                        ),
                        Expanded(
                          child: Text(
                            msg,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: AppFontSize.xs, fontWeight: FontWeight.w600, color: toneColor),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            ],
            if (recorded && _takes[section.index]?.isNotEmpty == true) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (var i = 0; i < _takes[section.index]!.length; i++)
                    ChoiceChip(
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      visualDensity: VisualDensity.standard,
                      label: Text(strings.practiceTakeChip(_takes[section.index]![i].no),
                          style: const TextStyle(fontSize: AppFontSize.xs)),
                      selected: (_selectedTake[section.index] ?? 0) == i,
                      onSelected: (_) => setState(() {
                        _selectedTake[section.index] = i;
                        _syncSelectedResult(section.index, effectiveEngine);
                      }),
                    ),
                ],
              ),
              _buildTakeScoreRow(section),
              if (!_rec.isScaleRecording && !_rec.isSectionRecording && !_rec.arming)
                AudioPlayerBar(bytes: _selectedTakeRec(section.index)?.bytes),
            ] else if (recorded && _recordPaths[section.index] != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  HueIcon(HueIcons.replay, size: 14, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      strings.practiceReplayTake,
                      style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
              if (kIsWeb)
                AudioPlayerBar(url: _recordPaths[section.index])
              else
                AudioPlayerBar(filePath: _recordPaths[section.index]),
            ],
            if (_takePreview != null && recorded && result == null && _previewTakeMatches(section)) _buildTakePreview(section),
            if (_analyzingPreviewSection == section.index && recorded && result == null) _buildAnalyzingRow(),
            if (recorded && result == null && _practicingSection != section.index)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(strings.practiceRecorded, style: const TextStyle(fontSize: AppFontSize.sm)),
              ),
            if (result != null) ...[
              const Divider(height: 20),
              if (result.metrics.isAiPreview)
                _buildAiResultView(result, section)
              else ...[
                _buildResultSummary(result, section),
                const SizedBox(height: 8),
                OverlayPitchChart(result: result),
                _buildWordScore(result, section),
                if (result.notes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final n in result.notes)
                        Tooltip(
                          message: _noteTooltip(n),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(AppRadius.xl),
                            onTap: n.refEnd > n.refStart ? () => _playRefSegment(n.refStart, n.refEnd, section) : null,
                            child: Chip(
                              backgroundColor: _verdictColor(n.verdictCode),
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (n.errCents != null && (n.verdictCode == 'off' || n.verdictCode == 'octave' || n.verdictCode == 'minor'))
                                    HueIcon(n.errCents! > 0 ? HueIcons.arrowUpward : HueIcons.arrowDownward, size: 11, color: scheme.onSurfaceVariant),
                                  if (n.verdictCode == 'ok' && n.vibrato) HueIcon(HueIcons.waves, size: 11, color: scheme.onSurfaceVariant),
                                  const SizedBox(width: 3),
                                  Text(
                                    n.verdictCode == 'unclear' || n.errCents == null
                                        ? _verdictLabel(n.verdictCode)
                                        : '${n.errCents! > 0 ? '+' : ''}${n.errCents!.toStringAsFixed(0)}c',
                                    style: const TextStyle(fontSize: AppFontSize.xs),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ],
            ],
            ),
            if (_countInSection == section.index)
              Positioned.fill(
                child: ValueListenableBuilder<int>(
                  valueListenable: _countInLeft,
                  builder: (context, countLeft, _) {
                    if (countLeft <= 0) return const SizedBox.shrink();
                    final digit = Text(
                      '$countLeft',
                      style: TextStyle(
                        fontFamily: AppTheme.displayFontFamily,
                        fontSize: AppFontSize.display,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.goldReadable(context),
                      ),
                    );
                    final disableAnimations = MediaQuery.of(context).disableAnimations;
                    return ColoredBox(
                      color: scheme.surface.withValues(alpha: 0.72),
                      child: Center(
                        child: Container(
                          width: 96,
                          height: 96,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: AppTheme.goldReadable(context), width: 1.4),
                          ),
                          child: disableAnimations
                              ? digit
                              : TweenAnimationBuilder<double>(
                                  key: ValueKey<int>(countLeft),
                                  tween: Tween<double>(begin: 0.86, end: 1),
                                  duration: AppMotion.fast,
                                  curve: AppMotion.emphasized,
                                  builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                                  child: digit,
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Color _verdictColor(String code) {
    final alpha = code == 'octave' ? 70 : 40;
    switch (practiceVerdictKind(code)) {
      case AppStatusKind.success:
        return AppTheme.statusReadable(context, AppStatusKind.success).withAlpha(alpha);
      case AppStatusKind.warning:
        return AppTheme.statusReadable(context, AppStatusKind.warning).withAlpha(alpha);
      case AppStatusKind.danger:
        return AppTheme.statusReadable(context, AppStatusKind.danger).withAlpha(alpha);
      case AppStatusKind.info:
        return Theme.of(context).colorScheme.onSurfaceVariant.withAlpha(40);
    }
  }

  String _verdictLabel(String code) {
    switch (code) {
      case 'ok':
        return strings.verdictOk;
      case 'minor':
        return strings.verdictMinor;
      case 'off':
        return strings.verdictOff;
      case 'octave':
        return strings.verdictOctave;
      default:
        return strings.verdictUnclear;
    }
  }

  String _noteTooltip(PracticeNote n) {
    final hint = noteHintText(n.hintCodes, n.errCents, n.onsetErrMs, n.vibrato, n.hint, strings);
    if (hint.isNotEmpty) return '${_verdictLabel(n.verdictCode)}: $hint';
    return _verdictLabel(n.verdictCode);
  }

  bool _previewTakeMatches(LessonSection section) {
    final takes = _takes[section.index];
    if (takes == null || takes.isEmpty || _takePreviewNo == null) return false;
    final idx = (_selectedTake[section.index] ?? takes.length - 1).clamp(0, takes.length - 1);
    return takes[idx].no == _takePreviewNo;
  }

  Widget _buildAnalyzingRow() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        children: [
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 6),
          Text(strings.practiceAnalyzingPreview, style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildTakeScoreRow(LessonSection section) {
    final allTakeResults = _takeResults[section.index];
    if (allTakeResults == null || allTakeResults.isEmpty) return const SizedBox.shrink();
    final effectiveEngine = _effectiveEngine(context, listen: true);
    final filtered = <int, PracticeResult>{};
    for (final entry in allTakeResults.entries) {
      final res = entry.value[effectiveEngine];
      if (res != null) filtered[entry.key] = res;
    }
    if (filtered.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final entries = filtered.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final validEntries = entries.where((e) => e.value.metrics.scoreValid).toList();
    final bestKey = validEntries.isEmpty
        ? null
        : validEntries.reduce((a, b) => a.value.metrics.score >= b.value.metrics.score ? a : b).key;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Wrap(
        spacing: 10,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(strings.practiceCompareTakes, style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant)),
          for (final e in entries)
            InkWell(
              borderRadius: BorderRadius.circular(AppRadius.xs),
              onTap: () => setState(() {
                final takes = _takes[section.index];
                if (takes != null) {
                  final idx = takes.indexWhere((t) => t.no == e.key);
                  if (idx >= 0) _selectedTake[section.index] = idx;
                }
                _results[section.index] = e.value;
                _selectedAnchorIndex = null;
              }),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (bestKey != null && e.key == bestKey) ...[
                      HueIcon(HueIcons.workspacePremium, size: 12, color: AppTheme.goldReadable(context)),
                      const SizedBox(width: 2),
                    ],
                    Text(
                      e.value.metrics.scoreValid
                          ? 'T${e.key}: ${e.value.metrics.score.toStringAsFixed(1)}'
                          : 'T${e.key}: —',
                      style: TextStyle(
                        fontSize: AppFontSize.xs,
                        fontWeight: FontWeight.w600,
                        color: !e.value.metrics.scoreValid
                            ? scheme.onSurfaceVariant
                            : e.value.metrics.score >= 80
                                ? AppTheme.statusReadable(context, AppStatusKind.success)
                                : (e.value.metrics.score >= 60
                                    ? AppTheme.statusReadable(context, AppStatusKind.warning)
                                    : AppTheme.statusReadable(context, AppStatusKind.danger)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildWordScore(PracticeResult result, LessonSection section) {
    if (section.lyrics.isEmpty) return const SizedBox.shrink();
    final fromServer = result.words.isNotEmpty;
    final words = fromServer ? serverWordScores(result.words) : wordScores(section, result.notes);
    if (words.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(strings.practiceWordScoreTitle, style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant)),
              Text(
                strings.practiceWordTapHint,
                style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          if (fromServer && result.wordsAlignment.isNotEmpty)
            Text(
              strings.practiceWordApprox,
              style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 3,
            children: [
              for (final w in words)
                Tooltip(
                  message: w.verdictCode.isEmpty
                      ? strings.practiceWordMissing
                      : w.errCents == null
                          ? _verdictLabel(w.verdictCode)
                          : '${_verdictLabel(w.verdictCode)} · ${w.errCents! > 0 ? '+' : ''}${w.errCents!.toStringAsFixed(0)}c · ${w.onsetErrMs.toStringAsFixed(0)}ms${w.octaveDiff ? ' · ${strings.wordOctaveDiffHint}' : ''}',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      onTap: () => unawaited(_playWordRef(section, w, absolute: fromServer)),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                        decoration: BoxDecoration(
                          color: w.verdictCode.isEmpty
                              ? scheme.onSurfaceVariant.withAlpha(25)
                              : _verdictColor(w.verdictCode),
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              w.word,
                              style: TextStyle(
                                fontSize: AppFontSize.sm,
                                color: w.verdictCode.isEmpty ? scheme.onSurfaceVariant : scheme.onSurface,
                              ),
                            ),
                            if (w.octaveDiff) ...[
                              const SizedBox(width: 3),
                              HueIcon(HueIcons.waves, size: 11, color: AppTheme.goldReadable(context)),
                            ],
                            const SizedBox(width: 3),
                            HueIcon(HueIcons.playArrow, size: 11, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _playWordRef(LessonSection section, WordScore w, {required bool absolute}) async {
    final startRel = absolute ? math.max(0.0, w.start - section.start) : w.start;
    final endRel = absolute ? math.max(0.0, w.end - section.start) : w.end;
    if (endRel <= startRel) return;
    await _playRefSegment(startRel, endRel, section, leadIn: 0.05);
  }

  List<FlSpot> _guideSpots(LessonSection section) {
    final detail = _detail;
    if (detail == null) return const [];
    return _guideSpotCache.putIfAbsent(section.index, () {
      final spots = <FlSpot>[];
      final pts = <FlSpot>[];
      for (var i = 0; i < detail.contourTimes.length && i < detail.contourF0.length; i++) {
        final t = detail.contourTimes[i];
        final f = detail.contourF0[i];
        if (t.isFinite && f.isFinite && t >= section.start && t <= section.end && f > 0) {
          pts.add(FlSpot(t - section.start, f));
        }
      }
      if (pts.length > 200) {
        final step = pts.length / 200;
        var k = 0.0;
        while (spots.length < 200 && k < pts.length) {
          spots.add(pts[k.toInt()]);
          k += step;
        }
      } else {
        spots.addAll(pts);
      }
      return spots;
    });
  }

  Widget _buildSectionGuide(LessonSection section) {
    final scheme = Theme.of(context).colorScheme;
    final spots = _guideSpots(section);
    final boundaries = <double>[
      for (final lt in section.lineTimes)
        if (lt.start - section.start > 0.01) lt.start - section.start,
    ];
    final palette = ChartPalette.of(context);
    var maxY = spots.isEmpty ? 1.0 : spots.map((s) => s.y).reduce(math.max);
    final recActive = _rec.isSectionRecording && _rec.activeSection == section.index;
    final playActive = !recActive &&
        ((_looping[section.index] ?? false) || (_playingSample[section.index] ?? false));
    final maxX = math.max(1.0, section.duration);
    final staticChart = LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: 0,
        maxY: maxY * 1.15,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: true, border: Border.all(color: Theme.of(context).dividerColor)),
        titlesData: const FlTitlesData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        extraLinesData: ExtraLinesData(
          verticalLines: [
            for (final bx in boundaries)
              VerticalLine(x: bx, color: scheme.onSurfaceVariant.withAlpha(90), strokeWidth: 0.8, dashArray: const [3, 3]),
          ],
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: false,
            barWidth: 2,
            color: palette.reference,
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (spots.isNotEmpty)
            RepaintBoundary(
              child: SizedBox(
                height: 110,
                child: (!recActive && !playActive)
                    ? staticChart
                    : Stack(
                        children: [
                          Positioned.fill(child: staticChart),
                          Positioned.fill(
                            child: LayoutBuilder(
                              builder: (context, box) => AnimatedBuilder(
                                animation: Listenable.merge([_recElapsed, _samplePos]),
                                builder: (context, _) {
                                  final rAct = _rec.isSectionRecording && _rec.activeSection == section.index;
                                  final pAct = !rAct &&
                                      ((_looping[section.index] ?? false) || (_playingSample[section.index] ?? false));
                                  final guidePos = rAct
                                      ? _recElapsed.value * _recordSpeed
                                      : (pAct ? _samplePos.value : 0.0);
                                  if (guidePos <= 0 || guidePos > maxX) {
                                    return const SizedBox.shrink();
                                  }
                                  final left = (guidePos / maxX).clamp(0.0, 1.0) * box.maxWidth;
                                  return Stack(
                                    children: [
                                      Positioned(
                                        left: left,
                                        top: 0,
                                        bottom: 0,
                                        child: IgnorePointer(
                                          child: Container(width: 1.5, color: scheme.primary),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTakePreview(LessonSection section) {
    final detail = _detail;
    final scheme = Theme.of(context).colorScheme;
    final preview = _takePreview!;
    final target = <FlSpot>[];
    if (detail != null) {
      final pts = <FlSpot>[];
      for (var i = 0; i < detail.contourTimes.length && i < detail.contourF0.length; i++) {
        final t = detail.contourTimes[i];
        if (t >= section.start - 0.5 && t <= section.end + 0.5 && detail.contourF0[i] > 0) {
          pts.add(FlSpot(t - section.start, detail.contourF0[i]));
        }
      }
      if (pts.length > 300) {
        final step = pts.length / 300;
        var k = 0.0;
        while (target.length < 300 && k < pts.length) {
          target.add(pts[k.toInt()]);
          k += step;
        }
      } else {
        target.addAll(pts);
      }
    }
    final takeSpeed = _selectedTakeRec(section.index)?.speed ?? _speed;
    final taken = <FlSpot>[];
    for (final p in preview.points) {
      if (p.f0 > 0) taken.add(FlSpot(p.t * takeSpeed, p.f0));
    }
    if (taken.isEmpty) return const SizedBox.shrink();
    final all = [...taken, ...target];
    var maxY = all.map((s) => s.y).fold(0.0, math.max);
    final maxX = all.map((s) => s.x).fold(0.0, math.max);
    if (maxY <= 0) maxY = 1;
    final palette = ChartPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings.practiceTakePreview, style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          RepaintBoundary(
            child: SizedBox(
              height: 130,
              child: LineChart(
              LineChartData(
                minX: 0,
                maxX: math.max(1, maxX),
                minY: 0,
                maxY: maxY * 1.15,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: true, border: Border.all(color: Theme.of(context).dividerColor)),
                titlesData: const FlTitlesData(show: false),
                lineTouchData: ChartPalette.styledTouch(context),
                lineBarsData: [
                  if (target.isNotEmpty)
                    LineChartBarData(
                      spots: target,
                      isCurved: false,
                      barWidth: 2,
                      color: palette.reference,
                      dotData: const FlDotData(show: false),
                    ),
                  LineChartBarData(
                    spots: taken,
                    isCurved: false,
                    barWidth: 1.5,
                    color: palette.user,
                    dotData: const FlDotData(show: false),
                  ),
                ],
              ),
            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiResultView(PracticeResult result, LessonSection section) {
    final m = result.metrics;
    final scheme = Theme.of(context).colorScheme;
    final anchors = result.anchors;
    final invalid = !m.scoreValid || m.qualityStatus != 'ok';
    int? selectedIdx = _selectedAnchorIndex;
    if (anchors.isNotEmpty && (selectedIdx == null || selectedIdx < 0 || selectedIdx >= anchors.length)) {
      var worstIdx = 0;
      var worstErr = -1;
      for (var i = 0; i < anchors.length; i++) {
        final absErr = anchors[i].error.abs();
        if (absErr > worstErr) {
          worstErr = absErr;
          worstIdx = i;
        }
      }
      selectedIdx = worstIdx;
    }
    final selectedAnchor = (anchors.isNotEmpty && selectedIdx != null) ? anchors[selectedIdx] : null;
    final reasonCode = m.aiStatus.isNotEmpty
        ? m.aiStatus
        : (m.qualityIssues.isNotEmpty ? m.qualityIssues.first : '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(strings.practiceAiScoreTitle, style: Theme.of(context).textTheme.titleSmall),
            Chip(
              label: Text(m.engineVersion, style: const TextStyle(fontSize: AppFontSize.xs)),
              visualDensity: VisualDensity.compact,
            ),
            Chip(
              label: Text(strings.practiceModeFreestyle, style: const TextStyle(fontSize: AppFontSize.xs)),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        if (m.truncated && m.uploadedSeconds != null && m.analyzedSeconds != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Row(
              children: [
                HueIcon(HueIcons.contentCut, size: 12, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    strings.practiceTruncatedFlag(m.analyzedSeconds!, m.uploadedSeconds!),
                    style: TextStyle(fontSize: AppFontSize.xs, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        if (invalid) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _scoreBadge(strings.practiceScoreTotal, 0, scheme.primary, overrideText: '—'),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                  decoration: BoxDecoration(
                    color: AppTheme.statusReadable(context, AppStatusKind.warning).withAlpha(30),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Row(
                    children: [
                      HueIcon(HueIcons.info, size: 14, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          strings.practiceAiRetryReason(reasonCode),
                          style: const TextStyle(fontSize: AppFontSize.sm),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          FilledButton.icon(
            icon: const HueIcon(HueIcons.mic, size: 16, decorative: true),
            label: Text(strings.practiceAiRecordAgain),
            onPressed: _phraseLocked ? null : () => _toggleRecord(section),
          ),
        ] else ...[
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _scoreBadge(
                strings.practiceScoreTotal,
                m.score,
                scheme.primary,
                overrideText: m.score.toStringAsFixed(1),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(strings.practiceAiKeyShift(m.keyShiftCents), style: const TextStyle(fontSize: AppFontSize.sm)),
                  if (m.coverage != null)
                    Text(strings.practiceAiCoverage(m.coverage!), style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant)),
                  Text(
                    result.reference == 'sample' ? strings.practiceRefSample : strings.practiceRefOriginal,
                    style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ],
          ),
          if (m.reviewQuarter != null && m.analyzedSeconds != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(strings.practiceAiReview(m.reviewQuarter!, m.analyzedSeconds!)),
          ],
          if (anchors.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(strings.practiceAiAnchorsTitle, style: Theme.of(context).textTheme.labelLarge),
            Text(strings.practiceAiAnchorHint, style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant)),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < anchors.length; i++)
                  ChoiceChip(
                    selected: selectedIdx == i,
                    backgroundColor: _verdictColor(anchors[i].verdict),
                    selectedColor: _verdictColor(anchors[i].verdict),
                    side: BorderSide(
                      color: selectedIdx == i ? scheme.primary : Colors.transparent,
                      width: selectedIdx == i ? 1.5 : 0,
                    ),
                    label: Text(
                      '${anchors[i].ref.toStringAsFixed(1)}s ${anchors[i].verdict == 'ok' ? '✓' : (anchors[i].error > 0 ? '↑' : '↓')}',
                      style: const TextStyle(fontSize: AppFontSize.xs),
                    ),
                    onSelected: (_) => setState(() => _selectedAnchorIndex = i),
                  ),
              ],
            ),
            if (selectedAnchor != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                strings.practiceAiAnchorDetail(
                  selectedAnchor.ref,
                  selectedAnchor.take,
                  selectedAnchor.error,
                  selectedAnchor.verdict,
                ),
                style: const TextStyle(fontSize: AppFontSize.sm),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    icon: const HueIcon(HueIcons.headphones, size: 16, decorative: true),
                    label: Text(strings.practiceAiPlayRef),
                    onPressed: _phraseLocked
                        ? null
                        : () => _playRefSegment(
                              math.max(0.0, selectedAnchor.ref - 1.1),
                              selectedAnchor.ref + 1.2,
                              section,
                              leadIn: 0,
                            ),
                  ),
                  if (_selectedTakeRec(section.index) != null)
                    OutlinedButton.icon(
                      icon: const HueIcon(HueIcons.playArrow, size: 16, decorative: true),
                      label: Text(strings.practiceAiPlayTake),
                      onPressed: _phraseLocked ? null : () => _playTakeSegment(selectedAnchor.take, section),
                    ),
                ],
              ),
            ],
          ],
        ],
      ],
    );
  }

  Widget _buildResultSummary(PracticeResult result, LessonSection section) {
    final m = result.metrics;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (result.reference == 'local_offline') ...[
          Text(strings.onDeviceGrade),
          if (!LocalLessonEngine.isBuiltInLesson(_detail!.id) && context.read<AuthService?>()?.isGuest != true)
            TextButton(onPressed:_phraseLocked ? null : ()=>_submitPractice(section),
              child:Text(strings.requestOnlineGrade)),
        ],
        Text(m.missingNotes > m.matchedNotes
          ? (strings.singWholePhrase)
          : m.pitchScore < m.rhythmScore
            ? (strings.practiceFirstNote)
            : (strings.tapBeat)),
        if (m.truncated && m.uploadedSeconds != null && m.analyzedSeconds != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Row(
              children: [
                HueIcon(HueIcons.contentCut, size: 12, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    strings.practiceTruncatedFlag(m.analyzedSeconds!, m.uploadedSeconds!),
                    style: TextStyle(fontSize: AppFontSize.xs, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
                  ),
                ),
              ],
            ),
          ),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _scoreBadge(
              strings.practiceScoreTotal,
              m.score,
              scheme.primary,
              overrideText: (!m.scoreValid || m.qualityStatus == 'retry_recording' || m.qualityStatus == 'insufficient_evidence')
                  ? '—'
                  : null,
            ),
            _scoreBadge(strings.practiceScorePitch, m.pitchScore, AppTheme.goldReadable(context)),
            _scoreBadge(strings.practiceScoreRhythm, m.rhythmScore, ChartPalette.of(context).user),
            _scoreBadge(strings.practiceScoreStability, m.stabilityScore, scheme.tertiary),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(strings.practiceAvgError(m.meanAbsCents.toStringAsFixed(0)), style: const TextStyle(fontSize: AppFontSize.sm)),
                Text(
                  result.reference == 'sample' ? strings.practiceRefSample : strings.practiceRefOriginal,
                  style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
        if (m.ornament > 0)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              strings.practiceOrnamentValue(m.ornament.toStringAsFixed(0), m.vibratoRate.toStringAsFixed(1)),
              style: TextStyle(fontSize: AppFontSize.sm, color: AppTheme.goldReadable(context)),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Text(
            strings.practiceMatchedNotes(m.matchedNotes, m.missingNotes),
            style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
          ),
        ),
        if (m.qualityStatus == 'retry_recording' || m.qualityStatus == 'insufficient_evidence')
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
              decoration: BoxDecoration(
                color: AppTheme.statusReadable(context, AppStatusKind.warning).withAlpha(30),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Row(
                children: [
                  HueIcon(HueIcons.info, size: 13, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      strings.practiceQualityWarning(m.qualityStatus, m.qualityIssues),
                      style: const TextStyle(fontSize: AppFontSize.xs),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (m.mode == 'freestyle' || m.keyShiftCents.abs() >= 25.0)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              strings.practiceKeyShiftSummary(m.keyShiftCents, m.freestyleScore),
              style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
            ),
          ),
        if (m.referenceQuality == 'poor')
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
              decoration: BoxDecoration(
                color: AppTheme.statusReadable(context, AppStatusKind.warning).withAlpha(30),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Row(
                children: [
                  HueIcon(HueIcons.info, size: 13, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(strings.practiceRefPoorWarning, style: const TextStyle(fontSize: AppFontSize.xs)),
                  ),
                ],
              ),
            ),
          ),
        if (m.summaryHint.isNotEmpty || m.summaryCodes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              summaryHintText(
                verdictCounts: m.verdictCounts,
                summaryCodes: m.summaryCodes,
                missingNotes: m.missingNotes,
                fallback: m.summaryHint,
                strings: strings,
              ),
              style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget _scoreBadge(String label, double value, Color color, {String? overrideText}) {
    return Column(
      children: [
        Text(overrideText ?? value.toStringAsFixed(0), style: TextStyle(fontSize: AppFontSize.heading, fontWeight: FontWeight.bold, color: color)),
        Text(label, style: const TextStyle(fontSize: AppFontSize.xs)),
      ],
    );
  }

  Widget _buildProgressCard() {
    final strings = this.strings;
    final scheme = Theme.of(context).colorScheme;
    final canUseAi = _canUseAiPreview(context);
    final effectiveEngine = _effectiveEngine(context, listen: true);
    final engineLabel = effectiveEngine == _aiEngine ? strings.practiceEngineAiShort : strings.practiceEngineClassic;
    final historyAll = _practiceHistory();
    final engineHistory = historyAll.where((e) => e.engine == effectiveEngine).toList();
    final serverEntries = _serverProgress;
    final engineServerEntries = serverEntries.where((e) => e.engine == effectiveEngine && e.scoreValid).toList();
    final hasAnyServer = _serverProgressAvailable && serverEntries.isNotEmpty;
    final tzOffset = DateTime.now().timeZoneOffset;
    if (!hasAnyServer && historyAll.isEmpty) {
      return const SizedBox.shrink();
    }
    List<double> scores = const [];
    List<DateTime> pointDates = const [];
    String sourceLabel;
    if (hasAnyServer) {
      final es = engineServerEntries.take(10).toList().reversed.toList();
      scores = es.map((e) => e.score).toList();
      pointDates = es.map((e) => parsePracticeDate(e.createdAt, utcOffset: tzOffset)).whereType<DateTime>().toList();
      sourceLabel = engineServerEntries.any((e) => e.pending)
          ? strings.pendingScores
          : engineServerEntries.any((e) => e.takeId.isNotEmpty)
              ? strings.includesLocalScores
              : strings.practiceServerProgress;
    } else {
      final es = engineHistory.take(10).toList().reversed.toList();
      scores = es.map((e) => e.score ?? 0).toList();
      pointDates = es.map((e) => e.at).toList();
      sourceLabel = strings.practiceLocalProgress;
    }
    final dayOffsets = <double>[];
    if (pointDates.length == scores.length && pointDates.isNotEmpty) {
      final base = pointDates.first;
      for (final d in pointDates) {
        dayOffsets.add(d.difference(base).inMinutes / 1440.0);
      }
    }
    final avgList = hasAnyServer
        ? engineServerEntries.take(5).map((e) => e.score).toList()
        : engineHistory.take(5).map((e) => e.score ?? 0).toList();
    final avg = avgList.length >= 2 ? (avgList.reduce((a, b) => a + b) / avgList.length).toStringAsFixed(1) : null;
    final dates = <DateTime>[];
    final seenTakes = <String>{};
    if (_serverProgressAvailable) {
      for (var i = 0; i < _allProgress.length; i++) {
        final e = _allProgress[i];
        final key = e.takeId.isNotEmpty ? e.takeId : 'srv_${i}_${e.lessonId}_${e.section}_${e.createdAt}';
        if (!seenTakes.add(key)) continue;
        final d = parsePracticeDate(e.createdAt, utcOffset: tzOffset);
        if (d != null) dates.add(d);
      }
    } else {
      final entries = context.read<HistoryService>().entries;
      for (var i = 0; i < entries.length; i++) {
        final e = entries[i];
        if (e.kind != 'practice') continue;
        final key = e.takeId.isNotEmpty ? e.takeId : (e.id.isNotEmpty ? e.id : 'loc_$i');
        if (!seenTakes.add(key)) continue;
        dates.add(e.at);
      }
    }
    final stats = practiceStatsFromDates(dates, _serverToday ?? DateTime.now());
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(strings.practiceProgressTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
                      if (canUseAi)
                        Chip(
                          label: Text(engineLabel, style: const TextStyle(fontSize: AppFontSize.xs)),
                          visualDensity: VisualDensity.compact,
                        ),
                      Text('($sourceLabel)', style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                  if (avg != null)
                    Text('${strings.practiceAvg5}: $avg', style: TextStyle(fontSize: AppFontSize.sm, color: AppTheme.statusReadable(context, AppStatusKind.success))),
                ],
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        stats.streakDays > 0 ? strings.practiceStreakDays(stats.streakDays) : strings.practiceNoPracticeYet,
                        style: TextStyle(
                          fontSize: AppFontSize.sm,
                          fontWeight: FontWeight.w600,
                          color: stats.streakDays > 0 ? AppTheme.goldReadable(context) : scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(strings.practicePracticeCount(stats.totalPractices), style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                  Text(strings.practiceWeekLabel, style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                for (var i = 0; i < 7; i++) ...[
                  Expanded(
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(
                        color: stats.last7Counts[i] > 0
                            ? scheme.primary.withAlpha(60 + math.min(195, stats.last7Counts[i] * 65))
                            : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                      ),
                    ),
                  ),
                  if (i < 6) const SizedBox(width: 3),
                ],
              ],
            ),
            const SizedBox(height: 8),
            if (scores.isEmpty)
              Text(strings.practiceProgressEmptyForEngine, style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant))
            else ...[
              SizedBox(
                height: 90,
                child: scores.length >= 2
                    ? _ProgressLineChart(scores: scores, dayOffsets: dayOffsets)
                    : Text('${strings.practiceLastScore}: ${scores.last.toStringAsFixed(1)}'),
              ),
              const SizedBox(height: 6),
              if (hasAnyServer)
                for (final e in engineServerEntries.take(6))
                  _buildProgressEntryRow(
                    scheme: scheme,
                    timeLabel: e.createdAt.length >= 16 ? e.createdAt.substring(0, 16) : e.createdAt,
                    title: strings.practiceHistoryPhrase(_selected?.title ?? '', e.section + 1),
                    score: e.score,
                    lessonId: e.lessonId,
                  )
              else
                for (final e in engineHistory.take(6))
                  _buildProgressEntryRow(
                    scheme: scheme,
                    timeLabel:
                        '${e.at.day.toString().padLeft(2, '0')}/${e.at.month.toString().padLeft(2, '0')} ${e.at.hour.toString().padLeft(2, '0')}:${e.at.minute.toString().padLeft(2, '0')}',
                    title: e.title,
                    score: e.score ?? 0,
                    lessonId: e.detail,
                  ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProgressEntryRow({
    required ColorScheme scheme,
    required String timeLabel,
    required String title,
    required double score,
    required String lessonId,
  }) {
    final canOpenLesson = lessonId.isNotEmpty && !lessonId.startsWith('scale:');
    final row = Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        children: [
          Text(
            timeLabel,
            style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: AppFontSize.sm),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            score.toStringAsFixed(1),
            style: TextStyle(
              fontSize: AppFontSize.sm,
              color: AppTheme.statusReadable(context, AppStatusKind.success),
              fontWeight: FontWeight.w600,
            ),
          ),
          if (canOpenLesson)
            HueIcon(HueIcons.chevronRight, size: 13, color: scheme.onSurfaceVariant.withAlpha(140)),
        ],
      ),
    );
    if (!canOpenLesson) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.xs),
      onTap: () => unawaited(_openLessonById(lessonId)),
      child: row,
    );
  }
}

class _ProgressLineChart extends StatelessWidget {
  final List<double> scores;
  final List<double> dayOffsets;

  const _ProgressLineChart({required this.scores, this.dayOffsets = const []});

  @override
  Widget build(BuildContext context) {
    final useDays = dayOffsets.length == scores.length && dayOffsets.length >= 2 && dayOffsets.last > dayOffsets.first;
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: 100,
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: true, border: Border.all(color: Theme.of(context).dividerColor)),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < scores.length; i++)
                FlSpot(useDays ? dayOffsets[i] : i.toDouble(), scores[i]),
            ],
            isCurved: true,
            barWidth: 2,
            color: ChartPalette.of(context).reference,
            dotData: const FlDotData(show: true),
          ),
        ],
      ),
    );
  }
}

AppStatusKind practiceVerdictKind(String verdict) {
  switch (verdict) {
    case 'ok':
      return AppStatusKind.success;
    case 'minor':
    case 'octave':
      return AppStatusKind.warning;
    case 'off':
      return AppStatusKind.danger;
    default:
      return AppStatusKind.info;
  }
}
