import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/core/constants/app_constants.dart';
import 'package:hue_heritage_music/core/localization/app_strings.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/models/music_task.dart';
import 'package:hue_heritage_music/screens/creation/task_result_card.dart';
import 'package:hue_heritage_music/screens/home/home_screen.dart';
import 'package:hue_heritage_music/screens/settings/settings_screen.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/feature_flags_provider.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/local_ai/hardware_probe_models.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/music_backend/music_generation_backend.dart';
import 'package:hue_heritage_music/services/music_backend/remote_server_music_backend.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/session_media.dart';
import 'package:hue_heritage_music/services/theme_provider.dart';
import 'package:hue_heritage_music/widgets/feature_header.dart';
import 'package:hue_heritage_music/widgets/hue_icons.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _V005StubAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '{"url":"/api/music/generated/t_remote.mp3?e=9999999999&s=abc","expires":9999999999}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json']
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _V005StubJustAudio extends JustAudioPlatform {
  final Map<String, _V005StubPlayer> _players = {};

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    final p = _V005StubPlayer(request.id);
    _players[request.id] = p;
    return p;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest request) async {
    await _players.remove(request.id)?.dispose(DisposeRequest());
    return DisposePlayerResponse();
  }

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(DisposeAllPlayersRequest request) async {
    for (final p in _players.values.toList()) {
      await p.dispose(DisposeRequest());
    }
    _players.clear();
    return DisposeAllPlayersResponse();
  }
}

class _V005StubPlayer extends AudioPlayerPlatform {
  final _events = StreamController<PlaybackEventMessage>.broadcast();

  _V005StubPlayer(super.id);

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => const Stream.empty();

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    if (!_events.isClosed) {
      _events.add(
        PlaybackEventMessage(
          processingState: ProcessingStateMessage.ready,
          updateTime: DateTime.now(),
          updatePosition: Duration.zero,
          bufferedPosition: const Duration(seconds: 12),
          duration: const Duration(seconds: 12),
          icyMetadata: null,
          currentIndex: 0,
          androidAudioSessionId: null,
        ),
      );
    }
    return LoadResponse(duration: const Duration(seconds: 12));
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async => PlayResponse();

