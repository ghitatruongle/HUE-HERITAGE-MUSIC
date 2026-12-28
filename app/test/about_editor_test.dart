import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hue_heritage_music/core/localization/about_content.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/models/heritage_item.dart';
import 'package:hue_heritage_music/screens/about/about_editor_dialog.dart';
import 'package:hue_heritage_music/screens/about/about_screen.dart';
import 'package:hue_heritage_music/services/about_content_provider.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';

Map<String, List<String>> get _jsonHeaders => {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    };

class _MockAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _MockAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

class _FakeAboutServer {
  final Map<String, List<Map<String, dynamic>>> db = {
    'traditions': [
      {
        'id': 'court',
        'topic': 'traditions',
        'sort_order': 1,
        'index_label': '01',
        'tag_vi': 'Triều đình',
        'tag_en': '',
        'title_vi': 'Âm nhạc cung đình',
        'title_en': '',
        'subtitle_vi': 'Nhã nhạc Huế',
        'subtitle_en': '',
        'summary_vi': 'Tóm tắt cung đình',
        'summary_en': '',
        'highlights_vi': ['Đại nhạc'],
        'highlights_en': [],
        'match_terms': ['nhã nhạc'],
        'motif': 'gate',
        'accent_index': 0,
        'source_url': '',
        'source_label_vi': '',
        'source_label_en': '',
        'image_url': '',
        'image_rev': 0,
        'is_builtin': true,
        'updated_by_username': '',
        'updated_at': '2026-12-24T00:00:00',
      },
      {
        'id': 'chamber',
        'topic': 'traditions',
        'sort_order': 2,
        'index_label': '02',
        'tag_vi': 'Phủ đệ',
        'tag_en': '',
        'title_vi': 'Âm nhạc thính phòng',
        'title_en': '',
        'subtitle_vi': 'Ca Huế',
        'subtitle_en': '',
        'summary_vi': 'Tóm tắt thính phòng',
        'summary_en': '',
        'highlights_vi': ['Nam Bình'],
        'highlights_en': [],
        'match_terms': ['ca huế'],
        'motif': 'moon',
        'accent_index': 1,
        'source_url': '',
        'source_label_vi': '',
        'source_label_en': '',
        'image_url': '',
        'image_rev': 0,
        'is_builtin': true,
        'updated_by_username': '',
        'updated_at': '2026-12-24T00:00:00',
      },
    ],
    'instruments': [
      {
        'id': 'moon',
        'topic': 'instruments',
        'sort_order': 1,
        'index_label': '01',
        'tag_vi': '',
        'tag_en': '',
        'title_vi': 'Đàn nguyệt',
        'title_en': 'Moon lute',
        'subtitle_vi': 'Hai dây đàn',
        'subtitle_en': 'Two strings',
        'summary_vi': 'Mô tả đàn nguyệt',
        'summary_en': 'Moon lute summary',
        'highlights_vi': [],
        'highlights_en': [],
        'match_terms': [],
        'motif': 'moon',
        'accent_index': 0,
        'source_url': '',
        'source_label_vi': '',
        'source_label_en': '',
        'image_url': '',
        'image_rev': 0,
        'is_builtin': true,
        'updated_by_username': '',
        'updated_at': '2026-12-24T00:00:00',
      },
    ],
    'artisans': [
      {
        'id': 'minh-man',
        'topic': 'artisans',
        'sort_order': 1,
        'index_label': '01',
        'tag_vi': '',
        'tag_en': '',
        'title_vi': 'Minh Mẫn',
        'title_en': 'Minh Mẫn',
        'subtitle_vi': 'Ca Huế',
        'subtitle_en': 'Ca Huế singing',
        'summary_vi': 'Tiểu sử Minh Mẫn',
        'summary_en': 'Bio',
        'highlights_vi': [],
        'highlights_en': [],
        'match_terms': [],
        'motif': 'boat',
        'accent_index': 0,
        'source_url': '',
        'source_label_vi': '',
        'source_label_en': '',
        'image_url': '',
        'image_rev': 0,
        'is_builtin': true,
        'updated_by_username': '',
        'updated_at': '2026-12-24T00:00:00',
      },
    ],
  };

