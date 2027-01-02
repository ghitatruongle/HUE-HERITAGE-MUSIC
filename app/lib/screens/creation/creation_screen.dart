import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart' show DioException, Options, ResponseType;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, Uint8List, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/heritage_api.dart';
import '../../api/endpoints/music_api.dart';
import '../../core/theme/app_theme.dart';
import 'task_result_card.dart';
import '../../models/heritage_item.dart';
import '../../models/music_task.dart';
import '../../services/auth_service.dart';
import '../../services/connectivity_guard.dart';
import '../../services/feature_flags_provider.dart';
import '../../services/history_service.dart';
import '../../services/learning/local_lesson_engine.dart';
import '../../services/learning/offline_lesson_store.dart';
import '../../services/local_ai/hardware_probe_service.dart';
import '../../services/local_ai/local_ai_controller.dart';
import '../../services/local_ai/local_creations_store.dart';
import '../../services/local_ai/local_heritage_presets.dart';
import '../../services/locale_provider.dart';
import 'colab_screen.dart';
import '../../services/music_backend/local_on_device_music_backend.dart';
import '../../services/music_backend/music_generation_backend.dart';
import '../../services/music_backend/remote_server_music_backend.dart';
import '../../services/server_config.dart';
import '../settings/settings_screen.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/common_button.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/feature_header.dart';
import '../../widgets/heritage_motif.dart';
import '../../widgets/hue_button.dart';
import '../../widgets/hue_chip.dart';
import '../../widgets/maintenance_banner.dart';
import '../../widgets/skeleton_loader.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/youtube_embed_player.dart';

class CreationScreen extends StatefulWidget {
  static final ValueNotifier<String?> pendingTuneId = ValueNotifier<String?>(null);

  final int initialTabIndex;

  const CreationScreen({super.key, this.initialTabIndex = 0});

  @override
  State<CreationScreen> createState() => _CreationScreenState();
}

class _CreationScreenState extends State<CreationScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {

  Color get _surface => Theme.of(context).colorScheme.surface;
  Color get _surfaceVariant => Theme.of(context).colorScheme.surfaceContainerHighest;
  Color get _outline => Theme.of(context).colorScheme.outline;
  Color get _onSurface => Theme.of(context).colorScheme.onSurface;
  Color get _onSurfaceVariant => Theme.of(context).colorScheme.onSurfaceVariant;

  late TabController _tabController;

  List<HeritageItem> _tunes = [];
  HeritageItem? _selectedTune;
  bool _loadingTunes = true;
  String? _loadTunesError;
  int _wizardStep = 0;

  List<LoraAdapter> _loras = [];
  String _selectedLora = '';

  bool _showOrnaments = true;
  bool _showMasterPlayer = false;

  final TextEditingController _customLyricsCtrl = TextEditingController();
  final TextEditingController _fileCoverStyleCtrl = TextEditingController();
  final TextEditingController _heritageCoverStyleCtrl = TextEditingController();
  final TextEditingController _coverLyricsCtrl = TextEditingController();
  String _vocalTab2 = 'Nữ';
  String _tempoTab2 = 'Vừa';
  String _moodTab2 = 'Trữ tình';
  int _durationTab2 = 60;
  double _strengthTab2 = 0.8;

  String _vocalTab1 = 'Nữ';
  String _tempoTab1 = 'Vừa';
  String _moodTab1 = 'Trữ tình';
  int _durationTab1 = 60;
  double _strengthTab1 = 0.8;
  String _styleMode = 'hue';
  String _vocalLanguage = 'vi';

  bool _coverUseFile = false;
  bool _tuneSourceCached = false;
  bool _downloadingTuneSource = false;

  int _loadEpoch = 0;
  final List<int> _watchEpochs = [0, 0];
  final List<StreamSubscription<MusicTask>?> _tabSubs = [null, null];

  bool _busyTab1 = false;
  bool _busyTab2 = false;
  final List<bool> _tabPolling = [false, false];
  final Set<String> _cancellingIds = {};
  String? _trackedToken;
  String? _trackedServerUrl;
  MusicBackendKind? _trackedLocalMode;
  String? _trackedBundleId;
  bool _didInitScope = false;

  LocalOnDeviceMusicBackend? _ownedLocalBackend;
  LocalAiController? _boundLocalController;
  String _localCoverAudioPath = '';
  String _localCoverAudioName = '';
  Uint8List? _localCoverAudioBytes;
  String _tab2CoverAudioPath = '';
  String _tab2CoverAudioName = '';
  Uint8List? _tab2CoverAudioBytes;
  final Set<String> _pickedTempFiles = {};

