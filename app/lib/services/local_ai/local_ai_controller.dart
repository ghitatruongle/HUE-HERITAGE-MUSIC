import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../music_backend/music_generation_backend.dart';
import 'hardware_probe_service.dart';
import 'local_ai_native_channel.dart';
import 'local_model_manager.dart';
import 'local_model_manifest.dart';

class LocalAiController extends ChangeNotifier {
  static const String _prefModeKey = 'hue_ai_execution_mode';
  static const String _prefBundleKey = 'hue_local_bundle_id';
  static const String _prefFastModeKey = 'hue_local_fast_mode';

  final LocalModelManager _manager;
  final Future<HardwareProbeResult> Function() _probeFn;
  final Future<bool> Function() _engineCheckFn;
  final Future<double?> Function()? _freeDiskGbFn;
  final Future<bool> Function() _releaseCacheFn;
  final bool _hasCustomProbeFn;
  final bool _hasExplicitInitialManifest;

  MusicBackendKind _mode = MusicBackendKind.remoteServer;
  String _selectedBundleId = 'candidate_1_quality_first';
  bool _fastMode = false;
  bool _fastModeExplicit = false;
  bool _bundleExplicit = false;
  bool _disposed = false;
  HardwareProbeResult? _probeResult;
  bool _probing = false;
  bool _nativeEngineAvailable = false;
  LocalModelManifest _manifest;
  Map<String, LocalBundleStatus> _bundleStatuses = const {};
  LocalDownloadProgress? _activeDownload;
  bool _downloading = false;
  bool _refreshingManifest = false;
  String? _lastError;
  int _totalDiskUsedBytes = 0;
  CancelToken? _cancelToken;
  Future<void>? _activeDownloadFuture;

  LocalAiController({
    LocalModelManager? manager,
    Future<HardwareProbeResult> Function()? probeFn,
    Future<bool> Function()? engineCheckFn,
    LocalModelManifest? initialManifest,
    Future<double?> Function()? freeDiskGbFn,
    Future<bool> Function()? releaseCacheFn,
  })  : _manager = manager ?? LocalModelManager(),
        _probeFn = probeFn ?? HardwareProbeService.probe,
        _hasCustomProbeFn = probeFn != null,
        _engineCheckFn = engineCheckFn ?? LocalAiNativeChannel.instance.isEngineAvailable,
        _freeDiskGbFn = freeDiskGbFn,
        _releaseCacheFn = releaseCacheFn ?? LocalAiNativeChannel.instance.releaseCache,
        _hasExplicitInitialManifest = initialManifest != null,
        _manifest = initialManifest ?? LocalModelManifest.embeddedFallback();

