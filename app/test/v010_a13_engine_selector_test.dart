import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/models/lesson.dart';
import 'package:hue_heritage_music/screens/learning/lesson_practice_view.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/session_media.dart';
import 'package:hue_heritage_music/services/theme_provider.dart';
import 'package:hue_heritage_music/widgets/overlay_pitch_chart.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _dummyWav() {
  const sr = 16000;
  const samples = 24000;
  const dataLen = samples * 2;
  final bd = ByteData(44 + dataLen);
  final bytes = bd.buffer.asUint8List();
  bytes.setRange(0, 4, utf8.encode('RIFF'));
  bd.setUint32(4, 36 + dataLen, Endian.little);
  bytes.setRange(8, 12, utf8.encode('WAVE'));
  bytes.setRange(12, 16, utf8.encode('fmt '));
  bd.setUint32(16, 16, Endian.little);
  bd.setUint16(20, 1, Endian.little);
  bd.setUint16(22, 1, Endian.little);
  bd.setUint32(24, sr, Endian.little);
  bd.setUint32(28, sr * 2, Endian.little);
  bd.setUint16(32, 2, Endian.little);
  bd.setUint16(34, 16, Endian.little);
  bytes.setRange(36, 40, utf8.encode('data'));
  bd.setUint32(40, dataLen, Endian.little);
  return bytes;
}

const Map<String, dynamic> _lessonSummary = {
  'id': 't13-lesson',
  'title': 'Tu Dai Canh A13',
  'type': 'Ca Hue',
  'artist': 'ART_01',
  'mode_system': 'Nam',
  'bpm': 60,
  'has_ornaments': false,
  'sections': 1,
};

const Map<String, dynamic> _lessonDetail = {
  'id': 't13-lesson',
  'title': 'Tu Dai Canh A13',
  'lyrics': 'Tinh tang oi',
  'lyrics_plain': 'Tinh tang oi',
  'lyrics_with_ornaments': 'Tinh tang oi',
  'mode_system': 'Nam',
  'bpm': 60,
  'pitch_source': 'vocal',
  'sections': [
    {
      'index': 0,
      'start': 0,
      'end': 4,
      'duration': 4,
      'lyrics': 'Tinh tang oi',
      'has_sample': true,
      'sample_url': '/api/lessons/t13-lesson/sections/0/sample.wav',
    },
  ],
  'contour': {'times': [], 'f0': []},
};

class _A13MockAdapter implements HttpClientAdapter {
  final List<Map<String, dynamic>> practiceCalls = [];
  final List<Map<String, dynamic>> progressItems = [];
  bool meIsBeta;
  bool? aiAvailable = true;
  int? aiErrorStatus;
  Map<String, dynamic>? aiErrorBody;
  bool aiInvalidScore;
  double classicScore;
  double aiScore;

  _A13MockAdapter({
    this.meIsBeta = true,
    this.aiErrorStatus,
    this.aiErrorBody,
    this.aiInvalidScore = false,
    this.classicScore = 81.5,
    this.aiScore = 92.4,
  });

