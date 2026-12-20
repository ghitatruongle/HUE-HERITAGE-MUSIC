import 'dart:async';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:dio/dio.dart' show CancelToken, DioException;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/heritage_api.dart';
import '../../api/endpoints/transcription_api.dart';
import '../../core/theme/app_theme.dart';
import '../../models/heritage_item.dart';
import '../../models/transcribe_result.dart';
import '../../services/auth_service.dart';
import '../../services/connectivity_guard.dart';
import '../../services/download_helper.dart';
import '../../services/feature_flags_provider.dart';
import '../../services/file_saver.dart';
import '../../services/history_service.dart';
import '../../services/locale_provider.dart';
import '../../services/midi_synth_wav.dart';
import '../../services/server_config.dart';
import '../../services/session_media.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/common_button.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/feature_header.dart';
import '../../widgets/hue_button.dart';
import '../../widgets/hue_chip.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/maintenance_banner.dart';
import '../../widgets/sheet_music_view.dart';
import '../../widgets/skeleton_loader.dart';
import '../../widgets/waveform_view.dart';

class TranscriptionScreen extends StatefulWidget {
  const TranscriptionScreen({super.key});

  @override
  State<TranscriptionScreen> createState() => _TranscriptionScreenState();
}

class _TranscriptionScreenState extends State<TranscriptionScreen> {
  final _bpm = TextEditingController(text: '60');
  final _heritageCancel = CancelToken();
  String _engine = 'basic_pitch';
  bool _autoBpm = false;
  String _sourceLabel = '';
  String _selectedHeritageId = '';
  Uint8List? _pickedBytes;
  Uint8List? _previewWavBytes;
  WaveformData? _waveform;
  List<HeritageItem> _heritageItems = const [];
  bool _loadedHeritage = false;
  bool _busy = false;
  bool _picking = false;
  bool _showSourcePlayer = false;
  String? _savingKind;
  TranscribeResult? _result;
  String? _error;
  VoidCallback? _retryAction;
  double _progress = 0;

