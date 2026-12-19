import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/sing_api.dart';
import '../../models/pitch_data.dart';
import '../../core/localization/app_strings.dart';
import '../../services/app_lifecycle_service.dart';
import '../../services/audio_wav_utils.dart';
import '../../services/local_pitch.dart';
import '../../services/recording_controller.dart';
import '../../services/history_service.dart';
import '../../services/auth_service.dart';
import '../../widgets/media_visibility.dart';
import '../../core/theme/app_theme.dart';
import '../../services/locale_provider.dart';
import '../../services/practice_resume.dart';
import '../../services/server_config.dart';
import '../../services/session_media.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/common_button.dart';
import '../../widgets/heritage_motif.dart';
import '../../widgets/pitch_contour_chart.dart';
import '../../widgets/error_panel.dart';
import 'lesson_practice_view.dart';
import '../../widgets/hue_icons.dart';

class LearningScreen extends StatefulWidget {
  const LearningScreen({super.key, this.openPractice = false});

  final bool openPractice;

  @override
  State<LearningScreen> createState() => _LearningScreenState();
}

class _LearningScreenState extends State<LearningScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _recorder = RecordingController(AudioRecorder());
  int _captureId = 0;
  bool _visible = true;
  Uint8List? _lastRecording;
  bool _recording = false;
  bool _arming = false;
  bool _stopping = false;
  bool _busy = false;
  String? _filePath;
  PitchData? _result;
  bool _analyzedOffline = false;
  String? _error;
  double _progress = 0;
  late AppStrings strings;
  late AppLifecycleHooks _lifecycleHooks;

  void _syncResumeTab() {
    final pending = PracticeResume.lessonId.value;
    if (pending != null && pending.isNotEmpty && mounted && _tabController.index != 1) {
      _tabController.animateTo(1);
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this, initialIndex: widget.openPractice ? 1 : 0);
    _tabController.addListener(_syncTab);
    PracticeResume.lessonId.addListener(_syncResumeTab);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncResumeTab());
    _lifecycleHooks = AppLifecycleHooks(
      onPause: _leavePitch,
    );
    AppLifecycleService.instance.register(_lifecycleHooks);
  }

  void _leavePitch() {
    _captureId++;
    if (_recording) unawaited(_stopAndKeep());
  }

  void _syncTab() {
    if (_tabController.index == 1) _leavePitch();
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = MediaVisibility.of(context);
    if (_visible && !visible) _leavePitch();
    _visible = visible;
  }

  @override
  void dispose() {
    _captureId++;
    _tabController.removeListener(_syncTab);
    PracticeResume.lessonId.removeListener(_syncResumeTab);
    AppLifecycleService.instance.unregister(_lifecycleHooks);
    _tabController.dispose();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  String _tmpPath() {
    return '${Directory.systemTemp.path}/hue_learn.wav';
  }

  Future<void> _stopAndKeep() async {
    if (!_recording || _stopping) {
      return;
    }
    _stopping = true;
    try {
      final path = (await _recorder.stop()).path;
      if (!mounted) return;
      final wav = await readRecordingWav(path);
      if (!mounted) return;
      context.read<SessionMedia>().setRecording(path: path, bytes: wav);
      _lastRecording = wav;
      _filePath = path;
    } catch (_) {
      if (mounted) _error = strings.recordingReadFailed;
    } finally {
      _stopping = false;
      if (mounted) setState(() => _recording = false);
    }
  }

  Future<void> _toggle() async {
    if (!_visible || _tabController.index != 0 || _arming || _stopping || _busy) return;
    if (_recording) {
      await _stopAndKeep();
      return;
    }
    if (RecordingController.anyBusy) {
      setState(() => _error = strings.practiceBusySection);
      return;
    }
    final id = ++_captureId;
    _arming = _recorder.arming = true;
    try {
      final permission = await _recorder.hasPermission();
      if (!mounted || id != _captureId) return;
      if (!permission) {
        setState(() => _error = strings.practiceMicDenied);
        return;
      }
      final started = await _recorder.begin(
        mode: RecordingMode.pitch,
        path: kIsWeb ? 'hue_learn.wav' : _tmpPath(),
        permissionGranted: true,
      );
      if (!mounted || id != _captureId) {
        if (started) await _recorder.stop();
        return;
      }
      if (!started) {
        setState(() => _error = strings.practiceMicStartFail);
        return;
      }
      setState(() {
        _recording = true;
        _filePath = null;
        _lastRecording = null;
        _error = null;
        _result = null;
        _analyzedOffline = false;
      });
    } finally {
      _arming = _recorder.arming = false;
    }
  }

  Future<PitchData?> _analyzeLocalFallback(Uint8List rawBytes) async {
    final wav = AudioWavUtils.ensureWavBytes(rawBytes);
    final local = await LocalPitch.analyzeAsync(wav, secondsLimit: 35);
    if (local == null) return null;
    return PitchData(
      meanF0: local.meanF0,
      frames: local.points.length,
      times: [for (final p in local.points) p.t],
      f0: [for (final p in local.points) p.f0],
    );
  }

  Future<void> _analyze() async {
    if (_busy || _arming || _stopping) return;
    final path = _filePath;
    if (path == null) {
      return;
    }
    final history = context.read<HistoryService>();
    final analyzeTitle = strings.learnAnalyzeBtn;
    final server = context.read<ServerConfig>();
    final guest = context.read<AuthService?>()?.isGuest == true;
    setState(() {
      _busy = true;
      _error = null;
      _progress = 0;
    });
    try {
      final wav = _lastRecording ?? await readRecordingWav(path);
      PitchData? data;
      if (!guest && server.hasServer) {
        try {
          data = await SingApi(server.api.dio).analyzePitchBytes(
            wav,
            onProgress: (a, b) {
              if (mounted && b > 0) setState(() => _progress = a / b);
            },
          );
        } on DioException catch (e) {
          if (!{
            DioExceptionType.connectionError,
            DioExceptionType.connectionTimeout,
            DioExceptionType.receiveTimeout,
            DioExceptionType.unknown,
          }.contains(e.type)) {
            rethrow;
          }
        }
      }
      final local = data == null;
      data ??= await _analyzeLocalFallback(wav);
      if (!mounted) return;
      if (data == null) {
        setState(() => _error = strings.practiceErrNoVoice);
        return;
      }
      if (!guest) {
        history.add(HistoryEntry(
          id: HistoryService.newId(), kind: 'analyze-pitch', title: analyzeTitle,
          status: 'done', at: DateTime.now(),
        ));
      }
      setState(() {
        _result = data;
        _analyzedOffline = local;
      });
    } catch (e) {
      if (!guest) {
        history.add(HistoryEntry(
          id: HistoryService.newId(), kind: 'analyze-pitch', title: analyzeTitle,
          status: 'error', at: DateTime.now(),
        ));
      }
      if (mounted) setState(() => _error = ApiClient.describe(e));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _retry() async {
    await _analyze();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    strings = context.watch<LocaleProvider>().strings;
    return Column(
      children: [
        ImperialTabBar(
          controller: _tabController,
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
          tabs: [
            Tab(icon: const HueIcon(HueIcons.graphicEq), text: strings.listenTabTitle),
            Tab(icon: const HueIcon(HueIcons.school), text: strings.practiceTabTitle),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              MediaVisibility(active: _visible && _tabController.index == 0, child: _buildPitchTab(scheme)),
              MediaVisibility(active: _visible && _tabController.index == 1, child: const LessonPracticeView()),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPitchTab(ColorScheme scheme) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        CommonButton(
          label: _recording ? strings.learnStopBtn : strings.learnRecordBtn,
          onPressed: _busy ? null : _toggle,
        ),
        const SizedBox(height: 8),
        if (_recording)
          Row(
            children: [
              const _PulsingDot(),
              const SizedBox(width: 6),
              Text(strings.learnRecording),
            ],
          ),
        if (_lastRecording != null && !_recording) ...[
          const SizedBox(height: 8),
          AudioPlayerBar(bytes: _lastRecording, compact: true, label: strings.practiceReplayTake),
        ],
        const SizedBox(height: 8),
        CommonButton(
          label: strings.learnAnalyzeBtn,
          loading: _busy,
          onPressed: (_filePath == null || _recording) ? null : _analyze,
        ),
        const SizedBox(height: 8),
        if (_error != null) ErrorPanel(message: _error!, onRetry: _busy ? null : _retry),
        if (_busy) LinearProgressIndicator(value: _progress > 0 ? _progress : null),
        if (_result != null) ...[
          const SizedBox(height: 12),
          if (_analyzedOffline)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                strings.analysisLocalModeBadge,
                style: TextStyle(fontSize: AppFontSize.xs, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          Text(strings.analysisMeanF0(_result!.meanF0.toStringAsFixed(1))),
          Text(strings.learnFrames(_result!.frames), style: Theme.of(context).textTheme.bodySmall),
          PitchContourChart(data: _result!),
          if (_result!.truncated)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                strings.analysisTruncatedNote(
                  '${_result!.maxSeconds?.toStringAsFixed(0) ?? '35'}s',
                  _result!.durationFull?.toStringAsFixed(1),
                ),
                style: TextStyle(fontSize: AppFontSize.sm, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ],
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final CurvedAnimation _curved = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
  late final Animation<double> _opacity = Tween<double>(begin: 0.35, end: 1.0).animate(_curved);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.stop();
      _ctrl.value = 1.0;
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: HueIcon(HueIcons.recordDot, color: AppTheme.statusReadable(context, AppStatusKind.danger), size: 14),
    );
  }
}
