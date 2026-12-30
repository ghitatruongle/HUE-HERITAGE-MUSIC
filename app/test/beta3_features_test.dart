import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/core/constants/app_constants.dart';
import 'package:hue_heritage_music/core/localization/app_strings.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/main.dart';
import 'package:hue_heritage_music/models/heritage_item.dart';
import 'package:hue_heritage_music/screens/admin/admin_screen.dart';
import 'package:hue_heritage_music/screens/auth/login_screen.dart';
import 'package:hue_heritage_music/screens/creation/creation_screen.dart';
import 'package:hue_heritage_music/screens/heritage/heritage_list_screen.dart';
import 'package:hue_heritage_music/screens/home/home_screen.dart';
import 'package:hue_heritage_music/screens/transcription/transcription_screen.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/video_resume.dart';
import 'package:hue_heritage_music/services/feature_flags_provider.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/session_media.dart';
import 'package:hue_heritage_music/services/theme_provider.dart';
import 'package:hue_heritage_music/widgets/hue_icons.dart';
import 'package:hue_heritage_music/widgets/maintenance_banner.dart';
import 'package:hue_heritage_music/widgets/heritage_motif.dart';
import 'package:hue_heritage_music/widgets/youtube_embed_player.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Beta3StubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _Beta3StubAdapter(this.handler);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

