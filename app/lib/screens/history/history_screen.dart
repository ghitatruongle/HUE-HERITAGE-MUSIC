import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../services/history_service.dart';
import '../../services/local_ai/local_creations_store.dart';
import '../../services/locale_provider.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/feature_header.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_colors.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/staggered_entrance.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _selectedFilter = 'all';
  String? _playingEntryId;

  static const Map<String, List<String>> _chipKinds = {
    'all': [],
    'analyze-pitch': ['analyze-pitch'],
    'instruments': ['instruments'],
    'practice': ['practice', 'compare'],
    'compare-tune': ['compare-tune'],
    'transcribe': ['transcribe'],
    'restore': ['restore', 'restore-upload'],
    'sing': ['sing_original', 'sing_new_lyrics', 'generate', 'cover'],
  };

  @override
  Widget build(BuildContext context) {
    final locale = context.watch<LocaleProvider>();
    final strings = locale.strings;
    final scheme = Theme.of(context).colorScheme;
    final allEntries = context.watch<HistoryService>().entries;

    final selectedKinds = _chipKinds[_selectedFilter] ?? const <String>[];
    final entries = _selectedFilter == 'all'
        ? allEntries
        : allEntries.where((e) => selectedKinds.contains(e.kind)).toList();

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FeatureHeader(
                    title: strings.taskHistoryTitle,
                    icon: HueIcons.historyToggleOff,
                    actions: [
                      if (allEntries.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () => _confirmClear(context, strings),
                          icon: const HueIcon(HueIcons.deleteSweep, size: 18, decorative: true),
                          label: Text(strings.clearHistory),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: scheme.error,
                            side: BorderSide(color: scheme.error.withValues(alpha: 0.5)),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppTheme.emeraldReadable(context).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: AppTheme.emeraldReadable(context).withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        HueIcon(HueIcons.verified,
                            color: AppTheme.emeraldReadable(context), size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            strings.historyPrivacyNote,
                            style: TextStyle(
                              fontSize: AppFontSize.sm,
                              fontWeight: FontWeight.w500,
                              color: AppTheme.emeraldReadable(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _filterChip('all', strings.historyFilterAll, allEntries.length),
                        const SizedBox(width: 8),
                        _filterChip('analyze-pitch', strings.featAnalysisTitle, allEntries.where((e) => _chipKinds['analyze-pitch']!.contains(e.kind)).length),
                        const SizedBox(width: 8),
                        _filterChip('practice', strings.historyFilterPractice, allEntries.where((e) => _chipKinds['practice']!.contains(e.kind)).length),
                        const SizedBox(width: 8),
                        _filterChip('compare-tune', strings.restorationTabCompare, allEntries.where((e) => _chipKinds['compare-tune']!.contains(e.kind)).length),
                        const SizedBox(width: 8),
                        _filterChip('transcribe', strings.featTranscriptionTitle, allEntries.where((e) => _chipKinds['transcribe']!.contains(e.kind)).length),
                        const SizedBox(width: 8),
                        _filterChip('restore', strings.navRestoration, allEntries.where((e) => _chipKinds['restore']!.contains(e.kind)).length),
                        const SizedBox(width: 8),
                        _filterChip('sing', strings.navCreation, allEntries.where((e) => _chipKinds['sing']!.contains(e.kind)).length),
                        const SizedBox(width: 8),
                        _filterChip('instruments', strings.historyKindInstruments, allEntries.where((e) => _chipKinds['instruments']!.contains(e.kind)).length),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (entries.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(icon: HueIcons.historyToggleOff, title: strings.emptyHistory),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxxl),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => StaggeredEntrance(
                    index: index,
                    maxAnimatedIndex: 11,
                    child: _localTile(context, entries[index], locale),
                  ),
                  childCount: entries.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterChip(String key, String label, int count) {
    final isSelected = _selectedFilter == key;
    final primary = Theme.of(context).colorScheme.primary;
    return FilterChip(
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      selected: isSelected,
      label: Text('$label ($count)'),
      onSelected: (_) => setState(() {
        _selectedFilter = key;
        _playingEntryId = null;
      }),
      selectedColor: primary.withValues(alpha: 0.2),
      checkmarkColor: primary,
      labelStyle: TextStyle(
        fontSize: AppFontSize.sm,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: isSelected ? primary : null,
      ),
    );
  }

  String _resolveLocalAudioPath(HistoryEntry e, LocalCreationsStore? store) {
    if (kIsWeb || e.localFilePath.isEmpty) return '';
    if (store == null) return e.localFilePath;
    final targetBase = e.localFilePath.split('/').last.split('\\').last;
    for (final c in store.entries) {
      if (c.filePath == e.localFilePath || c.id == e.id) {
        return c.filePath;
      }
      final cBase = c.filePath.split('/').last.split('\\').last;
      if (targetBase.isNotEmpty && cBase == targetBase) {
        return c.filePath;
      }
    }
    return '';
  }

  Widget _localTile(BuildContext context, HistoryEntry e, LocaleProvider locale) {
    final primary = Theme.of(context).colorScheme.primary;
    final successColor = AppTheme.statusReadable(context, AppStatusKind.success);
    final localStore = LocalCreationsStore.maybeOf(context);
    final resolvedPath = _resolveLocalAudioPath(e, localStore);
    final hasLocalAudio = resolvedPath.isNotEmpty;
    final isExpanded = hasLocalAudio && _playingEntryId == e.id;
    final tile = ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: HueIcon(_kindIcon(e.kind), color: primary, size: 22, decorative: true),
      ),
      title: Text(
        e.title.isEmpty ? _kindLabel(e.kind, locale) : e.title,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: AppFontSize.lg),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Wrap(
          spacing: 4,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(_kindLabel(e.kind, locale), style: TextStyle(fontSize: AppFontSize.xs, color: AppTheme.goldReadable(context), fontWeight: FontWeight.w600)),
            const Text(' • ', style: TextStyle(fontSize: AppFontSize.xs)),
            Text(_formatDate(e.at), style: TextStyle(fontSize: AppFontSize.xs, color: Theme.of(context).colorScheme.onSurfaceVariant)),
            if (e.score != null) ...[
              const Text(' • ', style: TextStyle(fontSize: AppFontSize.xs)),
              Text(
                locale.strings.historyScore(e.score!.toStringAsFixed(1)),
                style: TextStyle(fontSize: AppFontSize.xs, color: successColor, fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _statusChip(e.status, locale),
          IconButton(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            tooltip: locale.strings.historyDeleteEntry,
            icon: const HueIcon(HueIcons.delete, size: 18, decorative: true),
            onPressed: () {
              if (_playingEntryId == e.id) {
                setState(() => _playingEntryId = null);
              }
              context.read<HistoryService>().remove(e.id);
            },
          ),
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(
          color: Theme.of(context).colorScheme.outline,
        ),
      ),
      child: hasLocalAudio
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                tile,
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _playingEntryId = isExpanded ? null : e.id;
                        });
                      },
                      icon: HueIcon(
                        isExpanded ? HueIcons.stop : HueIcons.playArrow,
                        size: 16,
                        color: primary,
                        decorative: true,
                      ),
                      label: Text(
                        isExpanded
                            ? locale.strings.historyHidePlayerBtn
                            : locale.strings.historyPlayLocalBtn,
                      ),
                    ),
                  ),
                ),
                if (isExpanded)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                    child: AudioPlayerBar(
                      key: ValueKey('hist-${e.id}'),
                      filePath: resolvedPath,
                      compact: true,
                    ),
                  ),
              ],
            )
          : tile,
    );
  }

  Widget _statusChip(String status, LocaleProvider locale) {
    final color = statusColor(context, status);
    final label = switch (status) {
      'done' => locale.strings.historyStatusDone,
      'error' => locale.strings.historyStatusError,
      'running' => locale.strings.historyStatusRunning,
      _ => status,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 0.8),
      ),
      child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: AppFontSize.xs)),
    );
  }

  void _confirmClear(BuildContext context, dynamic strings) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.clearHistory),
        content: Text(strings.confirmClearHistory),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.cancelBtn),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () {
              setState(() => _playingEntryId = null);
              context.read<HistoryService>().clear();
              Navigator.pop(ctx);
            },
            child: Text(strings.deleteBtn),
          ),
        ],
      ),
    );
  }

  IconData _kindIcon(String kind) => switch (kind) {
        'transcribe' => HueIcons.musicNote,
        'restore' => HueIcons.healing,
        'restore-upload' => HueIcons.uploadFile,
        'instruments' => HueIcons.piano,
        'generate' => HueIcons.autoAwesome,
        'cover' => HueIcons.shuffle,
        'compare' => HueIcons.mic,
        'compare-tune' => HueIcons.compareArrows,
        'analyze-pitch' => HueIcons.queryStats,
        'practice' => HueIcons.school,
        'sing_original' || 'sing_new_lyrics' => HueIcons.autoAwesome,
        _ => HueIcons.task,
      };

  String _kindLabel(String kind, LocaleProvider locale) {
    final s = locale.strings;
    return switch (kind) {
      'transcribe' => s.featTranscriptionTitle,
      'restore' || 'restore-upload' => s.navRestoration,
      'instruments' => s.navInstruments,
      'generate' => s.navCreation,
      'cover' => s.navCover,
      'compare' => s.navLearning,
      'compare-tune' => s.restorationTabCompare,
      'analyze-pitch' => s.featAnalysisTitle,
      'practice' => s.historyFilterPractice,
      'sing_original' || 'sing_new_lyrics' => s.navCreation,
      _ => kind.isEmpty ? s.taskHistoryTitle : kind,
    };
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
