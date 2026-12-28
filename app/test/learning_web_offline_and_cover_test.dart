import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/api/endpoints/music_api.dart';
import 'package:hue_heritage_music/core/localization/app_strings.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/models/heritage_item.dart';
import 'package:hue_heritage_music/models/lesson.dart';
import 'package:hue_heritage_music/screens/admin/admin_screen.dart';
import 'package:hue_heritage_music/screens/creation/creation_screen.dart';
import 'package:hue_heritage_music/screens/learning/lesson_practice_view.dart';
import 'package:hue_heritage_music/services/audio_wav_utils.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/feature_flags_provider.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/learning/local_lesson_engine.dart';
import 'package:hue_heritage_music/services/learning/local_scale_engine.dart';
import 'package:hue_heritage_music/services/learning/offline_lesson_store.dart';
import 'package:hue_heritage_music/services/local_ai/hardware_probe_models.dart';
import 'package:hue_heritage_music/services/local_ai/local_ai_controller.dart';
import 'package:hue_heritage_music/services/local_ai/local_model_manager.dart';
import 'package:hue_heritage_music/services/local_ai/local_model_manifest.dart';
import 'package:hue_heritage_music/services/local_pitch.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/music_backend/local_on_device_music_backend.dart';
import 'package:hue_heritage_music/services/music_backend/music_generation_backend.dart';
import 'package:hue_heritage_music/services/music_backend/remote_server_music_backend.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/session_media.dart';
import 'package:hue_heritage_music/services/theme_provider.dart';
import 'package:hue_heritage_music/widgets/hue_icons.dart';
import 'package:hue_heritage_music/widgets/responsive_layout.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _pcm16Sine(double freqHz, double sec, {int sr = 16000}) {
  final n = (sr * sec).round();
  final out = Uint8List(n * 2);
  final bd = ByteData.sublistView(out);
  for (var i = 0; i < n; i++) {
    final s = (12000.0 * math.sin(2.0 * math.pi * freqHz * i / sr)).round();
    bd.setInt16(i * 2, s, Endian.little);
  }
  return out;
}

