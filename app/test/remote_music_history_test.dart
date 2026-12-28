import 'dart:async';

import 'package:hue_heritage_music/widgets/media_visibility.dart';
import 'package:hue_heritage_music/api/endpoints/music_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/screens/history/history_screen.dart';
import 'package:hue_heritage_music/widgets/audio_player_bar.dart';
import 'package:dio/dio.dart';
import 'package:hue_heritage_music/services/auth_service.dart';

class _Account extends AuthService {
  @override
  bool get isLoggedIn => true;

  @override
  String get username => 'listener';
}

Map<String, dynamic> _track(int id, [String status = 'done']) => {
      'id': 'id-$id',
      'kind': 'generate',
      'status': status,
      'params': {'prompt': 'Track $id'},
    };

class _HistoryHarness {
  final config = ServerConfig();
  final history = HistoryService();
  final account = _Account();
  final locale = LocaleProvider();
  final requests = <RequestOptions>[];

  Future<void> connect(
      Future<Object?> Function(Map<String, dynamic>) respond) async {
    SharedPreferences.setMockInitialValues({});
    await config.saveServerUrl('https://history.invalid');
    await history.selectAccount(config.baseUrl, account.username);
    config.api.dio.interceptors
        .add(InterceptorsWrapper(onRequest: (o, h) async {
      requests.add(o);
      final data = await respond(o.queryParameters);
      if (data is DioExceptionType) {
        h.reject(DioException(requestOptions: o, type: data));
      } else {
        h.resolve(Response(requestOptions: o, data: data));
      }
    }));
  }

