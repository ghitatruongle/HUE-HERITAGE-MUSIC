import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../models/music_task.dart';
import '../../services/download_helper.dart';
import '../../services/file_saver.dart';
import '../../services/locale_provider.dart';
import '../../services/server_config.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/hue_button.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/status_colors.dart' as sc;

class TaskResultCard extends StatefulWidget {
  final MusicTask task;
  final bool polling;
  final String? statusLabel;
  final bool cancelling;
  final void Function(String taskId) onCancel;

  const TaskResultCard({
    super.key,
    required this.task,
    required this.polling,
    required this.onCancel,
    this.cancelling = false,
    this.statusLabel,
  });

  @override
  State<TaskResultCard> createState() => _TaskResultCardState();
}

class _TaskResultCardState extends State<TaskResultCard> {
  bool _saving = false;
  late DateTime _taskStartedAt;
  late DateTime _phaseStartedAt;
  double _phaseStartProgress = 0.0;
  String _activePhase = '';
  Timer? _ticker;

  String _phaseBucket(MusicTask t) {
    final raw = '${t.info} ${t.reason}'.toLowerCase();
    if (raw.contains('cancelling')) return 'cancelling';
    if (raw.contains('saving_wav')) return 'saving';
    if (raw.contains('vae_decoding') || raw.contains('vae_tile')) return 'vae_decode';
    if (raw.contains('text_encoding') || raw.contains('vae_encoding')) return 'encoding';
    if (raw.contains('dit_step') || raw.contains('encoding_and_dit')) return 'dit';
    return 'loading';
  }

  String _computePhaseEta(MusicTask t, double p) {
    if (p >= 0.99) return '';
    final phase = _phaseBucket(t);
    if (phase == 'loading' || phase == 'encoding' || phase == 'cancelling' || phase == 'saving') {
      return '';
    }
    final dt = DateTime.now().difference(_phaseStartedAt).inSeconds;
    final dp = p - _phaseStartProgress;
    if (phase == 'dit') {
      if (dt < 2 || dp < 0.03) return '';
      final rem = (dt * (1.0 - p) / dp).round();
      return _formatMmSs(rem.clamp(1, 3600));
    }
    if (phase == 'vae_decode') {
      if (dt < 1 || dp < 0.01) return '';
      final rem = (dt * (0.99 - p) / dp).round();
      return _formatMmSs(rem.clamp(1, 600));
    }
    return '';
  }

  bool get _shouldTick {
    final st = widget.task.status;
    return widget.polling &&
        widget.task.progress != null &&
        (st == 'running' || st == 'pending' || st == 'queued');
  }