class _CoverStubAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final bool failOffline;

  final bool emptyCatalog;

  _CoverStubAdapter({this.failOffline = false, this.emptyCatalog = false});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (failOffline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    final p = options.uri.path;
    if (p.contains('/api/lessons/scales') || (p == '/api/lessons' && emptyCatalog)) {
      return ResponseBody.fromString('[]', 200, headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
    }
    if (p.contains('/api/admin/learning/stats')) {
      return ResponseBody.fromString(
        '{"total_sessions":3,"active_users":1,"sessions_last_7d":3}',
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (p.contains('/api/lessons/my-progress')) {
      return ResponseBody.fromString('{"items":[]}', 200, headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
    }
    if (p.contains('/api/lessons/srv_lesson_1/sections/0/audio.wav') ||
        p.contains('/api/lessons/srv_lesson_1/sections/0/local-audio.wav') ||
        p.contains('/api/lessons/srv_lesson_1/sections/0/admin-audio.wav')) {
      final wav = AudioWavUtils.ensureWavBytes(_pcm16Sine(261.63, 0.4, sr: 16000), sampleRate: 16000);
      return ResponseBody.fromBytes(wav, 200, headers: {Headers.contentTypeHeader: ['audio/wav']});
    }
    if (options.method == 'PUT' && p.contains('/api/lessons/srv_lesson_1/sections')) {
      return ResponseBody.fromString(
        jsonEncode({
          'id': 'srv_lesson_1',
          'title': 'Bài Huế Server',
          'lyrics': 'Nước non ngàn dặm mới',
          'mode_system': 'Nam',
          'bpm': 64,
          'alignment_mode': 'manual',
          'manual_aligned': true,
          'audio_duration': 12.0,
          'sections': [
            {
              'index': 0,
              'start': 0.5,
              'end': 3.5,
              'duration': 3.0,
              'lyrics': 'Nước non ngàn dặm mới',
              'has_sample': false,
              'sample_url': '',
              'audio_url': '',
            }
          ],
          'contour': {'times': [0.0, 1.0], 'f0': [220.0, 220.0]},
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (options.method == 'POST' && p.contains('/api/lessons/srv_lesson_1/rebuild')) {
      return ResponseBody.fromString(
        jsonEncode({
          'id': 'srv_lesson_1',
          'title': 'Bài Huế Server',
          'lyrics': 'Nước non ngàn dặm',
          'mode_system': 'Nam',
          'bpm': 64,
          'alignment_mode': 'demucs',
          'manual_aligned': false,
          'audio_duration': 12.0,
          'sections': [
            {
              'index': 0,
              'start': 1.2,
              'end': 4.2,
              'duration': 3.0,
              'lyrics': 'Nước non ngàn dặm',
              'has_sample': false,
              'sample_url': '',
              'audio_url': '',
            }
          ],
          'contour': {'times': [0.0, 1.0], 'f0': [220.0, 220.0]},
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (p.contains('/api/lessons/srv_lesson_1')) {
      return ResponseBody.fromString(
        jsonEncode({
          'id': 'srv_lesson_1',
          'title': 'Bài Huế Server',
          'lyrics': 'Nước non ngàn dặm',
          'mode_system': 'Nam',
          'bpm': 64,
          'alignment_mode': 'demucs',
          'manual_aligned': false,
          'audio_duration': 12.0,
          'sections': [
            {
              'index': 0,
              'start': 0,
              'end': 3,
              'duration': 3,
              'lyrics': 'Nước non ngàn dặm',
              'has_sample': false,
              'sample_url': '',
              'audio_url': '/api/lessons/srv_lesson_1/sections/0/audio.wav',
            }
          ],
          'contour': {'times': [0.0, 1.0], 'f0': [220.0, 220.0]},
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (p.contains('/api/lessons')) {
      return ResponseBody.fromString(
        jsonEncode([
          {
            'id': 'srv_lesson_1',
            'title': 'Bài Huế Server',
            'type': 'Ca Huế',
            'artist': 'Nghệ nhân',
            'mode_system': 'Nam',
            'bpm': 64,
            'has_ornaments': false,
            'sections': 1,
          }
        ]),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (p.contains('/api/music/play-url')) {
      final pathArg = options.queryParameters['path']?.toString() ?? '';
      return ResponseBody.fromString(
        jsonEncode({'url': pathArg}),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (p.contains('/api/music/models')) {
      return ResponseBody.fromString(
        '{"adapters":[{"name":"ghm_v1_preview","ready":true}]}',
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (p.contains('/api/music/heritage-tunes')) {
      return ResponseBody.fromString(
        jsonEncode([
          {
            'id': 'h_cover_1',
            'title': 'Cổ Bản',
            'type': 'Ca Huế',
            'mode_system': 'Điệu Bắc',
            'instruments': 'Đàn Tranh, Đàn Nguyệt',
            'lyrics': 'Ai phong lưu người điệu',
            'sha256': 'abc123',
            'size': 2048,
            'has_audio': true,
          }
        ]),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (p.contains('/api/music/cover-upload') || p.contains('/api/music/cover')) {
      return ResponseBody.fromString(
        jsonEncode({'id': 'task_cov_1', 'kind': 'cover', 'status': 'done', 'audio_url': '/api/music/generated/task_cov_1.mp3'}),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    return ResponseBody.fromString('{}', 200, headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
  }

  @override
  void close({bool force = false}) {}
}

class _MockChannelClient {
  Map<String, dynamic>? capturedConfig;
}

class _FakeModelManager extends LocalModelManager {
  final LocalBundlePaths paths;
  _FakeModelManager(this.paths);

  @override
  Future<LocalBundlePaths?> resolveInstalledPaths(
    LocalModelManifest manifest,
    String bundleId,
  ) async => paths;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'hue_server_url': 'http://127.0.0.1:8000'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (call) async => <String>['wifi'],
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.audio_session'),
      (call) async => call.method == 'setActive' ? true : null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.just_audio.methods'),
      (call) async {
        if (call.method == 'init' && call.arguments is Map && call.arguments['id'] != null) {
          final id = call.arguments['id'].toString();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.methods.$id'),
            (c) async => <String, dynamic>{},
          );
          for (final streamPrefix in [
            'com.ryanheise.just_audio.events.',
            'com.ryanheise.just_audio.data.',
          ]) {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
              MethodChannel('$streamPrefix$id'),
              (c) async => null,
            );
          }
          return null;
        }
        return <String, dynamic>{};
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.record/messages'),
      (call) async {
        switch (call.method) {
          case 'create':
            final id = call.arguments is Map ? call.arguments['recorderId']?.toString() : null;
            if (id != null && id.isNotEmpty) {
              for (final prefix in [
                'com.llfbandit.record/events/',
                'com.llfbandit.record/eventsRecordState/',
              ]) {
                TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
                  MethodChannel('$prefix$id'),
                  (c) async => null,
                );
              }
            }
            return 'mock-rec';
          case 'hasPermission':
            return true;
          case 'isEncoderSupported':
            return true;
          case 'isRecording':
          case 'isPaused':
            return false;
          case 'listInputDevices':
            return const <Map<String, dynamic>>[];
          case 'dispose':
          case 'stop':
          case 'cancel':
            return null;
          default:
            return null;
        }
      },
    );
  });

  test('AudioWavUtils wraps headerless Web PCM16 into valid RIFF/WAVE', () {
    final pcm = _pcm16Sine(261.63, 1.0, sr: 16000);
    expect(AudioWavUtils.isRiffWav(pcm), isFalse);

    final wav = AudioWavUtils.ensureWavBytes(pcm, sampleRate: 16000, channels: 1);
    expect(AudioWavUtils.isRiffWav(wav), isTrue);
    expect(wav.length, 44 + pcm.length);

    final analyzed = LocalPitch.analyze(wav);
    expect(analyzed, isNotNull);
    expect((analyzed!.meanF0 - 261.63).abs(), lessThan(6.0));
    expect(identical(AudioWavUtils.ensureWavBytes(wav), wav), isTrue);
  });

  test('LocalScaleEngine synthesizes pentatonic scale and grades singing offline', () async {
    final scales = LocalScaleEngine.listScales();
    expect(scales.map((s) => s.id), containsAll(['bac', 'nam']));

    final refWav = LocalScaleEngine.referenceWav('bac', transpose: 0);
    expect(AudioWavUtils.isRiffWav(refWav), isTrue);
    expect(refWav.length, greaterThan(44000));

    final result = await LocalScaleEngine.practiceScale('bac', refWav, transpose: 0);
    expect(result.onScaleShare, greaterThan(0.8));
    expect(result.score, greaterThan(70.0));
    expect(result.performance, isNotEmpty);

    final silentWav = AudioWavUtils.ensureWavBytes(Uint8List(16000 * 2));
    await expectLater(
      LocalScaleEngine.practiceScale('bac', silentWav),
      throwsA(isA<FormatException>()),
    );
  });

  test('LocalLessonEngine provides offline built-in Hue lessons, audio synthesis, and section grading', () async {
    final lessons = LocalLessonEngine.builtInLessons();
    expect(lessons.length, greaterThanOrEqualTo(2));

    final detail = LocalLessonEngine.builtInDetail(lessons.first.id)!;
    expect(detail.sections, isNotEmpty);
    expect(detail.contourF0.where((f) => f > 0), isNotEmpty);

    final section = detail.sections.first;
    final guideWav = LocalLessonEngine.synthesizeSectionWav(detail, section);
    expect(AudioWavUtils.isRiffWav(guideWav), isTrue);

    final practice = await LocalLessonEngine.gradeSection(
      lesson: detail,
      section: section,
      rawBytes: guideWav,
    );
    expect(practice.metrics.score, greaterThan(60.0));
    expect(practice.words, isNotEmpty);
    expect(practice.reference, 'local_offline');
  });

  test('OfflineLessonStore caches lesson metadata and appends progress entries', () async {
    final store = OfflineLessonStore();
    final built = LocalLessonEngine.builtInLessons();
    await store.saveLessons(built);
    final loaded = await store.loadCachedLessons();
    expect(loaded.map((l) => l.id), contains(built.first.id));

    await store.appendProgress(
      ProgressEntry(
        lessonId: built.first.id,
        section: 0,
        score: 88.5,
        pitchScore: 90,
        rhythmScore: 86,
        stabilityScore: 89,
        createdAt: '2026-12-13T10:00:00Z',
      ),
    );
    final progress = await store.loadProgress(lessonId: built.first.id);
    expect(progress, isNotEmpty);
    expect(progress.first.score, 88.5);
  });

  for (final offline in [true, false]) {
    testWidgets('LessonPracticeView offers built-in lessons with ${offline ? "no network" : "an empty catalog"}', (tester) async {
      const s = AppStrings('vi');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (call) async => <String>[offline ? 'none' : 'wifi'],
      );
      final server = ServerConfig();
      server.api.dio.httpClientAdapter = _CoverStubAdapter(failOffline: offline, emptyCatalog: !offline);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ServerConfig>.value(value: server),
            ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
            ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
            ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
            ChangeNotifierProvider<AuthService>.value(value: AuthService()),
            ChangeNotifierProvider<SessionMedia>(create: (_) => SessionMedia()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: LessonPracticeView()),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text(s.practiceOfflineModeBadge), findsOneWidget);
      expect(find.text(s.practiceOfflineScaleNotice), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<Lesson>));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Cổ Bản'), findsWidgets);
      await tester.tap(find.text('Cổ Bản').last);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Cổ Bản'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  test('RemoteServerMusicBackend.coverAudio posts multipart file to /api/music/cover-upload', () async {
    final adapter = _CoverStubAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))..httpClientAdapter = adapter;
    final backend = RemoteServerMusicBackend(MusicApi(dio));

    final task = await backend.coverAudio(
      bytes: AudioWavUtils.ensureWavBytes(_pcm16Sine(220.0, 0.5)),
      fileName: 'sample.wav',
      style: 'Ca Hue chamber arrangement',
      vocal: 'Nữ',
      duration: 30,
    );
    expect(task.kind, 'cover');
    expect(task.status, 'done');
    expect(adapter.requests.any((r) => r.uri.path.endsWith('/api/music/cover-upload')), isTrue);
  });

  test('LocalOnDeviceMusicBackend coverHeritage enforces source audio & passes Golden Cover params', () async {
    final capture = _MockChannelClient();
    final tmpDir = await Directory.systemTemp.createTemp('ghm_cov_test_');
    addTearDown(() => tmpDir.deleteSync(recursive: true));
    final dit = File('${tmpDir.path}/dit.gguf')..writeAsBytesSync([1, 2, 3]);
    final te = File('${tmpDir.path}/te.gguf')..writeAsBytesSync([1, 2, 3]);
    final vae = File('${tmpDir.path}/vae.gguf')..writeAsBytesSync([1, 2, 3]);
    final srcWav = File('${tmpDir.path}/src_ref.wav')..writeAsBytesSync(AudioWavUtils.ensureWavBytes(_pcm16Sine(261.63, 1.0)));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.ghita.hueheritagemusic/local_ai'),
      (call) async {
        if (call.method == 'startGeneration') {
          capture.capturedConfig = Map<String, dynamic>.from(call.arguments as Map);
          return true;
        }
        return true;
      },
    );

    final ctrl = LocalAiController(
      manager: _FakeModelManager(
        LocalBundlePaths(
          ditPath: dit.path,
          textEncoderPath: te.path,
          vaePath: vae.path,
        ),
      ),
      probeFn: () async => evaluateHardwareCapability(
        osName: 'macos',
        arch: 'arm64',
        cpuModel: 'Apple M4',
        gpuName: 'Apple M4',
        ramGb: 18.0,
        freeDiskGb: 50.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await ctrl.probeHardware();
    await ctrl.setMode(MusicBackendKind.localOnDevice);

    final backend = LocalOnDeviceMusicBackend(
      ctrl,
      outputDirProvider: () async => tmpDir,
      tuneResolver: (id) => HeritageItem(
        id: id,
        title: 'Nam Bình',
        type: 'Ca Huế',
        artist: 'Huế',
        sha256: 's',
        size: 0,
        createdAt: '',
        hasAudio: false,
      ),
    );

    await expectLater(
      backend.coverHeritage(heritageId: 'local_nam_binh', style: 'Dan Nguyet'),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'cover_source_missing')),
    );

    final task = await backend.coverAudio(
      filePath: srcWav.path,
      style: 'Dan Tranh acoustic',
      vocal: 'Không lời',
      duration: 30,
    );
    expect(task.kind, 'cover');
    expect(capture.capturedConfig, isNotNull);
    expect(capture.capturedConfig!['taskType'], 'cover');
    expect(capture.capturedConfig!['coverNoiseStrength'], 0.5);
    expect(capture.capturedConfig!['audioCoverStrength'], 0.75);
    expect(capture.capturedConfig!['guidanceScale'], 4.0);
    expect(capture.capturedConfig!['lyrics'], '[Instrumental]');
  });

  testWidgets('CreationScreen unified Tab 0 handles Original, Custom Cover & File Cover at 320px/1280px light/dark', (tester) async {
    const s = AppStrings('vi');
    final adapter = _CoverStubAdapter();
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = adapter;

    for (final size in const [Size(320, 640), Size(1280, 800)]) {
      for (final dark in const [false, true]) {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ServerConfig>.value(value: server),
              ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
              ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
              ChangeNotifierProvider<AuthService>.value(value: AuthService()),
              ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
            ],
            child: MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              home: CreationScreen(key: ValueKey('cov_${size.width}_$dark'), initialTabIndex: 0),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final verticalScroll = find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first;
        expect(find.text(s.coverSourceSectionTitle), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text(s.creationRunOriginalBtn),
          200,
          scrollable: verticalScroll,
        );
        expect(find.text(s.creationRunOriginalBtn), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }

    final verticalScroll = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    ).first;
    final styleField = find.widgetWithText(TextField, s.coverStyleLabel);
    await tester.scrollUntilVisible(styleField, -150, scrollable: verticalScroll);
    await tester.ensureVisible(styleField);
    await tester.enterText(styleField, 'Ca Hue Dan Nguyet');
    await tester.scrollUntilVisible(
      find.text(s.creationRunOriginalBtn),
      150,
      scrollable: verticalScroll,
    );
    await tester.ensureVisible(find.text(s.creationRunOriginalBtn));
    await tester.tap(find.text(s.creationRunOriginalBtn));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(adapter.requests.any((r) => r.uri.path.endsWith('/api/music/cover')), isTrue);

    await tester.scrollUntilVisible(
      find.text(s.coverSourceFile),
      -200,
      scrollable: verticalScroll,
    );
    await tester.ensureVisible(find.text(s.coverSourceFile));
    await tester.tap(find.text(s.coverSourceFile));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.scrollUntilVisible(
      find.text(s.coverPickAudioBtn),
      150,
      scrollable: verticalScroll,
    );
    expect(find.text(s.coverPickAudioBtn), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(s.coverRunBtn),
      150,
      scrollable: verticalScroll,
    );
    expect(find.text(s.coverRunBtn), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ResponsiveScaffold applies SafeArea top inset for Dynamic Island / Notch on mobile', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.reset);

    final server = ServerConfig();
    await server.load();

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(393, 852),
          padding: EdgeInsets.only(top: 59, bottom: 34),
        ),
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<ServerConfig>.value(value: server),
            ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
            ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
            ChangeNotifierProvider<AuthService>.value(value: AuthService()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: ResponsiveScaffold(
              selectedIndex: 0,
              onDestinationSelected: (_) {},
              destinations: const [
                NavigationDestinationItem(
                  icon: HueIcons.home,
                  selectedIcon: HueIcons.home,
                  labelKey: 'home',
                  screen: SizedBox.expand(key: ValueKey('island-safe-child')),
                ),
                NavigationDestinationItem(
                  icon: HueIcons.libraryMusic,
                  selectedIcon: HueIcons.libraryMusic,
                  labelKey: 'learning',
                  screen: SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byKey(const ValueKey('island-safe-child')));
    expect(rect.top, greaterThanOrEqualTo(59.0));
  });

  testWidgets('LessonPracticeView downloads native local-audio.wav even when heritageAudioPublic is false', (tester) async {
    const s = AppStrings('vi');
    final isolatedDir = Directory.systemTemp.createTempSync('ghm_priv_dl_');
    addTearDown(() => isolatedDir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => isolatedDir.path,
    );
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(900, 1400);
    addTearDown(tester.view.reset);

    final adapter = _CoverStubAdapter();
    final server = ServerConfig();
    server.api.dio.httpClientAdapter = adapter;
    final flags = FeatureFlagsProvider()..applyLocal(heritageAudioPublic: false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
          ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
          ChangeNotifierProvider<AuthService>.value(value: AuthService()),
          ChangeNotifierProvider<FeatureFlagsProvider>.value(value: flags),
          ChangeNotifierProvider<SessionMedia>(create: (_) => SessionMedia()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: LessonPracticeView()),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(find.byType(DropdownButtonFormField<Lesson>));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Bài Huế Server').last);
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    expect(find.text(s.practiceDownloadOfflineBtn), findsOneWidget);
    await tester.ensureVisible(find.text(s.practiceDownloadOfflineBtn));
    await tester.tap(find.text(s.practiceDownloadOfflineBtn));
    final ready = find.text(s.practiceOfflineAudioReady(1));
    for (var round = 0; round < 80 && ready.evaluate().isEmpty; round++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(ready, findsOneWidget);

    final localReq = adapter.requests.where(
      (r) => r.uri.path.endsWith('/api/lessons/srv_lesson_1/sections/0/local-audio.wav'),
    );
    expect(localReq, isNotEmpty);
    expect(localReq.first.headers['X-Hue-Client'], 'native-app');
    final saved = await tester.runAsync(() => OfflineLessonStore.scoped(server.baseUrl,null).loadSectionAudio('srv_lesson_1',0));
    expect(saved, isNotNull);
    expect(AudioWavUtils.isRiffWav(saved!),isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LessonPracticeView downloads server lesson audio for offline playback', (tester) async {
    const s = AppStrings('vi');
    final isolatedDir = Directory.systemTemp.createTempSync('ghm_off_dl_');
    addTearDown(() => isolatedDir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => isolatedDir.path,
    );
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(900, 1400);
    addTearDown(tester.view.reset);
    final adapter = _CoverStubAdapter();
    final server = ServerConfig();
    server.api.dio.httpClientAdapter = adapter;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
          ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
          ChangeNotifierProvider<AuthService>.value(value: AuthService()),
          ChangeNotifierProvider<SessionMedia>(create: (_) => SessionMedia()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: LessonPracticeView()),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(find.byType(DropdownButtonFormField<Lesson>));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Bài Huế Server').last);
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    expect(find.text(s.practiceDownloadOfflineBtn), findsOneWidget);
    await tester.ensureVisible(find.text(s.practiceDownloadOfflineBtn));
    await tester.tap(find.text(s.practiceDownloadOfflineBtn));
    final ready = find.text(s.practiceOfflineAudioReady(1));
    for (var round = 0; round < 80 && ready.evaluate().isEmpty; round++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(ready, findsOneWidget);

    expect(
      adapter.requests.any((r) => r.uri.path.endsWith('/api/lessons/srv_lesson_1/sections/0/audio.wav')),
      isTrue,
    );
    final saved = await tester.runAsync(() => OfflineLessonStore.scoped(server.baseUrl,null).loadSectionAudio('srv_lesson_1',0));
    expect(saved, isNotNull);
    expect(AudioWavUtils.isRiffWav(saved!),isTrue);
    expect(tester.takeException(), isNull);
  });

  test('Unvoiced or missing references cannot be inferred from a take', () async {
    for (final f0 in [<double>[], List.filled(24, 0.0), List.filled(24, double.nan)]) {
      final lesson = LessonDetail.fromJson({
        'id': 'missing',
        'sections': [{'index': 0, 'start': 0, 'end': 1, 'duration': 1}],
        'contour': {'times': List.generate(f0.length, (i) => i / 25), 'f0': f0},
      });
      await expectLater(LocalLessonEngine.gradeSection(
        lesson: lesson, section: lesson.sections.first,
        rawBytes: AudioWavUtils.ensureWavBytes(_pcm16Sine(220, 1.0))),
        throwsA(isA<FormatException>().having((e) => e.message, 'code', 'reference_invalid')));
    }
  });

  test('LocalLessonEngine filters cues and OfflineLessonStore invalidates changed sections', () async {
    final lines = LocalLessonEngine.cleanLyricLines(
      '[Intro]\n(Nhạc dạo mở đầu)\nMột thương (ơ tang tình) tóc xõa\n(Dạo ngắn)\nHai thương đi đứng',
    );
    expect(lines, ['Một thương (ơ tang tình) tóc xõa', 'Hai thương đi đứng']);

    final isolatedDir = Directory.systemTemp.createTempSync('ghm_off_inv_');
    addTearDown(() => isolatedDir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => isolatedDir.path,
    );
    SharedPreferences.setMockInitialValues({});
    final store = OfflineLessonStore();
    await store.saveLessonDetail(
      LessonDetail(
        id: 'l_inv',
        title: 'Test',
        lyrics: 'A',
        modeSystem: 'Nam',
        sections: [LessonSection(index: 0, start: 0.0, end: 5.0, duration: 5.0, lyrics: 'A')],
        contourTimes: const [0.0, 1.0],
        contourF0: const [220.0, 220.0],
      ),
    );
    await store.saveSectionAudio('l_inv', 0, AudioWavUtils.ensureWavBytes(_pcm16Sine(220, 0.5)));
    expect(await store.hasSectionAudio('l_inv', 0), isTrue);

    await store.saveLessonDetail(
      LessonDetail(
        id: 'l_inv',
        title: 'Test',
        lyrics: 'A',
        modeSystem: 'Nam',
        sections: [LessonSection(index: 0, start: 2.0, end: 7.0, duration: 5.0, lyrics: 'A')],
        contourTimes: const [2.0, 3.0],
        contourF0: const [220.0, 220.0],
      ),
    );
    expect(await store.hasSectionAudio('l_inv', 0), isFalse);
  });

  testWidgets('Admin LearningSamplesTab aligns with Demucs rebuild & manual editor across sizes', (tester) async {
    const s = AppStrings('vi');
    final adapter = _CoverStubAdapter();
    final server = ServerConfig();
    server.api.dio.httpClientAdapter = adapter;

    for (final size in const [Size(320, 720), Size(1280, 800)]) {
      for (final dark in const [false, true]) {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ServerConfig>.value(value: server),
              ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
              ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
            ],
            child: MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              home: Scaffold(body: LearningSamplesTab(key: ValueKey('adm_${size.width}_$dark'))),
            ),
          ),
        );
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('Bài Huế Server').last);
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(find.textContaining(s.adminLearningModeDemucs), findsOneWidget);
        expect(find.text('0.0s – 3.0s'), findsOneWidget);
        expect(find.text('Nước non ngàn dặm'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }

    await tester.tap(find.text(s.adminLearningPreviewAudio));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      adapter.requests.any((r) => r.uri.path.endsWith('/api/lessons/srv_lesson_1/sections/0/admin-audio.wav')),
      isTrue,
    );

    await tester.tap(find.text(s.adminLearningEditSection));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.enterText(find.widgetWithText(TextField, s.adminLearningStartSec), '0.50');
    await tester.enterText(find.widgetWithText(TextField, s.adminLearningEndSec), '3.50');
    await tester.enterText(find.widgetWithText(TextField, s.adminLearningLyricsLabel), 'Nước non ngàn dặm mới');
    await tester.tap(find.text(s.adminLearningSaveSection));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      adapter.requests.any((r) => r.method == 'PUT' && r.uri.path.endsWith('/api/lessons/srv_lesson_1/sections')),
      isTrue,
    );
    expect(find.textContaining(s.adminLearningModeManual), findsOneWidget);

    await tester.tap(find.text(s.adminLearningRebuildBtn));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      adapter.requests.any((r) => r.method == 'POST' && r.uri.path.endsWith('/api/lessons/srv_lesson_1/rebuild')),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  test('AudioWavUtils.sliceWavBytes clips exact range and LocalLessonEngine DTW grades slow speed', () async {
    final full = AudioWavUtils.ensureWavBytes(_pcm16Sine(261.63, 2.0, sr: 16000), sampleRate: 16000);
    final clipped = AudioWavUtils.sliceWavBytes(full, 0.5, 1.0);
    expect(AudioWavUtils.isRiffWav(clipped), isTrue);
    expect(clipped.length, lessThan(full.length));
    expect((clipped.length - 44), closeTo(8000 * 2, 64));

    final analyzed = await LocalPitch.analyzeAsync(clipped);
    expect(analyzed, isNotNull);
    expect(analyzed!.meanF0, closeTo(261.63, 8.0));

    final lessons = LocalLessonEngine.builtInLessons();
    final detail = LocalLessonEngine.builtInDetail(lessons.first.id)!;
    final section = detail.sections.first;
    final guideWav = LocalLessonEngine.synthesizeSectionWav(detail, section);
    final graded = await LocalLessonEngine.gradeSection(
      lesson: detail,
      section: section,
      rawBytes: guideWav,
      speed: 0.75,
    );
    expect(graded.metrics.pitchScore, greaterThan(60.0));
  });

  test('LocalLessonEngine octave/word alignment, AudioWavUtils data repair + passthrough, and sampleRev cache invalidation', () async {
    const dt = 0.032;
    final refTimes = <double>[];
    final refF0 = <double>[];
    final n = (4.0 / dt).round();
    for (var k = 0; k < n; k++) {
      final t = 10.0 + k * dt;
      refTimes.add(double.parse(t.toStringAsFixed(3)));
      refF0.add((t < 10.1 || t > 13.9) ? 0.0 : 261.63);
    }
    final detail = LessonDetail(
      id: 'oct_sec_test',
      title: 'Octave Section Test',
      lyrics: 'Ai phong lưu\nNgười điệu',
      modeSystem: 'Điệu Bắc',
      bpm: 64,
      sections: [
        LessonSection(
          index: 1,
          start: 10.0,
          end: 14.0,
          duration: 4.0,
          lyrics: 'Ai phong lưu\nNgười điệu',
        ),
      ],
      contourTimes: refTimes,
      contourF0: refF0,
    );
    final lowOctWav = AudioWavUtils.ensureWavBytes(
      _pcm16Sine(130.81, 3.6, sr: 16000),
      sampleRate: 16000,
    );
    final graded = await LocalLessonEngine.gradeSection(
      lesson: detail,
      section: detail.sections.first,
      rawBytes: lowOctWav,
    );
    expect(graded.metrics.octaveShift, closeTo(2.0, 0.01));
    final nonZeroUser = graded.userF0.where((f) => f > 0).toList();
    expect(nonZeroUser, isNotEmpty);
    expect(nonZeroUser.every((f) => f < 180.0), isTrue);
    expect(graded.words, isNotEmpty);
    expect(graded.words.first.start, greaterThanOrEqualTo(10.0));
    expect(graded.words.last.end, lessThanOrEqualTo(14.05));

    final brokenDataWav = Uint8List.fromList(
      AudioWavUtils.ensureWavBytes(_pcm16Sine(261.63, 0.4, sr: 16000), sampleRate: 16000),
    );
    final bd = ByteData.sublistView(brokenDataWav);
    bd.setUint32(40, 0xFFFFFFFF, Endian.little);
    final repaired = AudioWavUtils.ensureWavBytes(brokenDataWav);
    expect(AudioWavUtils.isRiffWav(repaired), isTrue);
    expect(
      ByteData.sublistView(repaired).getUint32(40, Endian.little),
      brokenDataWav.length - 44,
    );

    final mp3Bytes = Uint8List.fromList([0x49, 0x44, 0x33, 0x03, 0x00, 0x01, 0x02, 0x03]);
    expect(identical(AudioWavUtils.ensureWavBytes(mp3Bytes), mp3Bytes), isTrue);
    final oggBytes = Uint8List.fromList([0x4F, 0x67, 0x67, 0x53, 0x00, 0x02, 0x00, 0x00]);
    expect(identical(AudioWavUtils.ensureWavBytes(oggBytes), oggBytes), isTrue);

    final isolatedDir = Directory.systemTemp.createTempSync('ghm_rev_inv_');
    addTearDown(() => isolatedDir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => isolatedDir.path,
    );
    SharedPreferences.setMockInitialValues({});
    final store = OfflineLessonStore();
    await store.saveLessonDetail(
      LessonDetail(
        id: 'l_rev',
        title: 'Rev',
        lyrics: 'A',
        modeSystem: 'Nam',
        sections: [
          LessonSection(index: 0, start: 0.0, end: 5.0, duration: 5.0, lyrics: 'A', sampleRev: 1),
        ],
        contourTimes: const [0.0, 1.0],
        contourF0: const [220.0, 220.0],
      ),
    );
    await store.saveSectionAudio('l_rev', 0, AudioWavUtils.ensureWavBytes(_pcm16Sine(220, 0.5)));
    expect(await store.hasSectionAudio('l_rev', 0), isTrue);

    await store.saveLessonDetail(
      LessonDetail(
        id: 'l_rev',
        title: 'Rev',
        lyrics: 'A',
        modeSystem: 'Nam',
        sections: [
          LessonSection(index: 0, start: 0.0, end: 5.0, duration: 5.0, lyrics: 'A', sampleRev: 2),
        ],
        contourTimes: const [0.0, 1.0],
        contourF0: const [220.0, 220.0],
      ),
    );
    expect(await store.hasSectionAudio('l_rev', 0), isFalse);
  });
}
