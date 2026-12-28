import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/core/localization/app_strings.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/models/music_task.dart';
import 'package:hue_heritage_music/screens/creation/creation_screen.dart';
import 'package:hue_heritage_music/screens/creation/task_result_card.dart';
import 'package:hue_heritage_music/screens/heritage/heritage_list_screen.dart';
import 'package:hue_heritage_music/screens/history/history_screen.dart';
import 'package:hue_heritage_music/screens/settings/settings_screen.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/local_ai/hardware_probe_models.dart';
import 'package:hue_heritage_music/services/local_ai/local_ai_controller.dart';
import 'package:hue_heritage_music/services/local_ai/local_ai_native_channel.dart';
import 'package:hue_heritage_music/services/local_ai/local_creations_store.dart';
import 'package:hue_heritage_music/services/local_ai/local_heritage_presets.dart';
import 'package:hue_heritage_music/services/local_ai/local_model_manager.dart';
import 'package:hue_heritage_music/services/local_ai/local_model_manifest.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/music_backend/local_on_device_music_backend.dart';
import 'package:hue_heritage_music/services/music_backend/music_generation_backend.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/theme_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyRemoteAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '{"items":[]}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json']
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FailingRemoteAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    throw DioException.connectionError(
      requestOptions: options,
      reason: 'offline',
    );
  }

  @override
  void close({bool force = false}) {}
}

class _RangeMockAdapter implements HttpClientAdapter {
  final Map<String, List<int>> files;
  final List<String> requestedRanges = <String>[];
  bool corruptQ4 = true;

  _RangeMockAdapter(this.files);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    List<int>? raw;
    String? matchedKey;
    for (final entry in files.entries) {
      if (path == entry.key || path.endsWith(entry.key)) {
        raw = entry.value;
        matchedKey = entry.key;
        break;
      }
    }
    if (raw == null) {
      return ResponseBody.fromString('not found', 404);
    }
    var data = raw;
    if (matchedKey == '/dit/q4.gguf' && corruptQ4) {
      data = List<int>.from(raw)..[0] ^= 0xff;
    }
    String? range;
    for (final entry in options.headers.entries) {
      if (entry.key.toLowerCase() == 'range') {
        range = entry.value?.toString();
        break;
      }
    }
    if (range != null && range.startsWith('bytes=')) {
      requestedRanges.add(range);
      final startStr = range.substring(6).split('-').first;
      final start = int.tryParse(startStr) ?? 0;
      if (start >= data.length) {
        return ResponseBody.fromString('', 416);
      }
      final slice = Uint8List.fromList(data.sublist(start));
      return ResponseBody(
        Stream.value(slice),
        206,
        headers: {
          'content-range': ['bytes $start-${data.length - 1}/${data.length}'],
          Headers.contentLengthHeader: ['${slice.length}'],
        },
      );
    }
    final full = Uint8List.fromList(data);
    return ResponseBody(
      Stream.value(full),
      200,
      headers: {
        Headers.contentLengthHeader: ['${full.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'hue_server_url': 'http://192.0.2.50:8000'});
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
  });

  test('evaluateHardwareCapability accurately recommends mobile tiers for iPhone 11, Simulator, and Samsung J6', () {
    final iphone11 = evaluateHardwareCapability(
      osName: 'ios',
      arch: 'arm64',
      cpuModel: 'iPhone (iPhone12,1)',
      gpuName: 'Apple A13 GPU',
      ramGb: 3.8,
      freeDiskGb: 45.0,
      metalSupported: true,
      isSimulator: false,
      availableMemoryMb: 2050,
      nativeEngineAvailable: true,
    );
    expect(iphone11.tier, LocalAiTier.optimal);
    expect(iphone11.recommendedQuant, 'Q4_K_M');
    expect(iphone11.recommendedBundleId, 'candidate_2_compact_speed');
    expect(iphone11.reasons, contains('ios_metal_ready'));

    final iphone14 = evaluateHardwareCapability(
      osName: 'ios',
      arch: 'arm64',
      cpuModel: 'iPhone (iPhone14,7)',
      gpuName: 'Apple A15 GPU',
      ramGb: 5.8,
      freeDiskGb: 45.0,
      metalSupported: true,
      isSimulator: false,
      availableMemoryMb: 3500,
      nativeEngineAvailable: true,
    );
    expect(iphone14.tier, LocalAiTier.optimal);
    expect(iphone14.recommendedQuant, 'Q5_K_M');
    expect(iphone14.recommendedBundleId, 'candidate_1_quality_first');

    final iphoneXsOld = evaluateHardwareCapability(
      osName: 'ios',
      arch: 'arm64',
      cpuModel: 'iPhone (iPhone11,2)',
      gpuName: 'Apple A12 GPU',
      ramGb: 3.8,
      freeDiskGb: 45.0,
      metalSupported: false,
      isSimulator: false,
      availableMemoryMb: 2050,
      nativeEngineAvailable: true,
    );
    expect(iphoneXsOld.tier, LocalAiTier.unsupported);
    expect(iphoneXsOld.reasons, contains('ios_metal_unsupported'));

    final iphoneSe2LowRam = evaluateHardwareCapability(
      osName: 'ios',
      arch: 'arm64',
      cpuModel: 'iPhone SE 2',
      gpuName: 'Apple A13 GPU',
      ramGb: 2.9,
      freeDiskGb: 45.0,
      metalSupported: true,
      isSimulator: false,
      nativeEngineAvailable: true,
    );
    expect(iphoneSe2LowRam.tier, LocalAiTier.unsupported);
    expect(iphoneSe2LowRam.reasons, contains('mobile_low_ram'));

    final iphoneTightDisk = evaluateHardwareCapability(
      osName: 'ios',
      arch: 'arm64',
      cpuModel: 'iPhone (iPhone12,1)',
      gpuName: 'Apple A13 GPU',
      ramGb: 3.8,
      freeDiskGb: 3.2,
      metalSupported: true,
    );
    expect(iphoneTightDisk.tier, LocalAiTier.minimum);
    expect(iphoneTightDisk.recommendedQuant, 'Q3_K_M');
    expect(iphoneTightDisk.recommendedBundleId, 'ultra_compact_q3_q4_embq6');

    final iphoneSim = evaluateHardwareCapability(
      osName: 'ios',
      arch: 'arm64',
      cpuModel: 'iPhone Simulator',
      gpuName: 'Apple Simulator',
      ramGb: 18.0,
      freeDiskGb: 25.0,
      metalSupported: false,
      isSimulator: true,
    );
    expect(iphoneSim.tier, LocalAiTier.cpuSlow);
    expect(iphoneSim.recommendedQuant, 'Q4_K_M');
    expect(iphoneSim.reasons, contains('ios_simulator_cpu'));

    final iphoneHighMem = evaluateHardwareCapability(
      osName: 'ios',
      arch: 'arm64',
      cpuModel: 'iPhone Pro',
      gpuName: 'Apple GPU',
      ramGb: 8.0,
      freeDiskGb: 60.0,
      metalSupported: true,
    );
    expect(iphoneHighMem.recommendedQuant, 'Q8_0');
    expect(iphoneHighMem.recommendedBundleId, 'high_precision_q8_q5_embq6');

    final androidVulkan = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64-v8a',
      cpuModel: 'Pixel',
      gpuName: 'Vulkan GPU',
      ramGb: 8.0,
      freeDiskGb: 20.0,
      vulkanAvailable: true,
    );
    expect(androidVulkan.tier, LocalAiTier.optimal);
    expect(androidVulkan.recommendedBundleId, 'candidate_1_quality_first');
  });