  void _syncTicker() {
    if (_shouldTick) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {});
        }
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _taskStartedAt = now;
    _phaseStartedAt = now;
    _activePhase = _phaseBucket(widget.task);
    _phaseStartProgress = (widget.task.progress ?? 0.0).clamp(0.0, 1.0);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant TaskResultCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final now = DateTime.now();
    final nextPhase = _phaseBucket(widget.task);
    if (oldWidget.task.id != widget.task.id) {
      _taskStartedAt = now;
      _activePhase = nextPhase;
      _phaseStartedAt = now;
      _phaseStartProgress = (widget.task.progress ?? 0.0).clamp(0.0, 1.0);
    } else if (nextPhase != _activePhase) {
      _activePhase = nextPhase;
      _phaseStartedAt = now;
      _phaseStartProgress = (widget.task.progress ?? 0.0).clamp(0.0, 1.0);
    }
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }

  String _formatMmSs(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    final m = s ~/ 60;
    final rem = s % 60;
    return '${m.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
  }

  String _resolvedAudioUrl(ServerConfig server) {
    final raw = widget.task.audioUrl.trim();
    if (raw.isEmpty) return '';
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }
    return '${server.baseUrl}$raw';
  }

  String _suggestedFileName() {
    final idPart = widget.task.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final stem = idPart.isEmpty ? 'hue_music' : 'hue_$idPart';
    final pathSource = widget.task.localFilePath.isNotEmpty
        ? widget.task.localFilePath
        : widget.task.audioUrl.split('?').first;
    final lower = pathSource.toLowerCase();
    final ext = lower.endsWith('.wav')
        ? 'wav'
        : (lower.endsWith('.flac') ? 'flac' : 'mp3');
    return '$stem.$ext';
  }

  Future<String> _resolveDownloadUrl(
    Dio dio,
    String rawUrl, {
    bool forWebDownload = false,
    bool forceResign = false,
  }) async {
    final parsed = Uri.tryParse(rawUrl);
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final exp = int.tryParse(parsed?.queryParameters['e'] ?? '');
    final hasValidSig = parsed != null &&
        parsed.queryParameters.containsKey('e') &&
        parsed.queryParameters.containsKey('s') &&
        exp != null &&
        exp > nowSec + 60;
    final isExpired = exp != null && exp <= nowSec;
    String addDownloadFlag(String url) {
      if (!forWebDownload) return url;
      final uri = Uri.tryParse(url);
      if (uri == null) return url;
      if (uri.queryParameters['download'] == '1') return url;
      final nextParams = Map<String, String>.from(uri.queryParameters)..['download'] = '1';
      return uri.replace(queryParameters: nextParams).toString();
    }
    if (hasValidSig && !forceResign) return addDownloadFlag(rawUrl);
    final idx = rawUrl.indexOf('/api/');
    if (idx < 0) return addDownloadFlag(rawUrl);
    final pathAndQuery = rawUrl.substring(idx);
    final qIdx = pathAndQuery.indexOf('?');
    final path = qIdx >= 0 ? pathAndQuery.substring(0, qIdx) : pathAndQuery;
    final rawQuery = qIdx >= 0 ? pathAndQuery.substring(qIdx + 1) : '';
    final extraParams = <String>[];
    if (rawQuery.isNotEmpty) {
      for (final part in rawQuery.split('&')) {
        final key = part.split('=').first;
        if (key == 'e' || key == 's' || key.isEmpty) continue;
        extraParams.add(part);
      }
    }
    final query = extraParams.join('&');
    try {
      final res = await dio.get('/api/music/play-url', queryParameters: {'path': path});
      final data = res.data;
      if (data is Map && data['url'] is String && (data['url'] as String).isNotEmpty) {
        var signed = data['url'] as String;
        if (!signed.startsWith('http')) {
          signed = '${dio.options.baseUrl}$signed';
        }
        if (query.isNotEmpty) {
          signed = signed.contains('?') ? '$signed&$query' : '$signed?$query';
        }
        return addDownloadFlag(signed);
      }
    } catch (_) {
      if (isExpired || forWebDownload) {
        rethrow;
      }
    }
    if (isExpired || forWebDownload) {
      throw StateError('download_url_unavailable');
    }
    return addDownloadFlag(rawUrl);
  }

  Future<void> _downloadWithRetry(Dio dio, String rawUrl, String destPath) async {
    final dlUrl = await _resolveDownloadUrl(dio, rawUrl);
    try {
      await dio.download(dlUrl, destPath);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 401 && code != 403) rethrow;
      final resigned = await _resolveDownloadUrl(dio, rawUrl, forceResign: true);
      await dio.download(resigned, destPath);
    }
  }

  Future<void> _saveAudio() async {
    if (_saving) return;
    final strings = context.read<LocaleProvider>().strings;
    final server = context.read<ServerConfig>();
    final hasLocal = !kIsWeb && widget.task.localFilePath.isNotEmpty;
    final rawUrl = _resolvedAudioUrl(server);
    if (!hasLocal && rawUrl.isEmpty) return;

    setState(() => _saving = true);
    try {
      final fileName = _suggestedFileName();
      if (kIsWeb) {
        final dlUrl = await _resolveDownloadUrl(server.api.dio, rawUrl, forWebDownload: true);
        triggerDownload(dlUrl, fileName);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.taskDownloadStarted(fileName))),
          );
        }
        return;
      }

      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        final picked = await FilePicker.platform.saveFile(
          dialogTitle: strings.saveFileDialog(fileName),
          fileName: fileName,
        );
        if (picked == null || picked.isEmpty) return;
        if (hasLocal) {
          await File(widget.task.localFilePath).copy(picked);
        } else {
          await _downloadWithRetry(server.api.dio, rawUrl, picked);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.taskSavedTo(picked))),
          );
        }
        return;
      }

      final tempPath = '${Directory.systemTemp.path}/$fileName';
      if (hasLocal) {
        await File(widget.task.localFilePath).copy(tempPath);
      } else {
        await _downloadWithRetry(server.api.dio, rawUrl, tempPath);
      }
      if (Platform.isAndroid || Platform.isIOS) {
        await shareDownloadedFile(tempPath, fileName);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.taskShareDialog(fileName))),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.taskSaveFailed)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final server = context.read<ServerConfig>();
    final task = widget.task;
    final hasLocal = !kIsWeb && task.localFilePath.isNotEmpty;
    final fullUrl = _resolvedAudioUrl(server);
    final hasAudio = hasLocal || task.audioUrl.isNotEmpty;

    final scheme = Theme.of(context).colorScheme;
    final statusColor = sc.statusColor(context, task.status);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: task.status == 'done' ? AppTheme.goldReadable(context) : scheme.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              Text(strings.taskStatusLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: AppFontSize.md)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                decoration: BoxDecoration(
                  color: statusColor.withAlpha(40),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Text(
                  widget.statusLabel ?? task.status,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: AppFontSize.sm,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (widget.polling)
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.goldReadable(context), width: 1.4),
                  ),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: AppTheme.goldReadable(context),
                    ),
                  ),
                ),
              if (widget.polling &&
                  (task.status == 'running' || task.status == 'pending' || task.status == 'queued'))
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                    minimumSize: const Size(48, 48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                    visualDensity: VisualDensity.standard,
                  ),
                  icon: HueIcon(HueIcons.close, size: 14, color: scheme.onSurfaceVariant),
                  label: Text(strings.cancelBtn, style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant)),
                  onPressed: widget.cancelling ? null : () => widget.onCancel(task.id),
                ),
            ],
          ),
          if ((task.status == 'running' || task.status == 'pending' || task.status == 'queued') &&
              task.progress != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Builder(
              builder: (ctx) {
                final p = task.progress!.clamp(0.0, 1.0);
                final elapsedSec = DateTime.now().difference(_taskStartedAt).inSeconds;
                final elapsed = _formatMmSs(elapsedSec);
                final eta = _computePhaseEta(task, p);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.xs),
                      child: LinearProgressIndicator(
                        value: p,
                        minHeight: 6,
                        color: AppTheme.goldReadable(ctx),
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      strings.taskProgressMeta((p * 100).round(), elapsed, eta),
                      style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
                    ),
                  ],
                );
              },
            ),
          ],
          if (task.reason.isNotEmpty &&
              task.status != 'failed' &&
              task.status != 'error') ...[
            const SizedBox(height: 6),
            Text(strings.taskNotice(task.reason), style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant)),
          ],
          if (task.status == 'failed' || task.status == 'error') ...[
            const SizedBox(height: 8),
            ErrorPanel(
              message: task.reason.isNotEmpty
                  ? strings.taskNotice(task.reason)
                  : strings.taskFailedGeneric,
            ),
          ],
          if (task.status == 'blocked') ...[
            const SizedBox(height: 8),
            Text(
              strings.taskBlockedNote,
              style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
            ),
          ],
          if (task.status == 'done' && hasAudio) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                HueIcon(HueIcons.verified, size: 16, color: AppTheme.goldReadable(context)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    strings.taskAiGenerated,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: AppFontSize.sm, fontWeight: FontWeight.bold, color: AppTheme.goldReadable(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (hasLocal)
              AudioPlayerBar(key: ValueKey('task_local_${task.id}_${task.localFilePath}'), filePath: task.localFilePath)
            else
              AudioPlayerBar(
                key: ValueKey('task_audio_${task.id}_${Uri.tryParse(fullUrl)?.path ?? fullUrl}'),
                url: fullUrl,
                dio: server.api.dio,
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: HueButton(
                label: _saving ? strings.taskDownloading : strings.taskDownloadBtn,
                icon: HueIcons.download,
                variant: HueButtonVariant.gold,
                size: HueButtonSize.small,
                loading: _saving,
                onPressed: _saving ? null : _saveAudio,
              ),
            ),
            if (hasLocal) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                strings.localCreationSavedToLibrary,
                style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
