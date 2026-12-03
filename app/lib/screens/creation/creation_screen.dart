import 'dart:async';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/foundation.dart' show kIsWeb;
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
import '../../services/locale_provider.dart';
import '../../services/server_config.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/common_button.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/heritage_motif.dart';
import '../../widgets/hue_button.dart';
import '../../widgets/hue_chip.dart';
import '../../widgets/maintenance_banner.dart';
import '../../widgets/skeleton_loader.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/youtube_embed_player.dart';

class CreationScreen extends StatefulWidget {
  final int initialTabIndex;

  const CreationScreen({super.key, this.initialTabIndex = 0});

  @override
  State<CreationScreen> createState() => _CreationScreenState();
}

class _CreationScreenState extends State<CreationScreen> with SingleTickerProviderStateMixin {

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
  String _vocalTab2 = 'Nữ';
  String _tempoTab2 = 'Vừa';
  String _moodTab2 = 'Trữ tình';
  int _durationTab2 = 60;
  double _strengthTab2 = 0.8;

  String _vocalTab1 = 'Nữ';
  String _tempoTab1 = 'Vừa';
  int _durationTab1 = 60;
  double _strengthTab1 = 0.8;

  int _loadEpoch = 0;
  int _watchEpochTab1 = 0;
  int _watchEpochTab2 = 0;
  StreamSubscription<MusicTask>? _subTab1;
  StreamSubscription<MusicTask>? _subTab2;

  bool _busyTab1 = false;
  bool _busyTab2 = false;
  bool _pollingTab1 = false;
  bool _pollingTab2 = false;
  final Set<String> _cancellingIds = {};
  String? _trackedToken;
  String? _trackedServerUrl;
  bool _didInitScope = false;

  MusicTask? _taskTab1;
  MusicTask? _taskTab2;
  String? _errorTab1;
  String? _errorTab2;