  ResponseBody _json(Object data, [int status = 200]) {
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    if (path == '/api/lessons/engines') {
      if (aiAvailable == null) {
        throw DioException.connectionError(requestOptions: options, reason: 'offline');
      }
      return _json({
        'engines': [
          {'id': 'classic', 'available': true},
          {'id': 'ghm_vocal_v1_preview', 'available': aiAvailable},
        ],
      });
    }
    if (path.contains('/api/auth/me')) {
      return _json({
        'username': 'tester13',
        'email': 'tester13@gmail.com',
        'role': 'user',
        'is_beta': meIsBeta,
      });
    }
    if (path.contains('/api/lessons/scales')) {
      return _json([]);
    }
    if (path.contains('/api/lessons/my-progress')) {
      return _json({
        'items': progressItems,
        'server_history': true,
        'server_today': '2026-12-30',
        'server_utc_now': '2026-12-30T10:00:00',
      });
    }
    if (path.contains('/api/lessons/t13-lesson/practice')) {
      final qp = Map<String, dynamic>.from(options.queryParameters);
      practiceCalls.add(qp);
      final engine = qp['engine']?.toString() ?? 'classic';
      final takeId = qp['take_id']?.toString() ?? '';
      final mode = qp['mode']?.toString() ?? (engine == 'classic' ? 'standard' : 'freestyle');
      if (engine == 'ghm_vocal_v1_preview') {
        if (aiErrorStatus != null) {
          return _json(aiErrorBody ?? {'detail': 'vocal preview engine busy'}, aiErrorStatus!);
        }
        if (aiInvalidScore) {
          return _json({
            'engine': 'ghm_vocal_v1_preview',
            'engine_version': 'ghm_vocal_v1_preview_a13',
            'take_id': takeId,
            'progress_saved': false,
            'reference': 'vocal',
            'section': {'index': 0, 'start': 0, 'end': 4, 'duration': 4, 'lyrics': 'Tinh tang oi'},
            'lesson_title': 'Tu Dai Canh A13',
            'metrics': {
              'engine': 'ghm_vocal_v1_preview',
              'engine_version': 'ghm_vocal_v1_preview_a13',
              'scoring_version': 'ghm_vocal_v1_preview_a13',
              'mode': 'freestyle',
              'score': 0.0,
              'score_valid': false,
              'ai_status': 'bleed',
              'quality_status': 'retry_recording',
              'quality_issues': ['bleed'],
              'key_shift_cents': 0.0,
              'freestyle_score': null,
              'coverage': null,
            },
            'anchors': [],
            'sample': {'times': [], 'f0': []},
            'user_warped': {'times': [], 'f0': []},
            'notes': [],
            'words': [],
          });
        }
        progressItems.removeWhere((e) => e['take_id'] == takeId && e['engine'] == 'ghm_vocal_v1_preview');
        progressItems.insert(0, {
          'take_id': takeId,
          'lesson_id': 't13-lesson',
          'section': 0,
          'score': aiScore,
          'pitch_score': 0.0,
          'rhythm_score': 0.0,
          'stability_score': 0.0,
          'engine': 'ghm_vocal_v1_preview',
          'engine_version': 'ghm_vocal_v1_preview_a13',
          'mode': 'freestyle',
          'score_valid': true,
          'coverage': 0.88,
          'key_shift_cents': 200.0,
          'created_at': '2026-12-30T10:02:00',
        });
        return _json({
          'engine': 'ghm_vocal_v1_preview',
          'engine_version': 'ghm_vocal_v1_preview_a13',
          'take_id': takeId,
          'progress_saved': true,
          'reference': 'sample',
          'section': {'index': 0, 'start': 0, 'end': 4, 'duration': 4, 'lyrics': 'Tinh tang oi'},
          'lesson_title': 'Tu Dai Canh A13',
          'metrics': {
            'engine': 'ghm_vocal_v1_preview',
            'engine_version': 'ghm_vocal_v1_preview_a13',
            'scoring_version': 'ghm_vocal_v1_preview_a13',
            'mode': 'freestyle',
            'score': aiScore,
            'score_valid': true,
            'ai_status': 'ok',
            'review_quarter': 2,
            'analyzed_seconds': 8.0,
            'quality_status': 'ok',
            'quality_issues': [],
            'key_shift_cents': 200.0,
            'freestyle_score': aiScore,
            'coverage': 0.88,
          },
          'anchors': [
            {'ref': 0.8, 'take': 0.9, 'error': 12, 'verdict': 'ok'},
            {'ref': 2.1, 'take': 2.2, 'error': 75, 'verdict': 'off'},
          ],
          'sample': {'times': [], 'f0': []},
          'user_warped': {'times': [], 'f0': []},
          'notes': [],
          'words': [],
        });
      }
      progressItems.removeWhere((e) => e['take_id'] == takeId && e['engine'] == 'classic');
      progressItems.insert(0, {
        'take_id': takeId,
        'lesson_id': 't13-lesson',
        'section': 0,
        'score': classicScore,
        'pitch_score': 83.0,
        'rhythm_score': 79.0,
        'stability_score': 82.0,
        'engine': 'classic',
        'engine_version': 'dsp_v2',
        'mode': mode,
        'score_valid': true,
        'created_at': '2026-12-30T10:01:00',
      });
      return _json({
        'engine': 'classic',
        'engine_version': 'dsp_v2',
        'take_id': takeId,
        'progress_saved': true,
        'reference': 'sample',
        'section': {'index': 0, 'start': 0, 'end': 4, 'duration': 4, 'lyrics': 'Tinh tang oi'},
        'lesson_title': 'Tu Dai Canh A13',
        'metrics': {
          'engine': 'classic',
          'engine_version': 'dsp_v2',
          'scoring_version': 'dsp_v2',
          'mode': mode,
          'score': classicScore,
          'score_valid': true,
          'pitch_score': 83.0,
          'rhythm_score': 79.0,
          'stability_score': 82.0,
          'mean_abs_cents': 22.0,
          'matched_notes': 4,
          'unmatched_notes': 0,
          'missing_notes': 0,
          'quality_status': 'ok',
          'quality_issues': [],
        },
        'anchors': [],
        'sample': {'times': [0.0, 1.0], 'f0': [220.0, 261.0]},
        'user_warped': {'times': [0.0, 1.0], 'f0': [222.0, 260.0]},
        'notes': [],
        'words': [],
      });
    }
    if (path.contains('/api/lessons/t13-lesson')) {
      return _json(_lessonDetail);
    }
    if (path.contains('/api/lessons')) {
      return _json([_lessonSummary]);
    }
    return _json({});
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _loadBundledFonts() async {
  final be = FontLoader('BeVietnamPro');
  for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    be.addFont(rootBundle.load('assets/fonts/BeVietnamPro-$f.ttf'));
  }
  await be.load();
  final playfair = FontLoader('PlayfairDisplay')
    ..addFont(rootBundle.load('assets/fonts/PlayfairDisplay.ttf'));
  playfair.addFont(rootBundle.load('assets/fonts/PlayfairDisplay-SemiBold.ttf'));
  playfair.addFont(rootBundle.load('assets/fonts/PlayfairDisplay-Bold.ttf'));
  await playfair.load();
}

Future<void> _settle(WidgetTester tester, [int steps = 10]) async {
  for (var i = 0; i < steps; i++) {
    if (kIsWeb) await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 60));
  }
}

