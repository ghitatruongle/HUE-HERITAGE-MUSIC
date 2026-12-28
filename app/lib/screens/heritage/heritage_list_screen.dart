import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/heritage_api.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../models/heritage_item.dart';
import '../../services/auth_service.dart';
import '../../services/download_helper.dart';
import '../../services/feature_flags_provider.dart';
import '../../services/file_saver.dart';
import '../../services/local_ai/local_creations_store.dart';
import '../../services/locale_provider.dart';
import '../../services/practice_resume.dart';
import '../../core/query_epoch.dart';
import '../../services/server_config.dart';
import '../creation/creation_screen.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/common_button.dart';
import '../../widgets/feature_header.dart';
import '../../widgets/heritage_youtube_dialog.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/skeleton_loader.dart';
import '../../widgets/staggered_entrance.dart';
import '../../widgets/youtube_embed_player.dart';
import '../../widgets/youtube_thumbnail.dart';

class HeritageListScreen extends StatefulWidget {
  static final ValueNotifier<String?> pendingItemId = ValueNotifier<String?>(null);

  final ValueChanged<String>? onNavigateToTab;

  const HeritageListScreen({super.key, this.onNavigateToTab});

  @override
  State<HeritageListScreen> createState() => _HeritageListScreenState();
}

class _HeritageListScreenState extends State<HeritageListScreen> {
  final GlobalKey _listKey = GlobalKey();
  final GlobalKey _desktopPlayerKey = GlobalKey();
  final GlobalKey _sheetPlayerKey = GlobalKey();
  final GlobalKey _paneKey = GlobalKey();
  final ValueNotifier<bool> _panePauseSignal = ValueNotifier<bool>(false);
  final _searchCtrl = TextEditingController();
  final List<HeritageItem> _items = [];
  int _total = 0;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasError = false;
  bool _paneMounted = false;
  HeritageItem? _selectedItem;
  HeritageItem? _paneItem;
  bool _preferYoutube = false;
  int _playRequest = 0;
  String? _requestedId;
  bool _showOrnamentedLyrics = true;
  static const String _favoritesPrefKey = 'hue_heritage_favorites_v1';
  String _categoryFilter = 'all';
  String _sortOrder = 'newest';
  double _lyricsFontSize = 18.0;
  Timer? _searchDebounce;
  final Set<String> _favorites = <String>{};

  @override
  void initState() {
    super.initState();
    HeritageListScreen.pendingItemId.addListener(_onPendingItemChanged);
    unawaited(_loadFavorites());
    _reload();
  }