  static LocalAiController? maybeOf(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<LocalAiController>(context, listen: listen);
    } on ProviderNotFoundException {
      return null;
    }
  }

  MusicBackendKind get mode => _mode;
  String get selectedBundleId => _selectedBundleId;
  bool get fastMode => _fastMode;
  HardwareProbeResult? get probeResult => _probeResult;
  bool get probing => _probing;
  bool get nativeEngineAvailable => _probeResult?.nativeEngineAvailable ?? _nativeEngineAvailable;
  LocalModelManifest get manifest => _manifest;
  Map<String, LocalBundleStatus> get bundleStatuses => _bundleStatuses;
  LocalDownloadProgress? get activeDownload => _activeDownload;
  bool get downloading => _downloading;
  bool get refreshingManifest => _refreshingManifest;
  String? get lastError => _lastError;
  int get totalDiskUsedBytes => _totalDiskUsedBytes;
  List<String> get availableModelIds => _manifest.availableModelIds;

  LocalBundleSpec? get selectedBundle => _manifest.bundleById(_selectedBundleId);
  LocalBundleStatus? get selectedBundleStatus => _bundleStatuses[_selectedBundleId];

  bool get isSelectedBundleInstalled =>
      selectedBundleStatus?.state == LocalBundleInstallState.installed;

  bool get canUseLocalAi =>
      !kIsWeb &&
      nativeEngineAvailable &&
      (_probeResult == null || _probeResult!.tier != LocalAiTier.unsupported);

  bool get isLocalModeReady => canUseLocalAi && isSelectedBundleInstalled;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancelDownload();
    super.dispose();
  }

  Future<void> load() async {
    if (!kIsWeb && !_hasExplicitInitialManifest) {
      final cached = await _manager.loadCachedManifest();
      if (cached != null) {
        _manifest = cached;
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedMode = prefs.getString(_prefModeKey) ?? '';
      if (savedMode == 'local') {
        _mode = MusicBackendKind.localOnDevice;
      } else {
        _mode = MusicBackendKind.remoteServer;
      }
      final savedBundle = prefs.getString(_prefBundleKey) ?? '';
      if (savedBundle.isNotEmpty && _manifest.bundleById(savedBundle) != null) {
        _selectedBundleId = savedBundle;
        _bundleExplicit = true;
      }
      if (prefs.containsKey(_prefFastModeKey)) {
        _fastMode = prefs.getBool(_prefFastModeKey) ?? false;
        _fastModeExplicit = true;
      }
    } catch (_) {}

    _nativeEngineAvailable = kIsWeb ? false : await _engineCheckFn();
    if (!_nativeEngineAvailable || kIsWeb) {
      _mode = MusicBackendKind.remoteServer;
    }
    if (!kIsWeb) {
      await inspectDiskState();
    }

    if (!kIsWeb && HardwareProbeService.shouldAutoProbe && HardwareProbeService.isLocalAiSupported) {
      unawaited(probeHardware());
    }
    _safeNotify();
  }

  Future<void> inspectDiskState() async {
    if (kIsWeb) return;
    try {
      _bundleStatuses = await _manager.inspectAll(_manifest);
      _totalDiskUsedBytes = await _manager.computeDiskUsageBytes(_manifest);
      _safeNotify();
    } catch (_) {}
  }

  Future<void> probeHardware() async {
    if (_probing) return;
    _probing = true;
    _safeNotify();
    try {
      final res = await _probeFn();
      _probeResult = res;
      _nativeEngineAvailable = res.nativeEngineAvailable;
      if (!_fastModeExplicit) {
        final osLow = res.osName.toLowerCase();
        _fastMode = res.tier == LocalAiTier.cpuSlow ||
            res.tier == LocalAiTier.minimum ||
            osLow == 'ios' ||
            osLow == 'android';
      }
      if (res.tier == LocalAiTier.unsupported || !res.nativeEngineAvailable) {
        if (_mode == MusicBackendKind.localOnDevice) {
          _mode = MusicBackendKind.remoteServer;
        }
      } else if (!_downloading && !_bundleExplicit && !isSelectedBundleInstalled && res.recommendedBundleId.isNotEmpty) {
        final recommendedInstalled =
            _bundleStatuses[res.recommendedBundleId]?.state == LocalBundleInstallState.installed;
        final anyInstalled = _bundleStatuses.values
            .where((s) => s.state == LocalBundleInstallState.installed)
            .firstOrNull;
        if (recommendedInstalled || anyInstalled == null) {
          _selectedBundleId = res.recommendedBundleId;
        } else {
          _selectedBundleId = anyInstalled.bundleId;
        }
      }
    } catch (_) {
    } finally {
      _probing = false;
      _safeNotify();
    }
  }

  Future<void> refreshManifest() async {
    if (_refreshingManifest) return;
    _refreshingManifest = true;
    _lastError = null;
    _safeNotify();
    try {
      _manifest = await _manager.refreshManifest(throwOnError: true);
      await inspectDiskState();
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _refreshingManifest = false;
      _safeNotify();
    }
  }

  Future<void> refreshFamilyManifest(String manifestUrl) async {
    if (_refreshingManifest) return;
    _refreshingManifest = true;
    _lastError = null;
    _safeNotify();
    try {
      final sub = await _manager.refreshManifest(manifestUrl: manifestUrl, throwOnError: true);
      _manifest = _manifest.mergeWith(sub);
      await _manager.saveCachedManifest(_manifest);
      await inspectDiskState();
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _refreshingManifest = false;
      _safeNotify();
    }
  }

  Future<double?> measureFreeDiskGb() async {
    try {
      if (_freeDiskGbFn != null) {
        final v = await _freeDiskGbFn();
        if (v != null && v > 0) return v;
      } else if (_hasCustomProbeFn) {
        final res = await _probeFn();
        if (res.freeDiskGb > 0) return res.freeDiskGb;
      } else {
        final v = await HardwareProbeService.probeFreeDiskGb();
        if (v != null && v > 0) return v;
      }
    } catch (_) {}
    final cached = _probeResult?.freeDiskGb;
    return (cached != null && cached > 0) ? cached : null;
  }

  Future<void> setMode(MusicBackendKind nextMode) async {
    if (nextMode == MusicBackendKind.localOnDevice && !canUseLocalAi) return;
    if (_mode == nextMode) return;
    final wasLocal = _mode == MusicBackendKind.localOnDevice;
    _mode = nextMode;
    _safeNotify();
    if (wasLocal && nextMode == MusicBackendKind.remoteServer && !kIsWeb) {
      unawaited(_releaseCacheFn());
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefModeKey,
        nextMode == MusicBackendKind.localOnDevice ? 'local' : 'remote',
      );
    } catch (_) {}
  }

  Future<void> setFastMode(bool enabled) async {
    if (_fastMode == enabled && _fastModeExplicit) return;
    _fastMode = enabled;
    _fastModeExplicit = true;
    _safeNotify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefFastModeKey, enabled);
    } catch (_) {}
  }

  Future<void> selectBundle(String bundleId) async {
    if (_manifest.bundleById(bundleId) == null) return;
    final changed = bundleId != _selectedBundleId;
    _selectedBundleId = bundleId;
    _bundleExplicit = true;
    _lastError = null;
    _safeNotify();
    if (changed && !kIsWeb) {
      unawaited(_releaseCacheFn());
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefBundleKey, bundleId);
    } catch (_) {}
  }

  Future<void> downloadBundle(String bundleId) async {
    if (_downloading) return;
    if (!canUseLocalAi) {
      _lastError = 'local_engine_unavailable';
      _safeNotify();
      return;
    }
    final bundle = _manifest.bundleById(bundleId);
    if (bundle == null) {
      _lastError = 'Unknown bundle: $bundleId';
      _safeNotify();
      return;
    }
    final liveFreeGb = await measureFreeDiskGb();
    if (liveFreeGb != null && liveFreeGb > 0) {
      final remaining = await _manager.remainingDownloadBytes(_manifest, bundleId);
      final requiredBytes = remaining + 512 * 1024 * 1024;
      final freeBytes = (liveFreeGb * 1024 * 1024 * 1024).round();
      if (remaining > 0 && freeBytes < requiredBytes) {
        _lastError = 'insufficient_disk_space';
        _safeNotify();
        return;
      }
    }
    final fileCount = _manifest.artifactsForBundle(bundle).length;
    _downloading = true;
    _lastError = null;
    _activeDownload = LocalDownloadProgress(
      bundleId: bundleId,
      currentFileName: '',
      fileIndex: 0,
      fileCount: fileCount > 0 ? fileCount : 1,
      bytesReceived: 0,
      bytesTotal: 1,
    );
    _cancelToken = CancelToken();
    _safeNotify();

    final work = _runDownloadWork(bundleId);
    _activeDownloadFuture = work;
    await work;
  }

  Future<void> _runDownloadWork(String bundleId) async {
    var idleAcquired = false;
    try {
      await LocalAiNativeChannel.instance.setIdleTimerDisabled(true);
      idleAcquired = true;
      await _manager.downloadBundle(
        _manifest,
        bundleId,
        cancelToken: _cancelToken,
        onProgress: (p) {
          _activeDownload = p;
          _safeNotify();
        },
      );
      await selectBundle(bundleId);
      await inspectDiskState();
    } on DioException catch (e) {
      if (e.type != DioExceptionType.cancel) {
        _lastError = e.message ?? e.toString();
      }
      await inspectDiskState();
    } catch (e) {
      _lastError = e.toString();
      await inspectDiskState();
    } finally {
      if (idleAcquired) {
        await LocalAiNativeChannel.instance.setIdleTimerDisabled(false);
      }
      _downloading = false;
      _activeDownload = null;
      _cancelToken = null;
      _activeDownloadFuture = null;
      _safeNotify();
    }
  }

  void cancelDownload() {
    _cancelToken?.cancel('cancelled');
  }

  Future<void> deleteBundle(String bundleId) async {
    if (_downloading && _activeDownload?.bundleId == bundleId) {
      cancelDownload();
      await _activeDownloadFuture?.catchError((_) {});
    }
    if (bundleId == _selectedBundleId && !kIsWeb) {
      unawaited(_releaseCacheFn());
    }
    try {
      await _manager.deleteBundle(_manifest, bundleId);
      await inspectDiskState();
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
    }
  }

  Future<LocalBundlePaths?> resolveActiveBundlePaths() async {
    return _manager.resolveInstalledPaths(_manifest, _selectedBundleId);
  }
}