  test('LocalModelManifest embeddedFallback has valid 64-char SHA256s and all 4 bundles', () {
    final m = LocalModelManifest.embeddedFallback();
    expect(m.repoId, 'ghitatruongle/GHM_V1_Preview-GGUF');
    expect(m.bundles.length, 4);
    expect(m.artifactsByPath.length, 7);
    for (final a in m.artifactsByPath.values) {
      expect(a.sha256.length, 64, reason: 'Invalid sha256 length for ${a.id}');
      expect(a.bytes, greaterThan(0));
    }
    for (final b in m.bundles) {
      expect(m.artifactsForBundle(b).length, 3);
    }
  });

  test('LocalModelManager downloads, resumes via Range 206, verifies SHA256, shares VAE, and ref-count deletes', () async {
    final tmp = Directory.systemTemp.createTempSync('ghm_dl_test_');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final vaeBytes = utf8.encode('vae-bf16-payload-test-1234567890');
    final te5Bytes = utf8.encode('te-q5-embq6-payload-abcdefghij');
    final te4Bytes = utf8.encode('te-q4-embq6-payload-klmnopqrst');
    final q5Bytes = Uint8List.fromList(List<int>.generate(4096, (i) => (i * 17) & 0xff));
    final q4Bytes = Uint8List.fromList(List<int>.generate(2048, (i) => (i * 31) & 0xff));

    final fileTable = <String, List<int>>{
      '/vae/vae.gguf': vaeBytes,
      '/te/te5.gguf': te5Bytes,
      '/te/te4.gguf': te4Bytes,
      '/dit/q5.gguf': q5Bytes,
      '/dit/q4.gguf': q4Bytes,
    };

    final adapter = _RangeMockAdapter(fileTable);
    final testDio = Dio()..httpClientAdapter = adapter;

    const base = 'https://mock-hf.local/resolve/main';
    final manifest = LocalModelManifest.fromModelInfoJson(
      {
        'repo_id': 'test/repo',
        'version': 'v1',
        'artifacts': {
          'vae': {'path': 'vae/vae.gguf', 'bytes': vaeBytes.length, 'mib': 1.0, 'sha256': sha256.convert(vaeBytes).toString()},
          'te5': {'path': 'te/te5.gguf', 'bytes': te5Bytes.length, 'mib': 1.0, 'sha256': sha256.convert(te5Bytes).toString()},
          'te4': {'path': 'te/te4.gguf', 'bytes': te4Bytes.length, 'mib': 1.0, 'sha256': sha256.convert(te4Bytes).toString()},
          'q5': {'path': 'dit/q5.gguf', 'bytes': q5Bytes.length, 'mib': 1.0, 'sha256': sha256.convert(q5Bytes).toString()},
          'q4': {'path': 'dit/q4.gguf', 'bytes': q4Bytes.length, 'mib': 1.0, 'sha256': sha256.convert(q4Bytes).toString()},
        },
        'recommended_bundles': {
          'b_q5': {'dit': 'dit/q5.gguf', 'text_encoder': 'te/te5.gguf', 'vae': 'vae/vae.gguf', 'total_mib': 3, 'total_gib': 0.01},
          'b_q4': {'dit': 'dit/q4.gguf', 'text_encoder': 'te/te4.gguf', 'vae': 'vae/vae.gguf', 'total_mib': 3, 'total_gib': 0.01},
        },
      },
      resolveBaseUrlOverride: base,
    );

    final manager = LocalModelManager(
      rootDirProvider: () async => Directory('${tmp.path}/models'),
      dio: testDio,
      excludeBackupHook: (_) async => true,
    );

    final partQ5 = File('${tmp.path}/models/.partial/q5.part');
    partQ5.parent.createSync(recursive: true);
    partQ5.writeAsBytesSync(q5Bytes.sublist(0, 1024));

    final initial = await manager.inspectAll(manifest);
    expect(initial['b_q5']!.state, LocalBundleInstallState.partial);

    final resolvedQ5 = await manager.downloadBundle(
      manifest,
      'b_q5',
      onProgress: (_) {},
    );
    expect(adapter.requestedRanges, contains('bytes=1024-'));
    expect(File(resolvedQ5.ditPath).readAsBytesSync(), q5Bytes);
    expect(partQ5.existsSync(), isFalse);

    await expectLater(
      () => manager.downloadBundle(manifest, 'b_q4', onProgress: (_) {}),
      throwsA(isA<LocalModelChecksumException>()),
    );
    expect(File('${tmp.path}/models/vae/vae.gguf').existsSync(), isTrue);

    adapter.corruptQ4 = false;
    final resolvedQ4 = await manager.downloadBundle(manifest, 'b_q4', onProgress: (_) {});
    expect(File(resolvedQ4.ditPath).readAsBytesSync(), q4Bytes);

    await manager.deleteBundle(manifest, 'b_q4');
    expect(File('${tmp.path}/models/dit/q4.gguf').existsSync(), isFalse);
    expect(File('${tmp.path}/models/te/te4.gguf').existsSync(), isFalse);
    expect(File('${tmp.path}/models/vae/vae.gguf').existsSync(), isTrue);

    await manager.deleteBundle(manifest, 'b_q5');
    expect(File('${tmp.path}/models/vae/vae.gguf').existsSync(), isFalse);
  });

  test('LocalHeritagePresets.buildLocalPrompt follows trigger tags and Golden Cover rules', () {
    final vocalTune = LocalHeritagePresets.defaultTunes.firstWhere((t) => t.id == 'local_co_ban');
    final t2mPayload = LocalHeritagePresets.buildLocalPrompt(
      tune: vocalTune,
      kind: 'sing_original',
      vocal: 'Nữ',
      tempo: 'Vừa',
      durationSeconds: 30,
    );
    expect(t2mPayload.caption.startsWith('hue_heritage_vocal, authentic Hue dialect singing'), isTrue);
    expect(t2mPayload.lyrics, isNot('[Instrumental]'));
    expect(t2mPayload.taskType, 'text2music');
    expect(t2mPayload.guidanceScale, 4.0);

    final nhaNhacTune = LocalHeritagePresets.defaultTunes.firstWhere((t) => t.id == 'local_xuan_nu');
    final coverPayload = LocalHeritagePresets.buildLocalPrompt(
      tune: nhaNhacTune,
      kind: 'sing_original',
      vocal: 'Không lời',
      tempo: 'Vừa',
      srcAudioPath: '/tmp/ref.wav',
      durationSeconds: 30,
    );
    expect(coverPayload.caption.startsWith('hue_heritage_nha_nhac'), isTrue);
    expect(coverPayload.lyrics, '[Instrumental]');
    expect(coverPayload.taskType, 'cover');
    expect(coverPayload.coverNoiseStrength, 0.5);
    expect(coverPayload.audioCoverStrength, 0.75);

    final soloTune = LocalHeritagePresets.defaultTunes.firstWhere((t) => t.id == 'local_doc_tau_dan_nguyet');
    final soloPayload = LocalHeritagePresets.buildLocalPrompt(
      tune: soloTune,
      kind: 'sing_original',
      vocal: 'Không lời',
      tempo: 'Chậm',
    );
    expect(soloPayload.caption.startsWith('hue_heritage_solo_instrument'), isTrue);
    expect(soloPayload.lyrics, '[Instrumental]');
  });