  Future<void> _loadFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_favoritesPrefKey);
      if (saved != null && mounted) {
        setState(() {
          _favorites
            ..clear()
            ..addAll(saved);
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleFavorite(String id) async {
    setState(() {
      if (!_favorites.remove(id)) {
        _favorites.add(id);
      }
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_favoritesPrefKey, _favorites.toList());
    } catch (_) {}
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) unawaited(_reload());
    });
    setState(() {});
  }

  void _onPendingItemChanged() {
    if (HeritageListScreen.pendingItemId.value == null) return;
    if (_searchCtrl.text.isNotEmpty) {
      _searchCtrl.clear();
      unawaited(_reload());
      return;
    }
    _consumePendingSelection(openSheetOnNarrow: true);
  }

  void _consumePendingSelection({bool openSheetOnNarrow = false}) {
    final targetId = HeritageListScreen.pendingItemId.value;
    if (targetId == null || !mounted) return;
    final store = LocalCreationsStore.maybeOf(context, listen: false);
    final all = _allVisibleItems(store);
    if (all.isEmpty) return;
    final match = all.where((e) => e.id == targetId).firstOrNull;
    if (match == null) return;
    HeritageListScreen.pendingItemId.value = null;
    setState(() {
      _categoryFilter = 'all';
      _requestedId = match.hasYoutube ? match.id : null;
      _playRequest++;
      _selectedItem = match;
      _paneItem = match;
      _preferYoutube = match.hasYoutube;
    });
    if (openSheetOnNarrow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (MediaQuery.of(context).size.width < AppBreakpoints.desktop) {
          _showMobileListeningSheet(match, context.read<LocaleProvider>().strings);
        }
      });
    }
  }

  bool _matchesCategory(HeritageItem it) {
    if (_categoryFilter == 'all') return true;
    if (_categoryFilter == 'favorites') return _favorites.contains(it.id);
    return it.categoryBucket == _categoryFilter;
  }

  List<HeritageItem> _allVisibleItems(LocalCreationsStore? store) {
    final localItems = store?.heritageItems ?? const <HeritageItem>[];
    final q = HeritageItem.searchKey(_searchCtrl.text);
    final filteredLocal = q.isEmpty
        ? localItems
        : localItems.where((it) {
            final hay = HeritageItem.searchKey('${it.title} ${it.artist} ${it.type} ${it.lyrics} ${it.notes} ${it.instruments} ${it.modeSystem}');
            return hay.contains(q);
          });
    final merged = <HeritageItem>[];
    final seen = <String>{};
    for (final it in filteredLocal) {
      if (seen.add(it.id)) {
        merged.add(it);
      }
    }
    for (final it in _items) {
      if (seen.add(it.id)) {
        merged.add(it);
      }
    }
    return merged;
  }

  final QueryEpoch _queryEpoch = QueryEpoch();

  Future<void> _reload() async {
    final epoch = _queryEpoch.next();
    final prevSelectedId = _selectedItem?.id;
    final localStore = LocalCreationsStore.maybeOf(context, listen: false);
    unawaited(localStore?.refresh());
    setState(() {
      _loading = true;
      _hasError = false;
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final page = await HeritageApi(dio).list(
        q: _searchCtrl.text.trim(),
        category: _categoryFilter,
        sort: _sortOrder,
        limit: 100,
      );
      if (!mounted || !_queryEpoch.isCurrent(epoch)) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _total = page.total;
        final all = _allVisibleItems(localStore);
        final filtered = all.where(_matchesCategory).toList();
        if (prevSelectedId != null) {
          final updated = all.where((e) => e.id == prevSelectedId).firstOrNull;
          if (updated != null && _matchesCategory(updated)) {
            _selectedItem = updated;
            _preferYoutube = updated.hasYoutube;
          } else {
            _selectedItem = filtered.isNotEmpty ? filtered.first : null;
          }
        } else if (_selectedItem == null && filtered.isNotEmpty) {
          _selectedItem = filtered.first;
          _preferYoutube = _selectedItem!.hasYoutube;
        }
        if (_paneItem != null && !all.any((e) => e.id == _paneItem!.id)) {
          _paneItem = null;
        }
      });
      _consumePendingSelection(openSheetOnNarrow: true);
    } catch (_) {
      if (mounted && _queryEpoch.isCurrent(epoch)) {
        final all = _allVisibleItems(localStore);
        setState(() {
          _hasError = true;
          if (_selectedItem == null && all.isNotEmpty) {
            _selectedItem = all.first;
            _preferYoutube = all.first.hasYoutube;
          }
        });
      }
    } finally {
      if (mounted && _queryEpoch.isCurrent(epoch)) setState(() => _loading = false);
    }
  }

  bool _isAdminViewer(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<AuthService>(context, listen: listen).isAdmin;
    } on ProviderNotFoundException {
      return false;
    }
  }

  bool _canPlayServerAudio(BuildContext context, HeritageItem item, {bool listen = true}) {
    if (kIsWeb || item.isLocalCreation || !item.hasAudio) {
      return false;
    }
    return FeatureFlagsProvider.maybeOf(context, listen: listen)?.heritageAudioPublic ?? true;
  }

  String _safeLyricsFilename(String title, dynamic strings) {
    final cleaned = title
        .trim()
        .replaceAll(RegExp(r'[^\w\s-]+', unicode: true), '')
        .replaceAll(RegExp(r'\s+'), '_');
    final stem = cleaned.isEmpty ? 'hue_heritage_lyrics' : cleaned;
    return '${stem}_${strings.heritageLyricsFileSuffix}.txt';
  }

  Future<void> _copyLyrics(String lyrics, dynamic strings) async {
    await Clipboard.setData(ClipboardData(text: lyrics));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.lyricsCopiedNotice)),
    );
  }

  Future<void> _downloadLyrics(HeritageItem item, String lyrics, dynamic strings) async {
    final fileName = _safeLyricsFilename(item.title, strings);
    final payload = '${item.title}\n${item.artist.isNotEmpty ? '${item.artist}\n' : ''}\n$lyrics\n';
    final bytes = utf8.encode(payload);
    if (kIsWeb) {
      final dataUri = Uri.dataFromBytes(bytes, mimeType: 'text/plain;charset=utf-8').toString();
      triggerDownload(dataUri, fileName);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.lyricsDownloadedNotice(fileName))),
        );
      }
      return;
    }
    var savePath = '${Directory.systemTemp.path}/$fileName';
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      try {
        final picked = await FilePicker.platform.saveFile(
          dialogTitle: strings.saveFileDialog(fileName),
          fileName: fileName,
        );
        if (picked == null) return;
        savePath = picked;
      } catch (_) {}
    }
    await File(savePath).writeAsBytes(bytes, flush: true);
    if (Platform.isAndroid || Platform.isIOS) {
      await shareDownloadedFile(savePath, fileName);
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.lyricsSavedNotice(savePath))),
      );
    }
  }

  Future<void> _openAdminAddYoutube() async {
    final strings = context.read<LocaleProvider>().strings;
    final saved = await showHeritageYoutubeEditDialog(context);
    if (saved == null || !mounted) return;
    await _reload();
    if (!mounted) return;
    setState(() {
      final match = _items.where((e) => e.id == saved.id).firstOrNull;
      if (match != null) {
        _selectedItem = match;
      } else {
        _items.insert(0, saved);
        _selectedItem = saved;
      }
      _preferYoutube = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.librarySavedNotice)),
    );
  }

  Future<void> _openAdminEditItem(HeritageItem item, {VoidCallback? onLocalStateChanged}) async {
    final strings = context.read<LocaleProvider>().strings;
    final saved = await showHeritageYoutubeEditDialog(
      context,
      id: item.id,
      initialTitle: item.title,
      initialYoutubeUrl: item.youtubeUrl,
      initialType: item.type,
      initialLyrics: item.lyrics,
      initialLyricsWithOrnaments: item.lyricsWithOrnaments,
    );
    if (saved == null || !mounted) return;
    setState(() {
      final idx = _items.indexWhere((e) => e.id == saved.id);
      if (idx >= 0) {
        _items[idx] = saved;
      }
      if (_selectedItem?.id == saved.id) {
        _selectedItem = saved;
      }
      if (_paneItem?.id == saved.id) {
        _paneItem = saved;
      }
      _preferYoutube = saved.hasYoutube;
    });
    onLocalStateChanged?.call();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.librarySavedNotice)),
    );
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _items.length >= _total) return;
    setState(() => _loadingMore = true);
    final epoch = _queryEpoch.value;
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final page = await HeritageApi(dio).list(
        q: _searchCtrl.text.trim(),
        category: _categoryFilter,
        sort: _sortOrder,
        limit: 100,
        offset: _items.length,
      );
      if (!mounted || !_queryEpoch.isCurrent(epoch)) return;
      final known = _items.map((e) => e.id).toSet();
      setState(() {
        for (final it in page.items) {
          if (!known.contains(it.id)) _items.add(it);
        }
        _total = page.total;
      });
    } catch (e) {
      if (mounted && _queryEpoch.isCurrent(epoch)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ApiClient.describe(e))),
        );
      }
    } finally {
      if (mounted && _queryEpoch.isCurrent(epoch)) setState(() => _loadingMore = false);
    }
  }

  void _select(HeritageItem item) {
    setState(() {
      _selectedItem = item;
      _requestedId = item.hasYoutube ? item.id : null;
      _playRequest++;
      _preferYoutube = item.hasYoutube;
    });
  }

  Future<void> _deleteOwnUpload(HeritageItem item, {VoidCallback? onLocalDeleted}) async {
    final strings = context.read<LocaleProvider>().strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.heritageDeleteOwnTitle),
        content: Text(strings.heritageDeleteOwnBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(strings.cancelBtn)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(strings.deleteBtn)),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final dio = context.read<ServerConfig>().api.dio;
      await HeritageApi(dio).delete(item.id);
      if (!mounted) return;
      setState(() {
        _items.removeWhere((e) => e.id == item.id);
        if (_total > 0) _total--;
        if (_selectedItem?.id == item.id) {
          _selectedItem = _items.isNotEmpty ? _items.first : null;
        }
        if (_paneItem?.id == item.id) {
          _paneItem = null;
        }
      });
      onLocalDeleted?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.heritageDeleteOwnDone)),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ApiClient.describe(e))),
        );
      }
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    HeritageListScreen.pendingItemId.removeListener(_onPendingItemChanged);
    _panePauseSignal.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _safeAudioFilename(String title) {
    final cleaned = title
        .trim()
        .replaceAll(RegExp(r'[^\w\s-]+', unicode: true), '')
        .replaceAll(RegExp(r'\s+'), '_');
    final stem = cleaned.isEmpty ? 'hue_ai_music' : cleaned;
    return '$stem.wav';
  }

  Future<void> _saveLocalAudioFile(HeritageItem item, dynamic strings) async {
    if (kIsWeb || item.localAudioPath.isEmpty) return;
    final src = File(item.localAudioPath);
    if (!src.existsSync()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.taskSaveFailed)),
        );
      }
      return;
    }
    final fileName = _safeAudioFilename(item.title);
    try {
      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        final picked = await FilePicker.platform.saveFile(
          dialogTitle: strings.saveFileDialog(fileName),
          fileName: fileName,
        );
        if (picked == null || picked.isEmpty) return;
        await src.copy(picked);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.taskSavedTo(picked))),
          );
        }
        return;
      }
      final tempPath = '${Directory.systemTemp.path}/$fileName';
      await src.copy(tempPath);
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
    }
  }

  Future<void> _confirmDeleteLocalCreation(
    HeritageItem item,
    dynamic strings, {
    VoidCallback? onDeleted,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.localCreationDeleteTitle),
        content: Text(strings.localCreationDeleteConfirm(item.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.cancelBtn),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.deleteBtn),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final store = LocalCreationsStore.maybeOf(context, listen: false);
    await store?.removeCreation(item.id);
    if (!mounted) return;
    setState(() {
      if (_selectedItem?.id == item.id) {
        _selectedItem = null;
      }
      if (_paneItem?.id == item.id) {
        _paneItem = null;
      }
    });
    onDeleted?.call();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.localCreationDeleted)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final localCreations = LocalCreationsStore.maybeOf(context);
    final width = MediaQuery.of(context).size.width;
    final isMasterDetail = width >= AppBreakpoints.desktop;
    if (isMasterDetail) {
      _autoSelectFirst(localCreations);
      if (_selectedItem != null) {
        _paneMounted = true;
        _paneItem = _selectedItem;
        if (_panePauseSignal.value) {
          _panePauseSignal.value = false;
        }
      }
    }

    final listColumn = KeyedSubtree(
      key: _listKey,
      child: Column(
        children: [
          _buildArchiveHeader(strings),
          if (context.watch<AuthService?>()?.isLoggedIn == true && localCreations?.hasLegacyData == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
              child: Card(
                key: const Key('heritage-legacy-import-banner'),
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(strings.legacyImportTitle, style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        strings.legacyImportSummary(0, localCreations!.legacyCount),
                        style: TextStyle(fontSize: AppFontSize.sm, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          FilledButton(
                            key: const Key('heritage-legacy-import-btn'),
                            onPressed: () async {
                              final auth = context.read<AuthService?>();
                              final server = context.read<ServerConfig?>();
                              final messenger = ScaffoldMessenger.of(context);
                              if (auth == null || !auth.isLoggedIn || server == null) return;
                              final revision = AuthService.sessionRevision;
                              final host = server.baseUrl;
                              bool valid() =>
                                  mounted &&
                                  auth.isLoggedIn &&
                                  AuthService.sessionRevision == revision &&
                                  host == server.baseUrl;
                              final target = '${auth.username ?? ''} ($host)';
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: Text(strings.legacyImportTitle),
                                  content: Text(strings.legacyImportConfirmBody(target)),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(strings.cancelBtn)),
                                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(strings.legacyImportBtn)),
                                  ],
                                ),
                              );
                              if (ok != true || !valid()) return;
                              final imported = await localCreations.importLegacyData();
                              if (!valid()) return;
                              messenger.showSnackBar(
                                SnackBar(content: Text(strings.legacyImportDone(0, imported))),
                              );
                            },
                            child: Text(strings.legacyImportBtn),
                          ),
                          TextButton(
                            key: const Key('heritage-legacy-dismiss-btn'),
                            onPressed: () => unawaited(localCreations.dismissLegacyImport()),
                            child: Text(strings.legacyDismissBtn),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          _buildSearchBar(strings),
          _buildCategoryFilterBar(strings, localCreations),
          Expanded(
            child: _buildItemsFuture(
              (it, i, isSel) => _buildItemTile(it, i, strings, isMasterDetail && isSel),
              strings,
              localCreations,
            ),
          ),
        ],
      ),
    );

    final paneItem = _paneItem;
    final pane = paneItem == null
        ? null
        : KeyedSubtree(
            key: _paneKey,
            child: _buildMusicListeningPane(
              paneItem,
              strings,
              localCreations: localCreations,
              pauseSignal: _panePauseSignal,
            ),
          );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: isMasterDetail
          ? _buildMasterDetail(context, strings, listColumn, pane)
          : Stack(
              children: [
                if (_paneMounted && pane != null)
                  Positioned.fill(
                    child: Offstage(
                      offstage: true,
                      child: TickerMode(enabled: false, child: pane),
                    ),
                  ),
                listColumn,
              ],
            ),
    );
  }

  Widget _buildMasterDetail(
    BuildContext context,
    dynamic strings,
    Widget listColumn,
    Widget? pane,
  ) {
    final borderColor = Theme.of(context).colorScheme.outline;

    return Row(
      children: [
        SizedBox(
          width: MediaQuery.sizeOf(context).width < 1120 ? 292 : 352,
          child: listColumn,
        ),
        VerticalDivider(width: 1, color: borderColor),
        Expanded(
          child: pane ??
              EmptyState(
                icon: HueIcons.headphones,
                title: strings.masterDetailEmptyTitle,
                desc: strings.masterDetailEmptySubtitle,
              ),
        ),
      ],
    );
  }

  Widget _buildArchiveHeader(dynamic strings) {
    return FeatureHeader(
      title: strings.heritageArchiveTitle,
      subtitle: strings.heritageArchiveSubtitle,
    );
  }

  Widget _buildSearchBar(dynamic strings) {
    final isAdmin = _isAdminViewer(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              onSubmitted: (_) {
                _searchDebounce?.cancel();
                unawaited(_reload());
              },
              decoration: InputDecoration(
                hintText: strings.searchHint,
                prefixIcon: const HueIcon(HueIcons.search, size: 20),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: strings.heritageSearchClear,
                        icon: const HueIcon(HueIcons.close, size: 18, decorative: true),
                        onPressed: () {
                          _searchDebounce?.cancel();
                          _searchCtrl.clear();
                          setState(() {});
                          unawaited(_reload());
                        },
                      ),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          CommonButton(
            label: strings.searchBtn,
            loading: _loading,
            onPressed: _reload,
          ),
          if (isAdmin) ...[
            const SizedBox(width: AppSpacing.xs),
            IconButton.filledTonal(
              tooltip: strings.youtubeAddTitle,
              onPressed: _openAdminAddYoutube,
              icon: const HueIcon(HueIcons.addCircle, size: 20),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategoryFilterBar(dynamic strings, LocalCreationsStore? localCreations) {
    final options = [
      ('all', strings.heritageFilterAll),
      ('favorites', strings.heritageFavoritesChip),
      if (!kIsWeb && localCreations != null) ('ai_local', strings.heritageFilterAiCreations),
      ('cahue', strings.heritageFilterCaHue),
      ('nhanhac', strings.heritageFilterNhaNhac),
      ('khinhac', strings.heritageFilterInstrumental),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < options.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.xs),
                ChoiceChip(
                  label: Text(options[i].$2),
                  selected: _categoryFilter == options[i].$1,
                  onSelected: (_) {
                    final nextFilter = options[i].$1;
                    setState(() {
                      _categoryFilter = nextFilter;
                      final visible = _allVisibleItems(localCreations).where(_matchesCategory).toList();
                      if (visible.isNotEmpty &&
                          (_selectedItem == null || !visible.any((e) => e.id == _selectedItem!.id))) {
                        _selectedItem = visible.first;
                        _preferYoutube = visible.first.hasYoutube;
                      }
                    });
                    if (nextFilter != 'ai_local' && nextFilter != 'favorites') {
                      unawaited(_reload());
                    }
                  },
                ),
              ],
              const SizedBox(width: AppSpacing.sm),
              ActionChip(
                label: Text(_sortOrder == 'title' ? strings.heritageSortTitle : strings.heritageSortNewest),
                onPressed: () {
                  setState(() {
                    _sortOrder = _sortOrder == 'title' ? 'newest' : 'title';
                  });
                  unawaited(_reload());
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItemsFuture(
    Widget Function(HeritageItem item, int index, bool isSelected) tileBuilder,
    dynamic strings,
    LocalCreationsStore? localCreations,
  ) {
    final all = _allVisibleItems(localCreations);
    if (_loading && all.isEmpty) {
      return const SkeletonList(itemCount: 7, itemHeight: 68);
    }
    if (_hasError && all.isEmpty) {
      if (_categoryFilter == 'ai_local') {
        return EmptyState(
          icon: HueIcons.autoAwesome,
          title: strings.noRecordings,
          ctaLabel: strings.heritageFilterAll,
          onCta: () => setState(() => _categoryFilter = 'all'),
        );
      }
      return ErrorPanel(message: '${strings.errorPrefix}: ${strings.loadFailGeneric}', onRetry: _reload);
    }
    if (all.isEmpty) {
      return EmptyState(icon: HueIcons.libraryMusic, title: strings.noRecordings, ctaLabel: strings.learnRetry, onCta: _reload);
    }
    final filtered = all.where(_matchesCategory).toList();
    if (filtered.isEmpty) {
      return EmptyState(
        icon: HueIcons.libraryMusic,
        title: strings.noRecordings,
        ctaLabel: strings.heritageFilterAll,
        onCta: () => setState(() => _categoryFilter = 'all'),
      );
    }
    final hasMore = _items.length < _total && _categoryFilter != 'ai_local' && _categoryFilter != 'favorites';
    final list = ListView.builder(
      itemCount: filtered.length + (hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= filtered.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Center(
              child: _loadingMore
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : OutlinedButton.icon(
                      onPressed: _loadMore,
                      icon: const HueIcon(HueIcons.expandMore, size: 18),
                      label: Text('${strings.adminLoadMore} ($_total)'),
                    ),
            ),
          );
        }
        final it = filtered[i];
        return tileBuilder(it, i + 1, _selectedItem?.id == it.id);
      },
    );
    if (_hasError && _categoryFilter != 'ai_local') {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
            child: ErrorPanel(
              message: '${strings.errorPrefix}: ${strings.loadFailGeneric}',
              onRetry: _loading ? null : _reload,
            ),
          ),
          Expanded(child: list),
        ],
      );
    }
    return list;
  }

  void _autoSelectFirst(LocalCreationsStore? localCreations) {
    final all = _allVisibleItems(localCreations);
    if (_selectedItem == null && all.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = _allVisibleItems(LocalCreationsStore.maybeOf(context, listen: false));
        if (_selectedItem == null && current.isNotEmpty) {
          setState(() => _selectedItem = current.first);
        }
      });
    }
  }

  Widget _buildItemTile(HeritageItem it, int index, dynamic strings, bool isSelected) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return StaggeredEntrance(
      index: index,
      maxAnimatedIndex: 11,
      child: Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: isSelected
            ? scheme.primary.withValues(alpha: isDark ? 0.25 : 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: isSelected
            ? Border.all(color: scheme.primary, width: 1.5)
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
        leading: it.isLocalCreation
            ? Container(
                width: 58,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: AppTheme.goldReadable(context).withValues(alpha: 0.5),
                    width: 0.9,
                  ),
                ),
                child: Center(
                  child: HueIcon(
                    HueIcons.autoAwesome,
                    size: 20,
                    color: AppTheme.goldReadable(context),
                    decorative: true,
                  ),
                ),
              )
            : YoutubeThumbnail(
                youtubeId: it.youtubeId,
                fallbackIndex: index,
                selected: isSelected,
                width: 58,
                height: 38,
              ),
        title: Text(
          it.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.lg),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              [
                if (it.type.isNotEmpty) it.type,
                if (it.artist.isNotEmpty) it.artist,
                if (it.recordedTime.isNotEmpty) it.recordedTime,
              ].join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: AppFontSize.sm),
            ),
            if (it.lyrics.trim().isNotEmpty || it.lyricsWithOrnaments.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HueIcon(HueIcons.menuBook, size: 12, color: scheme.primary, decorative: true),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        strings.heritageLyricsBadge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppFontSize.xs,
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        onTap: () => _openItem(it, strings),
        trailing: IconButton(
          icon: HueIcon(
            isSelected
                ? HueIcons.headphones
                : (it.isLocalCreation
                    ? HueIcons.playArrow
                    : (it.hasYoutube
                        ? HueIcons.smartDisplay
                        : (_canPlayServerAudio(context, it) ? HueIcons.playArrow : HueIcons.menuBook))),
            color: scheme.primary,
            size: 26,
            decorative: true,
          ),
          tooltip: strings.playBtn,
          onPressed: () => _openItem(it, strings),
        ),
        ),
      ),
      ),
    );
  }

  void _openItem(HeritageItem item, dynamic strings) {
    _select(item);
    final width = MediaQuery.of(context).size.width;
    if (width < AppBreakpoints.desktop) {
      _showMobileListeningSheet(item, strings);
    }
  }

  void _showMobileListeningSheet(HeritageItem item, dynamic strings) {
    _panePauseSignal.value = true;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).longestSide),
      showDragHandle: true,
      builder: (sheetNavContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.85,
          child: _buildMusicListeningPane(
            item,
            strings,
            localCreations: LocalCreationsStore.maybeOf(sheetContext),
            onLocalStateChanged: () {
              if (sheetContext.mounted) {
                setSheetState(() {});
              }
            },
            onLocalDeleted: () {
              if (Navigator.of(sheetNavContext).canPop()) {
                Navigator.of(sheetNavContext).pop();
              }
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerCard(
    HeritageItem item,
    dynamic strings, {
    required bool isAdmin,
    required bool showYoutube,
    required bool hasBothSources,
    required bool allowServerAudio,
    required bool allowLocalAudio,
    required String audioUrl,
    required dynamic dio,
    ValueNotifier<bool>? pauseSignal,
    VoidCallback? onLocalStateChanged,
    VoidCallback? onLocalDeleted,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isAdmin && !item.isLocalCreation) ...[
              const SizedBox(height: AppSpacing.sm),
              FilledButton.tonalIcon(
                onPressed: () => _openAdminEditItem(item, onLocalStateChanged: onLocalStateChanged),
                icon: HueIcon(item.hasYoutube ? HueIcons.edit : HueIcons.smartDisplay, size: 16, decorative: true),
                label: Text(item.hasYoutube ? strings.libraryEditYoutubeBtn : strings.libraryAttachYoutubeBtn),
              ),
            ],
            if (hasBothSources) ...[
              const SizedBox(height: AppSpacing.md),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment<bool>(
                    value: true,
                    icon: const HueIcon(HueIcons.smartDisplay, size: 16, decorative: true),
                    label: Text(strings.youtubeTabLabel),
                  ),
                  ButtonSegment<bool>(
                    value: false,
                    icon: const HueIcon(HueIcons.audioFile, size: 16, decorative: true),
                    label: Text(strings.localAudioTabLabel),
                  ),
                ],
                selected: {_preferYoutube},
                onSelectionChanged: (sel) {
                  setState(() => _preferYoutube = sel.first);
                  onLocalStateChanged?.call();
                },
              ),
            ],
            if (hasBothSources || isAdmin) const SizedBox(height: 12),
            if (showYoutube)
              YoutubeEmbedPlayer(
                key: ValueKey('yt-${item.id}-${item.youtubeId}'),
                playRequest: _requestedId == item.id && (pauseSignal == null || MediaQuery.sizeOf(context).width >= AppBreakpoints.desktop) ? _playRequest : 0,
                youtubeUrl: item.youtubeUrl,
                youtubeId: item.youtubeId,
                title: item.title,
              )
            else if (allowLocalAudio) ...[
              AudioPlayerBar(
                key: ValueKey('local-aud-${item.id}'),
                filePath: item.localAudioPath,
                label: item.title,
                autoPlay: true,
                pauseSignal: pauseSignal,
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () => _saveLocalAudioFile(item, strings),
                    icon: const HueIcon(HueIcons.download, size: 16, decorative: true),
                    label: Text(strings.taskDownloadBtn),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _confirmDeleteLocalCreation(
                      item,
                      strings,
                      onDeleted: onLocalDeleted,
                    ),
                    icon: HueIcon(
                      HueIcons.delete,
                      size: 16,
                      color: Theme.of(context).colorScheme.error,
                      decorative: true,
                    ),
                    label: Text(
                      strings.deleteBtn,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                ],
              ),
            ] else if (allowServerAudio)
              AudioPlayerBar(
                key: ValueKey('aud-${item.id}'),
                url: audioUrl,
                label: item.title,
                autoPlay: true,
                dio: dio,
                pauseSignal: pauseSignal,
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HueIcon(
                    HueIcons.info,
                    size: 18,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      strings.youtubeNoAudioYet,
                      style: TextStyle(
                        fontSize: AppFontSize.sm,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLyricsSection(
    HeritageItem item,
    dynamic strings, {
    required String displayLyrics,
    required bool hasPlain,
    required bool hasDistinctOrnament,
    VoidCallback? onLocalStateChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              strings.heritageLyricsTitle,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold, letterSpacing: 0.5),
            ),
            if (hasPlain && hasDistinctOrnament) ...[
              ChoiceChip(
                label: Text(strings.lyricsTabOrnament),
                selected: _showOrnamentedLyrics,
                onSelected: (_) {
                  setState(() => _showOrnamentedLyrics = true);
                  onLocalStateChanged?.call();
                },
              ),
              ChoiceChip(
                label: Text(strings.lyricsTabPlain),
                selected: !_showOrnamentedLyrics,
                onSelected: (_) {
                  setState(() => _showOrnamentedLyrics = false);
                  onLocalStateChanged?.call();
                },
              ),
            ],
            ActionChip(
              tooltip: strings.lyricsFontDecrease,
              label: const Text('A-'),
              onPressed: _lyricsFontSize <= 13.0
                  ? null
                  : () {
                      setState(() => _lyricsFontSize = (_lyricsFontSize - 1.5).clamp(13.0, 21.0));
                      onLocalStateChanged?.call();
                    },
            ),
            ActionChip(
              tooltip: strings.lyricsFontIncrease,
              label: const Text('A+'),
              onPressed: _lyricsFontSize >= 21.0
                  ? null
                  : () {
                      setState(() => _lyricsFontSize = (_lyricsFontSize + 1.5).clamp(13.0, 21.0));
                      onLocalStateChanged?.call();
                    },
            ),
            ActionChip(
              avatar: const HueIcon(HueIcons.copy, size: 15, decorative: true),
              label: Text(strings.lyricsCopyBtn),
              onPressed: () => _copyLyrics(displayLyrics, strings),
            ),
            ActionChip(
              avatar: const HueIcon(HueIcons.arrowDownward, size: 15, decorative: true),
              label: Text(strings.lyricsDownloadBtn),
              onPressed: () => _downloadLyrics(item, displayLyrics, strings),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          color: AppTheme.lyricsSurface(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            side: BorderSide(color: AppTheme.lyricsBorder(context), width: 0.9),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: SelectableText(
              displayLyrics,
              style: TextStyle(height: 1.85, fontSize: _lyricsFontSize, fontStyle: FontStyle.normal),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMusicListeningPane(
    HeritageItem initialItem,
    dynamic strings, {
    LocalCreationsStore? localCreations,
    ValueNotifier<bool>? pauseSignal,
    VoidCallback? onLocalStateChanged,
    VoidCallback? onLocalDeleted,
  }) {
    final all = _allVisibleItems(localCreations);
    final item = all.where((e) => e.id == initialItem.id).firstOrNull ?? initialItem;
    final isAdmin = _isAdminViewer(context);
    final rows = item.metadataRows(strings);
    final dio = context.read<ServerConfig>().api.dio;
    final audioUrl = HeritageApi(dio).audioUrl(item.id);
    final screenWidth = MediaQuery.of(context).size.width;
    final labelWidth = screenWidth > 500 ? 150.0 : 110.0;
    final horizontalPad = screenWidth < 1120 ? AppSpacing.md : AppSpacing.xl;
    final allowLocalAudio = !kIsWeb && item.isLocalCreation;
    final allowServerAudio = _canPlayServerAudio(context, item);
    final hasBothSources = item.hasYoutube && allowServerAudio;
    final showYoutube = item.hasYoutube && (_preferYoutube || (!allowServerAudio && !allowLocalAudio));
    final hasPlain = item.lyrics.trim().isNotEmpty;
    final hasOrnament = item.lyricsWithOrnaments.trim().isNotEmpty;
    final hasDistinctOrnament = hasOrnament && item.lyricsWithOrnaments.trim() != item.lyrics.trim();
    final displayLyrics = (hasOrnament && (_showOrnamentedLyrics || !hasPlain))
        ? item.lyricsWithOrnaments
        : item.lyrics;

    final playerCard = KeyedSubtree(key: pauseSignal == null ? _sheetPlayerKey : _desktopPlayerKey, child: _buildPlayerCard(
      item,
      strings,
      isAdmin: isAdmin,
      showYoutube: showYoutube,
      hasBothSources: hasBothSources,
      allowServerAudio: allowServerAudio,
      allowLocalAudio: allowLocalAudio,
      audioUrl: audioUrl,
      dio: dio,
      pauseSignal: pauseSignal,
      onLocalStateChanged: onLocalStateChanged,
      onLocalDeleted: onLocalDeleted,
    ));
    final lyricsSection = _buildLyricsSection(
      item,
      strings,
      displayLyrics: displayLyrics,
      hasPlain: hasPlain,
      hasDistinctOrnament: hasDistinctOrnament,
      onLocalStateChanged: onLocalStateChanged,
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(horizontalPad, AppSpacing.xl, horizontalPad, AppSpacing.xxxl),
      children: [
        Text(item.title, style: Theme.of(context).textTheme.headlineMedium),
        if (item.description.trim().isNotEmpty)
          Padding(padding:const EdgeInsets.only(top:AppSpacing.sm),child: Text(item.description.trim())) ,
        if (item.artist.isNotEmpty || item.type.isNotEmpty || item.tonal.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              [item.artist, item.type, if (item.tonal.isNotEmpty) strings.heritageTonal(item.tonal)]
                  .where((s) => s.isNotEmpty).join(' · '),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            ActionChip(
              avatar: HueIcon(
                _favorites.contains(item.id) ? HueIcons.favorite : HueIcons.favoriteBorder,
                size: 16,
                color: _favorites.contains(item.id) ? Theme.of(context).colorScheme.error : null,
                decorative: true,
              ),
              label: Text(
                _favorites.contains(item.id) ? strings.heritageFavoriteRemove : strings.heritageFavoriteAdd,
              ),
              onPressed: () {
                unawaited(_toggleFavorite(item.id));
                onLocalStateChanged?.call();
              },
            ),
            if (!item.isLocalCreation && widget.onNavigateToTab != null) ...[
              ActionChip(
                avatar: const HueIcon(HueIcons.mic, size: 16, decorative: true),
                label: Text(strings.heritageQuickLearn),
                onPressed: () {
                  PracticeResume.lessonId.value = item.id;
                  widget.onNavigateToTab?.call('learning');
                },
              ),
              ActionChip(
                avatar: const HueIcon(HueIcons.autoAwesome, size: 16, decorative: true),
                label: Text(strings.heritageQuickCover),
                onPressed: () {
                  CreationScreen.pendingTuneId.value = item.id;
                  widget.onNavigateToTab?.call('creation');
                },
              ),
            ],
            if (item.canDelete && !item.isLocalCreation)
              ActionChip(
                avatar: HueIcon(HueIcons.delete, size: 16, color: Theme.of(context).colorScheme.error, decorative: true),
                label: Text(strings.heritageDeleteOwnBtn),
                onPressed: () => unawaited(_deleteOwnUpload(item, onLocalDeleted: onLocalDeleted)),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 580 && displayLyrics.isNotEmpty) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 11, child: playerCard),
                  const SizedBox(width: AppSpacing.xl),
                  Expanded(flex: 9, child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
                    child: SingleChildScrollView(primary: false, child: lyricsSection),
                  )),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                playerCard,
                if (displayLyrics.isEmpty && !item.isLocalCreation)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: Text(item.isInstrumental ? strings.instrumentalOnly : strings.noLyricsYet),
                  ),
                if (displayLyrics.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  lyricsSection,
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        Text(
          strings.heritageInfoTitle,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              children: [
                for (final e in rows.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: labelWidth,
                          child: Text(e.key, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: AppFontSize.md)),
                        ),
                        Expanded(child: Text(e.value, style: const TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.w500))),
                      ],
                    ),
                  ),
                if (isAdmin)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: labelWidth,
                          child: Text('SHA-256', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: AppFontSize.md)),
                        ),
                        Expanded(
                          child: SelectableText(item.sha256, style: const TextStyle(fontFamily: AppTheme.monoFontFamily, fontSize: AppFontSize.xs)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            HueIcon(HueIcons.verified, size: 16, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(strings.heritageOriginalNote)),
          ],
        ),
      ],
    );
  }
}
