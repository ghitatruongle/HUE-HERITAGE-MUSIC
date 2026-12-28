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
import 'package:hue_heritage_music/models/heritage_item.dart';
import 'package:hue_heritage_music/models/music_task.dart';
import 'package:hue_heritage_music/screens/creation/creation_screen.dart';
import 'package:hue_heritage_music/screens/creation/task_result_card.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/feature_flags_provider.dart';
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

class _ResilientMockAdapter implements HttpClientAdapter {
  final Map<String, List<int>> filesByUrl;
  final Map<String, String> etagsByUrl;
  final Map<String, int> failCountRemaining;
  final Map<String, String> wrongContentRangeOnce;
  final List<Map<String, dynamic>> requests = [];

  _ResilientMockAdapter({
    required this.filesByUrl,
    this.etagsByUrl = const {},
    Map<String, int>? failCountRemaining,
    Map<String, String>? wrongContentRangeOnce,
  })  : failCountRemaining = failCountRemaining ?? {},
        wrongContentRangeOnce = wrongContentRangeOnce ?? {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requests.add({
      'url': url,
      'headers': Map<String, dynamic>.from(options.headers),
    });

    final remFail = failCountRemaining[url] ?? 0;
    if (remFail > 0) {
      failCountRemaining[url] = remFail - 1;
      return ResponseBody.fromString(
        'temporary error',
        503,
        headers: {Headers.contentTypeHeader: ['text/plain']},
      );
    }

    final payload = filesByUrl[url];
    if (payload == null) {
      return ResponseBody.fromString(
        'not found',
        404,
        headers: {Headers.contentTypeHeader: ['text/plain']},
      );
    }

    final etag = etagsByUrl[url];
    final range = options.headers['Range']?.toString() ?? '';
    final ifRange = options.headers['If-Range']?.toString() ?? '';
    final baseHeaders = <String, List<String>>{
      if (etag != null && etag.isNotEmpty) 'etag': [etag],
    };

    if (range.startsWith('bytes=') && (etag == null || ifRange.isEmpty || ifRange == etag)) {
      final start = int.tryParse(range.substring(6).split('-').first) ?? 0;
      if (wrongContentRangeOnce.containsKey(url)) {
        final badRange = wrongContentRangeOnce.remove(url)!;
        final stream = Stream<Uint8List>.value(Uint8List.fromList(payload));
        return ResponseBody(
          stream,
          206,
          headers: {
            ...baseHeaders,
            'content-range': [badRange],
          },
        );
      }
      if (start >= payload.length) {
        return ResponseBody.fromString('', 416, headers: baseHeaders);
      }
      final slice = payload.sublist(start);
      return ResponseBody(
        _chunkedStream(slice),
        206,
        headers: {
          ...baseHeaders,
          'content-range': ['bytes $start-${payload.length - 1}/${payload.length}'],
        },
      );
    }

    return ResponseBody(
      _chunkedStream(payload),
      200,
      headers: baseHeaders,
    );
  }

  Stream<Uint8List> _chunkedStream(List<int> data) async* {
    const chunkSize = 1024;
    for (var i = 0; i < data.length; i += chunkSize) {
      final end = (i + chunkSize < data.length) ? i + chunkSize : data.length;
      yield Uint8List.fromList(data.sublist(i, end));
    }
  }

  @override
  void close({bool force = false}) {}
}