  int _cancelTabWatcher(bool isTab1) {
    if (isTab1) {
      unawaited(_subTab1?.cancel());
      _subTab1 = null;
      return ++_watchEpochTab1;
    }
    unawaited(_subTab2?.cancel());
    _subTab2 = null;
    return ++_watchEpochTab2;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    final epoch = ++_loadEpoch;
    final dio = context.read<ServerConfig>().api.dio;
    final musicApi = MusicApi(dio);

    try {
      final models = await musicApi.models();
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
      try {
        items = await musicApi.getHeritageTunes();
      } catch (_) {
        items = (await HeritageApi(dio).list(limit: 200)).items;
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
          _loadingTunes = false;
        });
      }
    } catch (e) {
      if (mounted && epoch == _loadEpoch) {
        setState(() {
          _loadingTunes = false;
          _loadTunesError = ApiClient.describe(e);
        });
      }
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
    _cancelTabWatcher(true);
    _cancelTabWatcher(false);
    _tabController.dispose();
    _customLyricsCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSingOriginal() async {
    if (_busyTab1 || _selectedTune == null) return;
    final strings = context.read<LocaleProvider>().strings;
    final dio = context.read<ServerConfig>().api.dio;
    final history = context.read<HistoryService>();
    if (!mounted) return;
    _cancelTabWatcher(true);
    setState(() {
      _busyTab1 = true;
      _errorTab1 = null;
      _taskTab1 = null;
      _pollingTab1 = false;
    });

    try {
      if (!await ConnectivityGuard.instance.isOnline) {
        if (mounted) setState(() => _errorTab1 = strings.offlineMessage);
        return;
      }
      final task = await MusicApi(dio).singOriginal(
        heritageId: _selectedTune!.id,
        vocal: _vocalTab1,
        tempo: _tempoTab1,
        lora: _selectedLora,
        strength: _strengthTab1,
        duration: _durationTab1,
      );

      history.add(
        HistoryEntry(
          id: task.id,
          kind: 'sing_original',
          title: strings.historySingOriginal(_selectedTune!.title),
          status: task.status,
          at: DateTime.now(),
        ),
      );

      if (mounted) {
        setState(() => _taskTab1 = task);
        if (task.status == 'running' || task.status == 'pending' || task.status == 'queued') {
          unawaited(_watchTask(task.id, isTab1: true, durationSeconds: _durationTab1));
        }
      }
    } catch (e) {
      if (mounted) {
        _handlePossibleMaintenanceError(e);
        setState(() => _errorTab1 = ApiClient.describe(e));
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
    final dio = context.read<ServerConfig>().api.dio;
    final history = context.read<HistoryService>();
    if (!mounted) return;
    final lyrics = _customLyricsCtrl.text.trim();
    if (lyrics.isEmpty) {
      setState(() => _errorTab2 = strings.creationLyricsRequired);
      return;
    }

    _cancelTabWatcher(false);
    setState(() {
      _busyTab2 = true;
      _errorTab2 = null;
      _taskTab2 = null;
      _pollingTab2 = false;
    });

    try {
      if (!await ConnectivityGuard.instance.isOnline) {
        if (mounted) setState(() => _errorTab2 = strings.offlineMessage);
        return;
      }
      final task = await MusicApi(dio).singNewLyrics(
        heritageId: _selectedTune!.id,
        newLyrics: lyrics,
        vocal: _vocalTab2,
        tempo: _tempoTab2,
        mood: _moodTab2,
        lora: _selectedLora,
        strength: _strengthTab2,
        duration: _durationTab2,
      );

      history.add(
        HistoryEntry(
          id: task.id,
          kind: 'sing_new_lyrics',
          title: strings.historySingNew(_selectedTune!.title),
          status: task.status,
          at: DateTime.now(),
        ),
      );

      if (mounted) {
        setState(() => _taskTab2 = task);
        if (task.status == 'running' || task.status == 'pending' || task.status == 'queued') {
          unawaited(_watchTask(task.id, isTab1: false, durationSeconds: _durationTab2));
        }
      }
    } catch (e) {
      if (mounted) {
        _handlePossibleMaintenanceError(e);
        setState(() => _errorTab2 = ApiClient.describe(e));
      }
    } finally {
      if (mounted) {
        setState(() => _busyTab2 = false);
      }
    }
  }

  Future<void> _watchTask(String id, {required bool isTab1, required int durationSeconds}) async {
    final epoch = isTab1 ? _watchEpochTab1 : _watchEpochTab2;
    bool isCurrent() => mounted && epoch == (isTab1 ? _watchEpochTab1 : _watchEpochTab2);

    void apply(MusicTask t) {
      if (!isCurrent()) return;
      setState(() {
        if (isTab1) {
          _taskTab1 = t;
        } else {
          _taskTab2 = t;
        }
      });
    }

    if (!kIsWeb) {
      var reachedTerminal = false;
      try {
        final dio = context.read<ServerConfig>().api.dio;
        final history = context.read<HistoryService>();
        if (!isCurrent()) return;
        setState(() {
          if (isTab1) {
            _pollingTab1 = true;
          } else {
            _pollingTab2 = true;
          }
        });
        final done = Completer<void>();
        final sub = MusicApi(dio).taskEvents(id).listen(
          (t) {
            if (!isCurrent()) {
              if (!done.isCompleted) done.complete();
              return;
            }
            apply(t);
            if (t.status != 'running' && t.status != 'pending' && t.status != 'queued') {
              history.updateStatus(id, t.status);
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
        if (isTab1) {
          _subTab1 = sub;
        } else {
          _subTab2 = sub;
        }
        await done.future.timeout(
          Duration(seconds: 150 + durationSeconds * 3),
          onTimeout: () {},
        );
        await sub.cancel();
        if (isTab1 && identical(_subTab1, sub)) _subTab1 = null;
        if (!isTab1 && identical(_subTab2, sub)) _subTab2 = null;
        if (!isCurrent()) return;
        if (reachedTerminal) {
          setState(() {
            if (isTab1) {
              _pollingTab1 = false;
            } else {
              _pollingTab2 = false;
            }
          });
          return;
        }
      } catch (_) {}
    }
    if (!isCurrent()) return;
    await _pollTask(id, isTab1: isTab1, durationSeconds: durationSeconds, epoch: epoch);
  }

  Future<void> _pollTask(String id, {required bool isTab1, required int durationSeconds, required int epoch}) async {
    bool isCurrent() => mounted && epoch == (isTab1 ? _watchEpochTab1 : _watchEpochTab2);
    if (!isCurrent()) return;
    final history = context.read<HistoryService>();
    final pollLost = context.read<LocaleProvider>().strings.creationPollLost;
    final taskLost = context.read<LocaleProvider>().strings.creationTaskLost;
    setState(() {
      if (isTab1) {
        _pollingTab1 = true;
      } else {
        _pollingTab2 = true;
      }
    });
    final deadline = DateTime.now().add(Duration(seconds: 150 + durationSeconds * 3));
    var consecutiveFailures = 0;

    while (isCurrent() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || !isCurrent()) return;
      final dio = context.read<ServerConfig>().api.dio;
      try {
        final t = await MusicApi(dio).task(id);
        if (!isCurrent()) return;
        consecutiveFailures = 0;
        setState(() {
          if (isTab1) {
            _taskTab1 = t;
          } else {
            _taskTab2 = t;
          }
        });
        if (t.status != 'running' && t.status != 'pending' && t.status != 'queued') {
          await history.updateStatus(id, t.status);
          break;
        }
      } on DioException catch (e) {
        if (!isCurrent()) return;
        if (e.response?.statusCode == 404) {
          setState(() {
            if (isTab1) {
              _errorTab1 = taskLost;
            } else {
              _errorTab2 = taskLost;
            }
          });
          break;
        }
        consecutiveFailures++;
        if (consecutiveFailures >= 5) {
          final msg = pollLost(consecutiveFailures);
          setState(() {
            if (isTab1) {
              _errorTab1 = msg;
            } else {
              _errorTab2 = msg;
            }
          });
          break;
        }
      } catch (_) {
        if (!isCurrent()) return;
        consecutiveFailures++;
        if (consecutiveFailures >= 5) {
          final msg = pollLost(consecutiveFailures);
          setState(() {
            if (isTab1) {
              _errorTab1 = msg;
            } else {
              _errorTab2 = msg;
            }
          });
          break;
        }
      }
    }

    if (isCurrent()) {
      setState(() {
        if (isTab1) {
          _pollingTab1 = false;
        } else {
          _pollingTab2 = false;
        }
      });
    }
  }

  Future<void> _cancelTask(String id) async {
    if (_cancellingIds.contains(id)) return;
    setState(() => _cancellingIds.add(id));
    final dio = context.read<ServerConfig>().api.dio;
    final history = context.read<HistoryService>();
    try {
      final t = await MusicApi(dio).cancelTask(id);
      await history.updateStatus(id, t.status);
      if (mounted) {
        setState(() {
          if (_taskTab1?.id == id) _taskTab1 = t;
          if (_taskTab2?.id == id) _taskTab2 = t;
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
    if (!_didInitScope) {
      _didInitScope = true;
      _trackedToken = token;
      _trackedServerUrl = serverUrl;
      return;
    }
    if (token != _trackedToken || serverUrl != _trackedServerUrl) {
      _trackedToken = token;
      _trackedServerUrl = serverUrl;
      _cancelTabWatcher(true);
      _cancelTabWatcher(false);
      Future.microtask(() {
        if (mounted) {
          setState(() {
            _taskTab1 = null;
            _taskTab2 = null;
            _errorTab1 = null;
            _errorTab2 = null;
            _pollingTab1 = false;
            _pollingTab2 = false;
          });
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
    final strings = context.watch<LocaleProvider>().strings;
    if (features != null && !features.creationEnabled && !isAdmin) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _buildHeaderBanner(context),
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
        child: Column(
          children: [
            _buildHeaderBanner(context),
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
    return RepaintBoundary(
      child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      decoration: BoxDecoration(
        gradient: AppTheme.brandGradientOf(context),
        border: Border(
          bottom: BorderSide(color: AppTheme.imperialGold.withValues(alpha: 0.2), width: 1),
        ),
      ),
      child: HeritageMotif(
        color: Colors.white,
        opacity: 0.09,
        radius: 0,
        child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppTheme.gradientAccentGold.withAlpha(40),
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.gradientAccentGold, width: 1.2),
            ),
            child: const HueIcon(
              HueIcons.autoAwesome,
              color: AppTheme.gradientAccentGold,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.navCreation,
                  style: const TextStyle(
                    fontSize: AppFontSize.heading,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.3,
                    color: Colors.white,
                    fontFamily: AppTheme.displayFontFamily,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  strings.creationBannerSubtitle,
                  style: TextStyle(
                    fontSize: AppFontSize.sm,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ],
            ),
          ),
        ],
        ),
      ),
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
    if (_tunes.isEmpty) {
      return _buildEmptyTunesState();
    }
    final item = _selectedTune;
    final server = context.read<ServerConfig>();

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        _buildTuneSelector(),
        const SizedBox(height: 14),
        if (item != null) ...[
          _buildMusicologyCard(item),
          const SizedBox(height: 14),
          _buildMasterLyricsCard(item),
          const SizedBox(height: 14),
          _buildMasterPlaybackControls(item, server),
          const SizedBox(height: 14),
          _buildAiRecreationControls(),
          if (_taskTab1 != null) ...[
            const SizedBox(height: 14),
            TaskResultCard(
              task: _taskTab1!,
              polling: _pollingTab1,
              cancelling: _cancellingIds.contains(_taskTab1!.id),
              onCancel: _cancelTask,
            ),
          ],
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
                const SizedBox(height: AppSpacing.md),
                CommonButton(
                  label: strings.creationRunNewLyricsBtn,
                  loading: _busyTab2,
                  onPressed: _runSingNewLyrics,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _buildWizardFooter(),
        if (_errorTab2 != null) ...[
          const SizedBox(height: AppSpacing.sm),
          ErrorPanel(message: _errorTab2!),
        ],
        if (_taskTab2 != null) ...[
          const SizedBox(height: AppSpacing.md),
          TaskResultCard(
            task: _taskTab2!,
            polling: _pollingTab2,
            cancelling: _cancellingIds.contains(_taskTab2!.id),
            onCancel: _cancelTask,
          ),
        ],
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
            icon: HueIcons.arrowForwardIos,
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
              Text(
                strings.creationPickTuneLabel,
                style: TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.bold, color: _onSurface),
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
                _taskTab1 = null;
                _taskTab2 = null;
              });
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
        color: _surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                                  ? AppTheme.primaryPurple.withAlpha(120)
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
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: _surfaceVariant,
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
    final allowServerAudio = !kIsWeb &&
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

  Widget _buildAiRecreationControls() {
    final strings = context.watch<LocaleProvider>().strings;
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
                child: _dropdownField(strings.creationDurationLabel, '$_durationTab1', ['30', '60', '90', '120'], (v) {
                  setState(() => _durationTab1 = int.parse(v));
                }),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _dropdownField(strings.creationLoraStrength, _strengthTab1.toStringAsFixed(1), ['0.4', '0.6', '0.8', '1.0'], (v) {
                  setState(() => _strengthTab1 = double.parse(v));
                }),
              ),
            ],
          ),
          if (_loras.isNotEmpty) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey('tab1-lora-$_selectedLora'),
              initialValue: _selectedLora.isEmpty ? '' : _selectedLora,
              isDense: true,
              decoration: InputDecoration(
                labelText: strings.creationLoraModelLabel,
                labelStyle: const TextStyle(fontSize: AppFontSize.sm),
                contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
              ),
              items: [
                DropdownMenuItem(value: '', child: Text(strings.creationLoraBaseDefault)),
                for (final l in _loras)
                  DropdownMenuItem(value: l.name, child: Text(l.name)),
              ],
              onChanged: (v) => setState(() => _selectedLora = v ?? ''),
            ),
          ],
          const SizedBox(height: 12),
          CommonButton(
            label: strings.creationRunOriginalBtn,
            loading: _busyTab1,
            onPressed: _runSingOriginal,
          ),
          if (_errorTab1 != null) ...[
            const SizedBox(height: 8),
            ErrorPanel(message: _errorTab1!),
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
            color: AppTheme.primaryPurple.withAlpha(60),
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
                child: _dropdownField(strings.creationDurationLabel, '$_durationTab2', ['30', '60', '90', '120'], (v) {
                  setState(() => _durationTab2 = int.parse(v));
                }),
              ),
            ],
          ),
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
                    decoration: InputDecoration(
                      labelText: strings.creationLoraModelLabel,
                      labelStyle: const TextStyle(fontSize: AppFontSize.sm),
                      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
                    ),
                    items: [
                      DropdownMenuItem(value: '', child: Text(strings.creationDefault)),
                      for (final l in _loras)
                        DropdownMenuItem(value: l.name, child: Text(l.name)),
                    ],
                    onChanged: (v) => setState(() => _selectedLora = v ?? ''),
                  ),
                ),
              ],
            ],
          ),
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
            child: Text(display != null ? display(item) : item, style: const TextStyle(fontSize: AppFontSize.sm)),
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
