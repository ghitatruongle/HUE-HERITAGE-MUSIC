import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/api/api_client.dart';
import 'package:hue_heritage_music/core/localization/about_content.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/models/lesson.dart';
import 'package:hue_heritage_music/screens/about/about_editor_dialog.dart';
import 'package:hue_heritage_music/screens/about/about_screen.dart';
import 'package:hue_heritage_music/screens/creation/colab_screen.dart';
import 'package:hue_heritage_music/screens/history/history_screen.dart';
import 'package:hue_heritage_music/screens/home/home_screen.dart';
import 'package:hue_heritage_music/screens/settings/settings_screen.dart';
import 'package:hue_heritage_music/services/about_content_provider.dart';
import 'package:hue_heritage_music/services/audio_wav_utils.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/feature_flags_provider.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/legacy_import.dart';
import 'package:hue_heritage_music/services/local_ai/local_creations_store.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/session_media.dart';
import 'package:hue_heritage_music/services/theme_provider.dart';
import 'package:hue_heritage_music/widgets/audio_player_bar.dart';
import 'package:hue_heritage_music/widgets/media_visibility.dart';
import 'package:hue_heritage_music/widgets/server_onboarding_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FnAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handle;
  _FnAdapter(this.handle);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handle(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object data, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    FlutterSecureStorage.setMockInitialValues({});
    const connChannel = MethodChannel('dev.fluttercommunity.plus/connectivity');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      connChannel,
      (call) async => <String>['wifi'],
    );
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathChannel,
      (call) async => Directory.systemTemp.path,
    );
    const audioChannel = MethodChannel('com.ryanheise.just_audio.methods');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      audioChannel,
      (call) async => <String, dynamic>{},
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('Item 01: session origin binding rejects cross-scheme/port/host tokens and detaches on switch', () async {
    expect(ServerConfig.originOf('https://srv.invalid'), 'https://srv.invalid:443');
    expect(ServerConfig.originOf('http://srv.invalid:8000/api'), 'http://srv.invalid:8000');
    expect(ServerConfig.originOf('http://srv.invalid:8001'), 'http://srv.invalid:8001');
    expect(ServerConfig.normalize('ftp://srv.invalid'), '');
    expect(ServerConfig.normalize('http://bad host:8000'), '');
    expect(ServerConfig.normalize('http://'), '');

    final config = ServerConfig();
    await config.saveServerUrl('https://alpha.invalid:8443');
    final auth = AuthService();
    await auth.save(
      token: 'secret-alpha-tok',
      username: 'staff1',
      role: 'worker',
      serverUrl: config.baseUrl,
    );

    final capturedAuth = <String?>[];
    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      capturedAuth.add(o.headers['Authorization']?.toString());
      return _jsonBody({'ok': true});
    });

    await config.api.dio.get('/api/about');
    expect(capturedAuth.last, 'Bearer secret-alpha-tok');

    await config.api.dio.get('http://alpha.invalid:8443/api/about');
    expect(capturedAuth.last, isNull);

    await config.api.dio.get('https://alpha.invalid:9443/api/about');
    expect(capturedAuth.last, isNull);

    await config.api.dio.get('https://beta.invalid:8443/api/about');
    expect(capturedAuth.last, isNull);

    final staleClient = config.api.dio;
    final switched = await config.saveServerUrl('https://beta.invalid:8443');
    expect(switched, isTrue);
    expect(auth.isLoggedIn, isFalse);
    expect(AuthService.currentToken, isNull);

    await expectLater(staleClient.get('/api/about'), throwsA(isA<DioException>()));

    final betaAuth = <String?>[];
    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      betaAuth.add(o.headers['Authorization']?.toString());
      return _jsonBody({'ok': true});
    });
    await config.api.dio.get('/api/about');
    expect(betaAuth.single, isNull);
  });

  testWidgets('Item 02: switching server A -> B -> A preserves persisted history in both scopes', (tester) async {
    final config = ServerConfig();
    final auth = AuthService();
    final history = HistoryService();
    final store = LocalCreationsStore();
    await config.saveServerUrl('https://server-a.invalid');
    await auth.save(token: 'tok-b', username: 'worker1', role: 'worker', serverUrl: 'https://server-b.invalid');

    await history.selectAccount('https://server-b.invalid', 'worker1');
    await history.add(HistoryEntry(
      id: 'b-item-1',
      kind: 'practice',
      title: 'Bài ở B',
      status: 'done',
      at: DateTime.now(),
    ));

    await history.selectAccount('https://server-a.invalid', 'worker1');
    await history.add(HistoryEntry(
      id: 'a-item-1',
      kind: 'practice',
      title: 'Bài ở A',
      status: 'done',
      at: DateTime.now(),
    ));

    config.api.dio.httpClientAdapter = _FnAdapter((o) async => _jsonBody({'items': []}));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<HistoryService>.value(value: history),
          ChangeNotifierProvider<LocalCreationsStore>.value(value: store),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
          ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
          ChangeNotifierProvider<FeatureFlagsProvider>(create: (_) => FeatureFlagsProvider()),
          ChangeNotifierProvider<AboutContentProvider>(create: (_) => AboutContentProvider()),
          ChangeNotifierProvider<SessionMedia>(create: (_) => SessionMedia()),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();

    await auth.save(token: 'tok-b2', username: 'worker1', role: 'worker', serverUrl: 'https://server-b.invalid');
    await config.saveServerUrl('https://server-b.invalid');
    config.api.dio.httpClientAdapter = _FnAdapter((o) async => _jsonBody({'items': []}));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final checkB = HistoryService();
    await checkB.selectAccount('https://server-b.invalid', 'worker1');
    expect(checkB.entries.map((e) => e.id), contains('b-item-1'));

    final checkA = HistoryService();
    await checkA.selectAccount('https://server-a.invalid', 'worker1');
    expect(checkA.entries.map((e) => e.id), contains('a-item-1'));
    await tester.pumpWidget(const SizedBox());
  });

  test('Item 03: legacy 0.0.8 history and local AI creations import non-destructively and idempotently', () async {
    final temp = Directory.systemTemp.createTempSync('hhm-legacy-test');
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathChannel,
      (call) async => temp.path,
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        pathChannel,
        (call) async => Directory.systemTemp.path,
      );
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    final legacyDir = Directory('${temp.path}/local_ai_outputs')..createSync(recursive: true);
    final legacyWav = File('${legacyDir.path}/legacy_song.wav')
      ..writeAsBytesSync(AudioWavUtils.ensureWavBytes(Uint8List(32000)));

    SharedPreferences.setMockInitialValues({
      'task_history': jsonEncode([
        {
          'id': 'old-h1',
          'kind': 'practice',
          'title': 'Nam Ai cũ',
          'status': 'done',
          'at': '2026-11-01T10:00:00.000',
        },
      ]),
      'local_ai_creations_v1': jsonEncode([
        {
          'id': 'legacy_song',
          'title': 'Bản nhạc cũ',
          'filePath': legacyWav.path,
          'createdAt': '2026-11-01T10:00:00.000',
        },
      ]),
    });

    const host = 'https://srv.invalid';
    final history = HistoryService();
    final store = LocalCreationsStore();
    await LegacyImport.captureUpgradeSession(host, 'alice');
    await LegacyImport.captureUpgradeSession(host, 'bob');
    Future<void> select(String url, String? name, {bool verified = true}) async {
      await history.selectAccount(url, name, verified: verified);
      await store.selectAccount(url, name, verified: verified);
    }
    Future<void> blocked() async {
      expect(history.hasLegacyData, isFalse);
      expect(store.hasLegacyData, isFalse);
      expect(await history.importLegacyData(), 0);
      expect(await store.importLegacyData(), 0);
      expect(history.entries, isEmpty);
      expect(store.entries, isEmpty);
    }
    await select(host, 'alice', verified: false);
    await blocked();
    await select(host, 'bob');
    await blocked();
    await select(host, 'alice');
    final importing = store.importLegacyData();
    final importingHistory = history.importLegacyData();
    await select(host, 'bob');
    expect(await importing, 0);
    expect(await importingHistory, 0);
    await blocked();
    await select(host, 'alice');

    expect(history.hasLegacyData, isTrue);
    expect(history.legacyCount, 1);
    expect(history.entries, isEmpty);
    expect(store.hasLegacyData, isTrue);
    expect(store.legacyCount, 1);
    expect(store.entries, isEmpty);

    expect(await history.importLegacyData(), 1);
    expect(await history.importLegacyData(), 0);
    expect(history.entries, hasLength(1));
    expect(history.hasLegacyData, isFalse);

    expect(await store.importLegacyData(), 1);
    expect(await store.importLegacyData(), 0);
    expect(store.entries, hasLength(1));
    expect(store.hasLegacyData, isFalse);
    expect(legacyWav.existsSync(), isTrue);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('task_history'), isNotNull);
    expect(prefs.getString('local_ai_creations_v1'), isNotNull);

    for (final user in ['bob', null]) {
      await select(host, user);
      await blocked();
    }
    await select('https://other.invalid', 'alice');
    await blocked();
    await select(host, 'alice');
    expect(history.entries.single.id, 'old-h1');
    expect(store.entries.single.id, 'legacy_song');
    expect(history.hasLegacyData || store.hasLegacyData, isFalse);
    expect(legacyWav.existsSync(), isTrue);
  });

  test('Unattributed legacy data cannot be claimed by a later login', () async {
    const host = 'https://srv.invalid';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('task_history', jsonEncode([
      HistoryEntry(id: 'a', kind: 'practice', title: 'a', status: 'done', at: DateTime(2025)).toJson(),
    ]));
    await LegacyImport.captureUpgradeSession(host, null);
    await LegacyImport.captureUpgradeSession(host, 'later');
    final history = HistoryService();
    await history.selectAccount(host, 'later', verified: true);
    expect(history.hasLegacyData, isFalse);
    expect(await history.importLegacyData(), 0);
    expect(prefs.getString('task_history'), isNotNull);
  });

  test('Legacy history counts only retained items and resumes after capacity is available', () async {
    const host = 'https://srv.invalid';
    const user = 'original';
    HistoryEntry make(String id, int year) =>
        HistoryEntry(id: id, kind: 'practice', title: id, status: 'done', at: DateTime(year));
    final prefs = await SharedPreferences.getInstance();
    final legacy = jsonEncode([make('a', 2024).toJson(), make('b', 2025).toJson()]);
    await prefs.setString('task_history', legacy);
    await LegacyImport.captureUpgradeSession(host, user);
    final scope = LegacyImport.scope(host, user);
    await prefs.setString('history_$scope', jsonEncode([
      for (int i = 0; i < 200; i++) make('item-$i', 2026).toJson(),
    ]));
    final history = HistoryService();
    await history.selectAccount(host, user, verified: true);
    expect(history.legacyFull, isTrue);
    expect(await history.importLegacyData(), 0);
    expect(history.legacyCount, 2);
    await history.remove('item-0');
    expect(await history.importLegacyData(), 1);
    expect(history.entries, hasLength(200));
    expect(history.legacyCount, 1);
    final reopened = HistoryService();
    await reopened.selectAccount(host, user, verified: true);
    expect(reopened.legacyFull, isTrue);
    expect(reopened.legacyCount, 1);
    await reopened.remove('item-1');
    expect(await reopened.importLegacyData(), 1);
    expect(reopened.entries.map((e) => e.id), containsAll(['a', 'b', 'item-199']));
    expect(reopened.entries, hasLength(200));
    expect(reopened.hasLegacyData, isFalse);
    expect(prefs.getString('task_history'), legacy);
  });

  testWidgets('Item 04: AboutEditorDialog diffs payload and handles 409 conflict without losing draft', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final config = ServerConfig();
    await config.saveServerUrl('https://about-c.invalid');
    final auth = AuthService();
    await auth.save(token: 'tok-w', username: 'worker1', role: 'worker', serverUrl: config.baseUrl);
    final provider = AboutContentProvider();

    Map<String, dynamic>? lastPatch;
    var conflictOnce = true;
    final baseEntry = {
      'id': 'court',
      'topic': 'traditions',
      'sort_order': 1,
      'index_label': '01',
      'title_vi': 'Tên ban đầu',
      'summary_vi': 'Tóm tắt gốc',
      'motif': 'gate',
      'accent_index': 0,
      'version': 1,
      'is_builtin': true,
    };
    final serverCurrent = {
      ...baseEntry,
      'title_vi': 'Tên từ người khác',
      'version': 2,
    };

    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      if (o.method == 'GET' && o.path == '/api/about') {
        return _jsonBody({
          'traditions': [serverCurrent],
          'instruments': [],
          'artisans': [],
          'max_image_bytes': 1024 * 1024,
        });
      }
      if (o.method == 'PATCH' && o.path == '/api/about/court') {
        lastPatch = Map<String, dynamic>.from(o.data as Map);
        if (conflictOnce) {
          conflictOnce = false;
          return _jsonBody({
            'detail': {
              'code': 'about_conflict',
              'message': 'about entry was updated by another editor',
              'current': serverCurrent,
              'conflicting_fields': ['title_vi'],
            }
          }, 409);
        }
        return _jsonBody({...serverCurrent, ...lastPatch!, 'version': 3});
      }
      return _jsonBody({'detail': 'Not Found'}, 404);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<AboutContentProvider>.value(value: provider),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                key: const Key('open'),
                onPressed: () => showAboutEditorDialog(
                  ctx,
                  initialTopic: 'traditions',
                  existing: AboutCardData.fromJson(baseEntry),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('about-editor-title-vi')), 'Bản nháp của tôi');
    await tester.tap(find.byKey(const Key('about-editor-save')));
    await tester.pumpAndSettle();

    expect(lastPatch!.containsKey('summary_vi'), isFalse);
    expect(lastPatch!['expected_version'], 1);
    expect(lastPatch!['base_values'], {'title_vi': 'Tên ban đầu'});
    expect(find.byKey(const Key('about-conflict-panel')), findsOneWidget);
    expect(find.textContaining('Tên từ người khác'), findsOneWidget);
    expect(find.textContaining('Bản nháp của tôi'), findsWidgets);

    await tester.tap(find.byKey(const Key('about-conflict-overwrite')));
    await tester.pumpAndSettle();
    expect(lastPatch!['expected_version'], 2);
    expect(lastPatch!['title_vi'], 'Bản nháp của tôi');
    expect(find.byKey(const Key('about-conflict-panel')), findsNothing);
  });

  for (final size in [const Size(414, 896), const Size(1280, 800)]) {
    testWidgets('Item 05: reader enables edit pencil live when slow catalog arrives at ${size.width.toInt()}px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final gate = Completer<ResponseBody>();
      final config = ServerConfig();
      await config.saveServerUrl('https://about-slow.invalid');
      final auth = AuthService();
      await auth.save(token: 'tok-w', username: 'worker1', role: 'worker', serverUrl: config.baseUrl);
      final provider = AboutContentProvider();

      config.api.dio.httpClientAdapter = _FnAdapter((o) async {
        if (o.path == '/api/about') {
          return gate.future;
        }
        return _jsonBody({}, 404);
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ServerConfig>.value(value: config),
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<AboutContentProvider>.value(value: provider),
            ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: AboutScreen()),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('about-card-court')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('about-reader-edit-btn')), findsNothing);
      expect(find.byKey(const Key('about-reader-loading')), findsOneWidget);

      gate.complete(_jsonBody({
        'traditions': [
          {
            'id': 'chamber',
            'topic': 'traditions',
            'title_vi': 'Âm nhạc thính phòng',
            'motif': 'moon',
            'accent_index': 1,
            'version': 1,
          },
          {
            'id': 'court',
            'topic': 'traditions',
            'title_vi': 'Âm nhạc cung đình',
            'motif': 'gate',
            'accent_index': 0,
            'version': 1,
          },
        ],
        'instruments': [],
        'artisans': [],
        'max_image_bytes': 1024 * 1024,
      }));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('about-reader-edit-btn')), findsOneWidget);
      expect(find.byKey(const Key('about-reader-delete-btn')), findsNothing);
      expect(find.text('Âm nhạc cung đình'), findsWidgets);

      await auth.clearToken();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('about-reader-edit-btn')), findsNothing);
    });
  }

  testWidgets('Item 06: save success with failed refresh updates UI immediately and reports pending sync', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final config = ServerConfig();
    await config.saveServerUrl('https://about-sync.invalid');
    final auth = AuthService();
    await auth.save(token: 'tok-w', username: 'worker1', role: 'worker', serverUrl: config.baseUrl);
    final provider = AboutContentProvider();
    final calls = <String>[];
    var failGet = false;

    final entry = {
      'id': 'court',
      'topic': 'traditions',
      'sort_order': 1,
      'index_label': '01',
      'title_vi': 'Tên cũ',
      'motif': 'gate',
      'accent_index': 0,
      'version': 1,
    };

    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      calls.add('${o.method} ${o.path}');
      if (o.method == 'GET' && o.path == '/api/about') {
        if (failGet) {
          throw DioException(requestOptions: o, type: DioExceptionType.connectionError);
        }
        return _jsonBody({
          'traditions': [entry],
          'instruments': [],
          'artisans': [],
          'max_image_bytes': 1024 * 1024,
        });
      }
      if (o.method == 'PATCH' && o.path == '/api/about/court') {
        entry['title_vi'] = (o.data as Map)['title_vi'] as String;
        entry['version'] = 2;
        return _jsonBody(entry);
      }
      return _jsonBody({}, 404);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<AboutContentProvider>.value(value: provider),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const Scaffold(body: AboutScreen())),
      ),
    );
    await tester.pumpAndSettle();

    failGet = true;
    await tester.tap(find.byKey(const Key('about-edit-court')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('about-editor-title-vi')), 'Tên mới đã lưu');
    await tester.tap(find.byKey(const Key('about-editor-save')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();

    expect(find.text('Tên mới đã lưu'), findsOneWidget);
    expect(find.text('Đã lưu và đồng bộ.'), findsNothing);
    expect(find.textContaining('đang chờ đồng bộ'), findsWidgets);

    final patchCountBeforeRetry = calls.where((c) => c.startsWith('PATCH')).length;
    failGet = false;
    await tester.tap(find.byKey(const Key('about-retry-sync')));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.startsWith('PATCH')).length, patchCountBeforeRetry);
    expect(find.byKey(const Key('about-retry-sync')), findsNothing);
  });

  testWidgets('Item 09: ColabScreen 15s refresh keeps AudioPlayerBar state alive across URL resign', (tester) async {
    final config = ServerConfig();
    await config.saveServerUrl('https://colab-p.invalid');
    final auth = AuthService();
    await auth.save(token: 'tok-u', username: 'listener', role: 'user', serverUrl: config.baseUrl);
    var seq = 1;
    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      return _jsonBody({
        'accepting': true,
        'automatic': false,
        'tasks': [],
        'recent': [
          {
            'id': 'job-audio-1',
            'kind': 'generate',
            'status': 'done',
            'audio_url': '/api/music/generated/job-audio-1.wav?e=${now + 3600 + seq++}&s=sig$seq',
          },
        ],
      });
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
        ],
        child: const MaterialApp(home: Scaffold(body: ColabEntry(admin: false))),
      ),
    );
    await tester.tap(find.byType(ColabEntry));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.scrollUntilVisible(
      find.byType(AudioPlayerBar),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 200));

    final firstState = tester.state(find.byType(AudioPlayerBar));
    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(milliseconds: 300));
    final secondState = tester.state(find.byType(AudioPlayerBar));
    expect(identical(firstState, secondState), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  test('Item 11: PracticeResult parses progress_saved flag cleanly', () {
    final unsaved = PracticeResult.fromJson({
      'metrics': {'score': 82.5},
      'progress_saved': false,
    });
    expect(unsaved.progressSaved, isFalse);
    final legacy = PracticeResult.fromJson({'metrics': {'score': 82.5}});
    expect(legacy.progressSaved, isTrue);
  });

  testWidgets('Item 14 & 15: HistoryScreen separates loading/error, strips trigger tags, paginates, polls pending ids only, and pauses when hidden', (tester) async {
    final config = ServerConfig();
    await config.saveServerUrl('https://hist-p.invalid');
    final auth = AuthService();
    await auth.save(token: 'tok-u', username: 'listener', role: 'user', serverUrl: config.baseUrl);
    final history = HistoryService();
    await history.selectAccount(config.baseUrl, 'listener');

    final queries = <Map<String, dynamic>>[];
    final firstGate = Completer<ResponseBody>();
    var firstReq = true;
    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      queries.add(Map<String, dynamic>.from(o.queryParameters));
      if (firstReq) {
        firstReq = false;
        return firstGate.future;
      }
      if (o.queryParameters['ids'] != null) {
        return _jsonBody([
          {
            'id': 'item-0',
            'kind': 'generate',
            'status': 'queued',
            'params': {'prompt': 'hue_heritage_solo_instrument, Đàn bầu đêm trăng'},
            'created_at': '2026-12-25T10:00:00',
          },
        ]);
      }
      return _jsonBody([
        {
          'id': 'item-30',
          'kind': 'generate',
          'status': 'done',
          'params': {'prompt': 'Trang hai bài 31'},
          'created_at': '2026-12-25T09:00:00',
        },
      ]);
    });

    Widget buildScreen({bool visible = true}) => MultiProvider(
          providers: [
            ChangeNotifierProvider<ServerConfig>.value(value: config),
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<HistoryService>.value(value: history),
            ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
          ],
          child: MaterialApp(
            home: MediaVisibility(active: visible, child: const HistoryScreen()),
          ),
        );

    await tester.pumpWidget(buildScreen(visible: true));
    await tester.pump();
    expect(find.byKey(const Key('history-loading')), findsOneWidget);

    firstGate.complete(_jsonBody([
      for (var i = 0; i < 30; i++)
        {
          'id': 'item-$i',
          'kind': 'generate',
          'status': i == 0 ? 'queued' : 'done',
          'params': {
            'prompt': i == 0 ? 'hue_heritage_solo_instrument, Đàn bầu đêm trăng' : 'Bài số $i',
          },
          'created_at': '2026-12-25T10:00:00',
        },
    ]));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(queries.first['limit'], 30);
    expect(queries.first['compact'], true);
    expect(find.text('Đàn bầu đêm trăng'), findsOneWidget);
    expect(find.textContaining('hue_heritage_solo_instrument'), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('history-load-more')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('history-load-more')), findsOneWidget);

    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(queries.last['ids'], 'item-0');

    final countBeforeHidden = queries.length;
    await tester.pumpWidget(buildScreen(visible: false));
    await tester.pump();
    await tester.pump(const Duration(seconds: 25));
    expect(queries.length, countBeforeHidden);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('History refreshes once on return even without pending jobs', (tester) async {
    final config = ServerConfig();
    await config.saveServerUrl('https://hist-p.invalid');
    final auth = AuthService();
    await auth.save(token: 'test', username: 'listener', serverUrl: config.baseUrl);
    final history = HistoryService();
    int requests = 0;
    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      requests++;
      return _jsonBody([
        if (requests > 1)
          {'id': 'new-item', 'kind': 'generate', 'status': 'done', 'params': {'prompt': 'New song'}},
      ]);
    });
    Widget screen(bool active) => MultiProvider(
      providers: [
        ChangeNotifierProvider<ServerConfig>.value(value: config),
        ChangeNotifierProvider<AuthService>.value(value: auth),
        ChangeNotifierProvider<HistoryService>.value(value: history),
        ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
      ],
      child: MaterialApp(home: MediaVisibility(active: active, child: const HistoryScreen())),
    );
    await tester.pumpWidget(screen(true));
    await tester.pumpAndSettle();
    await tester.pumpWidget(screen(false));
    await tester.pump(const Duration(seconds: 45));
    expect(requests, 1);
    await tester.pumpWidget(screen(true));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 31));
    expect(requests, 2);
    expect(find.text('New song'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Item 16: ServerOnboardingDialog blocks invalid URL and SettingsScreen distinguishes unreachable vs connected', (tester) async {
    final config = ServerConfig();
    await config.saveServerUrl('https://srv-ok.invalid');
    var online = false;
    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      if (o.path == '/api/auth/me') {
        return _jsonBody({'username': 'ghitatruongle', 'role': 'admin'});
      }
      if (o.path == '/health') {
        if (!online) throw DioException(requestOptions: o, type: DioExceptionType.connectionError);
        return _jsonBody({'status': 'ok'});
      }
      return _jsonBody({}, 404);
    });
    final auth = AuthService();
    await auth.save(token: 'tok-a', username: 'ghitatruongle', role: 'admin', serverUrl: config.baseUrl);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
          ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SettingsScreen(isDesktopOverride: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('chưa kết nối được'), findsOneWidget);

    online = true;
    await tester.ensureVisible(find.byKey(const Key('settings-server-check-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-server-check-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Đã kết nối máy chủ'), findsOneWidget);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                key: const Key('open-srv'),
                onPressed: () => showDialog<bool>(
                  context: ctx,
                  builder: (_) => const ServerOnboardingDialog(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-srv')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ftp://invalid-server');
    await tester.tap(find.text('Kết nối'));
    await tester.pumpAndSettle();
    expect(find.byType(ServerOnboardingDialog), findsOneWidget);
    expect(find.textContaining('không hợp lệ'), findsOneWidget);
    expect(config.baseUrl, 'https://srv-ok.invalid');
  });

  testWidgets('Priority 1: HomeScreen A -> B -> A keeps verified legacy ownership, normalizes URL, and guards races', (tester) async {
    expect(ServerConfig.normalize('Https://Example.Invalid:8443/api/'), 'https://example.invalid:8443');
    expect(ServerConfig.originOf('HTTPS://Example.Invalid:8443/api'), 'https://example.invalid:8443');
    expect(ServerConfig.normalize('https://example.invalid/'), 'https://example.invalid');

    final temp = Directory.systemTemp.createTempSync('hhm-p1-legacy');
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathChannel,
      (call) async => temp.path,
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        pathChannel,
        (call) async => Directory.systemTemp.path,
      );
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    final legacyDir = Directory('${temp.path}/local_ai_outputs')..createSync(recursive: true);
    final legacyWav = File('${legacyDir.path}/p1_song.wav')
      ..writeAsBytesSync(AudioWavUtils.ensureWavBytes(Uint8List(32000)));
    SharedPreferences.setMockInitialValues({
      'task_history': jsonEncode([
        {'id': 'p1-old', 'kind': 'practice', 'title': 'Old A', 'status': 'done', 'at': '2026-11-01T10:00:00.000'},
      ]),
      'local_ai_creations_v1': jsonEncode([
        {'id': 'p1_song', 'title': 'Song A', 'filePath': legacyWav.path, 'createdAt': '2026-11-01T10:00:00.000'},
      ]),
    });

    final config = ServerConfig();
    final auth = AuthService();
    final history = HistoryService();
    final store = LocalCreationsStore();
    await LegacyImport.captureUpgradeSession('https://srv-a.invalid', 'alice');
    await config.saveServerUrl('https://srv-a.invalid');
    await auth.save(token: 'tok-a', username: 'alice', role: 'user', serverUrl: config.baseUrl);
    await history.selectAccount(config.baseUrl, 'alice', verified: true);
    await store.selectAccount(config.baseUrl, 'alice', verified: true);
    config.api.dio.httpClientAdapter = _FnAdapter((o) async => _jsonBody({'items': []}));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<HistoryService>.value(value: history),
          ChangeNotifierProvider<LocalCreationsStore>.value(value: store),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
          ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
          ChangeNotifierProvider<FeatureFlagsProvider>(create: (_) => FeatureFlagsProvider()),
          ChangeNotifierProvider<AboutContentProvider>(create: (_) => AboutContentProvider()),
          ChangeNotifierProvider<SessionMedia>(create: (_) => SessionMedia()),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();

    await config.saveServerUrl('https://srv-b.invalid');
    config.api.dio.httpClientAdapter = _FnAdapter((o) async => _jsonBody({'items': []}));
    await auth.save(token: 'tok-b', username: 'bob', role: 'user', serverUrl: 'https://srv-b.invalid');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(history.hasLegacyData, isFalse);
    expect(store.hasLegacyData, isFalse);

    await config.saveServerUrl('https://srv-a.invalid');
    config.api.dio.httpClientAdapter = _FnAdapter((o) async => _jsonBody({'items': []}));
    await auth.save(token: 'tok-a2', username: 'alice', role: 'user', serverUrl: 'https://srv-a.invalid');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(history.hasLegacyData, isTrue);
    expect(store.hasLegacyData, isTrue);

    final counts = await Future.wait([history.importLegacyData(), history.importLegacyData()]);
    expect(counts.reduce((a, b) => a + b), 1);
    expect(history.entries, hasLength(1));

    final revBefore = AuthService.sessionRevision;
    await auth.save(token: 'tok-a2', username: 'alice-renamed', role: 'user', serverUrl: 'https://srv-a.invalid');
    expect(AuthService.sessionRevision, greaterThan(revBefore));
    auth.continueAsGuest();
    final guestRev = AuthService.sessionRevision;
    await auth.clearToken();
    expect(AuthService.sessionRevision, greaterThan(guestRev));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Priority 2: HistoryScreen handles retry loading, local filter isolation, and page 2 recovery', (tester) async {
    final config = ServerConfig();
    await config.saveServerUrl('https://hist-p2.invalid');
    final auth = AuthService();
    await auth.save(token: 'tok-u', username: 'listener', role: 'user', serverUrl: config.baseUrl);
    final history = HistoryService();
    await history.selectAccount(config.baseUrl, 'listener');

    var phase = 0;
    final retryGate = Completer<ResponseBody>();
    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      final offset = o.queryParameters['offset'] ?? 0;
      if (phase == 0) {
        throw DioException(requestOptions: o, type: DioExceptionType.connectionError);
      }
      if (phase == 1) {
        return retryGate.future;
      }
      if (offset == 30) {
        if (phase == 2) {
          throw DioException(requestOptions: o, type: DioExceptionType.connectionError);
        }
        return _jsonBody([
          {'id': 'item-30', 'kind': 'generate', 'status': 'done', 'params': {'prompt': 'Bài trang hai'}, 'created_at': '2026-12-25T09:00:00'},
        ]);
      }
      return _jsonBody([
        for (var i = 0; i < 30; i++)
          {'id': 'item-$i', 'kind': 'generate', 'status': 'done', 'params': {'prompt': 'Bài số $i'}, 'created_at': '2026-12-25T10:00:00'},
      ]);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<HistoryService>.value(value: history),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
        ],
        child: const MaterialApp(home: HistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history-sync-error')), findsOneWidget);

    await tester.tap(find.textContaining('Luyện tập'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history-sync-error')), findsNothing);

    await tester.tap(find.textContaining('Tất cả'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history-sync-error')), findsOneWidget);

    phase = 1;
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('history-sync-error')),
        matching: find.byType(IconButton),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('history-loading')), findsOneWidget);

    retryGate.complete(_jsonBody([
      for (var i = 0; i < 30; i++)
        {'id': 'item-$i', 'kind': 'generate', 'status': 'done', 'params': {'prompt': 'Bài số $i'}, 'created_at': '2026-12-25T10:00:00'},
    ]));
    await tester.pumpAndSettle();

    phase = 2;
    await tester.scrollUntilVisible(
      find.byKey(const Key('history-load-more')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('history-load-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history-load-more-error')), findsOneWidget);

    phase = 3;
    await tester.ensureVisible(find.byKey(const Key('history-load-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('history-load-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history-load-more-error')), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Bài trang hai'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Bài trang hai'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Priority 3: About 428 message, conflict overwrite preserves untouched fields, and reader pending retry', (tester) async {
    final err428 = DioException(
      requestOptions: RequestOptions(path: '/api/about/court'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: '/api/about/court'),
        statusCode: 428,
        data: {'detail': {'code': 'about_version_required', 'message': 'reload'}},
      ),
    );
    expect(ApiClient.describe(err428, languageCode: 'vi'), contains('tải lại'));
    expect(ApiClient.describe(err428, languageCode: 'en'), contains('reload'));

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final config = ServerConfig();
    await config.saveServerUrl('https://about-p3.invalid');
    final auth = AuthService();
    await auth.save(token: 'tok-w', username: 'worker1', role: 'worker', serverUrl: config.baseUrl);
    final provider = AboutContentProvider();

    Map<String, dynamic>? lastPatch;
    var conflictOnce = true;
    var failGet = false;
    final baseEntry = {
      'id': 'court',
      'topic': 'traditions',
      'sort_order': 1,
      'index_label': '01',
      'title_vi': 'Tên gốc',
      'summary_vi': 'Tóm tắt gốc',
      'motif': 'gate',
      'accent_index': 0,
      'version': 1,
      'is_builtin': true,
    };
    final serverCurrent = {
      ...baseEntry,
      'title_vi': 'Tên người khác',
      'summary_vi': 'Tóm tắt mới của B',
      'version': 2,
    };

    config.api.dio.httpClientAdapter = _FnAdapter((o) async {
      if (o.method == 'GET' && o.path == '/api/about') {
        if (failGet) {
          throw DioException(requestOptions: o, type: DioExceptionType.connectionError);
        }
        return _jsonBody({
          'traditions': [serverCurrent],
          'instruments': [],
          'artisans': [],
          'max_image_bytes': 1024 * 1024,
        });
      }
      if (o.method == 'PATCH' && o.path == '/api/about/court') {
        lastPatch = Map<String, dynamic>.from(o.data as Map);
        if (conflictOnce) {
          conflictOnce = false;
          return _jsonBody({
            'detail': {
              'code': 'about_conflict',
              'message': 'about entry was updated by another editor',
              'current': serverCurrent,
              'conflicting_fields': ['title_vi'],
            }
          }, 409);
        }
        return _jsonBody({...serverCurrent, ...lastPatch!, 'version': 3});
      }
      return _jsonBody({}, 404);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<AboutContentProvider>.value(value: provider),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                key: const Key('open-p3'),
                onPressed: () => showAboutEditorDialog(
                  ctx,
                  initialTopic: 'traditions',
                  existing: AboutCardData.fromJson(baseEntry),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-p3')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('about-editor-title-vi')), 'Tên ghi đè của A');
    await tester.tap(find.byKey(const Key('about-editor-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('about-conflict-panel')), findsOneWidget);

    await tester.tap(find.byKey(const Key('about-conflict-overwrite')));
    await tester.pumpAndSettle();
    expect(lastPatch!['expected_version'], 2);
    expect(lastPatch!['title_vi'], 'Tên ghi đè của A');
    expect(lastPatch!.containsKey('summary_vi'), isFalse);

    failGet = true;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<AboutContentProvider>.value(value: provider),
          ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const Scaffold(body: AboutScreen())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about-card-court')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about-reader-edit-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('about-editor-title-vi')), 'Chờ đồng bộ reader');
    await tester.tap(find.byKey(const Key('about-editor-save')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('about-reader-retry-sync')), findsOneWidget);
  });

  testWidgets('Priority 5: AudioPlayerBar proactively resigns expired URL and skips resign for valid URL', (tester) async {
    final playUrlQueries = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://audio-p5.invalid'));
    dio.httpClientAdapter = _FnAdapter((o) async {
      if (o.path == '/api/music/play-url') {
        playUrlQueries.add(o.queryParameters['path']?.toString() ?? '');
        return _jsonBody({'url': '/api/music/generated/t1.wav?e=9999999999&s=fresh'});
      }
      return _jsonBody({}, 404);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider())],
        child: MaterialApp(
          home: Scaffold(
            body: AudioPlayerBar(
              key: const ValueKey('expired'),
              url: 'https://audio-p5.invalid/api/music/generated/t1.wav?e=1000&s=stale',
              dio: dio,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(playUrlQueries, ['/api/music/generated/t1.wav']);

    playUrlQueries.clear();
    final futureExp = (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 3600;
    await tester.pumpWidget(
      MultiProvider(
        providers: [ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider())],
        child: MaterialApp(
          home: Scaffold(
            body: AudioPlayerBar(
              key: const ValueKey('valid'),
              url: 'https://audio-p5.invalid/api/music/generated/t2.wav?e=$futureExp&s=ok',
              dio: dio,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(playUrlQueries, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test('Priority 4: AppTheme component textStyles bind BeVietnamPro so Web offline skips Noto Sans fallback storm', () {
    for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
      expect(theme.elevatedButtonTheme.style?.textStyle?.resolve({})?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.filledButtonTheme.style?.textStyle?.resolve({})?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.outlinedButtonTheme.style?.textStyle?.resolve({})?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.tabBarTheme.labelStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.tabBarTheme.unselectedLabelStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.chipTheme.labelStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.chipTheme.secondaryLabelStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.dialogTheme.titleTextStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.dialogTheme.contentTextStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.snackBarTheme.contentTextStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.tooltipTheme.textStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.inputDecorationTheme.labelStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.inputDecorationTheme.hintStyle?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.navigationBarTheme.labelTextStyle?.resolve({})?.fontFamily, AppTheme.bodyFontFamily);
      expect(theme.navigationBarTheme.labelTextStyle?.resolve({WidgetState.selected})?.fontFamily, AppTheme.bodyFontFamily);
    }
  });
}