  final List<String> calls = [];
  final patches = <Map<String, dynamic>>[];
  bool rejectImage = false;
  bool return404 = false;
  bool offline = false;
  int _seq = 1;

  Map<String, dynamic> catalog() {
    for (final list in db.values) {
      for (var i = 0; i < list.length; i++) {
        list[i]['index_label'] = (i + 1).toString().padLeft(2, '0');
        list[i]['sort_order'] = i + 1;
      }
    }
    return {
      'traditions': List<Map<String, dynamic>>.from(db['traditions']!),
      'instruments': List<Map<String, dynamic>>.from(db['instruments']!),
      'artisans': List<Map<String, dynamic>>.from(db['artisans']!),
      'max_image_bytes': 1024 * 1024,
      'updated_at': '2026-12-24T00:00:01',
    };
  }

  ResponseBody _json(Object data, [int status = 200]) =>
      ResponseBody.fromString(jsonEncode(data), status, headers: _jsonHeaders);

  void attach(Dio dio) {
    dio.httpClientAdapter = _MockAdapter((o) async {
      calls.add('${o.method} ${o.path}');
      if (offline && o.path == '/api/about') {
        throw DioException(requestOptions: o, type: DioExceptionType.connectionError);
      }
      if (return404 && o.path == '/api/about') {
        return _json({'detail': 'Not Found'}, 404);
      }
      if (o.method == 'GET' && o.path == '/api/about/history') {
        return _json([
          {
            'action': 'about_entry_updated',
            'actor': 'worker1',
            'topic': 'artisans',
            'title': 'Bài thử',
            'time': '2026-12-24 10:00:00'
          }
        ]);
      }
      if (o.method == 'GET' && o.path == '/api/about') {
        return _json(catalog());
      }
      if (o.method == 'POST' && o.path == '/api/about') {
        final body = o.data is Map ? Map<String, dynamic>.from(o.data as Map) : <String, dynamic>{};
        final topic = body['topic']?.toString() ?? 'traditions';
        final id = 'custom-${_seq++}';
        final entry = {
          'id': id,
          'topic': topic,
          'sort_order': db[topic]!.length + 1,
          'index_label': (db[topic]!.length + 1).toString().padLeft(2, '0'),
          'tag_vi': body['tag_vi'] ?? '',
          'tag_en': body['tag_en'] ?? '',
          'title_vi': body['title_vi'] ?? '',
          'title_en': body['title_en'] ?? '',
          'subtitle_vi': body['subtitle_vi'] ?? '',
          'subtitle_en': body['subtitle_en'] ?? '',
          'summary_vi': body['summary_vi'] ?? '',
          'summary_en': body['summary_en'] ?? '',
          'highlights_vi': body['highlights_vi'] ?? [],
          'highlights_en': body['highlights_en'] ?? [],
          'match_terms': body['match_terms'] ?? [],
          'motif': body['motif'] ?? 'lotus',
          'accent_index': body['accent_index'] ?? 0,
          'source_url': body['source_url'] ?? '',
          'source_label_vi': body['source_label_vi'] ?? '',
          'source_label_en': body['source_label_en'] ?? '',
          'image_url': '',
          'image_rev': 0,
          'is_builtin': false,
          'updated_by_username': 'worker1',
          'updated_at': '2026-12-24T00:00:02',
        };
        db[topic]!.add(entry);
        return _json(entry);
      }
      if (o.method == 'PATCH' && o.path.startsWith('/api/about/')) {
        final id = o.path.split('/').last;
        final body = o.data is Map ? Map<String, dynamic>.from(o.data as Map) : <String, dynamic>{};
        for (final list in db.values) {
          for (final row in list) {
            if (row['id'] == id) {
              patches.add(body);
              row.addAll(body);
              row['version'] = (row['version'] as int? ?? 1) + 1;
              return _json(row);
            }
          }
        }
        return _json({'detail': 'about entry not found'}, 404);
      }
      if (o.method == 'POST' && o.path.endsWith('/image')) {
        if (rejectImage) return _json({'detail': 'Image too large'}, 413);
        final parts = o.path.split('/');
        final id = parts[parts.length - 2];
        for (final list in db.values) {
          for (final row in list) {
            if (row['id'] == id) {
              row['image_rev'] = ((row['image_rev'] as int?) ?? 0) + 1;
              row['image_url'] = '/api/about/$id/image?v=${row['image_rev']}';
              return _json(row);
            }
          }
        }
        return _json({'detail': 'about entry not found'}, 404);
      }
      if (o.method == 'DELETE' && o.path.endsWith('/image')) {
        final parts = o.path.split('/');
        final id = parts[parts.length - 2];
        for (final list in db.values) {
          for (final row in list) {
            if (row['id'] == id) {
              row['image_rev'] = ((row['image_rev'] as int?) ?? 0) + 1;
              row['image_url'] = '';
              return _json(row);
            }
          }
        }
        return _json({'detail': 'about entry not found'}, 404);
      }
      if (o.method == 'DELETE' && o.path.startsWith('/api/about/')) {
        final id = o.path.split('/').last;
        for (final list in db.values) {
          list.removeWhere((row) => row['id'] == id);
        }
        return _json({'deleted': id});
      }
      if (o.method == 'POST' && o.path == '/api/about/reorder') {
        final body = o.data is Map ? Map<String, dynamic>.from(o.data as Map) : <String, dynamic>{};
        final topic = body['topic']?.toString() ?? 'traditions';
        final ids = (body['ids'] as List).map((e) => e.toString()).toList();
        final byId = {for (final r in db[topic]!) r['id'].toString(): r};
        db[topic] = [
          for (final id in ids)
            if (byId.containsKey(id)) byId[id]!
        ];
        return _json(catalog());
      }
      return _json({'detail': 'Not Found'}, 404);
    });
  }
}

