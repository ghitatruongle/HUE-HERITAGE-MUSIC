import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/screens/auth/account_manager_section.dart';
import 'package:hue_heritage_music/screens/auth/invite_manager_section.dart';
import 'package:hue_heritage_music/screens/auth/login_screen.dart';
import 'package:hue_heritage_music/screens/settings/settings_screen.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/theme_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _A14Adapter implements HttpClientAdapter {
  final List<Map<String, dynamic>> registerCalls = [];
  final List<(String, bool)> betaPatches = [];
  final List<String> revokedIds = [];
  final List<String> revokedCodes = [];
  final List<Map<String, dynamic>> userQueries = [];
  bool unlocked = false;
  bool plainBeta = false;
  bool invRevoked = false;
  bool extRevoked = false;
  bool failNextRegisterInvite = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    if (path.contains('/api/avatars/')) {
      return ResponseBody.fromString('not found', 404);
    }
    if (path == '/api/auth/register' && options.method == 'POST') {
      final raw = Map<String, dynamic>.from(options.data as Map);
      registerCalls.add(raw);
      if (failNextRegisterInvite && (raw['invite_code']?.toString().isNotEmpty ?? false)) {
        failNextRegisterInvite = false;
        return ResponseBody.fromString(
          jsonEncode({'detail': 'invitation code revoked'}),
          400,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({
          'id': 'u-new',
          'username': raw['username'],
          'email': raw['email'],
          'role': 'user',
          'is_beta': (raw['invite_code']?.toString().isNotEmpty ?? false),
          'must_change_password': false,
          'token': 'tok-new',
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (path == '/api/auth/admin-unlock' && options.method == 'POST') {
      unlocked = true;
      return ResponseBody.fromString(
        jsonEncode({'unlocked': true}),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (path == '/api/auth/invites' && options.method == 'GET') {
      return ResponseBody.fromString(
        jsonEncode({
          'total': 1,
          'items': [
            {
              'id': 'i-1',
              'code': 'HUE-ACTIVE1',
              'note': 'test',
              'source': 'db',
              'max_uses': 5,
              'used_count': 1,
              'remaining_uses': 4,
              'used': false,
              'expired': false,
              'revoked': invRevoked,
              'revoked_at': invRevoked ? '2026-12-30T10:00:00Z' : null,
              'active': !invRevoked,
              'expires_at': '2030-01-01T00:00:00Z',
            },
          ],
          'external_items': [
            {
              'id': '',
              'code': 'CFG-EXT01',
              'note': '',
              'source': 'config',
              'max_uses': 0,
              'used_count': 0,
              'remaining_uses': null,
              'used': false,
              'expired': false,
              'revoked': extRevoked,
              'revoked_at': extRevoked ? '2026-12-30T10:00:00Z' : null,
              'active': !extRevoked,
              'expires_at': null,
            },
          ],
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    final deleting = path == '/api/auth/invites/i-1' && options.method == 'DELETE';
    if (deleting || (path == '/api/auth/invites/i-1/revoke' && options.method == 'POST')) {
      if (!unlocked) {
        return ResponseBody.fromString(
          jsonEncode({'detail': 'admin reauth required'}),
          403,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
      }
      if (deleting) {
        return ResponseBody.fromString(
          jsonEncode({'deleted': 'i-1'}),
          200,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
      }
      invRevoked = true;
      revokedIds.add('i-1');
      return ResponseBody.fromString(
        jsonEncode({
          'id': 'i-1',
          'code': 'HUE-ACTIVE1',
          'note': 'test',
          'source': 'db',
          'max_uses': 5,
          'used_count': 1,
          'remaining_uses': 4,
          'used': false,
          'expired': false,
          'revoked': true,
          'revoked_at': '2026-12-30T10:00:00Z',
          'active': false,
          'expires_at': '2030-01-01T00:00:00Z',
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (path == '/api/auth/invites/revoke-code' && options.method == 'POST') {
      final raw = Map<String, dynamic>.from(options.data as Map);
      extRevoked = true;
      revokedCodes.add(raw['code'].toString());
      return ResponseBody.fromString(
        jsonEncode({
          'id': '',
          'code': raw['code'],
          'source': 'config',
          'revoked': true,
          'revoked_at': '2026-12-30T10:00:00Z',
          'active': false,
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (path == '/api/auth/users' && options.method == 'GET') {
      userQueries.add(Map<String, dynamic>.from(options.queryParameters));
      final betaFilter = options.queryParameters['beta']?.toString() ?? 'all';
      final items = <Map<String, dynamic>>[
        {
          'id': 'u-admin',
          'username': 'ghitatruongle',
          'email': '',
          'role': 'admin',
          'is_beta': false,
          'active': true,
        },
        {
          'id': 'u-plain',
          'username': 'learner01',
          'email': '',
          'role': 'user',
          'is_beta': plainBeta,
          'active': true,
        },
      ];
      final filtered = items.where((u) {
        if (betaFilter == 'beta') return u['is_beta'] == true;
        if (betaFilter == 'non_beta') return u['is_beta'] != true;
        return true;
      }).toList();
      return ResponseBody.fromString(
        jsonEncode({'total': filtered.length, 'items': filtered}),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    if (path.endsWith('/beta') && options.method == 'PATCH') {
      final raw = Map<String, dynamic>.from(options.data as Map);
      plainBeta = raw['is_beta'] == true;
      betaPatches.add((path, plainBeta));
      return ResponseBody.fromString(
        jsonEncode({
          'id': 'u-plain',
          'username': 'learner01',
          'role': 'user',
          'is_beta': plainBeta,
          'beta_source': 'worker',
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    return ResponseBody.fromString('{}', 200, headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
  }

  @override
  void close({bool force = false}) {}
}

Widget _wrap(AuthService auth, _A14Adapter adapter, Widget child, {String lang = 'vi', double width = 420}) {
  final server = ServerConfig();
  server.api.dio.httpClientAdapter = adapter;
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ServerConfig>.value(value: server),
      ChangeNotifierProvider<AuthService>.value(value: auth),
      ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale(lang)),
      ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
      ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: width,
          child: SingleChildScrollView(child: child),
        ),
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  if (!kIsWeb) {
    await tester.pumpAndSettle();
    return;
  }
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    const secureChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      secureChannel,
      (call) async => null,
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Register without invite succeeds and revoked invite offers clear-and-register button', (tester) async {
    final auth = AuthService();
    final adapter = _A14Adapter()..failNextRegisterInvite = true;
    await tester.pumpWidget(_wrap(auth, adapter, const SizedBox(height: 900, child: LoginScreen()), width: 420));
    await _settle(tester);

    await tester.tap(find.text('Đăng ký'));
    await _settle(tester);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'newbie01');
    await tester.enterText(fields.at(1), 'newbie01@gmail.com');
    await tester.enterText(fields.at(2), 'Pass1234');
    await tester.enterText(fields.at(3), 'DEAD-CODE');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Đăng ký tài khoản'));
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng ký tài khoản'));
    await _settle(tester);

    expect(find.text('Xóa mã mời và đăng ký thường'), findsOneWidget);
    await tester.ensureVisible(find.text('Xóa mã mời và đăng ký thường'));
    await tester.tap(find.text('Xóa mã mời và đăng ký thường'));
    await _settle(tester);

    expect(adapter.registerCalls.length, 2);
    expect(adapter.registerCalls.last['invite_code'], '');
    expect(auth.isLoggedIn, isTrue);
    expect(auth.isBeta, isFalse);
  });

  testWidgets('SettingsScreen displays users-beta badge when auth.isBeta is true', (tester) async {
    final auth = AuthService();
    await auth.save(token: 't1', username: 'betaperson', role: 'user', isBeta: true);
    final adapter = _A14Adapter();
    await tester.pumpWidget(_wrap(auth, adapter, const SizedBox(height: 900, child: SettingsScreen(isDesktopOverride: false))));
    await _settle(tester);
    expect(find.text('users-beta'), findsOneWidget);
  });

  testWidgets('Deleting an invite requires reauthentication and supports cancellation', (tester) async {
    final auth = AuthService();
    await auth.save(token: 't-adm', username: 'ghitatruongle', role: 'admin');
    final adapter = _A14Adapter();
    await tester.pumpWidget(_wrap(auth, adapter, const InviteManagerSection()));
    await _settle(tester);

    Future<void> requestDelete() async {
      await tester.tap(find.byTooltip('Xóa mã'));
      await _settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Đồng ý'));
      await _settle(tester);
    }

    await requestDelete();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)));
    await _settle(tester);
    expect(adapter.unlocked, isFalse);
    expect(find.text('HUE-ACTIVE1'), findsOneWidget);
    await requestDelete();
    await tester.enterText(find.byType(TextField), 'AdminPass#2026x');
    await tester.tap(find.text('Xác nhận'));
    await _settle(tester);
    expect(adapter.unlocked, isTrue);
    expect(find.text('HUE-ACTIVE1'), findsNothing);
  });

  testWidgets('InviteManagerSection disables DB and external config codes at 320px width', (tester) async {
    final auth = AuthService();
    await auth.save(token: 't-adm', username: 'ghitatruongle', role: 'admin');
    final adapter = _A14Adapter();
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_wrap(auth, adapter, const InviteManagerSection(), width: 320));
    await _settle(tester);

    expect(find.text('HUE-ACTIVE1'), findsOneWidget);
    expect(find.text('CFG-EXT01'), findsOneWidget);
    expect(find.text('Cấu hình'), findsOneWidget);

    await tester.tap(find.byTooltip('Vô hiệu hóa').first);
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Vô hiệu hóa'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'AdminPass#2026x');
    await tester.tap(find.text('Xác nhận'));
    await _settle(tester);

    expect(adapter.revokedIds, ['i-1']);
    expect(find.text('Đã vô hiệu hóa'), findsOneWidget);

    await tester.tap(find.byTooltip('Vô hiệu hóa').first);
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Vô hiệu hóa'));
    await _settle(tester);

    expect(adapter.revokedCodes, ['CFG-EXT01']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Worker AccountManagerSection filters users-beta and toggles beta only for regular users', (tester) async {
    final auth = AuthService();
    await auth.save(token: 't-w', username: 'worker1', role: 'worker');
    final adapter = _A14Adapter();

    await tester.pumpWidget(_wrap(auth, adapter, const AccountManagerSection(), width: 420));
    await _settle(tester);

    expect(find.byType(Switch), findsNothing);
    expect(find.byTooltip('Đặt lại mật khẩu'), findsNothing);
    expect(find.byTooltip('Xóa tài khoản'), findsNothing);
    expect(find.byTooltip('Cấp beta'), findsOneWidget);

    await tester.tap(find.byTooltip('Cấp beta'));
    await _settle(tester);
    await tester.tap(find.text('Đồng ý'));
    await _settle(tester);

    expect(adapter.betaPatches, [('/api/auth/users/u-plain/beta', true)]);
    expect(find.text('users-beta'), findsNWidgets(2));

    await tester.tap(find.widgetWithText(ChoiceChip, 'users-beta'));
    await _settle(tester);
    expect(adapter.userQueries.last['beta'], 'beta');
    expect(find.text('learner01'), findsOneWidget);
    expect(find.text('ghitatruongle'), findsNothing);
  });
}
