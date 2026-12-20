import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/instrument_api.dart';
import '../../api/endpoints/sing_api.dart';
import '../../core/theme/app_theme.dart';
import '../../models/instrument_result.dart';
import '../../models/pitch_data.dart';
import '../../services/connectivity_guard.dart';
import '../../services/history_service.dart';
import '../../services/local_pitch.dart';
import '../../services/locale_provider.dart';
import '../../services/server_config.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/feature_header.dart';
import '../../widgets/hue_chip.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/pitch_contour_chart.dart';
import '../../widgets/skeleton_loader.dart';
import '../../widgets/stat_card.dart';
import '../../widgets/waveform_view.dart';

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  bool _loading = false;
  bool _picking = false;
  bool _showAudioPlayer = false;
  String? _error;
  PitchData? _pitch;
  bool _pitchOffline = false;
  InstrumentResult? _instruments;
  bool _instrumentsFailed = false;
  WaveformData? _wave;
  Uint8List? _lastBytes;
  String _source = '';

  String _fmtSec(double s) {
    final total = s.round().clamp(0, 86400);
    final mm = (total ~/ 60).toString().padLeft(2, '0');
    final ss = (total % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  Future<void> _pickAndAnalyze() async {
    if (_loading || _picking) return;
    setState(() => _picking = true);
    Uint8List? bytes;
    String name = '';
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        withData: kIsWeb,
      );
      final file = (result == null || result.files.isEmpty) ? null : result.files.first;
      if (file == null) return;
      name = file.name;
      bytes = file.bytes;
      if (bytes == null && !kIsWeb && file.path != null) {
        bytes = await File(file.path!).readAsBytes();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = ApiClient.describe(e);
        _loading = false;
      });
      return;
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
    if (bytes == null) return;
    await _run(bytes, name);
  }

  void _retryLast() {
    if (_lastBytes != null && _source.isNotEmpty) {
      _run(_lastBytes!, _source);
    } else {
      _pickAndAnalyze();
    }
  }

  PitchData? _localPitchFallback(Uint8List bytes) {
    final local = LocalPitch.analyze(bytes);
    if (local == null || local.points.isEmpty) return null;
    return PitchData(
      meanF0: local.meanF0,
      frames: local.points.length,
      times: local.points.map((p) => p.t).toList(),
      f0: local.points.map((p) => p.f0).toList(),
    );
  }

  Future<void> _run(Uint8List bytes, String name) async {
    if (!mounted || _loading) return;
    final config = context.read<ServerConfig>();
    final strings = context.read<LocaleProvider>().strings;
    HistoryService? history;
    try {
      history = context.read<HistoryService>();
    } on ProviderNotFoundException {
      history = null;
    }
    setState(() {
      _loading = true;
      _error = null;
      _pitch = null;
      _pitchOffline = false;
      _instruments = null;
      _instrumentsFailed = false;
      _wave = null;
      _lastBytes = bytes;
      _source = name;
      _showAudioPlayer = false;
    });
    WaveformData? wave;
    try {
      wave = await compute(parseWaveformData, bytes);
    } catch (_) {}
    if (!mounted) return;

    final online = config.hasServer && await ConnectivityGuard.instance.isOnline;
    if (!mounted) return;
    if (!online) {
      final fallback = _localPitchFallback(bytes);
      setState(() {
        _wave = wave;
        _pitch = fallback;
        _pitchOffline = fallback != null;
        _error = fallback == null
            ? (config.hasServer ? strings.offlineMessage : strings.analysisNoServer)
            : null;
        _loading = false;
      });
      return;
    }

    PitchData? pitch;
    Object? pitchErr;
    InstrumentResult? instruments;
    bool instrumentsFailed = false;

    final pitchFut = SingApi(config.api.dio).analyzePitchBytes(bytes).then<PitchData?>((v) => v, onError: (Object e) {
      pitchErr = e;
      return null;
    });
    final instFut = InstrumentApi(config.api.dio).detectBytes(bytes, name).then<InstrumentResult?>((v) => v, onError: (_) {
      instrumentsFailed = true;
      return null;
    });

    final results = await Future.wait<dynamic>([pitchFut, instFut]);
    pitch = results[0] as PitchData?;
    instruments = results[1] as InstrumentResult?;
    var usedOfflinePitch = false;
    if (pitch == null) {
      final fallback = _localPitchFallback(bytes);
      if (fallback != null) {
        pitch = fallback;
        usedOfflinePitch = true;
      }
    }
    if (!mounted) return;
    final hasAny = pitch != null || instruments != null;
    history?.add(
      HistoryEntry(
        id: HistoryService.newId(),
        kind: 'instruments',
        title: name,
        status: hasAny ? 'done' : 'error',
        at: DateTime.now(),
      ),
    );
    setState(() {
      _wave = wave;
      _pitch = pitch;
      _pitchOffline = usedOfflinePitch;
      _instruments = instruments;
      _instrumentsFailed = instrumentsFailed;
      _error = (!hasAny && pitchErr != null) ? ApiClient.describe(pitchErr!) : null;
      _loading = false;
    });
  }

  AppStatusKind _confidenceKind(double confidence) {
    if (confidence >= 0.8) return AppStatusKind.success;
    if (confidence >= 0.4) return AppStatusKind.warning;
    return AppStatusKind.info;
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        FeatureHeader(
          title: strings.featAnalysisTitle,
          subtitle: strings.analysisHeaderSubtitle,
          icon: HueIcons.queryStats,
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(strings.analysisPickHint),
                      const SizedBox(height: AppSpacing.md),
                      FilledButton.icon(
                        onPressed: (_loading || _picking) ? null : _pickAndAnalyze,
                        icon: const HueIcon(HueIcons.folderOpen),
                        label: Text(strings.analysisPickBtn),
                      ),
                    ],
                  ),
                ),
              ),
              if (_loading) ...[
                const SizedBox(height: AppSpacing.lg),
                const LinearProgressIndicator(),
                const SizedBox(height: AppSpacing.md),
                const SkeletonLoader(height: 160),
                const SizedBox(height: AppSpacing.md),
                const Row(
                  children: [
                    Expanded(child: SkeletonLoader(height: 68)),
                    SizedBox(width: AppSpacing.md),
                    Expanded(child: SkeletonLoader(height: 68)),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.lg),
                ErrorPanel(message: _error!, onRetry: (_loading || _picking) ? null : _retryLast),
              ],
              if (_source.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(strings.analysisFileLabel(_source), style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: AppSpacing.sm),
                if (_wave != null) WaveformView(data: _wave!),
                if (_lastBytes != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() => _showAudioPlayer = !_showAudioPlayer),
                      icon: HueIcon(_showAudioPlayer ? HueIcons.stop : HueIcons.playArrow),
                      label: Text(_showAudioPlayer ? strings.audioPause : strings.analysisReplayAudio),
                    ),
                  ),
                  if (_showAudioPlayer) ...[
                    const SizedBox(height: AppSpacing.xs),
                    AudioPlayerBar(
                      key: ValueKey('analysis-audio-$_source-${_lastBytes!.length}'),
                      bytes: _lastBytes,
                      label: strings.analysisReplayAudio,
                      compact: true,
                    ),
                  ],
                ],
              ],
              if (_pitch != null) ...[
                const SizedBox(height: AppSpacing.lg),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(strings.analysisF0Title, style: Theme.of(context).textTheme.titleMedium),
                    if (_pitchOffline)
                      HueChip(
                        label: strings.analysisOfflinePitchBadge,
                        icon: HueIcons.cloudOff,
                        kind: AppStatusKind.warning,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                PitchContourChart(data: _pitch!),
                if (_pitch!.truncated) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      HueIcon(HueIcons.warning, size: 14, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          strings.analysisTruncatedNote(
                            '${_pitch!.maxSeconds?.toStringAsFixed(0) ?? '35'}s',
                            _pitch!.durationFull?.toStringAsFixed(1),
                          ),
                          style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        icon: HueIcons.graphicEq,
                        label: strings.analysisMeanF0Label,
                        value: '${_pitch!.meanF0.toStringAsFixed(1)} Hz',
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: StatCard(
                        icon: HueIcons.schedule,
                        label: strings.analysisFramesCount,
                        value: '${_pitch!.frames}',
                      ),
                    ),
                  ],
                ),
              ],
              if (_instrumentsFailed) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(strings.analysisInstrumentsFail, style: Theme.of(context).textTheme.bodySmall),
              ],
              if (_instruments != null) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(strings.analysisInstrumentsTitle, style: Theme.of(context).textTheme.titleMedium),
                if (_instruments!.truncated) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    strings.analysisTruncatedNotice,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                if (_instruments!.summary.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(strings.analysisInstrumentSummary, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (final item in _instruments!.summary)
                        HueChip(
                          label: '${item.instrument} ${(item.share * 100).toStringAsFixed(0)}% (${item.duration.toStringAsFixed(1)}s)',
                          icon: HueIcons.piano,
                          kind: _confidenceKind(item.avgConfidence),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Text(strings.analysisTimelineSegments, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: AppSpacing.sm),
                if (_instruments!.segments.isEmpty)
                  Text(
                    strings.analysisNoInstruments,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  )
                else
                  for (final s in _instruments!.segments)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${_fmtSec(s.start)} – ${_fmtSec(s.end)}',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                              HueChip(
                                label: '${s.instrument} ${(s.confidence * 100).toStringAsFixed(0)}%',
                                icon: HueIcons.piano,
                                kind: _confidenceKind(s.confidence),
                              ),
                              for (final alt in s.topK.skip(1).take(2))
                                Text(
                                  '${alt.instrument} ${(alt.confidence * 100).toStringAsFixed(0)}%',
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          LinearProgressIndicator(
                            value: s.confidence.clamp(0.0, 1.0),
                            minHeight: 6,
                            borderRadius: BorderRadius.circular(AppRadius.xs),
                            color: AppTheme.statusReadable(context, _confidenceKind(s.confidence)),
                            backgroundColor: scheme.surfaceContainerHighest,
                          ),
                        ],
                      ),
                    ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