Future<Widget> _buildHarness({
  required _FakeAboutServer fake,
  required String role,
  bool guest = false,
  List<HeritageItem> recordings = const [],
  ValueChanged<HeritageItem>? onOpenRecording,
  AboutContentProvider? providerOut,
  ServerConfig? configOut,
  LocaleProvider? localeOut,
}) async {
  SharedPreferences.setMockInitialValues({'hue_server_url': 'https://about-test.invalid'});
  final config = configOut ?? ServerConfig();
  await config.load();
  fake.attach(config.api.dio);
  final auth = AuthService();
  if (guest) {
    auth.continueAsGuest();
  } else if (role.isNotEmpty) {
    await auth.save(token: 'tok-$role', username: '${role}1', role: role);
  }
  final about = providerOut ?? AboutContentProvider();
  final locale = localeOut ?? LocaleProvider();
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ServerConfig>.value(value: config),
      ChangeNotifierProvider<AuthService>.value(value: auth),
      ChangeNotifierProvider<AboutContentProvider>.value(value: about),
      ChangeNotifierProvider<LocaleProvider>.value(value: locale),
    ],
    child: MaterialApp(
      key: UniqueKey(),
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: AboutScreen(recordings: recordings, onOpenRecording: onOpenRecording),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    FlutterSecureStorage.setMockInitialValues({});
    const secureChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      secureChannel,
      (call) async => null,
    );
    const connChannel = MethodChannel('dev.fluttercommunity.plus/connectivity');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      connChannel,
      (call) async => <String>['wifi'],
    );
  });

  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final sw = Stopwatch()..start();
    while (!condition()) {
      if (sw.elapsed > timeout) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<void> pumpUntilFound(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 6)}) =>
      pumpUntil(tester, () => finder.evaluate().isNotEmpty, timeout: timeout);

  testWidgets('Guest and regular user cannot see About editing controls', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(await _buildHarness(fake: _FakeAboutServer(), role: '', guest: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('about-add-btn')), findsNothing);
    expect(find.byKey(const Key('about-edit-court')), findsNothing);
    expect(find.byKey(const Key('about-delete-court')), findsNothing);

    await tester.pumpWidget(await _buildHarness(fake: _FakeAboutServer(), role: 'user'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('about-add-btn')), findsNothing);
    expect(find.byKey(const Key('about-edit-court')), findsNothing);
    expect(find.byKey(const Key('about-delete-court')), findsNothing);
  });

  testWidgets('Older server 404 hides editing controls and keeps built-in cards', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final fake = _FakeAboutServer()..return404 = true;
    await tester.pumpWidget(await _buildHarness(fake: fake, role: 'worker'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('about-add-btn')), findsNothing);
    expect(find.text('Âm nhạc cung đình'), findsOneWidget);
    expect(find.byKey(const Key('about-card-stage')), findsOneWidget);
  });

  testWidgets('Desktop worker recovers editing after catalog failure', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = _FakeAboutServer()..offline = true;
    await tester.pumpWidget(await _buildHarness(fake: fake, role: 'worker'));
    await pumpUntilFound(tester, find.byKey(const Key('about-retry-sync')));
    await tester.tap(find.byKey(const Key('about-topic-button-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('about-add-btn')), findsNothing);
    expect(find.byKey(const Key('about-retry-sync')), findsOneWidget);
    fake.offline = false;
    await tester.tap(find.byKey(const Key('about-retry-sync')));
    await pumpUntilFound(tester, find.byKey(const Key('about-add-btn')));
    expect(find.byKey(const Key('about-retry-sync')), findsNothing);
    expect(find.text('Thêm nghệ nhân'), findsOneWidget);
    expect(find.text('Chỉnh sửa'), findsWidgets);
    await tester.tap(find.byKey(const Key('about-topic-button-1')));
    await tester.pumpAndSettle();
    expect(find.text('Thêm nhạc cụ'), findsOneWidget);
    expect(find.byKey(const Key('about-history-btn')), findsNothing);
  });

  for (final role in ['worker', 'admin']) {
    testWidgets('Fixed traditions and editable catalogs for $role', (tester) async {
      tester.view.physicalSize = const Size(414, 896);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(await _buildHarness(fake: _FakeAboutServer(), role: role));
      await pumpUntilFound(tester, find.byKey(const Key('about-edit-court')));
      expect(find.byKey(const Key('about-add-btn')), findsNothing);
      expect(find.byKey(const Key('about-down-court')), findsNothing);
      expect(find.byKey(const Key('about-delete-court')), findsNothing);
      expect(find.byKey(const Key('about-history-btn')), role == 'admin' ? findsOneWidget : findsNothing);
      if (role == 'admin') {
        await tester.tap(find.byKey(const Key('about-history-btn')));
        await pumpUntilFound(tester, find.text('Lịch sử chỉnh sửa'));
        expect(find.text('Lịch sử chỉnh sửa'), findsOneWidget);
        expect(find.textContaining('worker1'), findsOneWidget);
        await tester.tap(find.text('Đóng'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('about-card-court')));
      await pumpUntilFound(tester, find.byKey(const Key('about-reader-edit-btn')));
      expect(find.byKey(const Key('about-reader-delete-btn')), findsNothing);
      await tester.tap(find.byKey(const Key('about-reader-edit-btn')));
      await pumpUntilFound(tester, find.byKey(const Key('about-editor-title-vi')));
      expect(find.byKey(const Key('about-editor-pick-image')), findsNothing);
      await tester.enterText(find.byKey(const Key('about-editor-title-vi')), 'Tên đã sửa');
      await tester.tap(find.byKey(const Key('about-editor-save')));
      await pumpUntil(tester, () => find.byKey(const Key('about-editor-save')).evaluate().isEmpty);
      expect(find.text('Tên đã sửa'), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      for (final topic in [1, 2]) {
        await tester.tap(find.byKey(Key('about-topic-button-$topic')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('about-add-btn')), findsOneWidget);
        await tester.tap(find.byKey(const Key('about-add-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('about-editor-topic-traditions')), findsNothing);
        expect(find.byKey(const Key('about-editor-pick-image')), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });
  }

  testWidgets('Worker creates, edits, reorders, and deletes entries and syncs immediately', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final fake = _FakeAboutServer();
    final about = AboutContentProvider();
    await tester.pumpWidget(await _buildHarness(fake: fake, role: 'worker', providerOut: about));
    await pumpUntil(tester, () => about.isLoaded && !about.isLoading);

    await tester.tap(find.byKey(const Key('about-topic-button-2')));
    await pumpUntilFound(tester, find.byKey(const Key('about-add-btn')));
    await tester.tap(find.byKey(const Key('about-add-btn')));
    await pumpUntilFound(tester, find.byKey(const Key('about-editor-save')));

    await tester.tap(find.byKey(const Key('about-editor-save')));
    await tester.pumpAndSettle();
    expect(find.text('Vui lòng nhập tên mục (tiếng Việt).'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('about-editor-title-vi')), 'Nghệ nhân Thử Nghiệm');
    await tester.enterText(find.byKey(const Key('about-editor-source-url')), 'javascript:alert(1)');
    await tester.tap(find.byKey(const Key('about-editor-save')));
    await tester.pumpAndSettle();
    expect(find.text('Liên kết phải bắt đầu bằng http:// hoặc https://.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('about-editor-source-url')), 'https://example.org/nghe-nhan');
    await tester.tap(find.byKey(const Key('about-editor-save')));
    await pumpUntil(tester, () => find.byKey(const Key('about-editor-save')).evaluate().isEmpty);
    await pumpUntilFound(tester, find.text('Nghệ nhân Thử Nghiệm'));
    expect(find.text('Nghệ nhân Thử Nghiệm'), findsOneWidget);
    expect(fake.calls.contains('POST /api/about'), isTrue);

    await tester.tap(find.byKey(const Key('about-up-custom-1')));
    await pumpUntil(tester, () => about.artisans.first.id == 'custom-1');
    expect(fake.calls.contains('POST /api/about/reorder'), isTrue);
    expect(about.artisans.first.id, 'custom-1');
    await tester.tap(find.byKey(const Key('about-edit-custom-1')));
    await pumpUntilFound(tester, find.byKey(const Key('about-editor-title-vi')));
    await tester.enterText(find.byKey(const Key('about-editor-title-vi')), 'Nghệ nhân Đã Sửa');
    await tester.tap(find.byKey(const Key('about-editor-save')));
    await pumpUntil(tester, () => find.byKey(const Key('about-editor-save')).evaluate().isEmpty);
    await pumpUntilFound(tester, find.text('Nghệ nhân Đã Sửa'));
    expect(find.text('Nghệ nhân Đã Sửa'), findsOneWidget);
    expect(fake.calls.contains('PATCH /api/about/custom-1'), isTrue);

    await tester.tap(find.byKey(const Key('about-card-custom-1')));
    await pumpUntilFound(tester, find.byKey(const Key('about-reader-edit-btn')));
    expect(find.byKey(const Key('about-reader-edit-btn')), findsOneWidget);
    expect(find.byKey(const Key('about-reader-delete-btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('about-reader-edit-btn')));
    await pumpUntilFound(tester, find.byKey(const Key('about-editor-title-vi')));
    await tester.enterText(find.byKey(const Key('about-editor-title-vi')), 'Nghệ nhân Sửa Từ Reader');
    await tester.tap(find.byKey(const Key('about-editor-save')));
    await pumpUntil(tester, () => find.byKey(const Key('about-editor-save')).evaluate().isEmpty);
    await pumpUntilFound(tester, find.descendant(of: find.byType(Dialog), matching: find.text('Nghệ nhân Sửa Từ Reader')));
    expect(find.descendant(of: find.byType(Dialog), matching: find.text('Nghệ nhân Sửa Từ Reader')), findsOneWidget);

    await tester.tap(find.byKey(const Key('about-reader-delete-btn')));
    await pumpUntilFound(tester, find.byKey(const Key('about-delete-confirm')));
    await tester.tap(find.byKey(const Key('about-delete-confirm')));
    await pumpUntil(tester, () => fake.calls.contains('DELETE /api/about/custom-1') && !about.artisans.any((c) => c.id == 'custom-1'));
    expect(find.text('Nghệ nhân Sửa Từ Reader'), findsNothing);
    expect(fake.calls.contains('DELETE /api/about/custom-1'), isTrue);
  });

  testWidgets('Editor enforces 1MB image limit, uploads valid image, and deletes image', (tester) async {
    SharedPreferences.setMockInitialValues({'hue_server_url': 'https://about-test.invalid'});
    final fake = _FakeAboutServer();
    final config = ServerConfig();
    await config.load();
    fake.attach(config.api.dio);
    final auth = AuthService();
    await auth.save(token: 'tok-worker', username: 'worker1', role: 'worker');
    final about = AboutContentProvider();
    final locale = LocaleProvider();

    var oversized = true;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<AboutContentProvider>.value(value: about),
          ChangeNotifierProvider<LocaleProvider>.value(value: locale),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (ctx) {
              if (!about.isLoaded && !about.isLoading) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  about.refresh(config.api.dio, serverUrl: config.baseUrl, silent: true);
                });
              }
              return Scaffold(
                body: ElevatedButton(
                  key: const Key('open-editor'),
                  onPressed: () => showAboutEditorDialog(
                    ctx,
                    initialTopic: 'artisans',
                    existing: about.artisans.first,
                    pickImage: () async => AboutPickedImage(
                      bytes: oversized
                          ? Uint8List(1024 * 1024 + 10)
                          : Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
                      filename: oversized ? 'big.png' : 'ok.png',
                      contentType: 'image/png',
                    ),
                  ),
                  child: const Text('open'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await pumpUntil(tester, () => about.isLoaded && !about.isLoading);
    await tester.tap(find.byKey(const Key('open-editor')));
    await pumpUntilFound(tester, find.byKey(const Key('about-editor-pick-image')));

    await tester.tap(find.byKey(const Key('about-editor-pick-image')));
    await pumpUntilFound(tester, find.textContaining('1 MB'));
    expect(find.textContaining('1 MB'), findsWidgets);

    oversized = false;
    await tester.tap(find.byKey(const Key('about-editor-pick-image')));
    await pumpUntilFound(tester, find.textContaining('ok.png'));
    expect(find.textContaining('ok.png'), findsOneWidget);

    await tester.tap(find.byKey(const Key('about-editor-save')));
    await pumpUntil(tester, () => find.byKey(const Key('about-editor-save')).evaluate().isEmpty);
    await pumpUntil(tester, () => about.artisans.first.hasImage);
    expect(fake.calls.contains('POST /api/about/minh-man/image'), isTrue);
    expect(about.artisans.first.hasImage, isTrue);

    await tester.tap(find.byKey(const Key('open-editor')));
    await pumpUntilFound(tester, find.byKey(const Key('about-editor-remove-image')));
    await tester.tap(find.byKey(const Key('about-editor-remove-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about-editor-save')));
    await pumpUntil(tester, () => find.byKey(const Key('about-editor-save')).evaluate().isEmpty);
    await pumpUntil(tester, () => !about.artisans.first.hasImage);
    expect(fake.calls.contains('DELETE /api/about/minh-man/image'), isTrue);
    expect(about.artisans.first.hasImage, isFalse);
  });

  for (final action in ['remove', 'replace', 'edit']) {
    testWidgets('Image retry after concurrent About edits preserves merged fields ($action)', (tester) async {
      final fake = _FakeAboutServer()..rejectImage = true;
      final about = AboutContentProvider();
      await tester.pumpWidget(await _buildHarness(fake: fake, role: 'worker', providerOut: about));
      await pumpUntil(tester, () => about.isLoaded && !about.isLoading);
      var picks = 0;
      final result = showAboutEditorDialog(
        tester.element(find.byType(AboutScreen)),
        initialTopic: 'artisans',
        existing: about.artisans.first,
        pickImage: () async => AboutPickedImage(
          bytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
          filename: 'pick-${++picks}.png',
          contentType: 'image/png',
        ),
      );
      await tester.pumpAndSettle();
      final row = fake.db['artisans']!.first;
      row['summary_vi'] = 'Changed by B';
      row['version'] = 2;
      final pick = find.byKey(const Key('about-editor-pick-image'));
      final save = find.byKey(const Key('about-editor-save'));
      await tester.tap(pick);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('about-editor-title-vi')), 'Title by A');
      await tester.tap(save);
      await pumpUntil(tester, () =>
          fake.calls.contains('POST /api/about/minh-man/image') &&
          tester.widget<FilledButton>(save).onPressed != null);
      expect(fake.patches.single.keys, unorderedEquals(['title_vi', 'expected_version', 'base_values']));
      expect(fake.calls.where((call) => call.endsWith('/image')), hasLength(1));
      expect(find.text('Changed by B'), findsOneWidget);
      fake.rejectImage = false;
      if (action == 'remove') {
        final remove = find.byKey(const Key('about-editor-remove-image'));
        await tester.ensureVisible(remove);
        await tester.tap(remove);
      } else if (action == 'replace') {
        await tester.ensureVisible(pick);
        await tester.tap(pick);
      } else {
        await tester.enterText(find.byKey(const Key('about-editor-tag-vi')), 'Tag by A');
      }
      await tester.pumpAndSettle();
      if (action == 'replace') expect(find.textContaining('pick-2.png'), findsOneWidget);
      await tester.tap(save);
      await pumpUntil(tester, () => save.evaluate().isEmpty);
      expect(save, findsNothing);
      expect(fake.patches, hasLength(action == 'edit' ? 2 : 1));
      if (action == 'edit') {
        expect(fake.patches.last, {
          'tag_vi': 'Tag by A',
          'expected_version': 3,
          'base_values': {'tag_vi': ''},
        });
      }
      expect(fake.calls.where((call) => call.endsWith('/image')), hasLength(action == 'remove' ? 1 : 2));
      expect(row['summary_vi'], 'Changed by B');
      expect(row['title_vi'], 'Title by A');
      expect((await result)?.summaryVi, 'Changed by B');
    });
  }

  test('English fallback and custom matchTerms recording match work', () {
    final customTradition = AboutCardData.fromJson({
      'id': 'new-form',
      'topic': 'traditions',
      'title_vi': 'Ca kịch Huế',
      'title_en': '',
      'subtitle_vi': 'Sân khấu mới',
      'subtitle_en': '',
      'summary_vi': 'Nội dung tiếng Việt',
      'summary_en': '',
      'highlights_vi': ['Điểm 1'],
      'highlights_en': [],
      'match_terms': ['ca kịch', 'ca kich'],
      'motif': 'stage',
      'accent_index': 3,
    });
    expect(customTradition.title(false), 'Ca kịch Huế');
    expect(customTradition.summary(false), 'Nội dung tiếng Việt');
    expect(customTradition.highlights(false), ['Điểm 1']);
    expect(
      customTradition.matches(
        title: 'Trích đoạn Ca kịch mới',
        genre: '',
        instruments: '',
        credits: '',
      ),
      isTrue,
    );

    final customArtisan = AboutCardData.fromJson({
      'id': 'new-artisan',
      'topic': 'artisans',
      'title_vi': 'Trần Thị Hoa',
      'motif': 'boat',
      'accent_index': 1,
    });
    expect(
      customArtisan.matches(
        title: 'Nam Bình',
        genre: 'Ca Huế',
        instruments: '',
        credits: 'Nghệ nhân Trần Thị Hoa',
      ),
      isTrue,
    );
  });
}
