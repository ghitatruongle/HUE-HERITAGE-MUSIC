import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/api/api_client.dart';
import 'package:hue_heritage_music/core/localization/about_content.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/core/youtube_source.dart';
import 'package:hue_heritage_music/models/heritage_item.dart';
import 'package:hue_heritage_music/screens/history/history_screen.dart';
import 'package:hue_heritage_music/services/audio_focus_coordinator.dart';
import 'package:hue_heritage_music/services/crash_log.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/local_ai/hardware_probe_service_stub.dart' as hw_stub;
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/video_resume.dart';
import 'package:hue_heritage_music/widgets/hue_icons.dart';
import 'package:hue_heritage_music/widgets/media_visibility.dart';
import 'package:hue_heritage_music/widgets/mini_player_bar.dart';
import 'package:hue_heritage_music/widgets/youtube_embed_player.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

class _OkAdapter implements HttpClientAdapter {
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    return ResponseBody.fromString('{"ok":true}', 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _FailAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString('{"detail":"boom"}', 500, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AudioFocusCoordinator.instance.resetForTest();
    VideoResume.clear();
    CrashLog.resetForTest();
    LocaleProvider.currentLanguageCode = 'vi';
  });

  test('YoutubeSource resolves precedence and rejects invalid URLs', () {
    expect(YoutubeSource.resolve('abcdefghijk', ''), 'abcdefghijk');
    expect(
      YoutubeSource.resolve('abcdefghijk', 'https://youtu.be/12345678901'),
      '12345678901',
    );
    expect(YoutubeSource.extractVideoId('youtube.com/watch?v=12345678901'), '12345678901');
    expect(YoutubeSource.extractVideoId('javascript:alert(1)'), '');
    expect(YoutubeSource.extractVideoId('https://example.com/watch?v=12345678901'), '');
    expect(YoutubeSource.extractVideoId('https://youtu.be/short'), '');
  });

  test('VideoResume persists positions and updates latest on finish', () async {
    VideoResume.update('vid11111111', 12);
    VideoResume.update('vid22222222', 25);
    expect(VideoResume.latest.value, 'vid22222222');
    VideoResume.finish('vid22222222');
    expect(VideoResume.latest.value, 'vid11111111');
    expect(VideoResume.position('vid11111111'), 12);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await VideoResume.load();
    expect(VideoResume.position('vid11111111'), 12);
  });

  test('AudioFocusCoordinator pauses previous player on claim and pauseAll', () {
    var pausedA = false;
    var pausedB = false;
    var extPaused = false;
    AudioFocusCoordinator.instance.registerExternalPauser(() => extPaused = true);
    AudioFocusCoordinator.instance.claimFocus(
      AudioFocusSession(
        id: 'a',
        title: 'Track A',
        isPlaying: true,
        onPause: () => pausedA = true,
        onResume: () {},
      ),
    );
    AudioFocusCoordinator.instance.claimFocus(
      AudioFocusSession(
        id: 'b',
        title: 'Track B',
        isPlaying: true,
        onPause: () => pausedB = true,
        onResume: () {},
      ),
    );
    expect(pausedA, isTrue);
    expect(pausedB, isFalse);
    AudioFocusCoordinator.instance.pauseAll();
    expect(pausedB, isTrue);
    expect(extPaused, isTrue);
  });