  bool get _saving => _savingKind != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedHeritage) {
      _loadedHeritage = true;
      unawaited(_loadHeritageItems());
    }
  }

  Future<void> _loadHeritageItems() async {
    final config = context.read<ServerConfig>();
    if (!config.hasServer) return;
    try {
      final page = await HeritageApi(config.api.dio).list(limit: 50, cancelToken: _heritageCancel);
      if (mounted) {
        setState(() {
          _heritageItems = page.items.where((it) => it.hasAudio).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFile() async {
    if (_busy || _picking || _saving) return;
    setState(() => _picking = true);
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.audio, withData: true);
      final file = (picked == null || picked.files.isEmpty) ? null : picked.files.first;
      if (file == null) return;
      Uint8List? bytes = file.bytes;
      if (bytes == null && !kIsWeb && file.path != null) {
        bytes = await XFile(file.path!).readAsBytes();
      }
      if (!mounted || bytes == null) return;
      await _applyPicked(bytes, file.name);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = ApiClient.describe(e);
          _retryAction = _pickFile;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
  }

  Future<void> _applyPicked(Uint8List bytes, String label) async {
    WaveformData? wave;
    try {
      wave = await compute(parseWaveformData, bytes);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _pickedBytes = bytes;
      _selectedHeritageId = '';
      _previewWavBytes = null;
      _showSourcePlayer = false;
      _waveform = wave;
      _sourceLabel = label;
      _result = null;
      _error = null;
      _retryAction = null;
    });
  }

  Future<void> _useRecording() async {
    final strings = context.read<LocaleProvider>().strings;
    final media = context.read<SessionMedia>();
    Uint8List? bytes = media.recordingBytes;
    if (bytes == null && media.recordingPath != null && media.recordingPath!.isNotEmpty) {
      try {
        bytes = await XFile(media.recordingPath!).readAsBytes();
      } catch (_) {
        bytes = null;
      }
    }
    if (!mounted) return;
    if (bytes == null || bytes.isEmpty) {
      setState(() {
        _error = strings.transcribeNoTake;
        _retryAction = null;
      });
      return;
    }
    await _applyPicked(bytes, strings.transcribeRecordedSource);
  }

  Future<void> _run() async {
    if (_busy || _picking || _saving) return;
    final strings = context.read<LocaleProvider>().strings;
    final bpm = double.tryParse(_bpm.text.trim()) ?? 0;
    if (!_autoBpm && (bpm <= 0 || bpm > 300)) {
      setState(() {
        _error = strings.transcribeBpmRange;
        _retryAction = null;
      });
      return;
    }
    if (_pickedBytes == null && _selectedHeritageId.isEmpty) {
      setState(() {
        _error = strings.transcribePickFile;
        _retryAction = null;
      });
      return;
    }
    final config = context.read<ServerConfig>();
    if (!config.hasServer) {
      setState(() {
        _error = strings.transcribeNoServer;
        _retryAction = null;
      });
      return;
    }
    if (!await ConnectivityGuard.instance.isOnline) {
      if (mounted) {
        setState(() {
          _error = strings.offlineMessage;
          _retryAction = _run;
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _retryAction = null;
      _progress = 0;
      _result = null;
      _previewWavBytes = null;
    });
    try {
      final dio = config.api.dio;
      final history = context.read<HistoryService>();
      final media = context.read<SessionMedia>();
      final api = TranscriptionApi(dio);
      final effBpm = bpm > 0 && bpm <= 300 ? bpm : 60.0;
      final data = _selectedHeritageId.isNotEmpty
          ? await api.transcribeItem(
              _selectedHeritageId,
              bpm: effBpm,
              engine: _engine,
              autoBpm: _autoBpm,
            )
          : await api.transcribeBytes(
              _pickedBytes!,
              filename: _sourceLabel.isNotEmpty ? _sourceLabel : 'transcribe.wav',
              bpm: effBpm,
              engine: _engine,
              autoBpm: _autoBpm,
              onProgress: (a, b) {
                if (mounted && b > 0) {
                  setState(() => _progress = a / b);
                }
              },
            );
      if (_selectedHeritageId.isEmpty) {
        media.clearRecording();
      }
      history.add(
        HistoryEntry(
          id: HistoryService.newId(),
          kind: 'transcribe',
          title: strings.transcribeHistoryTitle(_sourceLabel, data.notes.length),
          status: 'done',
          at: DateTime.now(),
        ),
      );
      if (mounted) {
        if (data.detectedBpm != null && data.detectedBpm! > 0) {
          _bpm.text = data.detectedBpm!.round().toString();
        }
        setState(() => _result = data);
      }
    } catch (e) {
      if (mounted) {
        if (e is DioException && e.response?.statusCode == 503) {
          final data = e.response?.data;
          if (data is Map && data['detail'] == 'feature under maintenance') {
            final flags = FeatureFlagsProvider.maybeOf(context, listen: false);
            flags?.applyLocal(transcriptionEnabled: false);
            if (flags != null) {
              unawaited(flags.refresh(config.api.dio, serverUrl: config.baseUrl));
            }
          }
        }
        setState(() {
          _error = ApiClient.describe(e);
          _retryAction = _run;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _togglePreviewSynth() {
    final r = _result;
    if (r == null || r.notes.isEmpty) return;
    if (_previewWavBytes != null) {
      setState(() => _previewWavBytes = null);
      return;
    }
    final wav = MidiSynthWav.render(r.notes);
    if (wav.isNotEmpty) {
      setState(() => _previewWavBytes = wav);
    }
  }

  Future<void> _save(bool midi) async {
    if (_busy || _saving) return;
    final strings = context.read<LocaleProvider>().strings;
    final r = _result;
    if (r == null) {
      return;
    }
    if (r.sha.isEmpty || r.sha.length < 8) {
      setState(() {
        _error = strings.transcribeNoSha;
        _retryAction = null;
      });
      return;
    }
    setState(() {
      _savingKind = midi ? 'midi' : 'xml';
      _error = null;
      _retryAction = null;
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final api = TranscriptionApi(dio);
      final ext = midi ? 'mid' : 'musicxml';
      final name = 'hue_${r.sha.substring(0, 8)}.$ext';
      if (kIsWeb) {
        final url = midi ? api.midiUrl(r.sha, bpm: r.bpm) : api.xmlUrl(r.sha, bpm: r.bpm);
        var dl = url;
        try {
          final raw = url.substring(url.indexOf('/api/'));
          final qIdx = raw.indexOf('?');
          final pathOnly = qIdx >= 0 ? raw.substring(0, qIdx) : raw;
          final query = qIdx >= 0 ? raw.substring(qIdx + 1) : '';
          final res = await dio.get('/api/music/play-url', queryParameters: {'path': pathOnly});
          final data = res.data;
          if (data is Map && data['url'] is String && (data['url'] as String).isNotEmpty) {
            var signed = data['url'] as String;
            if (!signed.startsWith('http')) signed = '${dio.options.baseUrl}$signed';
            if (query.isNotEmpty) signed = signed.contains('?') ? '$signed&$query' : '$signed?$query';
            dl = signed;
          }
        } catch (_) {}
        triggerDownload(dl, name);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.transcribeDownloadedFile(name))),
          );
        }
        return;
      }
      var savePath = '${Directory.systemTemp.path}/$name';
      var savedNote = strings.transcribeSavedTempFile(name);
      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        try {
          final picked = await FilePicker.platform.saveFile(
            dialogTitle: strings.saveFileDialog(name),
            fileName: name,
          );
          if (picked == null) {
            return;
          }
          savePath = picked;
          savedNote = strings.transcribeSavedTo(savePath);
        } catch (_) {}
      }
      await api.download(midi ? api.midiUrl(r.sha, bpm: r.bpm) : api.xmlUrl(r.sha, bpm: r.bpm), savePath);
      if (Platform.isAndroid || Platform.isIOS) {
        await shareDownloadedFile(savePath, name);
        try {
          await File(savePath).delete();
        } catch (_) {}
        savedNote = strings.transcribeShareDialog(name);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(savedNote)),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = ApiClient.describe(e);
          _retryAction = () => _save(midi);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _savingKind = null);
      }
    }
  }

  @override
  void dispose() {
    _heritageCancel.cancel();
    _bpm.dispose();
    super.dispose();
  }

  Color _pitchAccent(BuildContext context, int midi) {
    return AppTheme.featureAccent(context, (midi % 12) % 8);
  }

  bool _isAdminViewer(BuildContext context) {
    try {
      return context.watch<AuthService>().isAdmin;
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final scheme = Theme.of(context).colorScheme;
    final features = FeatureFlagsProvider.maybeOf(context);
    final isAdmin = _isAdminViewer(context);
    if (features != null && !features.transcriptionEnabled && !isAdmin) {
      return ListView(
        padding: EdgeInsets.zero,
        children: [
          FeatureHeader(
            title: strings.featTranscriptionTitle,
            subtitle: strings.transcriptionHeaderSubtitle,
            icon: HueIcons.musicNote,
          ),
          MaintenanceBanner(
            featureName: strings.featTranscriptionTitle,
            onRefresh: () {
              final server = context.read<ServerConfig>();
              unawaited(features.refresh(server.api.dio, serverUrl: server.baseUrl));
            },
          ),
        ],
      );
    }
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        FeatureHeader(
          title: strings.featTranscriptionTitle,
          subtitle: strings.transcriptionHeaderSubtitle,
          icon: HueIcons.musicNote,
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
                      Text(strings.transcribePickHint),
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          FilledButton.icon(
                            onPressed: (_busy || _picking || _saving) ? null : _pickFile,
                            icon: const HueIcon(HueIcons.folderOpen),
                            label: Text(strings.transcribePickBtn),
                          ),
                          OutlinedButton.icon(
                            onPressed: (_busy || _picking || _saving) ? null : _useRecording,
                            icon: const HueIcon(HueIcons.mic),
                            label: Text(strings.transcribeUseLast),
                          ),
                          if (_pickedBytes != null)
                            OutlinedButton.icon(
                              onPressed: (_busy || _picking || _saving)
                                  ? null
                                  : () => setState(() => _showSourcePlayer = !_showSourcePlayer),
                              icon: HueIcon(_showSourcePlayer ? HueIcons.stop : HueIcons.playArrow),
                              label: Text(_showSourcePlayer ? strings.audioPause : strings.playBtn),
                            ),
                        ],
                      ),
                      if (_heritageItems.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        DropdownButtonFormField<String>(
                          initialValue: _selectedHeritageId.isEmpty ? null : _selectedHeritageId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: strings.transcribeFromHeritage,
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            for (final it in _heritageItems)
                              DropdownMenuItem(
                                value: it.id,
                                child: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (_busy || _picking || _saving)
                              ? null
                              : (val) {
                                  if (val == null) return;
                                  final picked = _heritageItems.where((e) => e.id == val).firstOrNull;
                                  setState(() {
                                    _selectedHeritageId = val;
                                    _pickedBytes = null;
                                    _waveform = null;
                                    _sourceLabel = picked?.title ?? val;
                                    _result = null;
                                    _previewWavBytes = null;
                                    _showSourcePlayer = false;
                                    _error = null;
                                    _retryAction = null;
                                  });
                                },
                        ),
                      ],
                      if (_sourceLabel.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text('${strings.transcribeSource}: $_sourceLabel', style: Theme.of(context).textTheme.bodySmall),
                        if (_waveform != null) ...[
                          const SizedBox(height: AppSpacing.sm),
                          WaveformView(data: _waveform!),
                        ],
                        if (_pickedBytes != null && _showSourcePlayer) ...[
                          const SizedBox(height: AppSpacing.sm),
                          AudioPlayerBar(
                            key: ValueKey('trans-src-$_sourceLabel-${_pickedBytes!.length}'),
                            bytes: _pickedBytes,
                            label: _sourceLabel,
                            compact: true,
                          ),
                        ],
                      ],
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.md,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _bpm,
                              enabled: !_autoBpm,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: strings.transcribeBpm,
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          FilterChip(
                            label: Text(strings.transcribeAutoBpm),
                            selected: _autoBpm,
                            onSelected: (v) => setState(() => _autoBpm = v),
                          ),
                          Text('${strings.transcribeEngine}:'),
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'basic_pitch', label: Text('Basic Pitch')),
                              ButtonSegment(value: 'dsp', label: Text('DSP')),
                            ],
                            selected: {_engine},
                            onSelectionChanged: (s) => setState(() => _engine = s.first),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      CommonButton(
                        label: strings.transcribeRunBtn,
                        loading: _busy,
                        onPressed: (_picking || _saving) ? null : _run,
                      ),
                    ],
                  ),
                ),
              ),
              if (_busy) ...[
                const SizedBox(height: AppSpacing.md),
                LinearProgressIndicator(value: _progress > 0 ? _progress : null),
                const SizedBox(height: AppSpacing.md),
                const SkeletonLoader(height: 180),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.md),
                ErrorPanel(
                  message: _error!,
                  onRetry: (_busy || _picking || _saving) ? null : _retryAction,
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(strings.transcribeNotesSummary(_result!.label, _result!.notes.length), style: Theme.of(context).textTheme.titleMedium),
                if (_engine == 'basic_pitch' && _result!.engine == 'dsp' && (_result!.engineError?.isNotEmpty ?? false)) ...[
                  const SizedBox(height: AppSpacing.xs),
                  HueChip(
                    label: strings.transcribeFallbackNotice,
                    icon: HueIcons.warning,
                    kind: AppStatusKind.warning,
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                SheetMusicView(
                  bpm: _result!.bpm,
                  notes: _result!.notes
                      .map((n) => SheetNote(midi: n.midi, start: n.start, end: n.end))
                      .toList(),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.md,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    HueButton(
                      label: strings.transcribeMidiBtn,
                      icon: HueIcons.audioFile,
                      variant: HueButtonVariant.gold,
                      loading: _savingKind == 'midi',
                      onPressed: (_saving || _busy) ? null : () => _save(true),
                    ),
                    HueButton(
                      label: strings.transcribeXmlBtn,
                      variant: HueButtonVariant.gold,
                      size: HueButtonSize.small,
                      loading: _savingKind == 'xml',
                      onPressed: (_saving || _busy) ? null : () => _save(false),
                    ),
                    OutlinedButton.icon(
                      icon: const HueIcon(HueIcons.playArrow, size: 16),
                      label: Text(strings.transcribePreviewNotes),
                      onPressed: _result!.notes.isEmpty ? null : _togglePreviewSynth,
                    ),
                  ],
                ),
                if (_previewWavBytes != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  AudioPlayerBar(
                    key: ValueKey('trans-synth-${_result!.sha}-${_result!.notes.length}'),
                    bytes: _previewWavBytes,
                    label: strings.transcribePreviewNotes,
                    compact: true,
                    autoPlay: true,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final n in _result!.notes.take(50))
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xs),
                        decoration: BoxDecoration(
                          color: Color.alphaBlend(
                            _pitchAccent(context, n.midi).withValues(alpha: 0.10),
                            scheme.surface,
                          ),
                          borderRadius: BorderRadius.circular(AppRadius.xl),
                          border: Border.all(color: _pitchAccent(context, n.midi).withValues(alpha: 0.45)),
                        ),
                        child: HueChip(
                          label: '${n.name} ${n.start}s - ${n.end}s',
                          icon: HueIcons.musicNote,
                        ),
                      ),
                  ],
                ),
                if (_result!.notes.length > 50)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      strings.transcribeMoreNotes(_result!.notes.length - 50),
                      style: Theme.of(context).textTheme.bodySmall,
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