  test('LocalOnDeviceMusicBackend streams native progress events and handles cancellation cleanly', () async {
    final tmp = Directory.systemTemp.createTempSync('ghm_backend_test_');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final manifest = LocalModelManifest.embeddedFallback();
    final b = manifest.bundleById('candidate_1_quality_first')!;
    for (final spec in manifest.artifactsForBundle(b)) {
      final f = File('${tmp.path}/${spec.repoPath}');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(Uint8List(16));
    }

    final fakeManifest = LocalModelManifest(
      repoId: manifest.repoId,
      version: manifest.version,
      resolveBaseUrl: manifest.resolveBaseUrl,
      artifactsByPath: {
        for (final entry in manifest.artifactsByPath.entries)
          entry.key: LocalArtifactSpec(
            id: entry.value.id,
            repoPath: entry.value.repoPath,
            bytes: 16,
            mib: entry.value.mib,
            sha256: sha256.convert(Uint8List(16)).toString(),
          ),
      },
      bundles: manifest.bundles,
    );

    final manager = LocalModelManager(rootDirProvider: () async => tmp);
    final controllerMissing = LocalAiController(
      manager: manager,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone',
        gpuName: 'Apple GPU',
        ramGb: 4.0,
        freeDiskGb: 30.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    final controller = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone',
        gpuName: 'Apple GPU',
        ramGb: 4.0,
        freeDiskGb: 30.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    expect(await manager.resolveInstalledPaths(fakeManifest, 'candidate_1_quality_first'), isNotNull);

    String? startedTaskId;
    int? capturedSteps;
    int? capturedVaeChunk;
    int? capturedVaeOverlap;
    bool? capturedStreamLayers;
    var cancelCalled = false;
    final idleDisabledCalls = <bool>[];
    MockStreamHandlerEventSink? eventSink;
    await File('${tmp.path}/out.wav').writeAsBytes(List<int>.filled(1964, 0));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.ghita.hueheritagemusic/local_ai'),
      (call) async {
        switch (call.method) {
          case 'isEngineAvailable':
            return true;
          case 'setIdleTimerDisabled':
            idleDisabledCalls.add((call.arguments as Map)['disabled'] == true);
            return true;
          case 'startGeneration':
            final args = call.arguments as Map;
            startedTaskId = args['taskId']?.toString();
            capturedSteps = args['inferenceSteps'] as int?;
            capturedVaeChunk = args['vaeChunk'] as int?;
            capturedVaeOverlap = args['vaeOverlap'] as int?;
            capturedStreamLayers = args['streamLayers'] as bool?;
            Future<void>.delayed(const Duration(milliseconds: 10), () {
              eventSink?.success({
                'taskId': startedTaskId,
                'status': 'running',
                'phase': 'dit_step',
                'message': 'dit_step:2/4:12/24',
                'progress': 0.5,
              });
            });
            Future<void>.delayed(const Duration(milliseconds: 18), () {
              eventSink?.success({
                'taskId': startedTaskId,
                'status': 'running',
                'phase': 'vae_decoding',
                'message': 'vae_tile:3/12',
                'progress': 0.88,
              });
            });
            Future<void>.delayed(const Duration(milliseconds: 25), () {
              eventSink?.success({
                'taskId': startedTaskId,
                'status': 'done',
                'phase': 'done',
                'progress': 1.0,
                'localFilePath': '${tmp.path}/out.wav',
              });
            });
            return true;
          case 'cancelGeneration':
            cancelCalled = true;
            return true;
        }
        return null;
      },
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('com.ghita.hueheritagemusic/local_ai_events'),
      MockStreamHandler.inline(
        onListen: (_, events) => eventSink = events,
        onCancel: (_) => eventSink = null,
      ),
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.ghita.hueheritagemusic/local_ai'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('com.ghita.hueheritagemusic/local_ai_events'),
        null,
      );
    });

