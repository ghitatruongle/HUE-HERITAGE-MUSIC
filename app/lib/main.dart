import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'screens/auth/login_screen.dart';
import 'screens/home/home_screen.dart';
import 'services/audio_focus_coordinator.dart';
import 'services/auth_service.dart';
import 'services/crash_log.dart';
import 'services/feature_flags_provider.dart';
import 'services/history_service.dart';
import 'services/linux_audio_init.dart';
import 'services/local_ai/local_ai_controller.dart';
import 'services/local_ai/local_ai_native_channel.dart';
import 'services/local_ai/local_creations_store.dart';
import 'services/locale_provider.dart';
import 'services/music_backend/local_on_device_music_backend.dart';
import 'services/music_backend/music_generation_backend.dart';
import 'services/server_config.dart';
import 'services/session_media.dart';
import 'services/theme_provider.dart';
import 'services/video_resume.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initLinuxAudioIfNeeded();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    unawaited(CrashLog.write('${details.exceptionAsString()}\n${details.stack ?? ''}'));
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    unawaited(CrashLog.write('$error\n$stack'));
    return true;
  };
  final config = ServerConfig();
  final theme = ThemeProvider();
  final history = HistoryService();
  final locale = LocaleProvider();
  final auth = AuthService();
  final featureFlags = FeatureFlagsProvider();
  final localAi = LocalAiController();
  final localCreations = LocalCreationsStore();
  await Future.wait([
    config.load(),
    theme.load(),
    history.load(),
    locale.load(),
    auth.load(),
    localAi.load(),
    localCreations.load(),
    VideoResume.load(),
  ]);
  final localBackend = LocalOnDeviceMusicBackend(
    localAi,
    creationsStore: localCreations,
  );
  try {
    final info = await PackageInfo.fromPlatform();
    if (info.version.isNotEmpty) {
      AppConstants.appVersion = info.version;
    }
  } catch (_) {}
  runApp(HueHeritageApp(
    config: config,
    theme: theme,
    history: history,
    locale: locale,
    auth: auth,
    featureFlags: featureFlags,
    localAi: localAi,
    localCreations: localCreations,
    localBackend: localBackend,
  ));
  if (config.hasServer) {
    unawaited(featureFlags.refresh(config.api.dio, serverUrl: config.baseUrl));
  }
  if (auth.isLoggedIn && config.hasServer) {
    unawaited(CrashLog.flushToServer(config.api.dio, AppConstants.appVersion, defaultTargetPlatform.name));
    unawaited(auth.validateSession(config.baseUrl));
  }
}

class HueHeritageApp extends StatelessWidget {
  final ServerConfig config;
  final ThemeProvider theme;
  final HistoryService history;
  final LocaleProvider locale;
  final AuthService auth;
  final FeatureFlagsProvider? featureFlags;
  final LocalAiController? localAi;
  final LocalCreationsStore? localCreations;
  final LocalOnDeviceMusicBackend? localBackend;

  const HueHeritageApp({
    super.key,
    required this.config,
    required this.theme,
    required this.history,
    required this.locale,
    required this.auth,
    this.featureFlags,
    this.localAi,
    this.localCreations,
    this.localBackend,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<ServerConfig>.value(value: config),
        ChangeNotifierProvider<ThemeProvider>.value(value: theme),
        ChangeNotifierProvider<HistoryService>.value(value: history),
        ChangeNotifierProvider<LocaleProvider>.value(value: locale),
        ChangeNotifierProvider<AuthService>.value(value: auth),
        if (featureFlags != null)
          ChangeNotifierProvider<FeatureFlagsProvider>.value(value: featureFlags!)
        else
          ChangeNotifierProvider<FeatureFlagsProvider>(create: (_) => FeatureFlagsProvider()),
        if (localAi != null)
          ChangeNotifierProvider<LocalAiController>.value(value: localAi!)
        else
          ChangeNotifierProvider<LocalAiController>(create: (_) => LocalAiController()),
        if (localCreations != null)
          ChangeNotifierProvider<LocalCreationsStore>.value(value: localCreations!)
        else
          ChangeNotifierProvider<LocalCreationsStore>(create: (_) => LocalCreationsStore()),
        if (localBackend != null)
          Provider<LocalOnDeviceMusicBackend>.value(value: localBackend!)
        else
          Provider<LocalOnDeviceMusicBackend>(
            create: (ctx) => LocalOnDeviceMusicBackend(
              ctx.read<LocalAiController>(),
              creationsStore: ctx.read<LocalCreationsStore>(),
            ),
            dispose: (_, b) => unawaited(b.dispose()),
          ),
        ChangeNotifierProvider<SessionMedia>(create: (_) => SessionMedia()),
        ChangeNotifierProvider<AudioFocusCoordinator>.value(value: AudioFocusCoordinator.instance),
      ],
      child: _LocalAiLifecycleObserver(
        child: Consumer3<ThemeProvider, LocaleProvider, AuthService>(
          builder: (context, themeProvider, localeProvider, authService, _) {
            return MaterialApp(
              title: localeProvider.strings.appTitle,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeProvider.mode,
              locale: localeProvider.currentLocale,
              supportedLocales: const [Locale('vi'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: authService.needsEntryChoice
                  ? const OfflineBanner(child: LoginScreen(entryGate: true))
                  : const OfflineBanner(child: HomeScreen()),
            );
          },
        ),
      ),
    );
  }
}

class _LocalAiLifecycleObserver extends StatefulWidget {
  final Widget child;

  const _LocalAiLifecycleObserver({required this.child});

  @override
  State<_LocalAiLifecycleObserver> createState() => _LocalAiLifecycleObserverState();
}

class _LocalAiLifecycleObserverState extends State<_LocalAiLifecycleObserver>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (kIsWeb) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      LocalOnDeviceMusicBackend? backend;
      try {
        backend = Provider.of<LocalOnDeviceMusicBackend>(context, listen: false);
      } on ProviderNotFoundException {
        backend = null;
      }
      if (backend?.hasActiveTask != true) {
        unawaited(LocalAiNativeChannel.instance.releaseCache());
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class OfflineBanner extends StatefulWidget {
  final Widget child;

  const OfflineBanner({super.key, required this.child});

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  bool _offline = false;

  bool _isOfflineList(List<ConnectivityResult> result) =>
      result.isEmpty || result.every((r) => r == ConnectivityResult.none);

  @override
  void initState() {
    super.initState();
    _check();
    try {
      _connSub = _connectivity.onConnectivityChanged.listen((result) {
        if (!mounted) return;
        final next = _isOfflineList(result);
        if (next != _offline) {
          setState(() => _offline = next);
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    unawaited(_connSub?.cancel());
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final result = await _connectivity.checkConnectivity();
      if (!mounted) return;
      setState(() {
        _offline = _isOfflineList(result);
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final locale = context.watch<LocaleProvider>();
    final localAi = LocalAiController.maybeOf(context);
    final suppressOffline =
        localAi != null && localAi.mode == MusicBackendKind.localOnDevice && localAi.isLocalModeReady;
    return Column(
      children: [
        if (_offline && !suppressOffline)
          Semantics(
            liveRegion: true,
            child: Material(
              color: Theme.of(context).colorScheme.errorContainer,
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  width: double.infinity,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm, horizontal: AppSpacing.md),
                    child: Text(
                      locale.strings.offlineMessage,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
          ),
        Expanded(child: widget.child),
      ],
    );
  }
}