class _TestServerConfig extends ServerConfig {
  final String _url;
  _TestServerConfig(this._url);
  @override
  String get baseUrl => _url;
}

class _TestAuthService extends AuthService {
  String _tRole;
  bool _tBeta;
  final bool _tGuest;
  final String? _tUsername;
  final String? _tToken;

  _TestAuthService({
    String role = 'user',
    bool isBeta = false,
    bool isGuest = false,
    String? username = 'tester13',
    String? token = 'tok-a13',
  })  : _tRole = role,
        _tBeta = isBeta,
        _tGuest = isGuest,
        _tUsername = username,
        _tToken = isGuest ? null : token;

  @override
  String get role => _tRole;
  @override
  bool get isBeta => !_tGuest && _tBeta;
  @override
  bool get isGuest => _tGuest;
  @override
  bool get isAdmin => !_tGuest && _tRole == 'admin';
  @override
  bool get isStaff => !_tGuest && (_tRole == 'admin' || _tRole == 'worker');
  @override
  bool get canUseBetaFeatures => isAdmin || isStaff || isBeta;
  @override
  String? get username => _tUsername;
  @override
  String? get token => _tToken;
  @override
  bool get isLoggedIn => !_tGuest && _tToken != null && _tToken.isNotEmpty;

  @override
  Future<void> validateSession(String serverUrl, {Dio? dio}) async {
    if (dio == null || _tGuest) return;
    final target = serverUrl.isNotEmpty ? serverUrl : dio.options.baseUrl;
    final res = await dio.get(
      '$target/api/auth/me',
      options: Options(validateStatus: (code) => code != null && code < 500),
    );
    if (res.statusCode == 200 && res.data is Map) {
      final data = Map<String, dynamic>.from(res.data as Map);
      final freshRole = (data['role'] ?? _tRole).toString();
      _tRole = (freshRole == 'admin' || freshRole == 'worker') ? freshRole : 'user';
      _tBeta = data['is_beta'] == true;
      notifyListeners();
    }
  }
}