class _StubRemoteAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '[]',
      200,
      headers: {Headers.contentTypeHeader: ['application/json']},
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
    LocalAiNativeChannel.instance.resetIdleLockCount();
  });

  test('Manifest persists across restarts and supports multi-model non-3-file SHA256 sharing', () async {
    final tmp = Directory.systemTemp.createTempSync('ghm_t5_multi_');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final vaeBytes = Uint8List.fromList(List<int>.generate(256, (i) => i & 0xff));
    final teBytes = Uint8List.fromList(List<int>.generate(256, (i) => (i + 3) & 0xff));
    final ditPrevBytes = Uint8List.fromList(List<int>.generate(512, (i) => (i * 5) & 0xff));
    final ditV1Bytes = Uint8List.fromList(List<int>.generate(512, (i) => (i * 7) & 0xff));
    final auxV1Bytes = Uint8List.fromList(List<int>.generate(128, (i) => (i * 11) & 0xff));

    final vaeSha = sha256.convert(vaeBytes).toString();
    final teSha = sha256.convert(teBytes).toString();
    final ditPrevSha = sha256.convert(ditPrevBytes).toString();
    final ditV1Sha = sha256.convert(ditV1Bytes).toString();
    final auxV1Sha = sha256.convert(auxV1Bytes).toString();

    final mPrev = LocalModelManifest.fromModelInfoJson(
      {
        'repo_id': 'test/GHM_V1_Preview-GGUF',
        'version': 'preview',
        'model_id': 'ghm_v1_preview',
        'model_name': 'GHM V1 Preview',
        'artifacts': {
          'vae_bf16': {'path': 'vae/vae-BF16.gguf', 'bytes': vaeBytes.length, 'mib': 0.01, 'sha256': vaeSha},
          'te_q5': {'path': 'text_encoder/te-Q5.gguf', 'bytes': teBytes.length, 'mib': 0.01, 'sha256': teSha},
          'dit_prev': {'path': 'dit/prev-Q5_K_M.gguf', 'bytes': ditPrevBytes.length, 'mib': 0.01, 'sha256': ditPrevSha},
        },
        'recommended_bundles': {
          'prev_q5': {
            'dit': 'dit/prev-Q5_K_M.gguf',
            'text_encoder': 'text_encoder/te-Q5.gguf',
            'vae': 'vae/vae-BF16.gguf',
            'total_mib': 1.0,
            'total_gib': 0.001,
          },
        },
      },
      resolveBaseUrlOverride: 'https://primary.local/prev',
    );

    final mV1 = LocalModelManifest.fromModelInfoJson(
      {
        'repo_id': 'test/GHM_V1-GGUF',
        'version': 'v1',
        'model_id': 'ghm_v1',
        'model_name': 'GHM V1',
        'artifacts': {
          'vae_v1': {'path': 'vae/vae-v1-alias.gguf', 'bytes': vaeBytes.length, 'mib': 0.01, 'sha256': vaeSha, 'shared': true},
          'te_v1': {'path': 'text_encoder/te-v1-alias.gguf', 'bytes': teBytes.length, 'mib': 0.01, 'sha256': teSha, 'shared': true},
          'dit_v1': {'path': 'dit/v1-Q5_K_M.gguf', 'bytes': ditV1Bytes.length, 'mib': 0.01, 'sha256': ditV1Sha},
          'aux_v1': {'path': 'aux/guide.bin', 'bytes': auxV1Bytes.length, 'mib': 0.01, 'sha256': auxV1Sha, 'shared': false},
        },
        'recommended_bundles': {
          'v1_q5_plus': {
            'dit': 'dit/v1-Q5_K_M.gguf',
            'text_encoder': 'text_encoder/te-v1-alias.gguf',
            'vae': 'vae/vae-v1-alias.gguf',
            'artifacts': ['vae/vae-v1-alias.gguf', 'text_encoder/te-v1-alias.gguf', 'dit/v1-Q5_K_M.gguf', 'aux/guide.bin'],
            'total_mib': 1.2,
            'total_gib': 0.002,
          },
        },
      },
      resolveBaseUrlOverride: 'https://primary.local/v1',
    );

    final merged = mPrev.mergeWith(mV1);
    expect(merged.availableModelIds, ['ghm_v1_preview', 'ghm_v1']);
    expect(merged.artifactsForBundle(merged.bundleById('v1_q5_plus')!).length, 4);

    final adapter = _ResilientMockAdapter(
      filesByUrl: {
        'https://primary.local/prev/vae/vae-BF16.gguf': vaeBytes,
        'https://primary.local/prev/text_encoder/te-Q5.gguf': teBytes,
        'https://primary.local/prev/dit/prev-Q5_K_M.gguf': ditPrevBytes,
        'https://primary.local/v1/dit/v1-Q5_K_M.gguf': ditV1Bytes,
        'https://primary.local/v1/aux/guide.bin': auxV1Bytes,
      },
    );

    final manager = LocalModelManager(
      rootDirProvider: () async => tmp,
      dio: Dio()..httpClientAdapter = adapter,
      excludeBackupHook: (_) async => true,
      retryBaseDelay: Duration.zero,
    );

    await manager.saveCachedManifest(merged);
    final loadedCache = await manager.loadCachedManifest();
    expect(loadedCache, isNotNull);
    expect(loadedCache!.bundleById('v1_q5_plus'), isNotNull);

    final ctrl = LocalAiController(
      manager: manager,
      engineCheckFn: () async => true,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'macos',
        arch: 'arm64',
        cpuModel: 'Apple M4',
        gpuName: 'Apple M4',
        ramGb: 18.0,
        freeDiskGb: 40.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
    );
    await ctrl.load();
    expect(ctrl.manifest.bundleById('v1_q5_plus'), isNotNull);

    final prevPaths = await manager.downloadBundle(merged, 'prev_q5', onProgress: (_) {});
    final v1Paths = await manager.downloadBundle(merged, 'v1_q5_plus', onProgress: (_) {});
    expect(v1Paths.vaePath, prevPaths.vaePath);
    expect(v1Paths.textEncoderPath, prevPaths.textEncoderPath);
    expect(v1Paths.ditPath.contains('models${Platform.pathSeparator}ghm_v1${Platform.pathSeparator}'), isTrue);
    expect(v1Paths.allPaths.length, 4);

    final sharedPart = File('${tmp.path}/.partial/sha_${vaeSha.substring(0, 24)}.part');
    sharedPart.parent.createSync(recursive: true);
    sharedPart.writeAsBytesSync([1, 2, 3]);

    final v1DitPart = File('${tmp.path}/.partial/sha_${ditV1Sha.substring(0, 24)}.part');
    v1DitPart.writeAsBytesSync([4, 5, 6]);

    await manager.deleteBundle(merged, 'prev_q5');
    expect(File(prevPaths.ditPath).existsSync(), isFalse);
    expect(File(v1Paths.vaePath).existsSync(), isTrue);
    expect(File(v1Paths.textEncoderPath).existsSync(), isTrue);
    expect(sharedPart.existsSync(), isTrue);
    expect(File(v1Paths.ditPath).existsSync(), isTrue);

    await manager.deleteBundle(merged, 'v1_q5_plus');
    expect(File(v1Paths.ditPath).existsSync(), isFalse);
    expect(File(v1Paths.vaePath).existsSync(), isFalse);
    expect(sharedPart.existsSync(), isFalse);
  });

  test('LocalModelManager retries with If-Range, handles bad Content-Range, falls back to mirror, and reports speed', () async {
    final tmp = Directory.systemTemp.createTempSync('ghm_t5_retry_');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final vaeBytes = Uint8List.fromList(List<int>.generate(4096, (i) => (i * 3) & 0xff));
    final vaeSha = sha256.convert(vaeBytes).toString();
    final teBytes = Uint8List.fromList(List<int>.generate(2048, (i) => (i * 5) & 0xff));
    final teSha = sha256.convert(teBytes).toString();
    final ditBytes = Uint8List.fromList(List<int>.generate(4096, (i) => (i * 9) & 0xff));
    final ditSha = sha256.convert(ditBytes).toString();

    final adapter = _ResilientMockAdapter(
      filesByUrl: {
        'https://mirror1.local/dit/model.gguf': ditBytes,
        'https://primary.local/vae/vae.gguf': vaeBytes,
        'https://primary.local/te/te.gguf': teBytes,
      },
      etagsByUrl: {
        'https://primary.local/vae/vae.gguf': '"etag-vae-1"',
      },
      failCountRemaining: {
        'https://primary.local/vae/vae.gguf': 2,
        'https://primary.local/dit/model.gguf': 3,
      },
      wrongContentRangeOnce: {
        'https://primary.local/vae/vae.gguf': 'bytes 99-4095/4096',
      },
    );

    final manifest = LocalModelManifest.fromModelInfoJson(
      {
        'repo_id': 'test/repo',
        'version': 'v1',
        'mirror_base_urls': ['https://mirror1.local'],
        'artifacts': {
          'vae': {'path': 'vae/vae.gguf', 'bytes': vaeBytes.length, 'mib': 0.01, 'sha256': vaeSha},
          'te': {'path': 'te/te.gguf', 'bytes': teBytes.length, 'mib': 0.01, 'sha256': teSha},
          'dit': {'path': 'dit/model.gguf', 'bytes': ditBytes.length, 'mib': 0.01, 'sha256': ditSha},
        },
        'recommended_bundles': {
          'b1': {
            'dit': 'dit/model.gguf',
            'text_encoder': 'te/te.gguf',
            'vae': 'vae/vae.gguf',
            'total_mib': 1.0,
            'total_gib': 0.001,
          },
        },
      },
      resolveBaseUrlOverride: 'https://primary.local',
    );

    final manager = LocalModelManager(
      rootDirProvider: () async => tmp,
      dio: Dio()..httpClientAdapter = adapter,
      excludeBackupHook: (_) async => true,
      maxRetries: 2,
      retryBaseDelay: Duration.zero,
    );

    final vaePart = File('${tmp.path}/.partial/sha_${vaeSha.substring(0, 24)}.part');
    vaePart.parent.createSync(recursive: true);
    vaePart.writeAsBytesSync(vaeBytes.sublist(0, 512));
    File('${vaePart.path}.etag').writeAsStringSync('"etag-vae-1"');

    final progressEvents = <LocalDownloadProgress>[];
    final paths = await manager.downloadBundle(
      manifest,
      'b1',
      onProgress: progressEvents.add,
    );

    expect(File(paths.vaePath).readAsBytesSync(), vaeBytes);
    expect(File(paths.textEncoderPath).readAsBytesSync(), teBytes);
    expect(File(paths.ditPath).readAsBytesSync(), ditBytes);
    expect(
      adapter.requests.any(
        (r) =>
            r['url'] == 'https://primary.local/vae/vae.gguf' &&
            (r['headers'] as Map)['If-Range'] == '"etag-vae-1"' &&
            (r['headers'] as Map)['Range'] == 'bytes=512-',
      ),
      isTrue,
    );
    expect(
      adapter.requests.any((r) => r['url'] == 'https://mirror1.local/dit/model.gguf'),
      isTrue,
    );
    expect(progressEvents.any((p) => p.verifyingChecksum), isTrue);
    expect(File('${vaePart.path}.etag').existsSync(), isFalse);
    final changed = List<int>.from(vaeBytes);
    changed[0] ^= 1;
    await File(paths.vaePath).writeAsBytes(changed,flush:true);
    expect(await manager.resolveInstalledPaths(manifest,'b1'),isNull);
    final repaired = await manager.downloadBundle(manifest,'b1',onProgress: progressEvents.add);
    expect(File(repaired.vaePath).readAsBytesSync(),vaeBytes);
  });

  test('LocalModelManager supports cancelling during SHA256 verification', () async {
    final tmp = Directory.systemTemp.createTempSync('ghm_t5_shacancel_');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final bigBytes = Uint8List(4 * 1024 * 1024);
    final sha = sha256.convert(bigBytes).toString();
    final manifest = LocalModelManifest.fromModelInfoJson(
      {
        'repo_id': 'test/repo',
        'version': 'v1',
        'artifacts': {
          'dit': {'path': 'dit/big.gguf', 'bytes': bigBytes.length, 'mib': 4.0, 'sha256': sha},
        },
        'recommended_bundles': {
          'solo_big': {
            'dit': 'dit/big.gguf',
            'artifacts': ['dit/big.gguf'],
            'total_mib': 4.0,
            'total_gib': 0.004,
          },
        },
      },
      resolveBaseUrlOverride: 'https://primary.local',
    );

    final partFile = File('${tmp.path}/.partial/sha_${sha.substring(0, 24)}.part');
    partFile.parent.createSync(recursive: true);
    partFile.writeAsBytesSync(bigBytes);

    final manager = LocalModelManager(
      rootDirProvider: () async => tmp,
      dio: Dio()..httpClientAdapter = _ResilientMockAdapter(filesByUrl: const {}),
      excludeBackupHook: (_) async => true,
      retryBaseDelay: Duration.zero,
    );

    final cancelToken = CancelToken();
    await expectLater(
      () => manager.downloadBundle(
        manifest,
        'solo_big',
        cancelToken: cancelToken,
        onProgress: (p) {
          if (p.verifyingChecksum && !cancelToken.isCancelled) {
            cancelToken.cancel('user_stop');
          }
        },
      ),
      throwsA(isA<DioException>().having((e) => e.type, 'type', DioExceptionType.cancel)),
    );
  });

  test('LocalAiNativeChannel ref-counts idle timer and controller releases cache on switch', () async {
    final idleCalls = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.ghita.hueheritagemusic/local_ai'),
      (call) async {
        if (call.method == 'setIdleTimerDisabled') {
          idleCalls.add((call.arguments as Map)['disabled'] == true);
          return true;
        }
        return true;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.ghita.hueheritagemusic/local_ai'),
        null,
      );
    });

    final ch = LocalAiNativeChannel.instance;
    ch.resetIdleLockCount();
    await ch.setIdleTimerDisabled(true);
    await ch.setIdleTimerDisabled(true);
    await ch.setIdleTimerDisabled(false);
    await ch.setIdleTimerDisabled(false);
    expect(idleCalls, [true, false]);

    var releaseCalls = 0;
    final ctrl = LocalAiController(
      engineCheckFn: () async => true,
      releaseCacheFn: () async {
        releaseCalls++;
        return true;
      },
      probeFn: () async => evaluateHardwareCapability(
        osName: 'macos',
        arch: 'arm64',
        cpuModel: 'Apple M4',
        gpuName: 'Apple M4',
        ramGb: 18.0,
        freeDiskGb: 40.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
    );
    await ctrl.probeHardware();
    await ctrl.setMode(MusicBackendKind.localOnDevice);
    await ctrl.setMode(MusicBackendKind.remoteServer);
    expect(releaseCalls, 1);
    await ctrl.selectBundle('candidate_2_compact_speed');
    expect(releaseCalls, 2);
  });

  test('LocalHeritagePresets fixes vocal contradiction, expands Nha Nhac, neutral mode, metas, and 78s cap', () {
    final emptyLyricsVocal = LocalHeritagePresets.buildLocalPrompt(
      tune: HeritageItem(
        id: 'x',
        title: 'Blank',
        type: 'Ca Huế',
        genre: 'Ca Huế',
        artist: '',
        lyrics: '',
        lyricsWithOrnaments: '',
        sha256: 'x',
        size: 0,
        createdAt: '',
        hasAudio: false,
      ),
      kind: 'sing_original',
      vocal: 'Nữ',
      tempo: 'Vừa',
    );
    expect(emptyLyricsVocal.lyrics, '[Instrumental]');
    expect(emptyLyricsVocal.caption.startsWith('hue_heritage_vocal'), isFalse);
    expect(emptyLyricsVocal.vocalLanguage, 'unknown');

    final nguTuyet = LocalHeritagePresets.buildLocalPrompt(
      tune: HeritageItem(
        id: 'nt',
        title: 'Ngũ Tuyệt Cung Đình',
        type: 'Hòa tấu',
        genre: 'Khí nhạc',
        artist: '',
        isInstrumental: true,
        sha256: 'nt',
        size: 0,
        createdAt: '',
        hasAudio: false,
      ),
      kind: 'sing_original',
      vocal: 'Không lời',
      tempo: 'Vừa',
    );
    expect(nguTuyet.caption.startsWith('hue_heritage_nha_nhac'), isTrue);

    final neutral = LocalHeritagePresets.buildLocalPrompt(
      tune: LocalHeritagePresets.defaultTunes.first,
      kind: 'sing_new_lyrics',
      vocal: 'Nam',
      tempo: 'Nhanh',
      style: 'acoustic ballad',
      customLyrics: 'Hello world',
      styleMode: 'neutral',
      vocalLanguage: 'en',
      bpm: 96,
      keyscale: 'D minor',
      timesignature: '3/4',
      srcAudioPath: '/tmp/in.wav',
      durationSeconds: 120,
    );
    expect(neutral.caption.contains('hue_heritage_'), isFalse);
    expect(neutral.vocalLanguage, 'en');
    expect(neutral.bpm, 96);
    expect(neutral.keyscale, 'D minor');
    expect(neutral.timesignature, '3/4');
    expect(neutral.durationSec, 78.0);
  });

  test('LocalCreationEntry persists modelId, quant, and seed', () {
    final now = DateTime.utc(2026, 12, 20, 12, 0);
    final entry = LocalCreationEntry(
      id: 'c1',
      title: 'Test Track',
      filePath: '/tmp/c1.wav',
      durationSec: 30,
      createdAt: now,
      sizeBytes: 1024,
      modelId: 'ghm_v1',
      quant: 'Q5_K_M',
      seed: 42,
    );
    final decoded = LocalCreationEntry.fromJson(jsonDecode(jsonEncode(entry.toJson())) as Map<String, dynamic>);
    expect(decoded.modelId, 'ghm_v1');
    expect(decoded.quant, 'Q5_K_M');
    expect(decoded.seed, 42);
    final item = decoded.toHeritageItem();
    expect(item.artist, contains('GHM V1'));
    expect(item.artist, contains('Q5_K_M'));
    expect(item.notes, contains('seed 42'));
  });

  testWidgets('TaskResultCard localizes text_encoding and vae_encoding phases cleanly at 320px', (tester) async {
    const vi = AppStrings('vi');
    const en = AppStrings('en');
    expect(vi.taskNotice('text_encoding'), contains('Text Encoder'));
    expect(en.taskNotice('vae_encoding'), contains('VAE'));

    final server = ServerConfig();
    await server.load();
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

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
                  id: 'enc1',
                  kind: 'cover',
                  status: 'running',
                  reason: 'text_encoding',
                  info: 'text_encoding',
                  progress: 0.11,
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
    expect(find.textContaining('Text Encoder'), findsOneWidget);
    expect(find.textContaining('ETA'), findsNothing);
    expect(find.textContaining('Còn ~'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CreationScreen allows Local AI during maintenance and renders style/language controls cleanly', (tester) async {
    const s = AppStrings('vi');
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _StubRemoteAdapter();

    final auth = AuthService();
    await auth.save(token: 'tok-u', username: 'listener', role: 'user');

    final flags = FeatureFlagsProvider()..applyLocal(creationEnabled: false);
    final localAi = LocalAiController(
      engineCheckFn: () async => true,
      probeFn: () async => evaluateHardwareCapability(
        osName: 'macos',
        arch: 'arm64',
        cpuModel: 'Apple M4',
        gpuName: 'Apple M4',
        ramGb: 18.0,
        freeDiskGb: 40.0,
        metalSupported: true,
        nativeEngineAvailable: true,
      ),
    );
    await localAi.probeHardware();
    await localAi.setMode(MusicBackendKind.localOnDevice);

    for (final size in const [Size(320, 640), Size(1280, 800)]) {
      for (final dark in const [false, true]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ServerConfig>.value(value: server),
              ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
              ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
              ChangeNotifierProvider<AuthService>.value(value: auth),
              ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
              ChangeNotifierProvider<FeatureFlagsProvider>.value(value: flags),
              ChangeNotifierProvider<LocalAiController>.value(value: localAi),
              Provider<LocalOnDeviceMusicBackend>(
                create: (_) => LocalOnDeviceMusicBackend(localAi),
                dispose: (_, b) => unawaited(b.dispose()),
              ),
            ],
            child: MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              home: CreationScreen(key: ValueKey('t5_${size.width}_$dark')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(s.coverSourceSectionTitle), findsOneWidget);
        final listScroll = find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first;
        await tester.scrollUntilVisible(
          find.text(s.creationStyleHue),
          200,
          scrollable: listScroll,
        );
        expect(find.text(s.creationStyleHue), findsOneWidget);
        expect(find.text(s.creationStyleNeutral), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });
}