    await controllerMissing.probeHardware();
    final missingBackend = LocalOnDeviceMusicBackend(
      controllerMissing,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    addTearDown(() => missingBackend.dispose());
    expect(missingBackend.capabilities().kind, MusicBackendKind.localOnDevice);
    await expectLater(
      () => missingBackend.singOriginal(heritageId: 'local_co_ban', duration: 30),
      throwsStateError,
    );

    await controller.probeHardware();
    expect(controller.fastMode, isTrue);
    await controller.setFastMode(false);
    await controller.selectBundle('candidate_1_quality_first');
    final creationsStore = LocalCreationsStore(outputDirProvider: () async => tmp);
    final backend = LocalOnDeviceMusicBackend(
      controller,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
      creationsStore: creationsStore,
    );
    addTearDown(() => backend.dispose());
    expect(backend.capabilities().kind, MusicBackendKind.localOnDevice);

    final task = await backend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    expect(task.status, 'running');
    expect(task.progress, 0.02);
    expect(startedTaskId, task.id);
    expect(capturedSteps, 32);
    expect(capturedVaeChunk, 256);
    expect(capturedVaeOverlap, 64);
    expect(capturedStreamLayers, isTrue);

    final events = await backend.watchTask(task.id).toList();
    expect(
      events.any(
        (e) =>
            e.status == 'running' &&
            e.reason == 'dit_step:2/4:12/24' &&
            (e.progress ?? 0) == 0.5,
      ),
      isTrue,
    );
    expect(
      events.any(
        (e) =>
            e.status == 'running' &&
            e.reason == 'vae_tile:3/12' &&
            (e.progress ?? 0) == 0.88,
      ),
      isTrue,
    );
    expect(events.last.status, 'done');
    expect(events.last.progress, 1.0);
    expect(events.last.localFilePath, '${tmp.path}/out.wav');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(creationsStore.entries.length, 1);
    expect(creationsStore.entries.first.title, 'Cổ Bản');

    final fetched = await backend.getTask(task.id);
    expect(fetched.status, 'done');
    expect(fetched.localFilePath, '${tmp.path}/out.wav');

    await Future<void>.delayed(Duration.zero);
    expect(idleDisabledCalls, [true, false]);

    final cancelled = await backend.cancelTask(task.id);
    expect(cancelCalled, isTrue);
    expect(cancelled.status, 'cancelled');

    final controllerCpu = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone Simulator',
        gpuName: 'Apple Simulator',
        ramGb: 16.0,
        freeDiskGb: 45.0,
        metalSupported: false,
        isSimulator: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await controllerCpu.probeHardware();
    await controllerCpu.selectBundle('candidate_1_quality_first');
    final cpuBackend = LocalOnDeviceMusicBackend(
      controllerCpu,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    addTearDown(() => cpuBackend.dispose());
    final cpuTask = await cpuBackend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    expect(capturedSteps, 16);
    expect(capturedVaeChunk, 128);
    expect(capturedVaeOverlap, 32);
    expect(capturedStreamLayers, isTrue);
    await cpuBackend.watchTask(cpuTask.id).toList();

    final controllerMacHighMem = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'macos',
        arch: 'arm64',
        cpuModel: 'Apple M4',
        gpuName: 'Apple M4 (Metal)',
        vramGb: 18.0,
        ramGb: 18.0,
        freeDiskGb: 45.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await controllerMacHighMem.probeHardware();
    await controllerMacHighMem.selectBundle('candidate_1_quality_first');
    final macBackend = LocalOnDeviceMusicBackend(
      controllerMacHighMem,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    addTearDown(() => macBackend.dispose());
    final macTask = await macBackend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    expect(capturedSteps, 32);
    expect(capturedVaeChunk, 768);
    expect(capturedVaeOverlap, 64);
    expect(capturedStreamLayers, isFalse);
    await macBackend.watchTask(macTask.id).toList();
  });

  testWidgets('TaskResultCard renders DiT step and VAE tile localization cleanly at 320px', (tester) async {
    const viStrings = AppStrings('vi');
    const enStrings = AppStrings('en');
    expect(viStrings.taskNotice('dit_step:4/16:12/24'), 'Đang tạo nhạc AI (DiT) — Bước 4/16 (Tầng 12/24)');
    expect(enStrings.taskNotice('dit_step:4/16:12/24'), 'Synthesizing music (DiT) — Step 4/16 (Layer 12/24)');
    expect(viStrings.taskNotice('vae_tile:3/12'), 'Đang giải mã âm thanh (VAE) — Khối 3/12');
    expect(enStrings.taskNotice('vae_tile:3/12'), 'Decoding waveform (VAE) — Tile 3/12');

    final server = ServerConfig();
    await server.load();
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: TaskResultCard(
                task: MusicTask(
                  id: 't1',
                  kind: 'sing_original',
                  status: 'running',
                  reason: 'dit_step:4/16:12/24',
                  progress: 0.42,
                ),
                polling: true,
                onCancel: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('42%'), findsOneWidget);
    expect(find.text('Đang tạo nhạc AI (DiT) — Bước 4/16 (Tầng 12/24)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsScreen & CreationScreen render Local AI mode controls across 320px and 1280px light & dark without server leak', (tester) async {
    const strings = AppStrings('vi');
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _EmptyRemoteAdapter();

    final auth = AuthService();
    await auth.save(token: 'tok-u', username: 'listener', role: 'user');

    final localAi = LocalAiController(
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone (iPhone12,1)',
        gpuName: 'Apple A13 GPU',
        ramGb: 3.8,
        freeDiskGb: 45.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await localAi.probeHardware();
    await localAi.setMode(MusicBackendKind.localOnDevice);

    final capturedErrors = <String>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      capturedErrors.add('${details.exceptionAsString()}\n${details.context}\n${details.informationCollector?.call().map((d) => d.toDescription()).join('\n') ?? ''}');
      prevOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevOnError);

    for (final width in [320.0, 1280.0]) {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ServerConfig>.value(value: server),
              ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
              ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
              ChangeNotifierProvider<AuthService>.value(value: auth),
              ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
              ChangeNotifierProvider<LocalAiController>.value(value: localAi),
            ],
            child: MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SettingsScreen(
                  isDesktopOverride: true,
                  probeOverride: () async => localAi.probeResult!,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(strings.localAiHfSectionTitle), findsOneWidget);
        expect(find.text('Máy chủ AI'), findsNothing);
        expect(find.text('Địa chỉ máy chủ'), findsNothing);
        expect(find.text('http://192.0.2.50:8000'), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ServerConfig>.value(value: server),
              ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
              ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
              ChangeNotifierProvider<AuthService>.value(value: auth),
              ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
              ChangeNotifierProvider<LocalAiController>.value(value: localAi),
            ],
            child: MaterialApp(
              theme: theme,
              home: const CreationScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(strings.localAiModeLocalShort), findsOneWidget);
        expect(find.text('Cổ Bản (Điệu Bắc)'), findsAtLeastNWidgets(1));
        final err = tester.takeException();
        expect(err, isNull, reason: 'width=$width errors=${capturedErrors.join("\n---\n")}');
      }
    }
    tester.view.resetPhysicalSize();
  });

  test('LocalCreationsStore discovers orphan wav, registers metadata, persists, and deletes', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('ghm_creations_store_');
    addTearDown(() async {
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    });
    final orphan = File('${dir.path}/local_1796997426459_1.wav');
    await orphan.writeAsBytes(List<int>.filled(44 + 192000 * 30, 0));

    final store1 = LocalCreationsStore(outputDirProvider: () async => dir);
    await store1.load();
    expect(store1.entries.length, 1);
    expect(store1.entries.first.id, 'local_1796997426459_1');
    expect(store1.entries.first.durationSec, 30);
    expect(store1.entries.first.toHeritageItem().categoryBucket, 'ai_local');

    final secondWav = File('${dir.path}/custom_song.wav');
    await secondWav.writeAsBytes(List<int>.filled(44 + 192000 * 15, 0));
    await store1.registerCreation(
      LocalCreationEntry(
        id: 'local_custom_2',
        title: 'Nam Bình (Lời mới)',
        tuneTitle: 'Nam Bình',
        kind: 'sing_new_lyrics',
        filePath: secondWav.path,
        lyrics: 'Dòng Hương lặng lẽ',
        vocal: 'Nữ',
        tempo: 'Chậm',
        durationSec: 15,
        createdAt: DateTime(2026, 12, 12, 6, 30),
        sizeBytes: secondWav.lengthSync(),
      ),
    );
    expect(store1.entries.length, 2);

    final store2 = LocalCreationsStore(outputDirProvider: () async => dir);
    await store2.load();
    expect(store2.entries.length, 2);
    expect(store2.entries.any((e) => e.title == 'Nam Bình (Lời mới)' && e.lyrics == 'Dòng Hương lặng lẽ'), isTrue);

    await store2.removeCreation('local_creation_local_custom_2');
    expect(store2.entries.length, 1);
    expect(secondWav.existsSync(), isFalse);
  });

  testWidgets('HeritageListScreen shows Local AI created tracks offline across 320px and 1280px light & dark', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('ghm_library_local_');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final wav = File('${dir.path}/local_offline_1.wav');
    wav.writeAsBytesSync(List<int>.filled(44 + 19200, 0));

    final store = LocalCreationsStore(outputDirProvider: () async => dir);
    await store.registerCreation(
      LocalCreationEntry(
        id: 'local_offline_1',
        title: 'Lý Mười Thương AI',
        tuneTitle: 'Lý Mười Thương',
        kind: 'sing_original',
        filePath: wav.path,
        lyrics: 'Một thương tóc xõa ngang vai',
        vocal: 'Nữ',
        tempo: 'Vừa',
        durationSec: 15,
        createdAt: DateTime(2026, 12, 12, 6, 40),
        sizeBytes: wav.lengthSync(),
      ),
    );

    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _FailingRemoteAdapter();

    final auth = AuthService();
    await auth.save(token: 'tok-u', username: 'listener', role: 'user');

    const strings = AppStrings('vi');

    for (final width in [320.0, 1280.0]) {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ServerConfig>.value(value: server),
              ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
              ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
              ChangeNotifierProvider<AuthService>.value(value: auth),
              ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
              ChangeNotifierProvider<LocalCreationsStore>.value(value: store),
            ],
            child: MaterialApp(
              theme: theme,
              home: const Scaffold(body: HeritageListScreen()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('Lý Mười Thương AI'), findsAtLeastNWidgets(1));
        expect(find.text(strings.heritageFilterAiCreations), findsOneWidget);
        await tester.tap(find.text(strings.heritageFilterAiCreations));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Lý Mười Thương AI'), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);
      }
    }
    tester.view.resetPhysicalSize();
  });

  test('LocalAiController enforces platform gate, free disk space, manifest errors, and partial-safe delete', () async {
    final tmp = Directory.systemTemp.createTempSync('ghm_ctrl_gate_');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final failDio = Dio()..httpClientAdapter = _FailingRemoteAdapter();
    final manager = LocalModelManager(
      rootDirProvider: () async => tmp,
      dio: failDio,
      excludeBackupHook: (_) async => true,
    );

    final noEngineCtrl = LocalAiController(
      manager: manager,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'android',
        arch: 'arm64-v8a',
        cpuModel: 'Pixel',
        gpuName: 'Vulkan GPU',
        ramGb: 8.0,
        freeDiskGb: 32.0,
        vulkanAvailable: true,
        nativeEngineAvailable: false,
      ),
      engineCheckFn: () async => false,
    );
    await noEngineCtrl.load();
    await noEngineCtrl.probeHardware();
    expect(noEngineCtrl.canUseLocalAi, isFalse);
    await noEngineCtrl.setMode(MusicBackendKind.localOnDevice);
    expect(noEngineCtrl.mode, MusicBackendKind.remoteServer);
    await noEngineCtrl.downloadBundle('candidate_1_quality_first');
    expect(noEngineCtrl.lastError, 'local_engine_unavailable');

    await noEngineCtrl.refreshManifest();
    expect(noEngineCtrl.lastError, isNotEmpty);

    final tightDiskCtrl = LocalAiController(
      manager: manager,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone 13',
        gpuName: 'Apple GPU',
        ramGb: 4.0,
        freeDiskGb: 3.1,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await tightDiskCtrl.probeHardware();
    expect(tightDiskCtrl.canUseLocalAi, isTrue);
    await tightDiskCtrl.downloadBundle('high_precision_q8_q5_embq6');
    expect(tightDiskCtrl.lastError, 'insufficient_disk_space');

    final manifest = LocalModelManifest.fromModelInfoJson({
      'repo_id': 'test/repo',
      'version': 'v1',
      'artifacts': {
        'vae': {'path': 'vae/vae.gguf', 'bytes': 8, 'mib': 0.01, 'sha256': ''},
        'te5': {'path': 'te/te5.gguf', 'bytes': 8, 'mib': 0.01, 'sha256': ''},
        'q5': {'path': 'dit/q5.gguf', 'bytes': 8, 'mib': 0.01, 'sha256': ''},
        'q8': {'path': 'dit/q8.gguf', 'bytes': 8, 'mib': 0.01, 'sha256': ''},
      },
      'recommended_bundles': {
        'b_q5': {'dit': 'dit/q5.gguf', 'text_encoder': 'te/te5.gguf', 'vae': 'vae/vae.gguf', 'total_mib': 1, 'total_gib': 0.01},
        'b_q8': {'dit': 'dit/q8.gguf', 'text_encoder': 'te/te5.gguf', 'vae': 'vae/vae.gguf', 'total_mib': 1, 'total_gib': 0.01},
      },
    });
    for (final rel in ['vae/vae.gguf', 'te/te5.gguf', 'dit/q5.gguf', '.partial/q8.part']) {
      final f = File('${tmp.path}/$rel');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(Uint8List(8));
    }
    await manager.deleteBundle(manifest, 'b_q5');
    expect(File('${tmp.path}/dit/q5.gguf').existsSync(), isFalse);
    expect(File('${tmp.path}/vae/vae.gguf').existsSync(), isTrue);
    expect(File('${tmp.path}/te/te5.gguf').existsSync(), isTrue);
  });

  test('LocalOnDeviceMusicBackend guards local_busy and awaits native terminal event on cancel', () async {
    final tmp = Directory.systemTemp.createTempSync('ghm_busy_cancel_');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final manifest = LocalModelManifest.fromModelInfoJson({
      'repo_id': 'test/repo',
      'version': 'v1',
      'artifacts': {
        'vae': {'path': 'vae/v.gguf', 'bytes': 8, 'mib': 0.01, 'sha256': ''},
        'te': {'path': 'te/t.gguf', 'bytes': 8, 'mib': 0.01, 'sha256': ''},
        'dit': {'path': 'dit/d.gguf', 'bytes': 8, 'mib': 0.01, 'sha256': ''},
      },
      'recommended_bundles': {
        'candidate_1_quality_first': {
          'dit': 'dit/d.gguf',
          'text_encoder': 'te/t.gguf',
          'vae': 'vae/v.gguf',
          'total_mib': 1,
          'total_gib': 0.01,
        },
      },
    });
    for (final rel in ['vae/v.gguf', 'te/t.gguf', 'dit/d.gguf']) {
      final f = File('${tmp.path}/$rel');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(Uint8List(8));
    }

    final ctrl = LocalAiController(
      manager: LocalModelManager(rootDirProvider: () async => tmp),
      initialManifest: manifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone 13',
        gpuName: 'Apple GPU',
        ramGb: 4.0,
        freeDiskGb: 30.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await ctrl.probeHardware();
    await ctrl.selectBundle('candidate_1_quality_first');

    MockStreamHandlerEventSink? eventSink;
    final idleCalls = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.ghita.hueheritagemusic/local_ai'),
      (call) async {
        switch (call.method) {
          case 'isEngineAvailable':
            return true;
          case 'setIdleTimerDisabled':
            idleCalls.add((call.arguments as Map)['disabled'] == true);
            return true;
          case 'startGeneration':
            return true;
          case 'cancelGeneration':
            final tid = (call.arguments as Map)['taskId']?.toString() ?? '';
            Future<void>.delayed(const Duration(milliseconds: 25), () {
              eventSink?.success({'taskId': tid, 'status': 'cancelled', 'reason': 'cancelled'});
            });
            return true;
        }
        return null;
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('com.ghita.hueheritagemusic/local_ai_events'),
      MockStreamHandler.inline(
        onListen: (_, events) => eventSink = events,
        onCancel: (_) => eventSink = null,
      ),
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.ghita.hueheritagemusic/local_ai'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('com.ghita.hueheritagemusic/local_ai_events'),
        null,
      );
    });

    final backend = LocalOnDeviceMusicBackend(
      ctrl,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    addTearDown(() => backend.dispose());

    final t1 = await backend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    expect(backend.hasActiveTask, isTrue);
    await expectLater(
      () => backend.singNewLyrics(heritageId: 'local_co_ban', newLyrics: 'Hò ơ', duration: 30),
      throwsStateError,
    );
    expect(backend.hasActiveTask, isTrue);
    expect(idleCalls, [true]);

    final cancelled = await backend.cancelTask(t1.id);
    expect(cancelled.status, 'cancelled');
    expect(backend.hasActiveTask, isFalse);
    expect(idleCalls, [true, false]);
  });

  testWidgets('SettingsScreen gates unsupported platforms, confirms delete, CreationScreen hides LoRA, HistoryScreen resolves relocated audio', (tester) async {
    const strings = AppStrings('vi');
    final tmp = Directory.systemTemp.createTempSync('ghm_ui_v006_');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _FailingRemoteAdapter();

    final auth = AuthService();
    await auth.save(token: 'tok-u', username: 'listener', role: 'user');

    final noEngineProbe = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64-v8a',
      cpuModel: 'Pixel',
      gpuName: 'Vulkan GPU',
      ramGb: 8.0,
      freeDiskGb: 32.0,
      vulkanAvailable: true,
      nativeEngineAvailable: false,
    );
    final noEngineCtrl = LocalAiController(
      probeFn: () async => noEngineProbe,
      engineCheckFn: () async => false,
    );
    await noEngineCtrl.probeHardware();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
          ChangeNotifierProvider<LocalAiController>.value(value: noEngineCtrl),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SettingsScreen(
              isDesktopOverride: true,
              probeOverride: () async => noEngineProbe,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(strings.localAiPlatformSupportNotice), findsOneWidget);
    expect(find.text(strings.localAiDownloadBtn), findsAtLeastNWidgets(1));

    final wav = File('${tmp.path}/local_relocated_1.wav');
    wav.writeAsBytesSync(List<int>.filled(44 + 19200, 0));
    final store = LocalCreationsStore(outputDirProvider: () async => tmp);
    await store.registerCreation(
      LocalCreationEntry(
        id: 'local_relocated_1',
        title: 'Hành Vân AI',
        filePath: wav.path,
        createdAt: DateTime(2026, 12, 13, 9, 0),
        sizeBytes: wav.lengthSync(),
      ),
    );
    final history = HistoryService();
    await history.add(
      HistoryEntry(
        id: 'local_relocated_1',
        kind: 'sing_original',
        title: 'Hành Vân AI',
        status: 'done',
        at: DateTime(2026, 12, 13, 9, 0),
        localFilePath: '/old/sandbox/uuid/local_ai_outputs/local_relocated_1.wav',
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
          ChangeNotifierProvider<HistoryService>.value(value: history),
          ChangeNotifierProvider<LocalCreationsStore>.value(value: store),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const HistoryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(strings.historyPlayLocalBtn), findsOneWidget);

    final iosReadyCtrl = LocalAiController(
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone 11',
        gpuName: 'Apple A13 GPU',
        ramGb: 4.0,
        freeDiskGb: 32.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await iosReadyCtrl.probeHardware();
    await iosReadyCtrl.setMode(MusicBackendKind.localOnDevice);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (call) async => <String>['none'],
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<HistoryService>.value(value: history),
          ChangeNotifierProvider<LocalAiController>.value(value: iosReadyCtrl),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const CreationScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cổ Bản (Điệu Bắc)'), findsAtLeastNWidgets(1));
    expect(find.text(strings.creationLoraStrength), findsNothing);
    expect(find.text(strings.creationLoraModelLabel), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('evaluateHardwareCapability accurately handles Android, Windows, and Linux hardware matrix', () {
    final android12Gb = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64-v8a',
      cpuModel: 'Snapdragon 8 Gen 3',
      gpuName: 'Adreno 750',
      ramGb: 12.0,
      freeDiskGb: 40.0,
      vulkanAvailable: true,
      androidSdkInt: 34,
      isIntegratedGpu: true,
    );
    expect(android12Gb.tier, LocalAiTier.optimal);
    expect(android12Gb.recommendedQuant, 'Q8_0');
    expect(android12Gb.estimatedDownloadGb, 3.10);
    expect(android12Gb.recommendedBundleId, 'high_precision_q8_q5_embq6');

    final android8Gb = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64-v8a',
      cpuModel: 'Snapdragon 870',
      gpuName: 'Adreno 650',
      ramGb: 8.0,
      freeDiskGb: 20.0,
      vulkanAvailable: true,
      androidSdkInt: 33,
      isIntegratedGpu: true,
    );
    expect(android8Gb.tier, LocalAiTier.optimal);
    expect(android8Gb.recommendedQuant, 'Q5_K_M');
    expect(android8Gb.estimatedDownloadGb, 2.31);

    final android6Gb = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64-v8a',
      cpuModel: 'Snapdragon 695',
      gpuName: 'Adreno 619',
      ramGb: 5.8,
      freeDiskGb: 12.0,
      vulkanAvailable: true,
      androidSdkInt: 31,
      isIntegratedGpu: true,
    );
    expect(android6Gb.tier, LocalAiTier.minimum);
    expect(android6Gb.recommendedQuant, 'Q4_K_M');
    expect(android6Gb.estimatedDownloadGb, 2.03);

    final android6GbTightDisk = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64-v8a',
      cpuModel: 'Snapdragon 778G',
      gpuName: 'Adreno 642L',
      ramGb: 6.0,
      freeDiskGb: 3.2,
      vulkanAvailable: true,
      androidSdkInt: 31,
    );
    expect(android6GbTightDisk.tier, LocalAiTier.minimum);
    expect(android6GbTightDisk.recommendedQuant, 'Q3_K_M');
    expect(android6GbTightDisk.estimatedDownloadGb, 1.74);

    final androidNoVk12 = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64-v8a',
      cpuModel: 'MediaTek Helio',
      gpuName: 'CPU Fallback',
      ramGb: 8.0,
      freeDiskGb: 20.0,
      vulkanAvailable: false,
      androidSdkInt: 31,
    );
    expect(androidNoVk12.tier, LocalAiTier.cpuSlow);
    expect(androidNoVk12.reasons, containsAll(['cpu_fallback', 'vulkan_12_missing']));

    final android4GbUnsupported = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64-v8a',
      cpuModel: 'Budget Phone',
      gpuName: 'Mali-G57',
      ramGb: 3.8,
      freeDiskGb: 16.0,
      vulkanAvailable: true,
      androidSdkInt: 31,
    );
    expect(android4GbUnsupported.tier, LocalAiTier.unsupported);
    expect(android4GbUnsupported.reasons, contains('mobile_low_ram'));

    final androidOldOs = evaluateHardwareCapability(
      osName: 'android',
      arch: 'arm64-v8a',
      cpuModel: 'Android 9 Device',
      gpuName: 'Adreno 630',
      ramGb: 6.0,
      freeDiskGb: 20.0,
      vulkanAvailable: true,
      androidSdkInt: 28,
    );
    expect(androidOldOs.tier, LocalAiTier.unsupported);
    expect(androidOldOs.reasons, contains('android_old_os'));

    final win6GbVram = evaluateHardwareCapability(
      osName: 'windows',
      arch: 'AMD64',
      cpuModel: 'Intel i5-12400F',
      gpuName: 'NVIDIA RTX 3050 6GB',
      vramGb: 6.0,
      ramGb: 16.0,
      freeDiskGb: 40.0,
      vulkanAvailable: true,
      isIntegratedGpu: false,
    );
    expect(win6GbVram.tier, LocalAiTier.optimal);
    expect(win6GbVram.recommendedQuant, 'Q5_K_M');
    expect(win6GbVram.estimatedDownloadGb, 2.31);

    final winIgpu16Gb = evaluateHardwareCapability(
      osName: 'windows',
      arch: 'AMD64',
      cpuModel: 'AMD Ryzen 7 7840HS',
      gpuName: 'AMD Radeon 780M',
      vramGb: 4.0,
      ramGb: 16.0,
      freeDiskGb: 40.0,
      vulkanAvailable: true,
      isIntegratedGpu: true,
    );
    expect(winIgpu16Gb.tier, LocalAiTier.optimal);
    expect(winIgpu16Gb.recommendedQuant, 'Q5_K_M');
    expect(winIgpu16Gb.reasons, contains('igpu_vulkan'));

    final winIgpu12Gb = evaluateHardwareCapability(
      osName: 'windows',
      arch: 'AMD64',
      cpuModel: 'Intel Core i5',
      gpuName: 'Intel Iris Xe',
      vramGb: 2.0,
      ramGb: 12.0,
      freeDiskGb: 20.0,
      vulkanAvailable: true,
      isIntegratedGpu: true,
    );
    expect(winIgpu12Gb.tier, LocalAiTier.minimum);
    expect(winIgpu12Gb.recommendedQuant, 'Q4_K_M');

    final winCpu8Gb = evaluateHardwareCapability(
      osName: 'windows',
      arch: 'AMD64',
      cpuModel: 'Intel Core i3',
      gpuName: '',
      vramGb: 0,
      ramGb: 8.0,
      freeDiskGb: 20.0,
      vulkanAvailable: false,
    );
    expect(winCpu8Gb.tier, LocalAiTier.cpuSlow);
    expect(winCpu8Gb.recommendedQuant, 'Q4_K_M');

    final linux6Gb = evaluateHardwareCapability(
      osName: 'linux',
      arch: 'x86_64',
      cpuModel: 'AMD Ryzen 5 7600',
      gpuName: 'NVIDIA RTX 2060',
      vramGb: 6.0,
      ramGb: 16.0,
      freeDiskGb: 30.0,
      vulkanAvailable: true,
      isIntegratedGpu: false,
    );
    expect(linux6Gb.tier, LocalAiTier.optimal);
    expect(linux6Gb.recommendedQuant, 'Q5_K_M');

    final linux4Gb = evaluateHardwareCapability(
      osName: 'linux',
      arch: 'x86_64',
      cpuModel: 'Intel i7',
      gpuName: 'AMD RX 5500 XT',
      vramGb: 4.0,
      ramGb: 8.0,
      freeDiskGb: 15.0,
      vulkanAvailable: true,
      isIntegratedGpu: false,
    );
    expect(linux4Gb.tier, LocalAiTier.minimum);
    expect(linux4Gb.recommendedQuant, 'Q4_K_M');

    final linuxCpuOnly = evaluateHardwareCapability(
      osName: 'linux',
      arch: 'x86_64',
      cpuModel: 'Intel Xeon',
      gpuName: '',
      ramGb: 16.0,
      freeDiskGb: 30.0,
      vulkanAvailable: false,
    );
    expect(linuxCpuOnly.tier, LocalAiTier.cpuSlow);

    final linuxLowRam = evaluateHardwareCapability(
      osName: 'linux',
      arch: 'x86_64',
      cpuModel: 'Dual Core',
      gpuName: '',
      ramGb: 4.0,
      freeDiskGb: 30.0,
      vulkanAvailable: false,
    );
    expect(linuxLowRam.tier, LocalAiTier.unsupported);
    expect(linuxLowRam.reasons, contains('low_ram'));
  });

  test('LocalOnDeviceMusicBackend tunes streamLayers, vaeChunk, and steps per platform profile', () async {
    final tmp = Directory.systemTemp.createTempSync('ghm_tuning_test_');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final manifest = LocalModelManifest.embeddedFallback();
    for (final b in manifest.bundles) {
      for (final spec in manifest.artifactsForBundle(b)) {
        final f = File('${tmp.path}/${spec.repoPath}');
        f.parent.createSync(recursive: true);
        f.writeAsBytesSync(Uint8List(16));
      }
    }
    final fakeManifest = LocalModelManifest(
      repoId: manifest.repoId,
      version: manifest.version,
      resolveBaseUrl: manifest.resolveBaseUrl,
      artifactsByPath: {
        for (final entry in manifest.artifactsByPath.entries)
          entry.key: LocalArtifactSpec(
            id: entry.value.id,
            repoPath: entry.value.repoPath,
            bytes: 16,
            mib: entry.value.mib,
            sha256: sha256.convert(Uint8List(16)).toString(),
          ),
      },
      bundles: manifest.bundles,
    );

    Map<Object?, Object?>? lastStartArgs;
    MockStreamHandlerEventSink? eventSink;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.ghita.hueheritagemusic/local_ai'),
      (call) async {
        if (call.method == 'startGeneration') {
          lastStartArgs = call.arguments as Map<Object?, Object?>;
          final taskId = lastStartArgs?['taskId']?.toString() ?? '';
          Future<void>.delayed(const Duration(milliseconds: 5), () {
            eventSink?.success({
              'taskId': taskId,
              'status': 'done',
              'progress': 1.0,
              'localFilePath': lastStartArgs?['outWavPath']?.toString() ?? '',
            });
          });
          return true;
        }
        return true;
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('com.ghita.hueheritagemusic/local_ai_events'),
      MockStreamHandler.inline(
        onListen: (_, events) => eventSink = events,
        onCancel: (_) => eventSink = null,
      ),
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.ghita.hueheritagemusic/local_ai'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('com.ghita.hueheritagemusic/local_ai_events'),
        null,
      );
    });

    final manager = LocalModelManager(rootDirProvider: () async => tmp);
    final cases = <({
      HardwareProbeResult probe,
      bool streamLayers,
      int vaeChunk,
      int steps,
    })>[
      (
        probe: evaluateHardwareCapability(
          osName: 'macos',
          arch: 'arm64',
          cpuModel: 'Apple M4',
          gpuName: 'Apple M4 (Metal)',
          vramGb: 24,
          ramGb: 24,
          freeDiskGb: 80,
          metalSupported: true,
          nativeEngineAvailable: true,
        ),
        streamLayers: false,
        vaeChunk: 768,
        steps: 32,
      ),
      (
        probe: evaluateHardwareCapability(
          osName: 'windows',
          arch: 'AMD64',
          cpuModel: 'Ryzen 7',
          gpuName: 'RTX 4060',
          vramGb: 8,
          ramGb: 16,
          freeDiskGb: 60,
          vulkanAvailable: true,
          nativeEngineAvailable: true,
        ),
        streamLayers: false,
        vaeChunk: 768,
        steps: 32,
      ),
      (
        probe: evaluateHardwareCapability(
          osName: 'linux',
          arch: 'x86_64',
          cpuModel: 'Ryzen 7 7840HS',
          gpuName: 'Radeon 780M',
          vramGb: 4,
          ramGb: 16,
          freeDiskGb: 60,
          vulkanAvailable: true,
          isIntegratedGpu: true,
          nativeEngineAvailable: true,
        ),
        streamLayers: true,
        vaeChunk: 256,
        steps: 32,
      ),
      (
        probe: evaluateHardwareCapability(
          osName: 'linux',
          arch: 'x86_64',
          cpuModel: 'Intel i5',
          gpuName: 'GTX 1650',
          vramGb: 4,
          ramGb: 8,
          freeDiskGb: 30,
          vulkanAvailable: true,
          nativeEngineAvailable: true,
        ),
        streamLayers: true,
        vaeChunk: 256,
        steps: 32,
      ),
      (
        probe: evaluateHardwareCapability(
          osName: 'android',
          arch: 'arm64-v8a',
          cpuModel: 'Snapdragon 8 Gen 3',
          gpuName: 'Adreno 750',
          ramGb: 12,
          freeDiskGb: 40,
          availableMemoryMb: 4200,
          vulkanAvailable: true,
          androidSdkInt: 34,
          isIntegratedGpu: true,
          nativeEngineAvailable: true,
        ),
        streamLayers: false,
        vaeChunk: 384,
        steps: 32,
      ),
      (
        probe: evaluateHardwareCapability(
          osName: 'android',
          arch: 'arm64-v8a',
          cpuModel: 'Snapdragon 695',
          gpuName: 'Adreno 619',
          ramGb: 6,
          freeDiskGb: 20,
          availableMemoryMb: 2800,
          vulkanAvailable: true,
          androidSdkInt: 33,
          isIntegratedGpu: true,
          nativeEngineAvailable: true,
        ),
        streamLayers: true,
        vaeChunk: 256,
        steps: 32,
      ),
      (
        probe: evaluateHardwareCapability(
          osName: 'windows',
          arch: 'AMD64',
          cpuModel: 'Intel i5',
          gpuName: '',
          ramGb: 8,
          freeDiskGb: 30,
          vulkanAvailable: false,
          nativeEngineAvailable: true,
        ),
        streamLayers: true,
        vaeChunk: 128,
        steps: 16,
      ),
    ];

    for (final c in cases) {
      final ctrl = LocalAiController(
        manager: manager,
        initialManifest: fakeManifest,
        probeFn: () async => c.probe,
        engineCheckFn: () async => true,
      );
      await ctrl.inspectDiskState();
      await ctrl.probeHardware();
      if (c.probe.tier != LocalAiTier.cpuSlow) {
        await ctrl.setFastMode(false);
      }
      await ctrl.selectBundle('candidate_1_quality_first');
      final backend = LocalOnDeviceMusicBackend(
        ctrl,
        channel: LocalAiNativeChannel.instance,
        outputDirProvider: () async => tmp,
      );
      final task = await backend.singOriginal(heritageId: 'local_co_ban', duration: 30);
      await backend.watchTask(task.id).last;
      expect(lastStartArgs?['streamLayers'], c.streamLayers,
          reason: '${c.probe.osName} ${c.probe.ramGb}GB ${c.probe.tier}');
      expect(lastStartArgs?['vaeChunk'], c.vaeChunk,
          reason: '${c.probe.osName} ${c.probe.ramGb}GB ${c.probe.tier}');
      expect(lastStartArgs?['inferenceSteps'], c.steps,
          reason: '${c.probe.osName} ${c.probe.ramGb}GB ${c.probe.tier}');
      await backend.dispose();
    }

    final b4 = manifest.bundleById('candidate_2_compact_speed')!;
    for (final spec in manifest.artifactsForBundle(b4)) {
      final f = File('${tmp.path}/${spec.repoPath}');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(Uint8List(16));
    }

    final ip11Ctrl = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone12,1',
        gpuName: 'Apple A13',
        ramGb: 4.0,
        freeDiskGb: 20.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await ip11Ctrl.inspectDiskState();
    await ip11Ctrl.probeHardware();
    await ip11Ctrl.selectBundle('candidate_2_compact_speed');
    await ip11Ctrl.setFastMode(true);
    final ip11Backend = LocalOnDeviceMusicBackend(
      ip11Ctrl,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    final ip11Task = await ip11Backend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    await ip11Backend.watchTask(ip11Task.id).last;
    expect(lastStartArgs?['streamLayers'], isTrue);
    expect(lastStartArgs?['streamGroupSize'], 1);
    expect(lastStartArgs?['inferenceSteps'], 20);
    expect(lastStartArgs?['cfgEndRatio'], 0.75);
    expect(lastStartArgs?['vaeOverlap'], 32);
    expect(lastStartArgs?['keepWarm'], isFalse);
    await ip11Backend.dispose();

    final ip15ProCtrl = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone16,1',
        gpuName: 'Apple A17 Pro',
        ramGb: 8.0,
        freeDiskGb: 40.0,
        availableMemoryMb: 3600.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await ip15ProCtrl.inspectDiskState();
    await ip15ProCtrl.probeHardware();
    await ip15ProCtrl.selectBundle('candidate_2_compact_speed');
    final ip15Backend = LocalOnDeviceMusicBackend(
      ip15ProCtrl,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    final ip15Task = await ip15Backend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    await ip15Backend.watchTask(ip15Task.id).last;
    expect(lastStartArgs?['streamLayers'], isFalse);
    expect(lastStartArgs?['keepWarm'], isFalse);
    await ip15Backend.dispose();

    final macCtrl = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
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
    await macCtrl.inspectDiskState();
    await macCtrl.probeHardware();
    await macCtrl.selectBundle('candidate_2_compact_speed');
    final macBackend = LocalOnDeviceMusicBackend(
      macCtrl,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    final macTask = await macBackend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    await macBackend.watchTask(macTask.id).last;
    expect(lastStartArgs?['streamLayers'], isFalse);
    expect(lastStartArgs?['keepWarm'], isTrue);
    expect(lastStartArgs?['vaeChunk'], 768);
    await macBackend.dispose();

    final win4gCtrl = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'windows',
        arch: 'AMD64',
        cpuModel: 'Core i5',
        gpuName: 'RTX 3050 Laptop',
        vramGb: 4.0,
        ramGb: 16.0,
        freeDiskGb: 40.0,
        vulkanAvailable: true,
        isIntegratedGpu: false,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await win4gCtrl.inspectDiskState();
    await win4gCtrl.probeHardware();
    await win4gCtrl.selectBundle('candidate_1_quality_first');
    final win4gBackend = LocalOnDeviceMusicBackend(
      win4gCtrl,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    final win4gTask = await win4gBackend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    await win4gBackend.watchTask(win4gTask.id).last;
    expect(lastStartArgs?['streamLayers'], isTrue);
    expect(lastStartArgs?['keepWarm'], isFalse);
    await win4gBackend.dispose();

    final linuxIgpuCompactCtrl = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'linux',
        arch: 'x86_64',
        cpuModel: 'Ryzen 7 7840HS',
        gpuName: 'Radeon 780M',
        vramGb: 4.0,
        ramGb: 16.0,
        freeDiskGb: 60.0,
        vulkanAvailable: true,
        isIntegratedGpu: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await linuxIgpuCompactCtrl.inspectDiskState();
    await linuxIgpuCompactCtrl.probeHardware();
    await linuxIgpuCompactCtrl.selectBundle('candidate_2_compact_speed');
    final linuxIgpuCompactBackend = LocalOnDeviceMusicBackend(
      linuxIgpuCompactCtrl,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    final linuxIgpuCompactTask = await linuxIgpuCompactBackend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    await linuxIgpuCompactBackend.watchTask(linuxIgpuCompactTask.id).last;
    expect(lastStartArgs?['streamLayers'], isFalse);
    expect(lastStartArgs?['vaeChunk'], 384);
    expect(lastStartArgs?['keepWarm'], isFalse);
    await linuxIgpuCompactBackend.dispose();

    final ip14Ctrl = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'ios',
        arch: 'arm64',
        cpuModel: 'iPhone14,7',
        gpuName: 'Apple A15 GPU',
        ramGb: 5.8,
        freeDiskGb: 40.0,
        availableMemoryMb: 2800.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await ip14Ctrl.inspectDiskState();
    await ip14Ctrl.probeHardware();
    await ip14Ctrl.selectBundle('candidate_1_quality_first');
    expect(ip14Ctrl.fastMode, isTrue);
    final ip14Backend = LocalOnDeviceMusicBackend(
      ip14Ctrl,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    final ip14Task = await ip14Backend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    await ip14Backend.watchTask(ip14Task.id).last;
    expect(lastStartArgs?['streamLayers'], isTrue);
    expect(lastStartArgs?['streamGroupSize'], 2);
    expect(lastStartArgs?['inferenceSteps'], 20);
    await ip14Backend.dispose();

    final androidLowAvailCtrl = LocalAiController(
      manager: manager,
      initialManifest: fakeManifest,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'android',
        arch: 'arm64-v8a',
        cpuModel: 'Snapdragon 8 Gen 3',
        gpuName: 'Adreno 750',
        ramGb: 12.0,
        freeDiskGb: 40.0,
        availableMemoryMb: 2000.0,
        vulkanAvailable: true,
        isIntegratedGpu: true,
        nativeEngineAvailable: true,
      ),
      engineCheckFn: () async => true,
    );
    await androidLowAvailCtrl.inspectDiskState();
    await androidLowAvailCtrl.probeHardware();
    await androidLowAvailCtrl.selectBundle('candidate_1_quality_first');
    final androidLowAvailBackend = LocalOnDeviceMusicBackend(
      androidLowAvailCtrl,
      channel: LocalAiNativeChannel.instance,
      outputDirProvider: () async => tmp,
    );
    final androidLowAvailTask = await androidLowAvailBackend.singOriginal(heritageId: 'local_co_ban', duration: 30);
    await androidLowAvailBackend.watchTask(androidLowAvailTask.id).last;
    expect(lastStartArgs?['streamLayers'], isTrue);
    await androidLowAvailBackend.dispose();

    final nullTuneEmptyLyrics = LocalHeritagePresets.buildLocalPrompt(
      tune: null,
      kind: 'cover',
      vocal: 'Nữ',
      tempo: 'Vừa',
      srcAudioPath: '${tmp.path}/src.wav',
    );
    expect(nullTuneEmptyLyrics.lyrics, '[Instrumental]');
    expect(nullTuneEmptyLyrics.vocalLanguage, 'unknown');

    final instTuneWithLyrics = LocalHeritagePresets.buildLocalPrompt(
      tune: LocalHeritagePresets.defaultTunes.last,
      kind: 'sing_new_lyrics',
      vocal: 'Nữ',
      tempo: 'Vừa',
      customLyrics: 'Câu hò mái nhì',
    );
    expect(instTuneWithLyrics.vocalLanguage, 'vi');
    expect(instTuneWithLyrics.lyrics, 'Câu hò mái nhì');
  });
}
