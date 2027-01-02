import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hue_heritage_music/api/api_client.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/server_config.dart';

class _FakeAdapter implements HttpClientAdapter {
  final int status;
  final List<RequestOptions> requests = [];
  _FakeAdapter(this.status);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      '{"detail":"fake"}',
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('Timeout phân lớp: mặc định 30s, DSP 15 phút, upload gửi 2 phút', () {
    final client = ApiClient(baseUrl: 'http://server.test');
    expect(client.dio.options.receiveTimeout, const Duration(seconds: 30));
    expect(client.dio.options.connectTimeout, const Duration(seconds: 30));
    expect(client.dio.options.sendTimeout, const Duration(minutes: 2));
    expect(ApiClient.dspOptions.receiveTimeout, const Duration(minutes: 15));
  });

  test('401 từ endpoint nghiệp vụ ngoài /auth/ → xóa token', () async {
    final auth = AuthService();
    await auth.save(token: 'tok123', username: 'tester');
    expect(AuthService.currentToken, 'tok123');

    final client = ApiClient(baseUrl: 'http://server.test');
    client.dio.httpClientAdapter = _FakeAdapter(401);
    await expectLater(client.dio.get('/api/lessons/list'), throwsException);
    var cleared = false;
    for (var i = 0; i < 50; i++) {
      if (auth.token == null) {
        cleared = true;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(cleared, isTrue);
    expect(auth.token, isNull);
    expect(AuthService.currentToken, isNull);
  });

  test('401 từ /api/auth/admin-unlock → giữ token phiên', () async {
    final auth = AuthService();
    await auth.save(token: 'tok456', username: 'tester');
    expect(AuthService.currentToken, 'tok456');

    final client = ApiClient(baseUrl: 'http://server.test');
    client.dio.httpClientAdapter = _FakeAdapter(401);
    await expectLater(client.dio.get('/api/auth/admin-unlock'), throwsException);
    expect(auth.token, 'tok456');
    expect(AuthService.currentToken, 'tok456');
  });

  test('401 từ /api/auth/change-password → giữ token phiên', () async {
    final auth = AuthService();
    await auth.save(token: 'tok789', username: 'tester');
    final client = ApiClient(baseUrl: 'http://server.test');
    client.dio.httpClientAdapter = _FakeAdapter(401);
    await expectLater(
      client.dio.post('/api/auth/change-password', data: {}),
      throwsException,
    );
    expect(auth.token, 'tok789');
  });

  test('Native gửi X-Hue-Client trên /api/auth/ và validateSession', () async {
    final auth = AuthService();
    await auth.save(token: 'tok_nat', username: 'tester', serverUrl: 'http://server.test');

    final client = ApiClient(baseUrl: 'http://server.test');
    final adapter = _FakeAdapter(200);
    client.dio.httpClientAdapter = adapter;

    await client.dio.post('/api/auth/login', data: {});
    await client.dio.get('/api/heritage');
    expect(adapter.requests[0].headers['X-Hue-Client'], 'native-app');
    expect(adapter.requests[1].headers['X-Hue-Client'], isNull);

    final valDio = Dio();
    final valAdapter = _FakeAdapter(200);
    valDio.httpClientAdapter = valAdapter;
    await auth.validateSession('http://server.test', dio: valDio);
    expect(valAdapter.requests.single.headers['X-Hue-Client'], 'native-app');
  });

  test('Đổi máy chủ xóa phiên cũ và không gửi token sang máy chủ mới', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    final config = ServerConfig();
    await config.saveServerUrl('http://server-a.test');
    final auth = AuthService();
    await auth.save(token: 'tok_a', username: 'tester', serverUrl: 'http://server-a.test');
    expect(auth.isLoggedIn, isTrue);
    expect(AuthService.currentToken, 'tok_a');

    await config.saveServerUrl('http://server-b.test');
    expect(auth.isLoggedIn, isFalse);
    expect(AuthService.currentToken, isNull);
    final adapter = _FakeAdapter(200);
    config.api.dio.httpClientAdapter = adapter;
    await config.api.dio.get('/api/heritage');
    expect(adapter.requests.single.headers['Authorization'], isNull);
  });
}