  Future<void> show(WidgetTester tester, bool visible,
      {bool settle = true}) async {
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: account),
          ChangeNotifierProvider.value(value: history),
          ChangeNotifierProvider.value(value: config),
          ChangeNotifierProvider.value(value: locale),
        ],
        child: MaterialApp(
            home: MediaVisibility(
                active: visible, child: const HistoryScreen()))));
    if (settle) await tester.pump(const Duration(milliseconds: 50));
  }

  Finder get more => find.byKey(const Key('history-load-more'));

  Future<void> loadMore(WidgetTester tester) async {
    await tester.scrollUntilVisible(more, 300,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    FlutterSecureStorage.setMockInitialValues({});
  });
  for (final supported in [true, false]) {
    test('Retry lost music response when supported=$supported', () async {
      final session = AuthService();
      await session.save(token: 'test-session', username: 'listener');
      final keys = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'));
      dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        if (o.path == '/health') {
          h.resolve(Response(
              requestOptions: o, data: {'music_idempotency': supported}));
          return;
        }
        keys.add(o.headers['Idempotency-Key'] as String);
        if (keys.length == 1) {
          h.reject(DioException(
              requestOptions: o, type: DioExceptionType.connectionError));
          return;
        }
        h.resolve(Response(
            requestOptions: o, data: {'id': 'same-job', 'status': 'queued'}));
      }));
      final result = MusicApi(dio).singOriginal(heritageId: 'tune');
      final check = supported
          ? expectLater(result.then((t) => t.id), completion('same-job'))
          : expectLater(result, throwsA(isA<DioException>()));
      await check;
      expect(keys.length, supported ? 2 : 1);
      expect(keys.toSet(), hasLength(1));
    });
  }

  for (final state in ['running', 'done', 'missing']) {
    testWidgets('Cold start with remote music $state', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final history = HistoryService();
      await history.selectAccount('https://example.invalid', 'listener');
      if (state != 'missing') {
        await history.add(HistoryEntry(
            id: 'remote-id',
            kind: 'sing_original',
            title: 'Du Xuân',
            status: state,
            at: DateTime.now()));
      }
      final restarted = HistoryService();
      await restarted.selectAccount('https://example.invalid', 'listener');
      final config = ServerConfig();
      await config.saveServerUrl('https://example.invalid');
      var reads = 0;
      config.api.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        reads++;
        expect(o.path, '/api/music/creations');
        h.resolve(Response(requestOptions: o, data: [
          {
            'id': 'remote-id',
            'kind': 'sing_original',
            'status': 'done',
            if (state == 'missing') 'params': {'prompt': 'Du Xuân'},
            'audio_url': '/api/music/generated/remote-id.mp3'
          }
        ]));
      }));
      final locale = LocaleProvider();
      await tester.pumpWidget(MultiProvider(providers: [
        ChangeNotifierProvider<AuthService>.value(value: _Account()),
        ChangeNotifierProvider.value(value: restarted),
        ChangeNotifierProvider.value(value: config),
        ChangeNotifierProvider.value(value: locale),
      ], child: const MaterialApp(home: HistoryScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Du Xuân'), findsOneWidget);
      expect(reads, 1);
      expect(
          find.text('${locale.strings.historyFilterAll} (1)'), findsOneWidget);
      expect(find.text('${locale.strings.navCreation} (1)'), findsOneWidget);
      if (state != 'missing') {
        expect(restarted.entries.single.status, 'done');
      }
      await tester.tap(find.text('Du Xuân'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(locale.strings.taskDownloadBtn), findsOneWidget);
      expect(find.byType(AudioPlayerBar), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final blockPoll in [false, true]) {
    testWidgets(
        'Return refresh supersedes an in-flight ${blockPoll ? "poll" : "initial read"}',
        (tester) async {
      final view = _HistoryHarness();
      final gate = Completer<List>();
      var reads = 0;
      await view.connect((query) async {
        if (query.containsKey('ids')) return gate.future;
        if (++reads == 1) {
          if (blockPoll) return [_track(1, 'queued')];
          return gate.future;
        }
        return [_track(2)];
      });
      await view.show(tester, true);
      if (blockPoll) await tester.pump(const Duration(seconds: 11));
      expect(view.requests, hasLength(blockPoll ? 2 : 1));
      final previous = view.requests.last;
      await view.show(tester, false);
      await tester.pump(const Duration(seconds: 30));
      expect(reads, 1);
      await view.show(tester, true);
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(previous.cancelToken?.isCancelled, isTrue);
      expect(find.text('Track 2'), findsOneWidget);
      gate.complete([_track(1, 'queued')]);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 30));
      expect(view.requests, hasLength(blockPoll ? 3 : 2));
      expect(find.text('Track 1'), findsNothing);
      expect(find.text('Track 2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Immediate hide and return still loads the visible history',
      (tester) async {
    final view = _HistoryHarness();
    await view.connect((query) async => [_track(7)]);
    await view.show(tester, true, settle: false);
    await view.show(tester, false, settle: false);
    await view.show(tester, true);
    await tester.pumpAndSettle();
    expect(find.text('Track 7'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Cancelled second page cannot lock or finish its replacement',
      (tester) async {
    final view = _HistoryHarness();
    final old = Completer<List>();
    final current = Completer<List>();
    var pages = 0;
    await view.connect((query) async {
      if (query['offset'] == 30) {
        return ++pages == 1 ? old.future : current.future;
      }
      return List.generate(30, _track);
    });
    await view.show(tester, true);
    await view.loadMore(tester);
    expect(pages, 1);
    await view.show(tester, false);
    await view.show(tester, true);
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(view.more).onPressed, isNotNull);
    await view.loadMore(tester);
    expect(pages, 2);
    old.complete([_track(100)]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<OutlinedButton>(view.more).onPressed, isNull);
    current.complete([_track(31)]);
    await tester.pumpAndSettle();
    expect(find.text('Track 100'), findsNothing);
    expect(find.text('Track 31'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Returning rechecks loaded pages, keeps surviving tracks and drops deletions',
      (tester) async {
    final view = _HistoryHarness();
    final tracks = List.generate(32, _track);
    await view.connect((query) async =>
        tracks.skip(query['offset'] ?? 0).take(query['limit']).toList());
    await view.show(tester, true);
    await view.loadMore(tester);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Track 31'), 100,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Track 30'), findsOneWidget);
    expect(find.text('Track 31'), findsOneWidget);
    await view.show(tester, false);
    tracks.removeLast();
    await view.show(tester, true);
    await tester.pumpAndSettle();
    expect(find.text('Track 30'), findsOneWidget);
    expect(find.text('Track 31'), findsNothing);
    expect(view.more, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Confirmed missing pending task stops polling without deleting local data',
      (tester) async {
    final view = _HistoryHarness();
    var polls = 0;
    await view.connect((query) async {
      if (!query.containsKey('ids')) {
        return [_track(1, 'queued'), _track(2, 'running')];
      }
      polls++;
      return polls == 1 ? [_track(2)] : [];
    });
    await view.history.add(HistoryEntry(
        id: 'id-1',
        kind: 'generate',
        title: 'Track 1',
        status: 'queued',
        at: DateTime(2026)));
    await view.show(tester, true);
    await tester.pumpAndSettle();
    expect(find.text('Track 1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(view.requests.last.queryParameters['ids'], 'id-1');
    expect(find.text('Track 1'), findsNothing);
    expect(find.text('Track 2'), findsOneWidget);
    expect(view.history.entries.single.id, 'id-1');
    await tester.pump(const Duration(seconds: 45));
    expect(polls, 2);
    await tester.pumpWidget(const SizedBox());
  });

  for (final failure in [
    DioExceptionType.connectionError,
    null,
    [
      {'id': 'id-1'}
    ]
  ]) {
    testWidgets('Bad status response keeps the task until recovery ($failure)',
        (tester) async {
      final view = _HistoryHarness();
      var recovered = false;
      await view.connect((query) async {
        if (recovered) return [_track(1)];
        if (query.containsKey('ids')) return failure;
        return [_track(1, 'queued')];
      });
      await view.show(tester, true);
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(find.text('Track 1'), findsOneWidget);
      expect(find.text(view.locale.strings.musicSyncFailed), findsOneWidget);
      recovered = true;
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(find.text('Track 1'), findsOneWidget);
      expect(find.text(view.locale.strings.musicSyncFailed), findsNothing);
      final count = view.requests.length;
      await tester.pump(const Duration(seconds: 30));
      expect(view.requests, hasLength(count));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('More than 50 pending jobs are checked in complete batches',
      (tester) async {
    final view = _HistoryHarness();
    final batches = <List<String>>[];
    await view.connect((query) async {
      if (query['ids'] != null) {
        final ids = (query['ids'] as String).split(',');
        batches.add(ids);
        return [
          for (final id in ids.take(50)) _track(int.parse(id.substring(3)))
        ];
      }
      final offset = query['offset'] as int? ?? 0;
      return List.generate(
          offset == 0 ? 30 : 25, (i) => _track(i + offset, 'queued'));
    });
    await view.show(tester, true);
    await view.loadMore(tester);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 30));
    expect(batches.map((b) => b.length), [50, 5]);
    expect(batches.expand((b) => b), List.generate(55, (i) => 'id-$i'));
    await tester.pumpWidget(const SizedBox());
  });
}