  @override
  Future<PauseResponse> pause(PauseRequest request) async => PauseResponse();

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async => SetVolumeResponse();

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async => SetSpeedResponse();

  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest request) async => SetPitchResponse();

  @override
  Future<SetSkipSilenceResponse> setSkipSilence(SetSkipSilenceRequest request) async =>
      SetSkipSilenceResponse();

  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async => SetLoopModeResponse();

  @override
  Future<SetShuffleModeResponse> setShuffleMode(SetShuffleModeRequest request) async =>
      SetShuffleModeResponse();

  @override
  Future<SeekResponse> seek(SeekRequest request) async => SeekResponse();

  @override
  Future<DisposeResponse> dispose(DisposeRequest request) async {
    if (!_events.isClosed) {
      await _events.close();
    }
    return DisposeResponse();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'hue_server_url': 'http://192.0.2.25:8000'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '/tmp/hue-v005-test',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (call) async => <String>['wifi'],
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.audio_session'),
      (call) async => call.method == 'setActive' ? true : null,
    );
  });

  test('Version is official 0.0.10-alpha and HueIcons.autoAwesome is not sparkle AI icon', () {
    expect(AppConstants.appVersion, '0.0.10-alpha');
    expect(HueIcons.autoAwesome, isNot(Icons.auto_awesome_outlined));
    expect(hueIconLabels[HueIcons.autoAwesome], 'Sáng tác');
  });

  test('evaluateHardwareCapability covers all 4 tiers on macOS and Windows and non-desktop', () {
    final macOptimal = evaluateHardwareCapability(
      osName: 'macos',
      arch: 'arm64',
      cpuModel: 'Apple M4',
      gpuName: 'Apple M4 (Metal)',
      vramGb: 24,
      ramGb: 24,
      freeDiskGb: 80,
    );
    expect(macOptimal.tier, LocalAiTier.optimal);
    expect(macOptimal.recommendedQuant, 'Q8_0');
    expect(macOptimal.estimatedDownloadGb, 3.10);

    final macMinimum = evaluateHardwareCapability(
      osName: 'macos',
      arch: 'arm64',
      cpuModel: 'Apple M1',
      gpuName: 'Apple M1 (Metal)',
      vramGb: 8,
      ramGb: 8,
      freeDiskGb: 20,
    );
    expect(macMinimum.tier, LocalAiTier.minimum);
    expect(macMinimum.recommendedQuant, 'Q4_K_M');
    expect(macMinimum.estimatedDownloadGb, 2.03);

    final macIntelSlow = evaluateHardwareCapability(
      osName: 'macos',
      arch: 'x86_64',
      cpuModel: 'Intel Core i7',
      gpuName: 'Intel Mac',
      ramGb: 16,
      freeDiskGb: 40,
    );
    expect(macIntelSlow.tier, LocalAiTier.cpuSlow);
    expect(macIntelSlow.reasons, contains('cpu_fallback'));

    final winOptimal = evaluateHardwareCapability(
      osName: 'windows',
      arch: 'AMD64',
      cpuModel: 'AMD Ryzen 7',
      gpuName: 'NVIDIA RTX 4070',
      vramGb: 8,
      ramGb: 16,
      freeDiskGb: 50,
      vulkanAvailable: true,
    );
    expect(winOptimal.tier, LocalAiTier.optimal);
    expect(winOptimal.recommendedQuant, 'Q8_0');
    expect(winOptimal.estimatedDownloadGb, 3.10);

    final winMinimum = evaluateHardwareCapability(
      osName: 'windows',
      arch: 'AMD64',
      cpuModel: 'Intel i5',
      gpuName: 'NVIDIA RTX 3050 Laptop',
      vramGb: 4,
      ramGb: 12,
      freeDiskGb: 30,
      vulkanAvailable: true,
    );
    expect(winMinimum.tier, LocalAiTier.minimum);
    expect(winMinimum.recommendedQuant, 'Q4_K_M');
    expect(winMinimum.estimatedDownloadGb, 2.03);

    final linuxOptimal = evaluateHardwareCapability(
      osName: 'linux',
      arch: 'x86_64',
      cpuModel: 'AMD Ryzen 7',
      gpuName: 'AMD Radeon RX 6700 XT',
      vramGb: 12,
      ramGb: 32,
      freeDiskGb: 64,
      vulkanAvailable: true,
    );
    expect(linuxOptimal.tier, LocalAiTier.optimal);
    expect(linuxOptimal.recommendedQuant, 'Q8_0');
    expect(linuxOptimal.estimatedDownloadGb, 3.10);

    final winCpuSlow = evaluateHardwareCapability(
      osName: 'windows',
      arch: 'AMD64',
      cpuModel: 'Intel i7',
      gpuName: 'Intel UHD Graphics',
      vramGb: 0,
      ramGb: 16,
      freeDiskGb: 30,
    );
    expect(winCpuSlow.tier, LocalAiTier.cpuSlow);

    final winUnsupported = evaluateHardwareCapability(
      osName: 'windows',
      arch: 'AMD64',
      cpuModel: 'Celeron',
      gpuName: '',
      ramGb: 4,
      freeDiskGb: 3,
    );
    expect(winUnsupported.tier, LocalAiTier.unsupported);
    expect(winUnsupported.reasons, containsAll(['low_ram', 'low_disk']));

    final androidCpuOnly = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64',
      cpuModel: 'Snapdragon',
      gpuName: 'Adreno',
      ramGb: 12,
      freeDiskGb: 64,
    );
    expect(androidCpuOnly.tier, LocalAiTier.cpuSlow);
    expect(androidCpuOnly.recommendedQuant, 'Q5_K_M');

    final samsungJ6 = evaluateHardwareCapability(
      osName: 'android',
      arch: 'armeabi-v7a',
      cpuModel: 'Samsung J6',
      gpuName: '',
      ramGb: 2.8,
      freeDiskGb: 16,
    );
    expect(samsungJ6.tier, LocalAiTier.unsupported);
    expect(samsungJ6.reasons, containsAll(['mobile_32bit_cpu', 'mobile_low_ram']));

    final webUnsupported = evaluateHardwareCapability(
      osName: 'web',
      arch: 'wasm',
      cpuModel: '',
      gpuName: '',
      ramGb: 16,
      freeDiskGb: 64,
    );
    expect(webUnsupported.tier, LocalAiTier.unsupported);
    expect(webUnsupported.reasons, contains('non_desktop'));
  });

  test('RemoteServerMusicBackend reports remote capabilities cleanly', () async {
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _V005StubAdapter();

    final configured = RemoteServerMusicBackend.fromDio(server.api.dio, serverConfigured: true);
    expect(configured.capabilities().kind, MusicBackendKind.remoteServer);
    expect(configured.capabilities().supportsCover, isTrue);
    expect(configured.capabilities().available, isTrue);

    final unconfigured = RemoteServerMusicBackend.fromDio(server.api.dio, serverConfigured: false);
    expect(unconfigured.capabilities().available, isFalse);
  });

  testWidgets('SettingsScreen shows Local AI Beta card for user on desktop without leaking server URL', (tester) async {
    const strings = AppStrings('vi');
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _V005StubAdapter();
    final auth = AuthService();
    await auth.save(token: 'tok-user', username: 'user_beta', role: 'user');

    Future<HardwareProbeResult> fakeProbe() async => evaluateHardwareCapability(
          osName: 'macos',
          arch: 'arm64',
          cpuModel: 'Apple M4',
          gpuName: 'Apple M4 (Metal)',
          vramGb: 24,
          ramGb: 24,
          freeDiskGb: 80,
        );

    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
          ChangeNotifierProvider<AuthService>.value(value: auth),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SettingsScreen(
              isDesktopOverride: true,
              probeOverride: fakeProbe,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(strings.localAiSectionTitle), findsAtLeastNWidgets(1));
    expect(find.text(strings.localAiBetaBadge), findsOneWidget);
    expect(find.text(strings.localAiBetaNotice), findsOneWidget);
    expect(find.text('24.0 GB'), findsOneWidget);
    expect(find.text('Apple M4'), findsOneWidget);
    expect(find.text('Máy chủ AI'), findsNothing);
    expect(find.text('Địa chỉ máy chủ'), findsNothing);
    expect(find.text('http://192.0.2.25:8000'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
          ChangeNotifierProvider<AuthService>.value(value: auth),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: SettingsScreen(
              isDesktopOverride: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(strings.localAiSectionTitle), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TaskResultCard exposes save audio action for remote URL and localFilePath', (tester) async {
    const strings = AppStrings('vi');
    final prevAudio = JustAudioPlatform.instance;
    JustAudioPlatform.instance = _V005StubJustAudio();
    addTearDown(() => JustAudioPlatform.instance = prevAudio);

    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _V005StubAdapter();

    Widget wrap(MusicTask task) => MultiProvider(
          providers: [
            ChangeNotifierProvider<ServerConfig>.value(value: server),
            ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: TaskResultCard(task: task, polling: false, onCancel: (_) {}),
              ),
            ),
          ),
        );

    await tester.pumpWidget(
      wrap(
        MusicTask(
          id: 't_remote',
          kind: 'sing_original',
          status: 'done',
          reason: '',
          audioUrl: '/api/music/generated/t_remote.mp3',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(strings.taskDownloadBtn), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      wrap(
        MusicTask(
          id: 't_local',
          kind: 'sing_original',
          status: 'done',
          reason: '',
          localFilePath: '/tmp/hue_local_render.wav',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(strings.taskDownloadBtn), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FeatureHeader and HomeScreen render cleanly across compact 320px and desktop 1280px in light & dark', (tester) async {
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _V005StubAdapter();
    final auth = AuthService()..continueAsGuest();
    final flags = FeatureFlagsProvider();

    for (final width in [320.0, 1280.0]) {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ServerConfig>.value(value: server),
              ChangeNotifierProvider<AuthService>.value(value: auth),
              ChangeNotifierProvider<FeatureFlagsProvider>.value(value: flags),
              ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
              ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
              ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
              ChangeNotifierProvider<SessionMedia>(create: (_) => SessionMedia()),
            ],
            child: MaterialApp(
              theme: theme,
              home: const Scaffold(
                body: Column(
                  children: [
                    FeatureHeader(
                      title: 'Sáng tác',
                      subtitle: 'Tạo bản phối mới',
                      icon: HueIcons.autoAwesome,
                    ),
                    Expanded(child: HomeScreen()),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sáng tác'), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);
      }
    }
    tester.view.resetPhysicalSize();
  });
}