Future<void> _finishWeb(WidgetTester tester) async {
  if (!kIsWeb) return;
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

Future<({AuthService auth, HistoryService history, ServerConfig server, LocaleProvider locale})> _pumpView(
  WidgetTester tester, {
  required _A13MockAdapter adapter,
  String role = 'user',
  bool isBeta = false,
  bool guest = false,
  String lang = 'vi',
  Size size = const Size(900, 1400),
  Uint8List? initialTakeBytes,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final server = _TestServerConfig('https://dev.example.test');
  server.api.dio.options.baseUrl = 'https://dev.example.test';
  server.api.dio.httpClientAdapter = adapter;

  final auth = _TestAuthService(
    role: role,
    isBeta: isBeta,
    isGuest: guest,
    username: guest ? null : 'tester13',
  );
  final history = HistoryService();
  final locale = LocaleProvider()..setLocale(lang);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ServerConfig>.value(value: server),
        ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
        ChangeNotifierProvider<HistoryService>.value(value: history),
        ChangeNotifierProvider<LocaleProvider>.value(value: locale),
        ChangeNotifierProvider<AuthService>.value(value: auth),
        ChangeNotifierProvider<SessionMedia>.value(value: SessionMedia()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: LessonPracticeView(initialTakeBytes: initialTakeBytes)),
      ),
    ),
  );
  await _settle(tester, 8);
  await tester.tap(find.byType(DropdownButtonFormField<Lesson>));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.text('Tu Dai Canh A13').last);
  await _settle(tester, 12);
  return (auth: auth, history: history, server: server, locale: locale);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const connChannel = MethodChannel('dev.fluttercommunity.plus/connectivity');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      connChannel,
      (call) async => <String>['wifi'],
    );
    if (!kIsWeb) {
      await _loadBundledFonts();
      const secureChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        secureChannel,
        (call) async => null,
      );
    }
  });

  testWidgets('Engine selector visibility by role and beta', (tester) async {
    await _pumpView(tester, adapter: _A13MockAdapter(meIsBeta: false), guest: true);
    expect(find.text('Máy chấm'), findsNothing);
    expect(find.text('GHM Vocal V1 Preview · YIN + AI'), findsNothing);

    await _pumpView(tester, adapter: _A13MockAdapter(meIsBeta: false), role: 'user', isBeta: false);
    expect(find.text('Máy chấm'), findsNothing);

    for (final cfg in [
      (role: 'user', isBeta: true),
      (role: 'worker', isBeta: false),
      (role: 'admin', isBeta: false),
    ]) {
      await _pumpView(tester, adapter: _A13MockAdapter(), role: cfg.role, isBeta: cfg.isBeta);
      expect(find.text('Máy chấm'), findsOneWidget);
      expect(find.text('Máy chấm hiện tại'), findsWidgets);
      expect(find.text('GHM Vocal V1 Preview · YIN + AI'), findsOneWidget);
      final classicChip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Máy chấm hiện tại'));
      expect(classicChip.selected, isTrue);
    }
    await _finishWeb(tester);
  });

  testWidgets('YIN unavailable and offline keep classic enabled until refresh', (tester) async {
    final adapter = _A13MockAdapter()..aiAvailable = false;
    await _pumpView(tester, adapter: adapter, role: 'user', isBeta: true, initialTakeBytes: _dummyWav());
    final ai = find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI');
    final refresh = find.byTooltip('Kiểm tra lại máy chấm YIN');
    expect(tester.widget<ChoiceChip>(ai).onSelected, isNull);
    expect(find.text('Tạm thời không khả dụng'), findsOneWidget);
    await tester.ensureVisible(find.text('Chấm điểm'));
    await tester.tap(find.text('Chấm điểm'));
    await _settle(tester, 8);
    expect(adapter.practiceCalls.single['engine'], isNull);
    adapter.aiAvailable = null;
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await _settle(tester, 4);
    expect(tester.widget<ChoiceChip>(ai).onSelected, isNull);
    adapter.aiAvailable = true;
    await tester.tap(refresh);
    await _settle(tester, 4);
    expect(tester.widget<ChoiceChip>(ai).onSelected, isNotNull);
    expect(refresh, findsNothing);
    await _finishWeb(tester);
  });

  testWidgets('Mode memory when switching between classic and YIN', (tester) async {
    await _pumpView(tester, adapter: _A13MockAdapter(), role: 'user', isBeta: true);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Tự do (dịch giọng)'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Tự do (dịch giọng)'));
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Tự do (dịch giọng)')).selected, isTrue);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
    await tester.pump();
    expect(find.text('Chế độ Freestyle · tốc độ 0,5–1,5× (cần mạng). Nên dùng tai nghe.'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Chuẩn'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Máy chấm hiện tại'));
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Tự do (dịch giọng)')).selected, isTrue);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Chuẩn'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Máy chấm hiện tại'));
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Chuẩn')).selected, isTrue);
    await _finishWeb(tester);
  });

  testWidgets('Re-grade same take with both engines preserves separate results and counts 1 take', (tester) async {
    final adapter = _A13MockAdapter(classicScore: 81.0, aiScore: 92.4);
    final ctx = await _pumpView(
      tester,
      adapter: adapter,
      role: 'user',
      isBeta: true,
      initialTakeBytes: _dummyWav(),
    );

    await tester.ensureVisible(find.text('Chấm điểm'));
    await tester.tap(find.text('Chấm điểm'));
    await _settle(tester, 25);
    expect(find.text('81'), findsOneWidget);
    expect(find.byType(OverlayPitchChart), findsOneWidget);

    await tester.ensureVisible(find.text('Chấm lại bằng YIN + AI'));
    await tester.tap(find.text('Chấm lại bằng YIN + AI'));
    await _settle(tester, 25);

    expect(adapter.practiceCalls.length, 2);
    expect(adapter.practiceCalls[0]['engine'], isNull);
    expect(adapter.practiceCalls[1]['engine'], equals('ghm_vocal_v1_preview'));
    expect(adapter.practiceCalls[1]['mode'], equals('freestyle'));
    expect(adapter.practiceCalls[0]['take_id'], equals(adapter.practiceCalls[1]['take_id']));

    expect(find.text('92.4'), findsWidgets);
    expect(find.text('Độ phủ: 88%'), findsOneWidget);
    expect(find.textContaining('AI gợi ý nghe lại đoạn 4.0–6.0'), findsOneWidget);
    expect(find.text('Đã bù tông +2.0 bán cung'), findsOneWidget);
    expect(find.text('Nghe mẫu'), findsOneWidget);
    expect(find.text('Nghe bạn hát'), findsOneWidget);
    expect(find.text('Nhịp'), findsNothing);
    expect(find.text('Độ ổn định'), findsNothing);
    expect(find.byType(OverlayPitchChart), findsNothing);
    expect(find.text('1 lần luyện'), findsOneWidget);
    expect(ctx.history.entries.length, 2);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Máy chấm hiện tại'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Máy chấm hiện tại'));
    await tester.pump();
    expect(find.text('81'), findsOneWidget);
    expect(find.byType(OverlayPitchChart), findsOneWidget);
    expect(find.text('1 lần luyện'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finishWeb(tester);
  });

  testWidgets('Invalid YIN result shows dash, reason, and record again button', (tester) async {
    final adapter = _A13MockAdapter(aiInvalidScore: true);
    await _pumpView(
      tester,
      adapter: adapter,
      role: 'user',
      isBeta: true,
      initialTakeBytes: _dummyWav(),
    );

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
    await tester.pump();
    await tester.ensureVisible(find.text('Chấm điểm'));
    await tester.tap(find.text('Chấm điểm'));
    await _settle(tester, 10);

    expect(find.text('—'), findsOneWidget);
    expect(find.text('Bản mẫu lọt vào mic. Hãy thử dùng tai nghe rồi hát lại.'), findsOneWidget);
    expect(find.text('Thu lại'), findsOneWidget);
    await _finishWeb(tester);
  });

  testWidgets('Error recovery for 429/503/422 and live beta revocation on 403', (tester) async {
    for (final errCase in [
      (code: 429, body: {'detail': 'too many requests'}, needle: 'Máy chấm YIN đang xử lý lượt khác'),
      (code: 503, body: {'detail': 'vocal preview engine unavailable'}, needle: 'chưa sẵn sàng'),
      (
        code: 422,
        body: {'detail': {'code': 'ai_reference_missing', 'message': 'missing'}},
        needle: 'chưa có giọng mẫu tách riêng',
      ),
    ]) {
      final adapter = _A13MockAdapter(aiErrorStatus: errCase.code, aiErrorBody: errCase.body);
      await _pumpView(
        tester,
        adapter: adapter,
        role: 'user',
        isBeta: true,
        initialTakeBytes: _dummyWav(),
      );
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
      await tester.pump();
      await tester.ensureVisible(find.text('Chấm điểm'));
      await tester.tap(find.text('Chấm điểm'));
      await _settle(tester, 8);
      expect(find.textContaining(errCase.needle), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.text('Dùng máy chấm hiện tại'), findsOneWidget);
      await tester.tap(find.text('Dùng máy chấm hiện tại'));
      await tester.pump();
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Máy chấm hiện tại')).selected, isTrue);
    }

    final revokeAdapter = _A13MockAdapter(
      meIsBeta: false,
      aiErrorStatus: 403,
      aiErrorBody: {'detail': 'beta or staff access required for AI vocal preview'},
    );
    final ctx = await _pumpView(
      tester,
      adapter: revokeAdapter,
      role: 'user',
      isBeta: true,
      initialTakeBytes: _dummyWav(),
    );
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
    await tester.pump();
    await tester.ensureVisible(find.text('Chấm điểm'));
    await tester.tap(find.text('Chấm điểm'));
    await _settle(tester, 10);

    expect(ctx.auth.canUseBetaFeatures, isFalse);
    expect(find.text('GHM Vocal V1 Preview · YIN + AI'), findsNothing);
    expect(find.textContaining('Quyền users-beta đã thay đổi'), findsOneWidget);
    expect(find.text('Take 1'), findsOneWidget);
    await _finishWeb(tester);
  });

  testWidgets('EN locale and 320px width render without overflow', (tester) async {
    final adapter = _A13MockAdapter();
    await _pumpView(
      tester,
      adapter: adapter,
      role: 'user',
      isBeta: true,
      lang: 'en',
      size: const Size(320, 800),
      initialTakeBytes: _dummyWav(),
    );
    expect(find.text('Scoring engine'), findsOneWidget);
    expect(find.text('GHM Vocal V1 Preview · YIN + AI'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'GHM Vocal V1 Preview · YIN + AI'));
    await tester.pump();
    await tester.ensureVisible(find.text('Grade'));
    await tester.tap(find.text('Grade'));
    await _settle(tester, 25);
    expect(find.text('Coverage: 88%'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finishWeb(tester);
  });
}