  void _deletePickedTemp(String path) {
    if (path.isEmpty || !_pickedTempFiles.remove(path)) return;
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  final List<MusicTask?> _tabTasks = [null, null];
  final List<String?> _tabErrors = [null, null];

  int _cancelTabWatcher(int tabIndex) {
    unawaited(_tabSubs[tabIndex]?.cancel());
    _tabSubs[tabIndex] = null;
    return ++_watchEpochs[tabIndex];
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    WidgetsBinding.instance.addObserver(this);
    ConnectivityGuard.instance.reconnected.addListener(_restoreMusic);
    CreationScreen.pendingTuneId.addListener(_consumePendingTune);
    _loadInitialData();
  }

  void _consumePendingTune() {
    final targetId = CreationScreen.pendingTuneId.value;
    if (targetId == null || targetId.isEmpty || !mounted) return;
    final match = _resolveTuneById(targetId);
    if (match == null) return;
    CreationScreen.pendingTuneId.value = null;
    setState(() {
      _selectedTune = match;
      _coverUseFile = false;
    });
    if (_tabController.index != 1) {
      _tabController.animateTo(1);
    }
    unawaited(_refreshTuneSourceCache());
  }

  HeritageItem? _resolveTuneById(String heritageId) {
    return _tunes.where((t) => t.id == heritageId).firstOrNull ??
        LocalHeritagePresets.defaultTunes.where((t) => t.id == heritageId).firstOrNull;
  }

  LocalOnDeviceMusicBackend? _currentLocalBackendIfAny() {
    try {
      return Provider.of<LocalOnDeviceMusicBackend>(context, listen: false);
    } on ProviderNotFoundException {
      return _ownedLocalBackend;
    }
  }

  Future<Uint8List?> Function(String heritageId) _remoteSourceFetcher(ServerConfig server) {
    return (String heritageId) async {
      final id = heritageId.trim();
      if (id.isEmpty || !server.hasServer || LocalLessonEngine.isBuiltInLesson(id)) {
        return null;
      }
      try {
        final res = await server.api.dio.get<List<int>>(
          '/api/heritage/$id/local-source',
          options: Options(
            responseType: ResponseType.bytes,
            headers: const {'X-Hue-Client': 'native-app'},
          ),
        );
        final data = res.data;
        if (data != null && data.isNotEmpty) {
          return Uint8List.fromList(data);
        }
      } catch (_) {}
      return null;
    };
  }

  OfflineLessonStore get _sourceStore {
    final auth = context.read<AuthService?>();
    return OfflineLessonStore.scoped(context.read<ServerConfig>().baseUrl, auth?.isGuest == true ? null : auth?.username);
  }

  Future<void> _refreshTuneSourceCache() async {
    final tune = _selectedTune;
    if (kIsWeb || tune == null) {
      if (mounted && _tuneSourceCached) {
        setState(() => _tuneSourceCached = false);
      }
      return;
    }
    final cached = await _sourceStore.hasFullAudio(tune.id);
    if (!mounted || _selectedTune?.id != tune.id) return;
    if (_tuneSourceCached != cached) {
      setState(() => _tuneSourceCached = cached);
    }
  }

  Future<void> _downloadSelectedTuneForLocal() async {
    final tune = _selectedTune;
    if (kIsWeb || tune == null || _downloadingTuneSource) return;
    final server = context.read<ServerConfig>();
    final strings = context.read<LocaleProvider>().strings;
    setState(() => _downloadingTuneSource = true);
    var saved = false;
    final store = _sourceStore;
    try {
      final bytes = await _remoteSourceFetcher(server)(tune.id);
      if (bytes != null && bytes.isNotEmpty) {
        saved = await store.saveFullAudio(tune.id, bytes);
      }
    } catch (_) {
      saved = false;
    } finally {
      if (mounted) {
        setState(() {
          _downloadingTuneSource = false;
          if (_selectedTune?.id == tune.id && saved) {
            _tuneSourceCached = true;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved ? strings.creationSourceDownloadDone : strings.creationSourceDownloadFailed,
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  LocalOnDeviceMusicBackend _resolveLocalBackend(LocalAiController activeLocal) {
    final fetcher = _remoteSourceFetcher(context.read<ServerConfig>());
    try {
      final shared = Provider.of<LocalOnDeviceMusicBackend>(context, listen: false);
      shared.sourceStore = _sourceStore;
      shared.bindResolvers(
        tuneResolver: _resolveTuneById,
        srcAudioResolver: () => _tabController.index == 1 ? _tab2CoverAudioPath : '',
        remoteSourceFetcher: fetcher,
      );
      return shared;
    } on ProviderNotFoundException {
      if (!identical(_boundLocalController, activeLocal) || _ownedLocalBackend == null) {
        unawaited(_ownedLocalBackend?.dispose());
        _boundLocalController = activeLocal;
        _ownedLocalBackend = LocalOnDeviceMusicBackend(
          activeLocal,
          tuneResolver: _resolveTuneById,
          srcAudioResolver: () => _tabController.index == 1 ? _tab2CoverAudioPath : '',
          remoteSourceFetcher: fetcher,
          creationsStore: LocalCreationsStore.maybeOf(context, listen: false),
        );
      }
      _ownedLocalBackend!.sourceStore = _sourceStore;
      return _ownedLocalBackend!;
    }
  }

  MusicGenerationBackend _backend(ServerConfig server, {LocalAiController? localAi}) {
    final activeLocal = localAi ?? LocalAiController.maybeOf(context, listen: false);
    if (activeLocal != null && activeLocal.mode == MusicBackendKind.localOnDevice) {
      return _resolveLocalBackend(activeLocal);
    }
    return RemoteServerMusicBackend.fromDio(
      server.api.dio,
      serverConfigured: server.hasServer,
    );
  }

  Future<void> _loadInitialData() async {
    final epoch = ++_loadEpoch;
    final server = context.read<ServerConfig>();
    final localAi = LocalAiController.maybeOf(context, listen: false);
    final isLocal = localAi?.mode == MusicBackendKind.localOnDevice;
    final dio = server.api.dio;
    final backend = _backend(server, localAi: localAi);
    final musicApi = MusicApi(dio);
    if (!isLocal && server.hasServer) unawaited(_restoreMusic());

    try {
      final models = await backend.listAdapters();
      final seenLora = <String>{};
      final uniqueLoras = models.where((l) => seenLora.add(l.name)).toList();
      if (mounted && epoch == _loadEpoch) {
        setState(() {
          _loras = uniqueLoras;
          if (_selectedLora.isNotEmpty && !uniqueLoras.any((l) => l.name == _selectedLora)) {
            _selectedLora = '';
          }
        });
      }
    } catch (_) {}

    try {
      List<HeritageItem> items = [];
      if (!isLocal) {
        try {
          items = await musicApi.getHeritageTunes();
        } catch (_) {
          items = (await HeritageApi(dio).list(limit: 200)).items;
        }
      } else if (server.hasServer && await ConnectivityGuard.instance.isOnline) {
        try {
          items = await musicApi.getHeritageTunes();
        } catch (_) {}
      }
      if (isLocal && items.isEmpty) {
        items = List<HeritageItem>.from(LocalHeritagePresets.defaultTunes);
      }

      final seenTune = <String>{};
      final uniqueTunes = items.where((it) => seenTune.add(it.id)).toList();

      if (mounted && epoch == _loadEpoch) {
        setState(() {
          _tunes = uniqueTunes;
          if (uniqueTunes.isNotEmpty) {
            final keep = _selectedTune != null
                ? uniqueTunes.where((t) => t.id == _selectedTune!.id).firstOrNull
                : null;
            _selectedTune = keep ?? uniqueTunes.first;
          } else {
            _selectedTune = null;
          }
          if (isLocal) {
            _applyLocalDurationClamp(localAi);
          }
          _loadingTunes = false;
          _loadTunesError = null;
        });
        unawaited(_refreshTuneSourceCache());
      }
    } catch (e) {
      if (mounted && epoch == _loadEpoch) {
        if (isLocal) {
          final fallbackTunes = List<HeritageItem>.from(LocalHeritagePresets.defaultTunes);
          setState(() {
            _tunes = fallbackTunes;
            _selectedTune = fallbackTunes.firstOrNull;
            _applyLocalDurationClamp(localAi);
            _loadingTunes = false;
            _loadTunesError = null;
          });
          unawaited(_refreshTuneSourceCache());
        } else {
          setState(() {
            _loadingTunes = false;
            _loadTunesError = ApiClient.describe(e);
          });
        }
      }
    }
  }

  List<String> _durationOptions(LocalAiController? localAi) {
    if (localAi?.mode != MusicBackendKind.localOnDevice) {
      return const ['15', '30', '60', '90', '120'];
    }
    final probe = localAi?.probeResult;
    if (probe?.tier == LocalAiTier.cpuSlow) {
      return const ['15', '30'];
    }
    if (probe != null &&
        ((probe.osName.toLowerCase() == 'ios' && probe.ramGb < 5.5) ||
            (probe.osName.toLowerCase() == 'android' && probe.ramGb < 7.2))) {
      return const ['15', '30', '60'];
    }
    return const ['15', '30', '60', '90'];
  }

  void _applyLocalDurationClamp(LocalAiController? localAi) {
    final durOptions = _durationOptions(localAi);
    final maxSec = int.parse(durOptions.last);
    if (!durOptions.contains('$_durationTab1')) {
      _durationTab1 = maxSec;
    }
    if (!durOptions.contains('$_durationTab2')) {
      _durationTab2 = maxSec;
    }
  }

  void _reloadInitialData() {
    setState(() {
      _loadingTunes = true;
      _loadTunesError = null;
    });
    _loadInitialData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ConnectivityGuard.instance.reconnected.removeListener(_restoreMusic);
    _restoreTimer?.cancel();
    CreationScreen.pendingTuneId.removeListener(_consumePendingTune);
    for (var i = 0; i < 2; i++) {
      _cancelTabWatcher(i);
    }
    for (final p in List<String>.from(_pickedTempFiles)) {
      _deletePickedTemp(p);
    }
    unawaited(_ownedLocalBackend?.dispose());
    _tabController.dispose();
    _customLyricsCtrl.dispose();
    _fileCoverStyleCtrl.dispose();
    _heritageCoverStyleCtrl.dispose();
    _coverLyricsCtrl.dispose();
    super.dispose();
  }

  String _describeCreationError(Object e, dynamic strings) {
    if (e is StateError) {
      switch (e.message) {
        case 'local_busy':
          return strings.taskNotice('local_busy');
        case 'cover_source_missing':
          return strings.coverNoHeritageAudioFallback;
        case 'cover_file_unreadable':
          return strings.coverFileUnreadable;
        case 'insufficient_disk_space':
          return strings.taskNotice('insufficient_disk_space');
      }
    }
    return ApiClient.describe(e);
  }

  Future<void> _runSingOriginal() async {
    if (_busyTab1 || (!_coverUseFile && _selectedTune == null)) return;
    final strings = context.read<LocaleProvider>().strings;
    final localAi = LocalAiController.maybeOf(context, listen: false);
    final isLocal = localAi?.mode == MusicBackendKind.localOnDevice;
    final backend = _backend(context.read<ServerConfig>(), localAi: localAi);
    final history = context.read<HistoryService>();
    if (!mounted) return;
    if (_coverUseFile && _localCoverAudioPath.isEmpty && _localCoverAudioBytes == null) {
      setState(() => _tabErrors[0] = strings.coverPickFileRequired);
      return;
    }
    if (isLocal) {
      if (!localAi!.nativeEngineAvailable) {
        setState(() => _tabErrors[0] = strings.taskNotice('local_engine_unavailable'));
        return;
      }
      if (!localAi.isSelectedBundleInstalled) {
        setState(() => _tabErrors[0] = strings.localAiNeedModelAction);
        return;
      }
      if (backend is LocalOnDeviceMusicBackend && backend.hasActiveTask) {
        setState(() => _tabErrors[0] = strings.taskNotice('local_busy'));
        return;
      }
    }
    final submitEpoch = _cancelTabWatcher(0);
    setState(() {
      _busyTab1 = true;
      _tabErrors[0] = null;
      _tabTasks[0] = null;
      _tabPolling[0] = false;
    });

    try {
      if (!isLocal && !await ConnectivityGuard.instance.isOnline) {
        if (mounted) setState(() => _tabErrors[0] = strings.offlineMessage);
        return;
      }
      final durOptions = _durationOptions(localAi);
      final rawDur = durOptions.contains('$_durationTab1')
          ? _durationTab1
          : int.parse(durOptions.last);
      final customStyle = _coverUseFile
          ? _fileCoverStyleCtrl.text.trim()
          : _heritageCoverStyleCtrl.text.trim();
      final customLyrics = _coverUseFile ? _coverLyricsCtrl.text.trim() : '';
      final isCoverCall = _coverUseFile || customStyle.isNotEmpty;
      final effectiveDur = (isCoverCall && rawDur > 78) ? 78 : rawDur;
      final sourceLabel = _coverUseFile
          ? (_localCoverAudioName.isNotEmpty ? _localCoverAudioName : 'Audio')
          : (_selectedTune?.title ?? '');
      final MusicTask task;
      if (_coverUseFile) {
        const fallbackStyle = 'Traditional Hue heritage arrangement';
        task = await backend.coverAudio(
          filePath: _localCoverAudioPath.isNotEmpty ? _localCoverAudioPath : null,
          bytes: _localCoverAudioBytes,
          fileName: _localCoverAudioName.isNotEmpty ? _localCoverAudioName : 'cover_source.wav',
          heritageId: '',
          style: customStyle.isNotEmpty ? customStyle : fallbackStyle,
          lyrics: customLyrics,
          vocal: _vocalTab1,
          tempo: _tempoTab1,
          mood: _moodTab1,
          lora: _selectedLora,
          strength: _strengthTab1,
          duration: effectiveDur,
          styleMode: _styleMode,
          vocalLanguage: _vocalLanguage,
        );
      } else if (customStyle.isNotEmpty) {
        task = await backend.coverHeritage(
          heritageId: _selectedTune!.id,
          style: customStyle,
          lyrics: '',
          vocal: _vocalTab1,
          tempo: _tempoTab1,
          mood: _moodTab1,
          lora: _selectedLora,
          strength: _strengthTab1,
          duration: effectiveDur,
          styleMode: _styleMode,
          vocalLanguage: _vocalLanguage,
        );
      } else {
        task = await backend.singOriginal(
          heritageId: _selectedTune!.id,
          vocal: _vocalTab1,
          tempo: _tempoTab1,
          lora: _selectedLora,
          strength: _strengthTab1,
          duration: effectiveDur,
          styleMode: _styleMode,
          vocalLanguage: _vocalLanguage,
        );
      }

      if (!mounted || submitEpoch != _watchEpochs[0]) return;
      final entryKind = task.kind.isNotEmpty
          ? task.kind
          : ((_coverUseFile || customStyle.isNotEmpty) ? 'cover' : 'sing_original');
      history.add(
        HistoryEntry(
          id: task.id,
          kind: entryKind,
          title: entryKind == 'cover'
              ? strings.historyCoverTitle(sourceLabel)
              : strings.historySingOriginal(sourceLabel),
          status: task.status,
          at: DateTime.now(),
        ),
      );

      if (mounted) {
        setState(() => _tabTasks[0] = task);
        if (task.status == 'running' || task.status == 'pending' || task.status == 'queued') {
          unawaited(_watchTask(task.id, tabIndex: 0, durationSeconds: effectiveDur, isLocal: isLocal));
        }
      }
    } catch (e) {
      if (mounted) {
        if (!isLocal) _handlePossibleMaintenanceError(e);
        setState(() => _tabErrors[0] = _describeCreationError(e, strings));
      }
    } finally {
      if (mounted) {
        setState(() => _busyTab1 = false);
      }
    }
  }

  Future<void> _runSingNewLyrics() async {
    if (_busyTab2 || _selectedTune == null) return;
    final strings = context.read<LocaleProvider>().strings;
    final localAi = LocalAiController.maybeOf(context, listen: false);
    final isLocal = localAi?.mode == MusicBackendKind.localOnDevice;
    final backend = _backend(context.read<ServerConfig>(), localAi: localAi);
    final history = context.read<HistoryService>();
    if (!mounted) return;
    final lyrics = _customLyricsCtrl.text.trim();
    if (lyrics.isEmpty) {
      setState(() => _tabErrors[1] = strings.creationLyricsRequired);
      return;
    }
    if (isLocal) {
      if (!localAi!.nativeEngineAvailable) {
        setState(() => _tabErrors[1] = strings.taskNotice('local_engine_unavailable'));
        return;
      }
      if (!localAi.isSelectedBundleInstalled) {
        setState(() => _tabErrors[1] = strings.localAiNeedModelAction);
        return;
      }
      if (backend is LocalOnDeviceMusicBackend && backend.hasActiveTask) {
        setState(() => _tabErrors[1] = strings.taskNotice('local_busy'));
        return;
      }
    }

    final submitEpoch = _cancelTabWatcher(1);
    setState(() {
      _busyTab2 = true;
      _tabErrors[1] = null;
      _tabTasks[1] = null;
      _tabPolling[1] = false;
    });

    try {
      if (!isLocal && !await ConnectivityGuard.instance.isOnline) {
        if (mounted) setState(() => _tabErrors[1] = strings.offlineMessage);
        return;
      }
      final durOptions = _durationOptions(localAi);
      final rawDur = durOptions.contains('$_durationTab2')
          ? _durationTab2
          : int.parse(durOptions.last);
      final hasTab2Cover = isLocal &&
          (_tab2CoverAudioPath.isNotEmpty || _tab2CoverAudioBytes != null);
      final effectiveDur = (hasTab2Cover && rawDur > 78) ? 78 : rawDur;
      final task = await backend.singNewLyrics(
        heritageId: _selectedTune!.id,
        newLyrics: lyrics,
        vocal: _vocalTab2,
        tempo: _tempoTab2,
        mood: _moodTab2,
        lora: _selectedLora,
        strength: _strengthTab2,
        duration: effectiveDur,
        styleMode: _styleMode,
        vocalLanguage: _vocalLanguage,
      );

      if (!mounted || submitEpoch != _watchEpochs[1]) return;
      final entryKind = task.kind.isNotEmpty ? task.kind : 'sing_new_lyrics';
      history.add(
        HistoryEntry(
          id: task.id,
          kind: entryKind,
          title: entryKind == 'cover'
              ? strings.historyCoverTitle(_selectedTune!.title)
              : strings.historySingNew(_selectedTune!.title),
          status: task.status,
          at: DateTime.now(),
        ),
      );

      if (mounted) {
        setState(() => _tabTasks[1] = task);
        if (task.status == 'running' || task.status == 'pending' || task.status == 'queued') {
          unawaited(_watchTask(task.id, tabIndex: 1, durationSeconds: effectiveDur, isLocal: isLocal));
        }
      }
    } catch (e) {
      if (mounted) {
        if (!isLocal) _handlePossibleMaintenanceError(e);
        setState(() => _tabErrors[1] = _describeCreationError(e, strings));
      }
    } finally {
      if (mounted) {
        setState(() => _busyTab2 = false);
      }
    }
  }

  Timer? _restoreTimer;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_restoreMusic());
  }

  Future<void> _restoreMusic() async {
    if (!mounted || LocalAiController.maybeOf(context, listen: false)?.mode == MusicBackendKind.localOnDevice) return;
    final auth = context.read<AuthService?>();
    final server = context.read<ServerConfig>();
    if (auth?.isLoggedIn != true || !server.hasServer) return;
    final owner = auth!.username;
    final client = server.api.dio;
    final epochs = List<int>.of(_watchEpochs);
    final history = context.read<HistoryService>();
    final pending = history.entries.where((entry) =>
        const ['sing_original', 'sing_new_lyrics', 'cover', 'generate'].contains(entry.kind) &&
        const ['pending', 'queued', 'running'].contains(entry.status)).map((e) => e.id).toSet();
    if (pending.isEmpty && _tabTasks.every((task) => task == null)) return;
    try {
      final rows = await MusicApi(client).creations();
      if (!mounted || auth.username != owner || !auth.isLoggedIn || server.api.dio != client) return;
      for (final row in rows) {
        final task = MusicTask.fromJson(row);
        final index = task.kind == 'sing_new_lyrics' ? 1 : 0;
        if (_watchEpochs[index] != epochs[index]) continue;
        final current = _tabTasks[index];
        if (current == null ? !pending.contains(task.id) : current.id != task.id) continue;
        if (index == 0 ? _busyTab1 : _busyTab2) continue;
        _cancelTabWatcher(index);
        final running = const ['pending', 'queued', 'running'].contains(task.status);
        setState(() {
          _tabTasks[index] = task;
          _tabErrors[index] = null;
          _tabPolling[index] = running;
        });
        unawaited(history.updateStatus(task.id, task.status));
        if (running) {
          final params = row['params'];
          final seconds = params is Map ? int.tryParse('${params['duration']}') : null;
          unawaited(_watchTask(task.id, tabIndex: index, durationSeconds: seconds ?? 60));
        }
      }
    } on DioException {
      if (mounted && server.api.dio == client && auth.username == owner) _scheduleRestore();
    }
  }

  void _scheduleRestore() {
    _restoreTimer?.cancel();
    _restoreTimer = Timer(const Duration(seconds: 15), _restoreMusic);
  }

  Future<void> _watchTask(
    String id, {
    required int tabIndex,
    required int durationSeconds,
    bool isLocal = false,
  }) async {
    final epoch = _watchEpochs[tabIndex];
    bool isCurrent() => mounted && epoch == _watchEpochs[tabIndex];

    void apply(MusicTask t) {
      if (!isCurrent()) return;
      setState(() {
        _tabTasks[tabIndex] = t;
      });
    }

    final timeoutSec = (isLocal ? 600 : 150) + durationSeconds * (isLocal ? 8 : 3);
    if (!kIsWeb || isLocal) {
      var reachedTerminal = false;
      try {
        final localAi = LocalAiController.maybeOf(context, listen: false);
        final backend = _backend(context.read<ServerConfig>(), localAi: localAi);
        final history = context.read<HistoryService>();
        if (!isCurrent()) return;
        setState(() {
          _tabPolling[tabIndex] = true;
        });
        final done = Completer<void>();
        final sub = backend.watchTask(id).listen(
          (t) {
            if (!isCurrent()) {
              if (!done.isCompleted) done.complete();
              return;
            }
            apply(t);
            if (t.status != 'running' && t.status != 'pending' && t.status != 'queued') {
              history.updateStatus(id, t.status, localFilePath: t.localFilePath);
              reachedTerminal = true;
              if (!done.isCompleted) done.complete();
            }
          },
          onError: (_) {
            if (!done.isCompleted) done.complete();
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
        );
        _tabSubs[tabIndex] = sub;
        if (isLocal) {
          await done.future;
        } else {
          await done.future.timeout(
            Duration(seconds: timeoutSec),
            onTimeout: () {},
          );
        }
        await sub.cancel();
        if (identical(_tabSubs[tabIndex], sub)) _tabSubs[tabIndex] = null;
        if (!isCurrent()) return;
        if (reachedTerminal) {
          setState(() {
            _tabPolling[tabIndex] = false;
          });
          return;
        }
      } catch (_) {}
    }
    if (!isCurrent()) return;
    await _pollTask(id, tabIndex: tabIndex, durationSeconds: durationSeconds, epoch: epoch);
  }

  Future<void> _pollTask(String id, {required int tabIndex, required int durationSeconds, required int epoch}) async {
    bool isCurrent() => mounted && epoch == _watchEpochs[tabIndex];
    if (!isCurrent()) return;
    final history = context.read<HistoryService>();
    final pollLost = context.read<LocaleProvider>().strings.creationPollLost;
    final taskLost = context.read<LocaleProvider>().strings.creationTaskLost;
    setState(() {
      _tabPolling[tabIndex] = true;
    });
    final localAi = LocalAiController.maybeOf(context, listen: false);
    final isLocal = localAi?.mode == MusicBackendKind.localOnDevice;
    final deadline = DateTime.now().add(
      Duration(seconds: (isLocal ? 600 : 150) + durationSeconds * (isLocal ? 8 : 3)),
    );
    var consecutiveFailures = 0;

    while (isCurrent() && (isLocal || DateTime.now().isBefore(deadline))) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || !isCurrent()) return;
      final backend = _backend(
        context.read<ServerConfig>(),
        localAi: LocalAiController.maybeOf(context, listen: false),
      );
      try {
        final t = await backend.getTask(id);
        if (!isCurrent()) return;
        consecutiveFailures = 0;
        setState(() {
          _tabTasks[tabIndex] = t;
        });
        if (t.status != 'running' && t.status != 'pending' && t.status != 'queued') {
          await history.updateStatus(id, t.status, localFilePath: t.localFilePath);
          break;
        }
      } on DioException catch (e) {
        if (!isCurrent()) return;
        if (e.response?.statusCode == 404) {
          setState(() {
            _tabErrors[tabIndex] = taskLost;
          });
          break;
        }
        consecutiveFailures++;
        if (consecutiveFailures >= 5) {
          setState(() {
            _tabErrors[tabIndex] = pollLost(consecutiveFailures);
          });
          break;
        }
      } catch (_) {
        if (!isCurrent()) return;
        consecutiveFailures++;
        if (consecutiveFailures >= 5) {
          setState(() {
            _tabErrors[tabIndex] = pollLost(consecutiveFailures);
          });
          break;
        }
      }
    }

    if (isCurrent()) {
      if (!isLocal && const ['running', 'pending', 'queued'].contains(_tabTasks[tabIndex]?.status)) {
        _scheduleRestore();
      }
      setState(() {
        _tabPolling[tabIndex] = false;
      });
    }
  }

  Future<void> _cancelTask(String id) async {
    if (_cancellingIds.contains(id)) return;
    setState(() => _cancellingIds.add(id));
    final localAi = LocalAiController.maybeOf(context, listen: false);
    final backend = _backend(context.read<ServerConfig>(), localAi: localAi);
    final history = context.read<HistoryService>();
    try {
      final t = await backend.cancelTask(id);
      await history.updateStatus(id, t.status);
      if (mounted) {
        setState(() {
          for (var i = 0; i < _tabTasks.length; i++) {
            if (_tabTasks[i]?.id == id) _tabTasks[i] = t;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ApiClient.describe(e))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _cancellingIds.remove(id));
      }
    }
  }

  void _applySampleVerse(String text) {
    _customLyricsCtrl.text = text;
    setState(() {});
  }

  void _syncAuthOrServer(BuildContext context) {
    String? token;
    try {
      token = context.watch<AuthService>().token;
    } catch (_) {}
    final serverUrl = context.watch<ServerConfig>().baseUrl;
    final localAi = LocalAiController.maybeOf(context);
    final localMode = localAi?.mode;
    final bundleId = localAi?.selectedBundleId;
    if (!_didInitScope) {
      _didInitScope = true;
      _trackedToken = token;
      _trackedServerUrl = serverUrl;
      _trackedLocalMode = localMode;
      _trackedBundleId = bundleId;
      return;
    }
    final authOrServerOrModeChanged = token != _trackedToken ||
        serverUrl != _trackedServerUrl ||
        localMode != _trackedLocalMode;
    final bundleOnlyChanged = !authOrServerOrModeChanged &&
        bundleId != _trackedBundleId &&
        !_tabPolling[0] &&
        !_tabPolling[1];
    if (authOrServerOrModeChanged) {
      final modeChanged = localMode != _trackedLocalMode;
      final wasLocal = _trackedLocalMode == MusicBackendKind.localOnDevice;
      _trackedToken = token;
      _trackedServerUrl = serverUrl;
      _trackedLocalMode = localMode;
      _trackedBundleId = bundleId;
      if (modeChanged && wasLocal) {
        final activeLocalBackend = _currentLocalBackendIfAny();
        final activeId = activeLocalBackend?.activeTaskId;
        if (activeLocalBackend != null && activeId != null) {
          unawaited(activeLocalBackend.cancelTask(activeId));
          unawaited(context.read<HistoryService>().updateStatus(activeId, 'cancelled'));
        }
      }
      for (var i = 0; i < 2; i++) {
        _cancelTabWatcher(i);
      }
      Future.microtask(() {
        if (mounted) {
          setState(() {
            for (var i = 0; i < 2; i++) {
              _tabTasks[i] = null;
              _tabErrors[i] = null;
              _tabPolling[i] = false;
            }
          });
          _reloadInitialData();
        }
      });
    } else if (bundleOnlyChanged) {
      _trackedBundleId = bundleId;
      Future.microtask(() {
        if (mounted) {
          _reloadInitialData();
        }
      });
    }
  }

  bool _isAdminViewer(BuildContext context) {
    try {
      return context.watch<AuthService>().isAdmin;
    } on ProviderNotFoundException {
      return false;
    }
  }

  void _handlePossibleMaintenanceError(Object error) {
    if (error is DioException && error.response?.statusCode == 503) {
      final data = error.response?.data;
      if (data is Map && data['detail'] == 'feature under maintenance') {
        final flags = FeatureFlagsProvider.maybeOf(context, listen: false);
        flags?.applyLocal(creationEnabled: false);
        if (flags != null) {
          final server = context.read<ServerConfig>();
          unawaited(flags.refresh(server.api.dio, serverUrl: server.baseUrl));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncAuthOrServer(context);
    final features = FeatureFlagsProvider.maybeOf(context);
    final isAdmin = _isAdminViewer(context);
    final localAi = LocalAiController.maybeOf(context);
    final strings = context.watch<LocaleProvider>().strings;
    final serverUnderMaintenance = features != null && !features.creationEnabled && !isAdmin;
    final canBypassViaLocal = localAi != null && localAi.canUseLocalAi;
    if (serverUnderMaintenance &&
        !(canBypassViaLocal && localAi.mode == MusicBackendKind.localOnDevice)) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeaderBanner(context),
              if (canBypassViaLocal)
                _buildLocalModeBar(context, localAi, strings),
              Expanded(
                child: MaintenanceBanner(
                  featureName: strings.featCreationTitle,
                  onRefresh: () {
                    final server = context.read<ServerConfig>();
                    unawaited(features.refresh(server.api.dio, serverUrl: server.baseUrl));
                  },
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeaderBanner(context),
            if (localAi != null &&
                (localAi.canUseLocalAi || localAi.mode == MusicBackendKind.localOnDevice))
              _buildLocalModeBar(context, localAi, strings),
            if (localAi?.mode != MusicBackendKind.localOnDevice &&
                context.watch<AuthService?>()?.isLoggedIn == true)
              const ColabEntry(),
            _buildTabBar(context),
            Expanded(
              child: _loadingTunes
                  ? const SkeletonList(itemCount: 5, itemHeight: 92)
                  : TabBarView(
                      controller: _tabController,
                      children: [
                        _buildTabOriginal(context),
                        _buildTabNewLyrics(context),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderBanner(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    return FeatureHeader(
      title: strings.navCreation,
      subtitle: strings.creationBannerSubtitle,
      icon: HueIcons.autoAwesome,
    );
  }

  void _openLocalSettings(BuildContext context, dynamic strings) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(strings.settingsTitle)),
            body: const SettingsScreen(),
          ),
        ),
      ),
    );
  }

  bool _isAllowedCoverExtension(String nameOrPath, {required bool isLocal}) {
    final low = nameOrPath.toLowerCase();
    if (low.endsWith('.wav') ||
        low.endsWith('.mp3') ||
        low.endsWith('.m4a') ||
        low.endsWith('.flac') ||
        low.endsWith('.ogg')) {
      return true;
    }
    if (isLocal &&
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS)) {
      return low.endsWith('.aac') || low.endsWith('.caf') || low.endsWith('.aiff');
    }
    return false;
  }

  Future<void> _pickLocalCoverAudio({bool forTab2 = false}) async {
    final strings = context.read<LocaleProvider>().strings;
    final localAi = LocalAiController.maybeOf(context, listen: false);
    final isLocal = localAi?.mode == MusicBackendKind.localOnDevice;
    final isApple = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
    final allowed = (isLocal && isApple)
        ? const ['wav', 'mp3', 'm4a', 'aac', 'caf', 'aiff', 'flac', 'ogg']
        : const ['wav', 'mp3', 'm4a', 'flac', 'ogg'];
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: allowed,
        withData: kIsWeb,
      );
      final file = picked?.files.firstOrNull;
      if (file == null) return;
      final name = file.name.isNotEmpty
          ? file.name
          : (file.path ?? '').split(RegExp(r'[/\\]')).last;
      final path = file.path ?? '';
      if (!_isAllowedCoverExtension(name.isNotEmpty ? name : path, isLocal: isLocal)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isLocal ? strings.coverLocalAudioFormatUnsupported : strings.localAiCoverFormatError,
              ),
            ),
          );
        }
        return;
      }
      var resolvedPath = path;
      Uint8List? resolvedBytes = file.bytes;
      if (!kIsWeb && (resolvedPath.isEmpty || !File(resolvedPath).existsSync())) {
        final pickedBytes = resolvedBytes;
        if (pickedBytes != null && pickedBytes.isNotEmpty) {
          final ext = name.contains('.') ? '.${name.split('.').last}' : '.wav';
          final temp = File(
            '${Directory.systemTemp.path}/ghm_cover_pick_${DateTime.now().millisecondsSinceEpoch}$ext',
          );
          await temp.writeAsBytes(pickedBytes, flush: true);
          resolvedPath = temp.path;
          _pickedTempFiles.add(resolvedPath);
        }
      }
      if (resolvedPath.isEmpty && resolvedBytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.coverFileUnreadable)),
          );
        }
        return;
      }
      if (mounted) {
        setState(() {
          if (forTab2) {
            _deletePickedTemp(_tab2CoverAudioPath);
            _tab2CoverAudioPath = resolvedPath;
            _tab2CoverAudioBytes = resolvedBytes;
            _tab2CoverAudioName = name;
          } else {
            _deletePickedTemp(_localCoverAudioPath);
            _localCoverAudioPath = resolvedPath;
            _localCoverAudioBytes = resolvedBytes;
            _localCoverAudioName = name;
          }
        });
      }
    } catch (_) {}
  }

  Widget _buildLocalModeBar(BuildContext context, LocalAiController localAi, dynamic strings) {
    final isLocal = localAi.mode == MusicBackendKind.localOnDevice;
    final bundle = localAi.selectedBundle;
    final needDownload = isLocal && !localAi.isSelectedBundleInstalled;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: _surface,
        border: Border(bottom: BorderSide(color: _outline)),
      ),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          HueChip(
            label: strings.localAiModeRemoteShort,
            icon: HueIcons.cloud,
            selected: !isLocal,
            onTap: () => unawaited(localAi.setMode(MusicBackendKind.remoteServer)),
          ),
          HueChip(
            label: bundle != null && isLocal && localAi.isSelectedBundleInstalled
                ? '${strings.localAiModeLocalShort} (${bundle.quant})'
                : strings.localAiModeLocalShort,
            icon: HueIcons.smartphone,
            selected: isLocal,
            onTap: () {
              setState(() => _applyLocalDurationClamp(localAi));
              unawaited(localAi.setMode(MusicBackendKind.localOnDevice));
            },
          ),
          if (needDownload)
            HueButton(
              label: strings.localAiOpenSettingsBtn,
              icon: HueIcons.download,
              variant: HueButtonVariant.gold,
              size: HueButtonSize.small,
              onPressed: () => _openLocalSettings(context, strings),
            ),
        ],
      ),
    );
  }

  Widget _buildLocalCoverPicker(BuildContext context, dynamic strings) {
    final hasFile = _tab2CoverAudioPath.isNotEmpty || _tab2CoverAudioBytes != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: _surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: _outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              HueButton(
                label: strings.localAiCoverFileBtn,
                icon: HueIcons.audioFile,
                variant: HueButtonVariant.ghost,
                size: HueButtonSize.small,
                onPressed: () => unawaited(_pickLocalCoverAudio(forTab2: true)),
              ),
              if (hasFile)
                HueButton(
                  label: strings.localAiClearCoverBtn,
                  icon: HueIcons.close,
                  variant: HueButtonVariant.ghost,
                  size: HueButtonSize.small,
                  onPressed: () => setState(() {
                    _deletePickedTemp(_tab2CoverAudioPath);
                    _tab2CoverAudioPath = '';
                    _tab2CoverAudioName = '';
                    _tab2CoverAudioBytes = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            hasFile ? strings.localAiCoverSelectedText(_tab2CoverAudioName) : strings.localAiNoCoverHint,
            style: TextStyle(fontSize: AppFontSize.xs, color: _onSurfaceVariant),
          ),
          if (hasFile && (_tab2CoverAudioBytes != null || (!kIsWeb && _tab2CoverAudioPath.isNotEmpty))) ...[
            const SizedBox(height: AppSpacing.xs),
            if (_tab2CoverAudioBytes != null)
              AudioPlayerBar(bytes: _tab2CoverAudioBytes, compact: true, key: ValueKey('cov-bytes-$_tab2CoverAudioName'))
            else
              AudioPlayerBar(filePath: _tab2CoverAudioPath, compact: true, key: ValueKey('cov-path-$_tab2CoverAudioPath')),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.localAiKeepAwakeHint,
            style: TextStyle(fontSize: AppFontSize.xs, color: _onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    return Container(
      color: _surfaceVariant,
      child: ImperialTabBar(
        controller: _tabController,
        tabs: [
          Tab(
            icon: const HueIcon(HueIcons.menuBook, size: 19),
            text: strings.creationTabOriginal,
          ),
          Tab(
            icon: const HueIcon(HueIcons.draw, size: 19),
            text: strings.creationTabNewLyrics,
          ),
        ],
      ),
    );
  }

  Widget _buildTabOriginal(BuildContext context) {
    final item = _selectedTune;
    final server = context.read<ServerConfig>();

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        _buildSourceModeCard(context),
        const SizedBox(height: AppSpacing.md),
        if (_coverUseFile)
          _buildFileCoverControls(context)
        else if (_tunes.isEmpty)
          _buildEmptyTunesState()
        else ...[
          _buildTuneSelector(),
          const SizedBox(height: AppSpacing.md),
          if (item != null) ...[
            _buildMusicologyCard(item),
            const SizedBox(height: AppSpacing.md),
            _buildMasterLyricsCard(item),
            const SizedBox(height: AppSpacing.md),
            _buildMasterPlaybackControls(item, server),
            const SizedBox(height: AppSpacing.md),
            _buildAiRecreationControls(),
          ],
        ],
        if (_tabTasks[0] != null) ...[
          const SizedBox(height: AppSpacing.md),
          TaskResultCard(
            task: _tabTasks[0]!,
            polling: _tabPolling[0],
            cancelling: _cancellingIds.contains(_tabTasks[0]!.id),
            onCancel: _cancelTask,
          ),
        ],
      ],
    );
  }

  Widget _buildTabNewLyrics(BuildContext context) {
    if (_tunes.isEmpty) {
      return _buildEmptyTunesState();
    }
    final item = _selectedTune;
    final strings = context.watch<LocaleProvider>().strings;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        _buildLockedMelodyBanner(),
        const SizedBox(height: AppSpacing.md),
        _buildWizardStepChips(),
        const SizedBox(height: AppSpacing.md),
        IndexedStack(
          key: const Key('wizard-steps'),
          index: _wizardStep,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildTuneSelector(),
                const SizedBox(height: AppSpacing.md),
                if (item != null) _buildPoeticRhymeAssistant(item),
              ],
            ),
            _buildLyricComposer(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item != null) _buildVocalAndStyleControlsTab2(),
                if (LocalAiController.maybeOf(context)?.mode == MusicBackendKind.localOnDevice) ...[
                  const SizedBox(height: AppSpacing.md),
                  _buildLocalCoverPicker(context, strings),
                ],
                const SizedBox(height: AppSpacing.md),
                CommonButton(
                  label: strings.creationRunNewLyricsBtn,
                  loading: _busyTab2,
                  onPressed: (LocalAiController.maybeOf(context)?.mode == MusicBackendKind.localOnDevice &&
                          (_currentLocalBackendIfAny()?.hasActiveTask ?? false))
                      ? null
                      : _runSingNewLyrics,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _buildWizardFooter(),
        if (_tabErrors[1] != null) ...[
          const SizedBox(height: AppSpacing.sm),
          ErrorPanel(message: _tabErrors[1]!),
        ],
        if (_tabTasks[1] != null) ...[
          const SizedBox(height: AppSpacing.md),
          TaskResultCard(
            task: _tabTasks[1]!,
            polling: _tabPolling[1],
            cancelling: _cancellingIds.contains(_tabTasks[1]!.id),
            onCancel: _cancelTask,
          ),
        ],
      ],
    );
  }

  Widget _buildSourceModeCard(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.coverSourceSectionTitle,
            style: TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.bold, color: _onSurface),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              HueChip(
                label: strings.coverSourceHeritage,
                icon: HueIcons.libraryMusic,
                selected: !_coverUseFile,
                onTap: () => setState(() => _coverUseFile = false),
              ),
              HueChip(
                label: strings.coverSourceFile,
                icon: HueIcons.audioFile,
                selected: _coverUseFile,
                onTap: () => setState(() => _coverUseFile = true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFileCoverControls(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final localAi = LocalAiController.maybeOf(context);
    final isLocal = localAi?.mode == MusicBackendKind.localOnDevice;
    final localBusy = isLocal && (_currentLocalBackendIfAny()?.hasActiveTask ?? false);
    final durOptions = _durationOptions(localAi);
    final selectedDur = durOptions.contains('$_durationTab1') ? '$_durationTab1' : durOptions.last;
    final hasFile = _localCoverAudioPath.isNotEmpty || _localCoverAudioBytes != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: _outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  HueButton(
                    label: strings.coverPickAudioBtn,
                    icon: HueIcons.audioFile,
                    variant: HueButtonVariant.ghost,
                    size: HueButtonSize.small,
                    onPressed: _pickLocalCoverAudio,
                  ),
                  if (hasFile)
                    HueButton(
                      label: strings.localAiClearCoverBtn,
                      icon: HueIcons.close,
                      variant: HueButtonVariant.ghost,
                      size: HueButtonSize.small,
                      onPressed: () => setState(() {
                        _deletePickedTemp(_localCoverAudioPath);
                        _localCoverAudioPath = '';
                        _localCoverAudioName = '';
                        _localCoverAudioBytes = null;
                      }),
                    ),
                ],
              ),
              if (hasFile) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '${strings.coverSelectedFileLabel} $_localCoverAudioName',
                  style: TextStyle(fontSize: AppFontSize.xs, color: _onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.xs),
                if (_localCoverAudioBytes != null)
                  AudioPlayerBar(
                    bytes: _localCoverAudioBytes,
                    compact: true,
                    key: ValueKey('tab1-file-bytes-$_localCoverAudioName'),
                  )
                else if (!kIsWeb && _localCoverAudioPath.isNotEmpty)
                  AudioPlayerBar(
                    filePath: _localCoverAudioPath,
                    compact: true,
                    key: ValueKey('tab1-file-path-$_localCoverAudioPath'),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: _outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _fileCoverStyleCtrl,
                decoration: InputDecoration(
                  labelText: strings.coverStyleLabel,
                  hintText: strings.coverStyleHint,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _coverLyricsCtrl,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: strings.coverOptionalLyricsLabel,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: _dropdownField(strings.creationVocalLabel, _vocalTab1, ['Nữ', 'Nam', 'Không lời'], (v) {
                      setState(() => _vocalTab1 = v);
                    }, display: strings.vocalChoiceLabel),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _dropdownField(strings.creationTempoLabel, _tempoTab1, ['Chậm', 'Vừa', 'Nhanh'], (v) {
                      setState(() => _tempoTab1 = v);
                    }, display: strings.tempoChoiceLabel),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: _dropdownField(strings.creationMoodLabel, _moodTab1, ['Trữ tình', 'Thiết tha', 'Tươi vui', 'Hào sảng'], (v) {
                      setState(() => _moodTab1 = v);
                    }, display: strings.moodChoiceLabel),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _dropdownField(strings.creationDurationLabel, selectedDur, durOptions, (v) {
                      setState(() => _durationTab1 = int.parse(v));
                    }),
                  ),
                ],
              ),
              if (isLocal && localAi != null) ...[
                const SizedBox(height: AppSpacing.sm),
                _buildLocalSpeedSelector(localAi),
              ],
              const SizedBox(height: AppSpacing.sm),
              _buildStyleAndLanguageControls(strings),
              const SizedBox(height: AppSpacing.xs),
              Text(
                strings.coverDurationCapHint,
                style: TextStyle(fontSize: AppFontSize.xs, color: _onSurfaceVariant),
              ),
              if (!isLocal) ...[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: _dropdownField(strings.creationLoraStrength, _strengthTab1.toStringAsFixed(1), ['0.4', '0.6', '0.8', '1.0'], (v) {
                        setState(() => _strengthTab1 = double.parse(v));
                      }),
                    ),
                    if (_loras.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('tab1-file-lora-$_selectedLora'),
                          initialValue: _selectedLora.isEmpty ? '' : _selectedLora,
                          isDense: true,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: strings.creationLoraModelLabel,
                            labelStyle: const TextStyle(fontSize: AppFontSize.sm),
                            contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: '',
                              child: Text(strings.creationLoraBaseDefault, overflow: TextOverflow.ellipsis),
                            ),
                            for (final l in _loras)
                              DropdownMenuItem(
                                value: l.name,
                                child: Text(l.name, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) => setState(() => _selectedLora = v ?? ''),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              CommonButton(
                label: strings.coverRunBtn,
                loading: _busyTab1,
                onPressed: localBusy ? null : _runSingOriginal,
              ),
              if (_tabErrors[0] != null) ...[
                const SizedBox(height: AppSpacing.sm),
                ErrorPanel(message: _tabErrors[0]!),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWizardStepChips() {
    final strings = context.watch<LocaleProvider>().strings;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        HueChip(
          label: strings.wizardStepTune,
          icon: HueIcons.musicNote,
          selected: _wizardStep == 0,
          onTap: () => setState(() => _wizardStep = 0),
        ),
        HueChip(
          label: strings.wizardStepLyrics,
          icon: HueIcons.draw,
          selected: _wizardStep == 1,
          onTap: () => setState(() => _wizardStep = 1),
        ),
        HueChip(
          label: strings.wizardStepStyle,
          icon: HueIcons.recordVoiceOver,
          selected: _wizardStep == 2,
          onTap: () => setState(() => _wizardStep = 2),
        ),
      ],
    );
  }

  Widget _buildWizardFooter() {
    final strings = context.watch<LocaleProvider>().strings;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_wizardStep > 0)
          HueButton(
            label: strings.wizardBack,
            variant: HueButtonVariant.ghost,
            size: HueButtonSize.small,
            icon: HueIcons.arrowBack,
            onPressed: () => setState(() => _wizardStep = (_wizardStep - 1).clamp(0, 2)),
          ),
        if (_wizardStep < 2)
          HueButton(
            label: strings.wizardNext,
            variant: HueButtonVariant.primary,
            icon: HueIcons.arrowForward,
            onPressed: () => setState(() => _wizardStep = (_wizardStep + 1).clamp(0, 2)),
          ),
      ],
    );
  }

  Widget _buildTuneSelector() {
    final strings = context.watch<LocaleProvider>().strings;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HueIcon(HueIcons.libraryMusic, size: 16, color: AppTheme.goldReadable(context)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  strings.creationPickTuneLabel,
                  style: TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.bold, color: _onSurface),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey(_selectedTune?.id),
            initialValue: _selectedTune?.id,
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                borderSide: BorderSide(color: _outline),
              ),
            ),
            items: [
              for (final tune in _tunes)
                DropdownMenuItem(
                  value: tune.id,
                  child: Text(
                    '${tune.title} (${tune.modeSystem.isNotEmpty ? tune.modeSystem.split("(")[0].trim() : tune.genre})',
                    style: const TextStyle(fontSize: AppFontSize.md),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) {
              if (id == null) return;
              setState(() {
                _selectedTune = _tunes.firstWhere((t) => t.id == id);
                _showMasterPlayer = false;
                _tuneSourceCached = false;
                for (var i = 0; i < 2; i++) {
                  if (!_tabPolling[i]) {
                    _cancelTabWatcher(i);
                    _tabTasks[i] = null;
                    _tabErrors[i] = null;
                  }
                }
              });
              unawaited(_refreshTuneSourceCache());
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMusicologyCard(HeritageItem item) {
    final strings = context.watch<LocaleProvider>().strings;
    final gold = AppTheme.goldReadable(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: gold.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                decoration: BoxDecoration(
                  color: gold.withAlpha(30),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: gold.withAlpha(120)),
                ),
                child: Text(
                  item.type,
                  style: TextStyle(
                    color: gold,
                    fontSize: AppFontSize.xs,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (item.bpm != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                  decoration: BoxDecoration(
                    color: _surfaceVariant,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    '${item.bpm!.toStringAsFixed(0)} BPM',
                    style: TextStyle(color: _onSurfaceVariant, fontSize: AppFontSize.xs),
                  ),
                ),
              Text(
                item.artist.isNotEmpty ? item.artist : strings.creationFolkArtist,
                style: TextStyle(color: _onSurfaceVariant, fontSize: AppFontSize.sm),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            item.title,
            style: TextStyle(
              fontSize: AppFontSize.title,
              fontWeight: FontWeight.bold,
              color: _onSurface,
            ),
          ),
          const SizedBox(height: 8),
          _infoRow(
            HueIcons.musicNote,
            strings.creationModeLabel,
            item.modeSystem.isNotEmpty ? item.modeSystem : item.tonal,
            accentColor: AppTheme.goldReadable(context),
          ),
          if (item.verseStructure.isNotEmpty) ...[
            const SizedBox(height: 6),
            _infoRow(
              HueIcons.formatQuote,
              strings.creationVerseLabel,
              item.verseStructure,
            ),
          ],
          if (item.instruments.isNotEmpty) ...[
            const SizedBox(height: 6),
            _infoRow(
              HueIcons.piano,
              strings.creationInstrumentsLabel,
              item.instruments,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMasterLyricsCard(HeritageItem item) {
    final strings = context.watch<LocaleProvider>().strings;
    final hasOrnaments = item.lyricsWithOrnaments.isNotEmpty;
    final displayLyrics = _showOrnaments && hasOrnaments
        ? item.lyricsWithOrnaments
        : item.lyrics;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
              Text(
                strings.creationLyricsTitle,
                style: TextStyle(
                  fontSize: AppFontSize.md,
                  fontWeight: FontWeight.bold,
                  color: _onSurface,
                ),
              ),
              if (hasOrnaments)
                Semantics(
                  button: true,
                  toggled: _showOrnaments,
                  label: _showOrnaments ? strings.creationModeOrnamented : strings.creationModePlain,
                  child: Tooltip(
                    message: _showOrnaments ? strings.creationModeOrnamented : strings.creationModePlain,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      onTap: () => setState(() => _showOrnaments = !_showOrnaments),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                        child: Center(
                          widthFactor: 1,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                            decoration: BoxDecoration(
                              color: _showOrnaments
                                  ? Theme.of(context).colorScheme.primary.withAlpha(120)
                                  : _surfaceVariant,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              border: Border.all(
                                color: _showOrnaments
                                    ? Theme.of(context).colorScheme.primary
                                    : _outline,
                              ),
                            ),
                            child: Text(
                              _showOrnaments ? strings.creationModeOrnamented : strings.creationModePlain,
                              style: TextStyle(fontSize: AppFontSize.xs, color: _onSurface),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppTheme.lyricsSurface(context),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: SelectableText(
              displayLyrics.isNotEmpty ? displayLyrics : strings.creationNoLyrics,
              style: TextStyle(
                fontSize: AppFontSize.md,
                height: 1.6,
                color: _onSurface,
                fontFamily: AppTheme.monoFontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMasterPlaybackControls(HeritageItem item, ServerConfig server) {
    final allowServerAudio =
        (FeatureFlagsProvider.maybeOf(context)?.heritageAudioPublic ?? true) &&
        item.hasAudio;
    if (!item.hasYoutube && !allowServerAudio) {
      return const SizedBox.shrink();
    }
    final strings = context.watch<LocaleProvider>().strings;
    final audioUrl = '${server.baseUrl}/api/heritage/${item.id}/audio';
    final gold = AppTheme.goldReadable(context);
    final showYoutube = item.hasYoutube;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: HueIcon(
                    _showMasterPlayer
                        ? HueIcons.stop
                        : (showYoutube ? HueIcons.smartDisplay : HueIcons.playArrow),
                    color: gold,
                    decorative: true,
                  ),
                  label: Text(
                    _showMasterPlayer
                        ? strings.creationCollapseMaster
                        : (showYoutube ? strings.youtubeTabLabel : strings.creationListenMaster),
                    style: TextStyle(color: gold, fontSize: AppFontSize.md),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: gold),
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  ),
                  onPressed: () => setState(() => _showMasterPlayer = !_showMasterPlayer),
                ),
              ),
            ],
          ),
          if (_showMasterPlayer) ...[
            const SizedBox(height: 10),
            if (showYoutube)
              YoutubeEmbedPlayer(
                key: ValueKey('cre-yt-${item.id}'),
                youtubeUrl: item.youtubeUrl,
                youtubeId: item.youtubeId,
                title: item.title,
              )
            else
              AudioPlayerBar(
                key: Key(audioUrl),
                url: audioUrl,
                dio: server.api.dio,
                label: strings.creationOriginalTrack(item.title),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildStyleAndLanguageControls(dynamic strings) {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          strings.creationStyleModeLabel,
          style: TextStyle(fontSize: AppFontSize.xs, color: _onSurfaceVariant),
        ),
        ChoiceChip(
          label: Text(strings.creationStyleHue, style: const TextStyle(fontSize: AppFontSize.xs)),
          selected: _styleMode == 'hue',
          onSelected: (_) => setState(() => _styleMode = 'hue'),
        ),
        ChoiceChip(
          label: Text(strings.creationStyleNeutral, style: const TextStyle(fontSize: AppFontSize.xs)),
          selected: _styleMode == 'neutral',
          onSelected: (_) => setState(() => _styleMode = 'neutral'),
        ),
        SizedBox(
          width: 150,
          child: _dropdownField(
            strings.creationVocalLanguageLabel,
            _vocalLanguage,
            const ['vi', 'en', 'auto'],
            (v) => setState(() => _vocalLanguage = v),
            display: strings.vocalLanguageLabel,
          ),
        ),
      ],
    );
  }

  Widget _buildLocalSpeedSelector(LocalAiController localAi) {
    final strings = context.watch<LocaleProvider>().strings;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          strings.localAiSpeedModeLabel,
          style: TextStyle(fontSize: AppFontSize.xs, color: _onSurfaceVariant),
        ),
        ChoiceChip(
          label: Text(strings.localAiSpeedFast, style: const TextStyle(fontSize: AppFontSize.xs)),
          selected: localAi.fastMode,
          onSelected: (_) => unawaited(localAi.setFastMode(true)),
        ),
        ChoiceChip(
          label: Text(strings.localAiSpeedStandard, style: const TextStyle(fontSize: AppFontSize.xs)),
          selected: !localAi.fastMode,
          onSelected: (_) => unawaited(localAi.setFastMode(false)),
        ),
      ],
    );
  }

  Widget _buildAiRecreationControls() {
    final strings = context.watch<LocaleProvider>().strings;
    final localAi = LocalAiController.maybeOf(context);
    final isLocal = localAi?.mode == MusicBackendKind.localOnDevice;
    final localBusy = isLocal && (_currentLocalBackendIfAny()?.hasActiveTask ?? false);
    final durOptions = _durationOptions(localAi);
    final selectedDur = durOptions.contains('$_durationTab1') ? '$_durationTab1' : durOptions.last;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.creationAiRecreateTitle,
            style: TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.bold, color: _onSurface),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _dropdownField(strings.creationVocalLabel, _vocalTab1, ['Nữ', 'Nam', 'Không lời'], (v) {
                  setState(() => _vocalTab1 = v);
                }, display: strings.vocalChoiceLabel),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _dropdownField(strings.creationTempoLabel, _tempoTab1, ['Chậm', 'Vừa', 'Nhanh'], (v) {
                  setState(() => _tempoTab1 = v);
                }, display: strings.tempoChoiceLabel),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _dropdownField(strings.creationDurationLabel, selectedDur, durOptions, (v) {
                  setState(() => _durationTab1 = int.parse(v));
                }),
              ),
              if (!isLocal) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _dropdownField(strings.creationLoraStrength, _strengthTab1.toStringAsFixed(1), ['0.4', '0.6', '0.8', '1.0'], (v) {
                    setState(() => _strengthTab1 = double.parse(v));
                  }),
                ),
              ],
            ],
          ),
          if (!isLocal && _loras.isNotEmpty) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey('tab1-lora-$_selectedLora'),
              initialValue: _selectedLora.isEmpty ? '' : _selectedLora,
              isDense: true,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: strings.creationLoraModelLabel,
                labelStyle: const TextStyle(fontSize: AppFontSize.sm),
                contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
              ),
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(strings.creationLoraBaseDefault, overflow: TextOverflow.ellipsis),
                ),
                for (final l in _loras)
                  DropdownMenuItem(
                    value: l.name,
                    child: Text(l.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _selectedLora = v ?? ''),
            ),
          ],
          if (isLocal && localAi != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _buildLocalSpeedSelector(localAi),
          ],
          const SizedBox(height: AppSpacing.sm),
          _buildStyleAndLanguageControls(strings),
          if (isLocal && !kIsWeb && _selectedTune != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_tuneSourceCached)
                  Chip(
                    avatar: HueIcon(HueIcons.checkCircle, size: 16, color: AppTheme.statusReadable(context, AppStatusKind.success)),
                    label: Text(strings.creationSourceCachedBadge, style: const TextStyle(fontSize: AppFontSize.xs)),
                  )
                else if (context.read<ServerConfig>().hasServer && !LocalLessonEngine.isBuiltInLesson(_selectedTune!.id))
                  HueButton(
                    label: _downloadingTuneSource ? strings.creationDownloadingSource : strings.creationDownloadSourceBtn,
                    icon: HueIcons.download,
                    variant: HueButtonVariant.ghost,
                    size: HueButtonSize.small,
                    onPressed: _downloadingTuneSource ? null : _downloadSelectedTuneForLocal,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              strings.localAiKeepAwakeHint,
              style: TextStyle(fontSize: AppFontSize.xs, color: _onSurfaceVariant),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _heritageCoverStyleCtrl,
            decoration: InputDecoration(
              labelText: strings.coverStyleLabel,
              hintText: strings.coverStyleHint,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
            ),
          ),
          if (_heritageCoverStyleCtrl.text.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              strings.coverDurationCapHint,
              style: TextStyle(fontSize: AppFontSize.xs, color: _onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          CommonButton(
            label: strings.creationRunOriginalBtn,
            loading: _busyTab1,
            onPressed: localBusy ? null : _runSingOriginal,
          ),
          if (_tabErrors[0] != null) ...[
            const SizedBox(height: 8),
            ErrorPanel(message: _tabErrors[0]!),
          ],
        ],
      ),
    );
  }

  Widget _buildLockedMelodyBanner() {
    final strings = context.watch<LocaleProvider>().strings;
    final title = _selectedTune?.title ?? strings.creationFallbackTuneTitle;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppTheme.deepPurple,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppTheme.imperialGold.withAlpha(160)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HueIcon(HueIcons.lock, size: 18, color: AppTheme.imperialGold),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  strings.creationLockedMelody(title),
                  style: const TextStyle(
                    fontSize: AppFontSize.md,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.imperialGold,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            strings.creationLockedMelodyDesc,
            style: TextStyle(fontSize: AppFontSize.sm, color: Colors.white.withValues(alpha: 0.78), height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _buildPoeticRhymeAssistant(HeritageItem item) {
    final strings = context.watch<LocaleProvider>().strings;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: _surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HueIcon(HueIcons.lightbulb, size: 16, color: AppTheme.goldReadable(context)),
              const SizedBox(width: 6),
              Text(
                strings.creationRhymeGuideTitle,
                style: TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.bold, color: _onSurface),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            item.rhymeGuide.isNotEmpty
                ? item.rhymeGuide
                : strings.creationRhymeGuideDefault(item.bpm?.toStringAsFixed(0)),
            style: TextStyle(fontSize: AppFontSize.sm, color: _onSurface, height: 1.4),
          ),
          const SizedBox(height: 10),
          Text(
            strings.creationSampleVerseTitle,
            style: TextStyle(fontSize: AppFontSize.sm, color: _onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _sampleButton(
                strings.creationSampleLucBat,
                'Sông Hương sóng vỗ êm đềm,\nThuyền ai thấp thoáng qua rèm trăng thanh.\nDịu dàng tà áo nghiêng vành,\nNón bài thơ thắm nghĩa tình trăm năm.',
              ),
              _sampleButton(
                strings.creationSampleFourWord,
                'Nắng trải cố đô,\nGió lay nhành liễu.\nTiếng đàn ngân vang,\nGợi bao thương nhớ.',
              ),
              _sampleButton(
                strings.creationSampleTuTinh,
                'Chiều chiều trước bến Văn Lâu,\nAi ngồi ai câu ai sầu ai thảm.\nAi thương ai cảm ai nhớ ai trông,\nThuyền ai thấp thoáng bên sông hữu tình.',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sampleButton(String label, String text) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => _applySampleVerse(text),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withAlpha(60),
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: Theme.of(context).colorScheme.primary.withAlpha(120)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HueIcon(HueIcons.addCircle, size: 13, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(fontSize: AppFontSize.sm, color: _onSurface),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLyricComposer() {
    final strings = context.watch<LocaleProvider>().strings;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.creationComposeTitle,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.bold, color: _onSurface),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                strings.creationWordCount(_customLyricsCtrl.text.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).length),
                style: TextStyle(fontSize: AppFontSize.xs, color: _onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _customLyricsCtrl,
            maxLines: 5,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: AppFontSize.md, height: 1.5),
            decoration: InputDecoration(
              hintText: strings.creationLyricsHint,
              hintStyle: TextStyle(color: _onSurfaceVariant, fontSize: AppFontSize.sm),
              filled: true,
              fillColor: _surfaceVariant,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                borderSide: BorderSide(color: _outline),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVocalAndStyleControlsTab2() {
    final strings = context.watch<LocaleProvider>().strings;
    final localAi = LocalAiController.maybeOf(context);
    final isLocal = localAi?.mode == MusicBackendKind.localOnDevice;
    final durOptions = _durationOptions(localAi);
    final selectedDur = durOptions.contains('$_durationTab2') ? '$_durationTab2' : durOptions.last;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _outline),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _dropdownField(strings.creationVocalLabel, _vocalTab2, ['Nữ', 'Nam'], (v) {
                  setState(() => _vocalTab2 = v);
                }, display: strings.vocalChoiceLabel),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _dropdownField(strings.creationMoodLabel, _moodTab2, ['Trữ tình', 'Thiết tha', 'Tươi vui', 'Hào sảng'], (v) {
                  setState(() => _moodTab2 = v);
                }, display: strings.moodChoiceLabel),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _dropdownField(strings.creationTempoLabel, _tempoTab2, ['Chậm', 'Vừa', 'Nhanh'], (v) {
                  setState(() => _tempoTab2 = v);
                }, display: strings.tempoChoiceLabel),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _dropdownField(strings.creationDurationLabel, selectedDur, durOptions, (v) {
                  setState(() => _durationTab2 = int.parse(v));
                }),
              ),
            ],
          ),
          if (isLocal && localAi != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: _buildLocalSpeedSelector(localAi),
            ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: _buildStyleAndLanguageControls(strings),
          ),
          if (!isLocal) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _dropdownField(strings.creationLoraStrength, _strengthTab2.toStringAsFixed(1), ['0.4', '0.6', '0.8', '1.0'], (v) {
                    setState(() => _strengthTab2 = double.parse(v));
                  }),
                ),
                if (_loras.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('tab2-lora-$_selectedLora'),
                      initialValue: _selectedLora.isEmpty ? '' : _selectedLora,
                      isDense: true,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: strings.creationLoraModelLabel,
                        labelStyle: const TextStyle(fontSize: AppFontSize.sm),
                        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: '',
                          child: Text(strings.creationDefault, overflow: TextOverflow.ellipsis),
                        ),
                        for (final l in _loras)
                          DropdownMenuItem(
                            value: l.name,
                            child: Text(l.name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) => setState(() => _selectedLora = v ?? ''),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value, {Color? accentColor}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HueIcon(icon, size: 15, color: accentColor ?? _onSurfaceVariant),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(fontSize: AppFontSize.sm, fontWeight: FontWeight.w600, color: _onSurfaceVariant),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: AppFontSize.sm,
              color: accentColor ?? _onSurface,
              fontWeight: accentColor != null ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ],
    );
  }

  Widget _dropdownField(
    String label,
    String value,
    List<String> items,
    ValueChanged<String> onChanged, {
    String Function(String)? display,
  }) {
    return DropdownButtonFormField<String>(
      key: ValueKey('$label-$value'),
      initialValue: value,
      isDense: true,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: AppFontSize.sm),
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
      ),
      items: [
        for (final item in items)
          DropdownMenuItem(
            value: item,
            child: Text(
              display != null ? display(item) : item,
              style: const TextStyle(fontSize: AppFontSize.sm),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Widget _buildEmptyTunesState() {
    final strings = context.watch<LocaleProvider>().strings;
    if (_loadTunesError != null) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ErrorPanel(message: _loadTunesError!),
            const SizedBox(height: AppSpacing.md),
            Center(
              child: HueButton(
                label: strings.creationReloadData,
                variant: HueButtonVariant.gold,
                icon: HueIcons.refresh,
                onPressed: _reloadInitialData,
              ),
            ),
          ],
        ),
      );
    }
    return EmptyState(
      icon: HueIcons.musicOff,
      title: strings.creationEmptyTunesTitle,
      desc: strings.creationEmptyTunesDesc,
      ctaLabel: strings.creationReloadData,
      onCta: _reloadInitialData,
    );
  }
}