ResponseBody _jsonBody(String jsonText) => ResponseBody.fromString(
      jsonText,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json']
      },
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'hue_server_url': 'http://127.0.0.1:9999'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '/tmp/hue-beta3-test',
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

  test('Beta3 version bump and YouTube URL extraction', () {
    expect(AppConstants.appVersion, '0.0.10-alpha');
    expect(
      YoutubeEmbedPlayer.extractVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=12s'),
      'dQw4w9WgXcQ',
    );
    expect(
      YoutubeEmbedPlayer.extractVideoId('https://youtu.be/dQw4w9WgXcQ?si=xyz'),
      'dQw4w9WgXcQ',
    );
    expect(
      YoutubeEmbedPlayer.extractVideoId('https://www.youtube.com/shorts/abcdefghijk'),
      'abcdefghijk',
    );
    expect(
      YoutubeEmbedPlayer.extractVideoId('https://evil.example/watch?v=dQw4w9WgXcQ'),
      '',
    );
  });

  test('Ảnh và vị trí nghe tiếp gắn với đúng video, không dùng liên kết sai', () {
    final item = HeritageItem.fromJson({'youtube_url': 'https://youtu.be/abcdefghijk'});
    expect(item.youtubeId, 'abcdefghijk');
    expect(item.hasYoutube, isTrue);
    expect(HeritageItem.fromJson({'youtube_url': 'https://example.org/abcdefghijk'}).hasYoutube, isFalse);
    addTearDown(VideoResume.clear);
    VideoResume.update(item.youtubeId, 13);
    VideoResume.update('12345678901', 8);
    expect(VideoResume.position(item.youtubeId), 13);
    VideoResume.finish(item.youtubeId);
    expect(VideoResume.position(item.youtubeId), 0);
    expect(VideoResume.latest.value, '12345678901');
    VideoResume.clear();
    expect(VideoResume.position('12345678901'), 0);
    expect(VideoResume.latest.value, isNull);
  });

  test('HeritageItem parses YouTube fields and audio availability', () {
    final ytOnly = HeritageItem.fromJson({
      'id': 'yt-1',
      'title': 'Cổ Bản',
      'type': 'Ca Huế',
      'artist': 'Nghệ nhân Huế',
      'youtube_url': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      'youtube_id': 'dQw4w9WgXcQ',
      'has_audio': false,
      'sha256': 'abc',
      'size': 0,
      'created_at': '2026-12-02',
    });
    expect(ytOnly.hasYoutube, isTrue);
    expect(ytOnly.hasAudio, isFalse);
    expect(ytOnly.youtubeId, 'dQw4w9WgXcQ');
  });

  test('Web index.html enlarges loading logo +10% and uses crisp splash image', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('width: 97px'));
    expect(html, contains('height: 97px'));
    expect(html, contains('splash/img/dark-4x.png'));
    expect(html, isNot(contains('<picture id="splash">')));
    expect(File('web/favicon.png').lengthSync(), greaterThan(1500));
  });

  testWidgets('Entry gate shows Login/Register/Guest and keeps invite code on Register', (tester) async {
    const s = AppStrings('vi');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _Beta3StubAdapter(
      (o) async => _jsonBody('{"creation_enabled":true,"transcription_enabled":true}'),
    );
    final auth = AuthService();

    await tester.pumpWidget(
      HueHeritageApp(
        config: server,
        theme: ThemeProvider(),
        history: HistoryService(),
        locale: LocaleProvider()..setLocale('vi'),
        auth: auth,
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(RiverScene), findsNothing);
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.text(s.authGuestBtn), findsOneWidget);

    await tester.tap(find.text(s.authTabRegister));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(s.authInviteLabel), findsOneWidget);
    expect(find.text(s.authGuestBtn), findsOneWidget);

    await tester.ensureVisible(find.text(s.authGuestBtn));
    await tester.pump();
    await tester.tap(find.text(s.authGuestBtn));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('Creation & Transcription show MaintenanceBanner when disabled, Chief Admin bypasses', (tester) async {
    const s = AppStrings('vi');
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _Beta3StubAdapter((options) async {
      if (options.path.contains('/api/music/heritage-tunes')) {
        return _jsonBody('[]');
      }
      if (options.path.contains('/api/music/models')) {
        return _jsonBody('{"loras":[]}');
      }
      if (options.path.contains('/api/heritage')) {
        return _jsonBody('{"items":[],"total":0}');
      }
      return _jsonBody('{"creation_enabled":false,"transcription_enabled":false}');
    });

    final flags = FeatureFlagsProvider()..applyLocal(creationEnabled: false, transcriptionEnabled: false);
    final workerAuth = AuthService();
    await workerAuth.save(token: 'w-tok', username: 'worker1', role: 'worker');

    Widget wrapScreen(Widget child, AuthService a) => MultiProvider(
          providers: [
            ChangeNotifierProvider<ServerConfig>.value(value: server),
            ChangeNotifierProvider<AuthService>.value(value: a),
            ChangeNotifierProvider<FeatureFlagsProvider>.value(value: flags),
            ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
            ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
            ChangeNotifierProvider<SessionMedia>.value(value: SessionMedia()),
          ],
          child: MaterialApp(theme: AppTheme.lightTheme, home: Scaffold(body: child)),
        );

    await tester.pumpWidget(wrapScreen(const CreationScreen(), workerAuth));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(MaintenanceBanner), findsOneWidget);
    expect(find.text(s.featureMaintenanceTitle), findsOneWidget);

    await tester.pumpWidget(wrapScreen(const TranscriptionScreen(), workerAuth));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(MaintenanceBanner), findsOneWidget);
    expect(find.text(s.featureMaintenanceTitle), findsOneWidget);

    final adminAuth = AuthService();
    await adminAuth.save(token: 'a-tok', username: 'ghitatruongle', role: 'admin');
    await tester.pumpWidget(wrapScreen(const TranscriptionScreen(), adminAuth));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(MaintenanceBanner), findsNothing);
    expect(find.text(s.transcribePickBtn), findsOneWidget);
  });

  testWidgets('HeritageListScreen renders YouTube player & ornamented lyrics toggle without overflow at 320px', (tester) async {
    const s = AppStrings('vi');
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);

    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _Beta3StubAdapter((options) async {
      return _jsonBody('''{
        "items": [{
          "id": "g1",
          "title": "Hò Mái Nhì, Nam Bình",
          "type": "Ca Huế",
          "artist": "Nghệ nhân Huế",
          "youtube_url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
          "youtube_id": "dQw4w9WgXcQ",
          "has_audio": false,
          "lyrics": "Lời chuẩn",
          "lyrics_with_ornaments": "Hơ... ơ... Lời có luyến láy",
          "sha256": "abc123",
          "size": 0,
          "created_at": "2026-12-02"
        }],
        "total": 1
      }''');
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const Scaffold(body: HeritageListScreen())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Hò Mái Nhì, Nam Bình'));
    await tester.pumpAndSettle();

    expect(find.byType(YoutubeEmbedPlayer), findsOneWidget);
    final scrollable = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(
      find.text(s.lyricsTabPlain),
      150,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('Hơ... ơ... Lời có luyến láy'), findsOneWidget);
    expect(find.text(s.lyricsTabPlain), findsOneWidget);

    await tester.tap(find.text(s.lyricsTabPlain));
    await tester.pumpAndSettle();
    expect(find.text('Lời chuẩn'), findsOneWidget);
    expect(find.text(s.localAudioTabLabel), findsNothing);
    expect(find.text(s.lyricsCopyBtn), findsOneWidget);
    expect(find.text(s.lyricsDownloadBtn), findsOneWidget);
    expect(find.text('A-'), findsOneWidget);
    expect(find.text('A+'), findsOneWidget);
    await tester.tap(find.text('A+'));
    await tester.pumpAndSettle();
    expect(find.text('SHA-256'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HeritageListScreen hides server audio when heritageAudioPublic is false', (tester) async {
    const s = AppStrings('vi');
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _Beta3StubAdapter((options) async {
      return _jsonBody('''{
        "items": [{
          "id": "g2",
          "title": "Bài nội bộ chưa gắn YouTube",
          "type": "Ca Huế",
          "artist": "Nghệ nhân Huế",
          "youtube_url": "",
          "youtube_id": "",
          "has_audio": true,
          "lyrics": "Lời bài hát chỉ để xem và tải về",
          "lyrics_with_ornaments": "",
          "sha256": "def456",
          "size": 1234,
          "created_at": "2026-12-02"
        }],
        "total": 1
      }''');
    });

    final flags = FeatureFlagsProvider()..applyLocal(heritageAudioPublic: false);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<FeatureFlagsProvider>.value(value: flags),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const Scaffold(body: HeritageListScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(s.heritageFilterNhaNhac), findsOneWidget);
    expect(find.text(s.heritageFilterInstrumental), findsOneWidget);
    await tester.tap(find.text('Bài nội bộ chưa gắn YouTube'));
    await tester.pumpAndSettle();

    expect(find.text(s.localAudioTabLabel), findsNothing);
    expect(find.text(s.youtubeNoAudioYet), findsOneWidget);
    expect(find.text('Lời bài hát chỉ để xem và tải về'), findsOneWidget);
    expect(find.text(s.lyricsDownloadBtn), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HomeScreen displays featured showcase cards and maintenance badge when creation disabled', (tester) async {
    const s = AppStrings('vi');
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1024, 900);
    addTearDown(tester.view.reset);

    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _Beta3StubAdapter((options) async {
      if (options.path.contains('/api/system/features')) {
        return _jsonBody('{"creation_enabled":false,"transcription_enabled":true,"heritage_audio_public":false}');
      }
      if (options.path.contains('/api/heritage')) {
        return _jsonBody('''{
          "items": [
            {
              "id": "f1",
              "title": "Lưu Thủy Kim Tiền",
              "type": "Nhã nhạc",
              "artist": "Đội Nhã nhạc Huế",
              "youtube_url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
              "youtube_id": "dQw4w9WgXcQ",
              "has_audio": false,
              "lyrics": "",
              "sha256": "aaa",
              "size": 0,
              "created_at": "2026-12-03"
            },
            {
              "id": "f2",
              "title": "Nam Bình",
              "type": "Ca Huế",
              "artist": "Nghệ nhân Huế",
              "youtube_url": "",
              "youtube_id": "",
              "has_audio": false,
              "lyrics": "Lời Nam Bình mẫu",
              "sha256": "bbb",
              "size": 0,
              "created_at": "2026-12-03"
            }
          ],
          "total": 2
        }''');
      }
      return _jsonBody('{}');
    });

    final flags = FeatureFlagsProvider()..applyLocal(creationEnabled: false, heritageAudioPublic: false);
    final auth = AuthService()..continueAsGuest();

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
        child: MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(s.featureBadgeMaintenance), findsOneWidget);
    expect(find.text(s.homeFeaturedTitle), findsOneWidget);
    expect(find.text('Lưu Thủy Kim Tiền'), findsOneWidget);
    expect(find.text('Nam Bình'), findsOneWidget);
    expect(find.text(s.homeLoginPromptBtn), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Admin dashboard exposes maintenance switches and storage YouTube CTA for admin', (tester) async {
    const s = AppStrings('vi');
    Future<void> settleDashboard() async {
      if (!kIsWeb) {
        await tester.pumpAndSettle();
        return;
      }
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    var vocalEnabled = false;
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _Beta3StubAdapter((options) async {
      if (options.path == '/api/admin/vocal-preview') {
        if (options.method == 'PATCH') vocalEnabled = options.data['enabled'] as bool;
        return _jsonBody('{"enabled":$vocalEnabled,"ready":$vocalEnabled}');
      }
      if (options.path.contains('/api/admin/stats')) {
        return _jsonBody('''{
          "users":{"total":2,"active":2,"workers":1},
          "invites":{"total":1,"unused":1},
          "storage":{"items_total":1,"items_bytes":0,"derived_files":0,"derived_bytes":0,"generated_bytes":0},
          "tasks":{"by_status":{},"by_kind":{}},
          "engine_online":false
        }''');
      }
      if (options.path.contains('/api/admin/storage')) {
        return _jsonBody('''{
          "items_total":1,"count":1,
          "items":[{
            "id":"it1","title":"Cổ Bản","type":"Ca Huế","filename":"","size":0,"created_at":"2026-12-02",
            "original_exists":false,"has_audio":false,"youtube_url":"","youtube_id":"",
            "lyrics":"","lyrics_with_ornaments":"","visibility":"public","owner_username":"",
            "derived_files":[],"derived_bytes":0
          }]
        }''');
      }
      if (options.path.contains('/api/system/features')) {
        return _jsonBody('{"creation_enabled":true,"transcription_enabled":true}');
      }
      return _jsonBody('{}');
    });

    final adminAuth = AuthService();
    await adminAuth.save(token: 'a-tok', username: 'ghitatruongle', role: 'admin');
    final flags = FeatureFlagsProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: server),
          ChangeNotifierProvider<AuthService>.value(value: adminAuth),
          ChangeNotifierProvider<FeatureFlagsProvider>.value(value: flags),
          ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const AdminScreen()),
      ),
    );
    await settleDashboard();

    expect(find.text(s.featureToggleTitle), findsOneWidget);
    expect(find.text(s.featureToggleCreationLabel), findsOneWidget);
    expect(find.text(s.featureToggleTranscriptionLabel), findsOneWidget);
    expect(find.text(s.featureTogglePublicAudioLabel), findsOneWidget);
    final vocal = find.text(s.vocalPreviewAdminTitle);
    await tester.ensureVisible(vocal);
    await settleDashboard();
    expect(find.text(s.vocalPreviewOff), findsOneWidget);
    await tester.tap(vocal);
    await settleDashboard();
    expect(vocalEnabled, isTrue);
    expect(find.text(s.vocalPreviewOn), findsOneWidget);
    await tester.tap(vocal);
    await settleDashboard();
    expect(vocalEnabled, isFalse);

    await tester.tap(find.text(s.adminTabStorage));
    await settleDashboard();
    expect(find.text(s.youtubeAddTitle), findsOneWidget);
    expect(find.text(s.libraryFilterMissingYoutube), findsOneWidget);
    expect(find.text(s.libraryAttachYoutubeBtn), findsOneWidget);
    expect(find.byIcon(HueIcons.edit), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