  testWidgets('MiniPlayerBar renders active session and releases on close', (tester) async {
    var stopped = false;
    AudioFocusCoordinator.instance.claimFocus(
      AudioFocusSession(
        id: 'm1',
        title: 'Nam Binh',
        isPlaying: true,
        duration: const Duration(minutes: 2),
        position: const Duration(seconds: 30),
        onPause: () {},
        onResume: () {},
        onStop: () => stopped = true,
      ),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<LocaleProvider>.value(
        value: LocaleProvider()..setLocale('en'),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: MiniPlayerBar()),
        ),
      ),
    );
    expect(find.text('Nam Binh'), findsOneWidget);
    expect(find.text('00:30 / 02:00'), findsOneWidget);
    await tester.tap(find.byTooltip('Close player'));
    await tester.pump();
    expect(stopped, isTrue);
    expect(AudioFocusCoordinator.instance.active, isNull);
  });

  testWidgets('MediaVisibility honors active flag and TickerMode', (tester) async {
    bool? captured;
    await tester.pumpWidget(
      MediaVisibility(
        active: false,
        child: Builder(builder: (ctx) {
          captured = MediaVisibility.of(ctx);
          return const SizedBox();
        }),
      ),
    );
    expect(captured, isFalse);
    await tester.pumpWidget(
      TickerMode(
        enabled: false,
        child: MediaVisibility(
          active: true,
          child: Builder(builder: (ctx) {
            captured = MediaVisibility.of(ctx);
            return const SizedBox();
          }),
        ),
      ),
    );
    expect(captured, isFalse);
  });

  testWidgets('YoutubeEmbedPlayer handles invalid URL and copies valid link', (tester) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text']?.toString();
        }
        return null;
      },
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<LocaleProvider>.value(
        value: LocaleProvider()..setLocale('en'),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: YoutubeEmbedPlayer(youtubeUrl: 'not-a-url'),
          ),
        ),
      ),
    );
    expect(find.textContaining('Invalid'), findsOneWidget);
    await tester.pumpWidget(
      ChangeNotifierProvider<LocaleProvider>.value(
        value: LocaleProvider()..setLocale('en'),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: YoutubeEmbedPlayer(youtubeUrl: 'https://youtu.be/12345678901', startSeconds: 15),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Copy link'));
    await tester.pump();
    expect(copied, 'https://www.youtube.com/watch?v=12345678901&t=15s');
  });

  test('CrashLog writes, flushes once, and keeps log on failure', () async {
    final dir = Directory.systemTemp.createTempSync('ghm_crash_');
    addTearDown(() => dir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
    await CrashLog.write('first boom');
    final failDio = Dio(BaseOptions(baseUrl: 'http://localhost'))..httpClientAdapter = _FailAdapter();
    await CrashLog.flushToServer(failDio, '0.0.8', 'macos');
    final logFile = File('${dir.path}/hue_crash_log.txt');
    expect(logFile.existsSync(), isTrue);
    expect(logFile.readAsStringSync(), contains('first boom'));

    final okAdapter = _OkAdapter();
    final okDio = Dio(BaseOptions(baseUrl: 'http://localhost'))..httpClientAdapter = okAdapter;
    await CrashLog.flushToServer(okDio, '0.0.8', 'macos');
    await CrashLog.flushToServer(okDio, '0.0.8', 'macos');
    expect(okAdapter.calls, 1);
  });

  test('HardwareProbeService web stub reports unsupported safely', () async {
    expect(hw_stub.HardwareProbeService.isDesktopSupported, isFalse);
    expect(hw_stub.HardwareProbeService.isLocalAiSupported, isFalse);
    expect(hw_stub.HardwareProbeService.shouldAutoProbe, isFalse);
    expect(await hw_stub.HardwareProbeService.probeFreeDiskGb(), isNull);
    final profile = await hw_stub.HardwareProbeService.probe();
    expect(profile.osName, 'web');
  });

  test('ServerConfig.normalize rejects unsafe schemes', () {
    expect(ServerConfig.normalize('javascript:alert(1)'), '');
    expect(ServerConfig.normalize('ftp://example.com'), '');
    expect(ServerConfig.normalize('https://example.com/api/'), 'https://example.com');
  });

  testWidgets('HistoryScreen Light Mode Clear History button meets WCAG AA contrast', (tester) async {
    final history = HistoryService();
    await history.add(
      HistoryEntry(
        id: 'h1',
        kind: 'instruments',
        title: 'Dan tranh clip',
        status: 'done',
        at: DateTime(2026, 12, 20, 10, 0),
      ),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('en')),
          ChangeNotifierProvider<HistoryService>.value(value: history),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const HistoryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final clearBtn = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('Clear History'),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      ),
    );
    final fg = clearBtn.style!.foregroundColor!.resolve({})!;
    final bg = AppTheme.lightTheme.colorScheme.surface;
    expect(_contrastRatio(fg, bg), greaterThanOrEqualTo(4.5));
    expect(find.textContaining('Instruments (1)'), findsOneWidget);
  });

  test('100 percent EN/VI localization covers ApiClient, HeritageItem, and AboutCardData', () {
    final err = DioException(
      requestOptions: RequestOptions(path: '/api/x'),
      response: Response(requestOptions: RequestOptions(path: '/api/x'), statusCode: 403),
      type: DioExceptionType.badResponse,
    );
    expect(ApiClient.describe(err, languageCode: 'vi'), 'Bạn không có quyền thực hiện hành động này.');
    expect(ApiClient.describe(err, languageCode: 'en'), 'You do not have permission to perform this action.');

    final item = HeritageItem(
      id: '1',
      title: 'T',
      type: 'Ca Hue',
      artist: 'A',
      sha256: 's',
      size: 0,
      createdAt: '',
    );
    LocaleProvider.currentLanguageCode = 'en';
    expect(item.metadataRows().containsKey('Type'), isTrue);
    expect(kAboutInstruments.every((c) => (c.sourceLabelEn ?? '').isNotEmpty), isTrue);
    expect(kAboutArtisans.every((c) => (c.sourceLabelEn ?? '').isNotEmpty), isTrue);
    expect(hueIconLabelsEn.length, equals(hueIconLabels.length));
  });
}
