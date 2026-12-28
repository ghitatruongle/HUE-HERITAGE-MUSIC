import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/screens/creation/colab_screen.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:provider/provider.dart';

class _Session extends AuthService {
  @override
  bool get isLoggedIn => true;
  @override
  String get username => 'tester';
  @override
  bool get isAdmin => true;
}

void main() {
  for (final automatic in [false, true]) {
    for (final admin in [true, false]) {
      testWidgets('Web Colab batch controls admin=$admin auto=$automatic',
          (tester) async {
        tester.view.physicalSize = const Size(360, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final config = ServerConfig();
        final locale = LocaleProvider();
        final strings = locale.strings;
        final submitted = <FormData>[];
        config.api.dio.interceptors.insert(0, InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'POST') {
              submitted.add(options.data as FormData);
            }
            handler.resolve(
                Response(requestOptions: options, statusCode: 200, data: {
              'accepting': true,
              'automatic': automatic,
              if (automatic) ...{
                'next_check': '10:10',
                'deadline': '10:15',
                'session': {'state': 'closed'},
              },
              'tasks': [
                {
                  'id': '12345678-001',
                  'status': 'colab_wait',
                  'kind': 'generate',
                  'duration': 30
                },
              ],
            }));
          },
        ));
        await tester.pumpWidget(MultiProvider(providers: [
          ChangeNotifierProvider<ServerConfig>.value(value: config),
          ChangeNotifierProvider<LocaleProvider>.value(value: locale),
          ChangeNotifierProvider<AuthService>.value(value: _Session()),
        ], child: MaterialApp(home: Scaffold(body: ColabEntry(admin: admin)))));
        await tester.tap(find.byType(ColabEntry));
        await tester.pumpAndSettle();
        final label = automatic
            ? strings.colabNext('10:10', '10:15')
            : strings.colabWaiting;
        final list = find.byType(ListView);
        await tester.drag(list, const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(find.textContaining(label), findsOneWidget);
        await tester.pump(const Duration(seconds: 15));
        await tester.pumpAndSettle();
        final button = find.byType(FilledButton);
        expect(tester.widget<FilledButton>(button).onPressed, isNull);
        if (admin) {
          await tester.ensureVisible(find.byType(Checkbox));
          await tester.tap(find.byType(Checkbox));
          await tester.pumpAndSettle();
          expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
          return;
        }
        await tester.drag(list, const Offset(0, 800));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Moon lute');
        await tester.ensureVisible(find.byType(Checkbox));
        await tester.tap(find.byType(Checkbox));
        await tester.pumpAndSettle();
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(Map.fromEntries(submitted.single.fields),
            containsPair('consent', 'true'));
        expect(tester.widget<FilledButton>(button).onPressed, isNull);
      });
    }
  }
}
