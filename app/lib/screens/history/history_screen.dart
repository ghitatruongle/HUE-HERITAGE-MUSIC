import 'dart:async';

import 'package:dio/dio.dart';

import '../../api/endpoints/music_api.dart';
import '../../models/music_task.dart';
import '../../services/auth_service.dart';
import '../../services/connectivity_guard.dart';
import '../../services/server_config.dart';
import '../creation/task_result_card.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../services/history_service.dart';
import '../../services/local_ai/local_creations_store.dart';
import '../../services/locale_provider.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/feature_header.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/media_visibility.dart';
import '../../widgets/status_colors.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/staggered_entrance.dart';

enum _HistoryRead { refresh, poll, more }

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> with WidgetsBindingObserver {
  static const int _pageSize = 30;
  static const _triggerPrefixes = [
    'hue_heritage_vocal, authentic Hue dialect singing',
    'hue_heritage_vocal',
    'hue_heritage_nha_nhac',
    'hue_heritage_solo_instrument',
    'cover uploaded audio:',
    'sing original heritage tune',
    'sing new lyrics on heritage melody',
  ];

  List<Map<String, dynamic>> _remote = [];
  Timer? _timer;
  CancelToken? _readToken;
  _HistoryRead? _reading;
  final _missingRemoteIds = <String>{};
  bool _hasLoadedRemote = false;
  bool _hasMoreRemote = false;
  bool _syncFailed = false;
  bool _loadMoreFailed = false;
  bool _appActive = true;
  bool _visible = true;
  String? _account;
  Dio? _client;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ConnectivityGuard.instance.reconnected.addListener(_onReconnect);
  }

  void _onReconnect() {
    if (_appActive && _visible) {
      unawaited(_refresh());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthService?>();
    final server = context.watch<ServerConfig?>();
    final nextVisible = MediaVisibility.of(context);
    final account = auth?.isLoggedIn == true ? auth?.username : null;
    final client = account != null && server?.hasServer == true ? server?.api.dio : null;
    final scopeChanged = _account != account || _client != client;
    if (scopeChanged) {
      _stopReading();
      _missingRemoteIds.clear();
      _account = account;
      _client = client;
      _remote = [];
      _playingEntryId = null;
      _hasLoadedRemote = false;
      _hasMoreRemote = false;
      _syncFailed = false;
      _loadMoreFailed = false;
      _visible = nextVisible;
      if (client != null && _appActive && _visible) scheduleMicrotask(_refresh);
      return;
    }
    if (nextVisible != _visible) {
      _visible = nextVisible;
      if (!_visible) {
        _stopReading();
      } else if (_appActive && _client != null) {
        scheduleMicrotask(_refresh);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    _appActive = active;
    if (!active) {
      _stopReading();
      return;
    }
    if (_visible && _client != null) {
      unawaited(_refresh());
    }
  }

  void _stopReading() {
    _timer?.cancel();
    _timer = null;
    _readToken?.cancel();
    _readToken = null;
    _reading = null;
  }

  @override
  void dispose() {
    _stopReading();
    WidgetsBinding.instance.removeObserver(this);
    ConnectivityGuard.instance.reconnected.removeListener(_onReconnect);
    super.dispose();
  }

  void _preservePlayingUrl(List<Map<String, dynamic>> incoming) {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final old in _remote) {
      if (old['id'] != _playingEntryId || old['status'] != 'done') continue;
      final url = old['audio_url'] as String? ?? '';
      final expiry = int.tryParse(Uri.tryParse(url)?.queryParameters['e'] ?? '') ?? 0;
      if (expiry <= nowSec + 60) continue;
      for (final row in incoming) {
        if (row['id'] == _playingEntryId && row['status'] == 'done') row['audio_url'] = url;
      }
    }
  }

  void _syncLocalStatuses(List<Map<String, dynamic>> rows) {
    final history = context.read<HistoryService>();
    final statuses = {for (final row in rows) row['id']: row['status']};
    for (final entry in history.entries) {
      final status = statuses[entry.id];
      if (status is String && entry.status != status) {
        unawaited(history.updateStatus(entry.id, status));
      }
    }
  }

  void _schedulePoll() {
    _timer?.cancel();
    _timer = null;
    if (!mounted || !_appActive || !_visible || _client == null) return;
    if (_syncFailed || _remote.any((row) => _pending(row['status']?.toString() ?? ''))) {
      _timer = Timer(Duration(seconds: _syncFailed ? 20 : 10), _syncFailed ? _refresh : _pollPending);
    }
  }

  Future<void> _refresh() => _readHistory(_HistoryRead.refresh);

  Future<void> _loadMore() => _readHistory(_HistoryRead.more);

  Future<void> _pollPending() => _readHistory(_HistoryRead.poll);

  Future<void> _readHistory(_HistoryRead mode) async {
    final dio = _client;
    if (!mounted || dio == null || !_visible || !_appActive) return;
    final refresh = mode == _HistoryRead.refresh;
    final more = mode == _HistoryRead.more;
    if (!refresh && _reading != null) return;
    if (more && !_hasMoreRemote) return;
    _stopReading();
    final token = CancelToken();
    _readToken = token;
    setState(() {
      _reading = mode;
      if (refresh && !_hasLoadedRemote) _syncFailed = false;
      if (more) _loadMoreFailed = false;
    });
    try {
      final api = MusicApi(dio);
      if (mode == _HistoryRead.poll) {
        await _updatePending(api, token);
      } else {
        await _readPages(api, token, append: more);
      }
    } on DioException {
      if (mounted && _readToken == token) {
        setState(() {
          _syncFailed = true;
          if (more) _loadMoreFailed = true;
        });
      }
    } finally {
      if (mounted && _readToken == token) {
        _readToken = null;
        setState(() => _reading = null);
        _schedulePoll();
      }
    }
  }

  Future<void> _readPages(MusicApi api, CancelToken token, {required bool append}) async {
    final offset = append ? _remote.length : 0;
    final target = append || _remote.length <= _pageSize
        ? _pageSize
        : ((_remote.length + _pageSize - 1) ~/ _pageSize) * _pageSize;
    final rows = <Map<String, dynamic>>[];
    var hasMore = true;
    while (rows.length < target && hasMore) {
      final limit = (target - rows.length).clamp(1, 500);
      final page = await api.creations(
        limit: limit,
        offset: offset + rows.length,
        compact: true,
        cancelToken: token,
      );
      if (!mounted || token != _readToken) return;
      rows.addAll(page);
      hasMore = page.length == limit;
    }
    _preservePlayingUrl(rows);
    final byId = {
      if (append) for (final row in _remote) row['id']: row,
      for (final row in rows) row['id']: row,
    };
    setState(() {
      if (!append && !hasMore) {
        _missingRemoteIds.addAll(_remote.map((r) => r['id'] as String));
      }
      _missingRemoteIds.removeAll(byId.keys);
      _remote = byId.values.toList();
      _hasMoreRemote = hasMore;
      _hasLoadedRemote = true;
      _loadMoreFailed = false;
      _syncFailed = false;
    });
    _syncLocalStatuses(rows);
  }

  Future<void> _updatePending(MusicApi api, CancelToken token) async {
    final pending = [
      for (final row in _remote)
        if (_pending(row['status'] as String)) row['id'] as String,
    ];
    final updates = <String, Map<String, dynamic>>{};
    const batchSize = 50;
    for (var start = 0; start < pending.length; start += batchSize) {
      var ids = pending.sublist(start, (start + batchSize).clamp(0, pending.length));
      for (var attempt = 0; attempt < 2 && ids.isNotEmpty; attempt++) {
        final rows = await api.creations(ids: ids, limit: ids.length, compact: true, cancelToken: token);
        if (!mounted || token != _readToken) return;
        for (final row in rows) {
          updates[row['id'] as String] = row;
        }
        ids = ids.where((id) => !updates.containsKey(id)).toList();
      }
    }
    final missing = pending.toSet().difference(updates.keys.toSet());
    setState(() {
      _missingRemoteIds.addAll(missing);
      _remote = [
        for (final row in _remote)
          if (!missing.contains(row['id'])) updates[row['id']] ?? row,
      ];
      _syncFailed = false;
    });
    _syncLocalStatuses(updates.values.toList());
    if (_remote.isEmpty && _hasMoreRemote) {
      await _readPages(api, token, append: false);
    }
  }

  bool _pending(String status) => const ['queued', 'running', 'pending'].contains(status) || status.startsWith('colab_');

  String _cleanTitle(String? raw) {
    var text = (raw ?? '').trim();
    var changed = true;
    while (changed && text.isNotEmpty) {
      changed = false;
      final lower = text.toLowerCase();
      for (final prefix in _triggerPrefixes) {
        if (lower.startsWith(prefix.toLowerCase())) {
          text = text.substring(prefix.length).replaceFirst(RegExp(r'^[\s,:;\-]+'), '');
          changed = true;
          break;
        }
      }
    }
    return text.trim();
  }

  Future<void> _cancel(String id) async {
    final client = _client;
    if (client == null) return;
    try {
      await MusicApi(client).cancelTask(id);
      if (mounted && client == _client) await _pollPending();
    } on DioException {
      if (mounted && client == _client) setState(() => _syncFailed = true);
    }
  }

  Widget _serverTile(Map<String, dynamic> row, String? title, LocaleProvider locale) {
    final strings = locale.strings;
    final task = MusicTask.fromJson(row);
    final expanded = _playingEntryId == task.id;
    final saved = row['saved_title']?.toString().trim() ?? '';
    final params = row['params'];
    final prompt = params is Map ? _cleanTitle(params['prompt']?.toString()) : '';
    final cleanedTitle = _cleanTitle(title);
    final label = saved.isNotEmpty
        ? saved
        : cleanedTitle.isNotEmpty
            ? cleanedTitle
            : prompt.isNotEmpty
                ? prompt
                : _kindLabel(task.kind, locale);
    final at = DateTime.tryParse("${row['created_at']}Z")?.toLocal();
    final status = ['done','error','cancelled','running','queued'].contains(task.status) || task.status.startsWith('colab_')
        ? strings.colabState(task.status) : task.status;
    final shortId = task.id.length > 8 ? task.id.substring(0, 8) : task.id;
    return Card(
      key: ValueKey(task.id),
      child: Column(children: [
        ListTile(
          title: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text([if (at != null) _formatDate(at), status, if (expanded) '#$shortId'].join(' · ')),
          trailing: RotatedBox(quarterTurns: expanded ? 2 : 0, child: const HueIcon(HueIcons.expandMore)),
          onTap: () {
            setState(() => _playingEntryId = expanded ? null : task.id);
            if (!expanded && _pending(task.status)) _pollPending();
          },
        ),
        if (expanded)
          TaskResultCard(task: task, statusLabel: status, polling: _pending(task.status), onCancel: _cancel),
        if (expanded && task.status.startsWith('colab_'))
          TextButton(onPressed: () => _cancel(task.id), child: Text(strings.colabCancel)),
      ]),
    );
  }

  Future<void> _confirmLegacyImport(
    BuildContext context,
    HistoryService history,
    LocalCreationsStore? localStore,
    dynamic strings,
  ) async {
    final auth = context.read<AuthService?>();
    final server = context.read<ServerConfig?>();
    final messenger = ScaffoldMessenger.of(context);
    if (auth == null || !auth.isLoggedIn || server == null) return;
    final revision = AuthService.sessionRevision;
    final host = server.baseUrl;
    bool valid() => mounted && auth.isLoggedIn && AuthService.sessionRevision == revision && host == server.baseUrl;
    final targetLabel = '${auth.username ?? ''} ($host)';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.legacyImportTitle),
        content: Text(strings.legacyImportConfirmBody(targetLabel)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.cancelBtn),
          ),
          FilledButton(
            key: const Key('legacy-import-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.legacyImportBtn),
          ),
        ],
      ),
    );
    if (confirmed != true || !valid()) return;
    final hCount = history.hasLegacyData ? await history.importLegacyData() : 0;
    if (!valid()) return;
    final cCount = (localStore?.hasLegacyData == true) ? await localStore!.importLegacyData() : 0;
    if (valid()) {
      messenger.showSnackBar(
        SnackBar(content: Text(strings.legacyImportDone(hCount, cCount))),
      );
    }
  }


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
    final historyService = context.watch<HistoryService>();
    final localStore = LocalCreationsStore.maybeOf(context);
    final allEntries = historyService.entries;
    final showLegacyBanner = context.watch<AuthService?>()?.isLoggedIn == true &&
        (historyService.hasLegacyData || localStore?.hasLegacyData == true);

    final showsServer = _selectedFilter == 'all' || _selectedFilter == 'sing';
    final serverRows = showsServer ? _remote : const <Map<String, dynamic>>[];
    final serverIds = _remote.map((row) => row['id']).toSet();
    final titles = {for (final entry in allEntries) entry.id: entry.title};
    final local = allEntries.where((entry) =>
        !serverIds.contains(entry.id) &&
        (entry.localFilePath.isNotEmpty || !_missingRemoteIds.contains(entry.id))).toList();
    final selectedKinds = _chipKinds[_selectedFilter] ?? const <String>[];
    final entries = _selectedFilter == 'all'
        ? local
        : local.where((e) => selectedKinds.contains(e.kind)).toList();
    final showInitialLoading = showsServer && _client != null && !_hasLoadedRemote && !_syncFailed && entries.isEmpty && serverRows.isEmpty;
    final showInitialError = showsServer && _client != null && _syncFailed && !_hasLoadedRemote && entries.isEmpty && serverRows.isEmpty;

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
                            _client == null ? strings.historyPrivacyNote : strings.musicHistoryPrivacy,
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
                        _filterChip('all', strings.historyFilterAll, serverIds.length + local.length),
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
                        _filterChip('sing', strings.navCreation, serverIds.length + local.where((e) => _chipKinds['sing']!.contains(e.kind)).length),
                        const SizedBox(width: 8),
                        _filterChip('instruments', strings.historyKindInstruments, allEntries.where((e) => _chipKinds['instruments']!.contains(e.kind)).length),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (showLegacyBanner)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.md),
                child: Card(
                  key: const Key('legacy-import-banner'),
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(strings.legacyImportTitle, style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          strings.legacyImportSummary(historyService.legacyCount, localStore?.legacyCount ?? 0),
                          style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
                        ),
                        if (historyService.legacyFull) Text(strings.legacyHistoryFull),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            FilledButton(
                              key: const Key('legacy-import-btn'),
                              onPressed: historyService.legacyFull && localStore?.hasLegacyData != true
                                  ? null
                                  : () => _confirmLegacyImport(context, historyService, localStore, strings),
                              child: Text(strings.legacyImportBtn),
                            ),
                            TextButton(
                              key: const Key('legacy-dismiss-btn'),
                              onPressed: () async {
                                if (historyService.hasLegacyData) await historyService.dismissLegacyImport();
                                if (localStore?.hasLegacyData == true) await localStore!.dismissLegacyImport();
                              },
                              child: Text(strings.legacyDismissBtn),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_client != null && (_selectedFilter == 'all' || _selectedFilter == 'sing'))
            SliverToBoxAdapter(child: ListTile(
              title: Text(strings.serverMusic),
              subtitle: _syncFailed ? Text(strings.musicSyncFailed) : null,
              trailing: IconButton(onPressed: _refresh, tooltip: strings.colabRefresh, icon: const HueIcon(HueIcons.refresh)),
            )),
          if (serverRows.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              sliver: SliverList.builder(
                itemCount: serverRows.length,
                itemBuilder: (_, index) => _serverTile(serverRows[index], titles[serverRows[index]['id']], locale),
              ),
            ),
          if (serverRows.isNotEmpty && _hasMoreRemote)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl, vertical: AppSpacing.sm),
                child: Column(
                  children: [
                    if (_loadMoreFailed) ...[
                      Text(
                        strings.musicSyncFailed,
                        key: const Key('history-load-more-error'),
                        style: TextStyle(fontSize: AppFontSize.sm, color: scheme.error),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                    ],
                    Center(
                      child: OutlinedButton(
                        key: const Key('history-load-more'),
                        onPressed: _reading != null ? null : _loadMore,
                        child: _reading == _HistoryRead.more
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(strings.historyLoadMore),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (showInitialLoading)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                key: const Key('history-loading'),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: AppSpacing.md),
                    Text(strings.historyLoading),
                  ],
                ),
              ),
            )
          else if (showInitialError)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: ErrorPanel(
                  key: const Key('history-sync-error'),
                  message: strings.musicSyncFailed,
                  onRetry: _refresh,
                ),
              ),
            )
          else if (entries.isEmpty && serverRows.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(icon: HueIcons.historyToggleOff, title: strings.emptyHistory),
            ),
          if (entries.isNotEmpty)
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
