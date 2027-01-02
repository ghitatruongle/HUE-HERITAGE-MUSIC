import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/core/localization/app_strings.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/core/theme/holiday_theme.dart';
import 'package:hue_heritage_music/main.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/feature_flags_provider.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/theme_provider.dart';
import 'package:hue_heritage_music/widgets/holiday_banner.dart';
import 'package:hue_heritage_music/widgets/hue_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _StubAdapter(this.handler);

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

ResponseBody _json(String body) => ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

Future<void> _settle(WidgetTester tester) async {
  if (!kIsWeb) {
    await tester.pumpAndSettle();
    return;
  }
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Missing and unknown themes keep the standard palette', () {
    expect(HolidayTheme.parse(null), HolidayTheme.standard);
    expect(HolidayTheme.parse('other'), HolidayTheme.standard);
    expect(AppTheme.lightTheme.colorScheme.primary, AppTheme.primaryPurple);
    expect(AppTheme.darkTheme.colorScheme.primary, AppTheme.primaryPurpleGlow);
  });

  testWidgets('Holiday greetings fit narrow screens in both modes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    for (final build in [AppTheme.lightFor, AppTheme.darkFor]) {
      final colors = <Color>{};
      for (final holiday in HolidayTheme.values) {
        final theme = build(holiday);
        colors.add(theme.colorScheme.primary);
        expect(theme.tabBarTheme.labelColor, theme.colorScheme.primary);
        for (final language in ['vi', 'en']) {
          final strings = AppStrings(language);
          await tester.pumpWidget(MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: HolidayBanner(theme: holiday, strings: strings),
              ),
            ),
          ));
          await tester.pumpAndSettle();
          expect(find.text(strings.holidayGreeting),
              holiday == HolidayTheme.newYear ? findsOneWidget : findsNothing);
          expect(
              find.text(strings.lunarGreeting),
              holiday == HolidayTheme.lunarNewYear
                  ? findsOneWidget
                  : findsNothing);
          expect(tester.takeException(), isNull);
        }
      }
      expect(colors, hasLength(3));
    }
  });

  testWidgets('Holiday themes update buttons and navigation colors in both modes',
      (tester) async {
    for (final build in [AppTheme.lightFor, AppTheme.darkFor]) {
      final indicators = <Color?>{};
      final primaries = <Color?>{};
      for (final holiday in HolidayTheme.values) {
        final theme = build(holiday);
        final primary = theme.colorScheme.primary;
        final container = theme.colorScheme.primaryContainer;
        expect(
          theme.elevatedButtonTheme.style?.backgroundColor?.resolve({}),
          primary,
        );
        expect(
          theme.filledButtonTheme.style?.backgroundColor?.resolve({}),
          primary,
        );
        expect(
          theme.outlinedButtonTheme.style?.foregroundColor?.resolve({}),
          primary,
        );
        expect(theme.navigationBarTheme.indicatorColor, container);
        expect(
          theme.navigationBarTheme.iconTheme?.resolve({WidgetState.selected})?.color,
          primary,
        );
        expect(
          theme.navigationBarTheme.labelTextStyle?.resolve({WidgetState.selected})?.color,
          primary,
        );
        indicators.add(container);
        primaries.add(primary);
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
            body: HueButton(label: 'Go', onPressed: () {}),
          ),
        ));
        await tester.pumpAndSettle();
        final btn = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(btn.style?.backgroundColor?.resolve({}), primary);
      }
      expect(primaries, hasLength(3));
      expect(indicators, hasLength(3));
    }
  });

  test('FeatureFlagsProvider handles missing field and ignores delayed old-server responses', () async {
    final flags = FeatureFlagsProvider();
    flags.applyHoliday(HolidayTheme.newYear);

    final oldServerDio = Dio(BaseOptions(baseUrl: 'http://legacy.test'));
    oldServerDio.httpClientAdapter = _StubAdapter((_) async => _json(
      '{"creation_enabled":false,"transcription_enabled":true,"heritage_audio_public":false}',
    ));
    await flags.refresh(oldServerDio, serverUrl: 'http://legacy.test');
    expect(flags.isLoaded, isTrue);
    expect(flags.holidayTheme, HolidayTheme.standard);
    expect(flags.creationEnabled, isFalse);
    expect(flags.heritageAudioPublic, isFalse);
    expect(flags.loadedServer, 'http://legacy.test');

    final slowCompleter = Completer<ResponseBody>();
    final dioA = Dio(BaseOptions(baseUrl: 'http://a.test'));
    dioA.httpClientAdapter = _StubAdapter((_) => slowCompleter.future);
    final dioB = Dio(BaseOptions(baseUrl: 'http://b.test'));
    dioB.httpClientAdapter = _StubAdapter((_) async => _json(
      '{"holiday_theme":"default","creation_enabled":true,"transcription_enabled":true,"heritage_audio_public":true}',
    ));

    final futureA = flags.refresh(dioA, serverUrl: 'http://a.test');
    flags.resetForServerSwitch('http://b.test');
    await flags.refresh(dioB, serverUrl: 'http://b.test');
    slowCompleter.complete(_json(
      '{"holiday_theme":"lunar_new_year","creation_enabled":false,"transcription_enabled":false,"heritage_audio_public":false}',
    ));
    await futureA;

    expect(flags.holidayTheme, HolidayTheme.standard);
    expect(flags.creationEnabled, isTrue);
    expect(flags.transcriptionEnabled, isTrue);
    expect(flags.heritageAudioPublic, isTrue);
    expect(flags.loadedServer, 'http://b.test');
  });

  testWidgets('Lifecycle resume updates holiday theme while preserving mode and locale',
      (tester) async {
    SharedPreferences.setMockInitialValues({'hue_server_url': 'http://holiday.test'});
    if (!kIsWeb) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => '/tmp/hue-holiday-test',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (call) async => <String>['wifi'],
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.ryanheise.audio_session'),
        (call) async => call.method == 'setActive' ? true : null,
      );
    }

    var activeHoliday = 'default';
    final server = ServerConfig();
    await server.load();
    server.api.dio.httpClientAdapter = _StubAdapter((options) async {
      if (options.path.contains('/api/system/features')) {
        return _json('{"holiday_theme":"$activeHoliday","creation_enabled":true,"transcription_enabled":true}');
      }
      if (options.path == '/api/system/visit') {
        return ResponseBody.fromString('', 204);
      }
      if (options.path.contains('/api/heritage')) {
        return _json('{"items":[],"total":0}');
      }
      return _json('{}');
    });

    final themeProvider = ThemeProvider();
    themeProvider.setMode(ThemeMode.dark);
    final locale = LocaleProvider()..setLocale('en');
    final auth = AuthService()..continueAsGuest();
    final flags = FeatureFlagsProvider();
    const strings = AppStrings('en');

    await tester.pumpWidget(HueHeritageApp(
      config: server,
      theme: themeProvider,
      history: HistoryService(),
      locale: locale,
      auth: auth,
      featureFlags: flags,
    ));
    await _settle(tester);

    for (final (value, expectedTheme, greeting) in [
      ('new_year', HolidayTheme.newYear, strings.holidayGreeting),
      ('lunar_new_year', HolidayTheme.lunarNewYear, strings.lunarGreeting),
      ('default', HolidayTheme.standard, strings.riverGreeting),
    ]) {
      activeHoliday = value;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);
      expect(flags.holidayTheme, expectedTheme);
      expect(find.text(greeting), findsOneWidget);
      final bannerCtx = tester.element(find.byType(HolidayBanner));
      expect(Theme.of(bannerCtx).brightness, Brightness.dark);
      expect(
        Theme.of(bannerCtx).colorScheme.primary,
        AppTheme.darkFor(expectedTheme).colorScheme.primary,
      );
      expect(locale.currentLocale.languageCode, 'en');
    }
    if (kIsWeb) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    } else {
      await tester.pump(const Duration(seconds: 3));
    }
  });
}
