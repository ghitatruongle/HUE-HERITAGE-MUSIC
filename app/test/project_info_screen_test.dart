import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/core/constants/app_constants.dart';
import 'package:hue_heritage_music/core/localization/app_strings.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/screens/home/home_screen.dart';
import 'package:hue_heritage_music/screens/info/project_info_screen.dart';
import 'package:hue_heritage_music/services/auth_service.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/server_config.dart';
import 'package:hue_heritage_music/services/session_media.dart';
import 'package:hue_heritage_music/services/theme_provider.dart';
import 'package:hue_heritage_music/widgets/hue_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapInfo({
  required ThemeData theme,
  String lang = 'vi',
  double textScale = 1.0,
  ValueChanged<String>? onSelectKey,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale(lang)),
    ],
    child: MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: ProjectInfoScreen(onSelectKey: onSelectKey),
      ),
    ),
  );
}

Widget _wrapHome(ServerConfig server) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ServerConfig>.value(value: server),
      ChangeNotifierProvider<LocaleProvider>.value(value: LocaleProvider()..setLocale('vi')),
      ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
      ChangeNotifierProvider<AuthService>.value(value: AuthService()),
      ChangeNotifierProvider<HistoryService>.value(value: HistoryService()),
      ChangeNotifierProvider<SessionMedia>(create: (_) => SessionMedia()),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: const HomeScreen(),
    ),
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    const secureChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      secureChannel,
      (call) async => null,
    );
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathChannel,
      (call) async => '/tmp/hue-project-info-test',
    );
  });

  testWidgets('ProjectInfoScreen hien du 3 khoi va goi onSelectKey khi cham chuc nang', (tester) async {
    const s = AppStrings('vi');
    final tapped = <String>[];
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrapInfo(theme: AppTheme.lightTheme, onSelectKey: tapped.add));
    await tester.pumpAndSettle();

    expect(find.text(s.navInfo), findsOneWidget);
    expect(find.text(AppConstants.appName), findsOneWidget);
    expect(find.text(s.infoVersionBadge(AppConstants.appVersion)), findsOneWidget);
    expect(find.text(s.infoOverviewBody), findsOneWidget);
    expect(find.text(s.infoPurposeHeading.toUpperCase()), findsOneWidget);
    expect(find.text(s.infoPurposePreserveTitle), findsOneWidget);
    expect(find.text(s.infoPurposeLearnTitle), findsOneWidget);
    expect(find.text(s.infoPurposeCreateTitle), findsOneWidget);
    expect(find.text(s.infoFeaturesHeading.toUpperCase()), findsOneWidget);

    for (final entry in <(String, String)>[
      (s.navAbout, 'about'),
      (s.navHeritage, 'heritage'),
      (s.navLearning, 'learning'),
      (s.infoFeatureAnalysisTitle, 'analysis'),
      (s.navCreation, 'creation'),
      (s.navRestoration, 'restoration'),
    ]) {
      final target = find.text(entry.$1);
      await tester.ensureVisible(target);
      await tester.pump();
      final tile = find.ancestor(of: target, matching: find.byType(InkWell)).first;
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
      await tester.tap(target);
      await tester.pump();
    }

    expect(tapped, ['about', 'heritage', 'learning', 'analysis', 'creation', 'restoration']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ProjectInfoScreen render sach o 320x640, 740x360, 1280x800, Light/Dark, EN va 200%', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const cases = <(Size, bool, String, double)>[
      (Size(320, 640), false, 'vi', 1.0),
      (Size(740, 360), true, 'vi', 1.0),
      (Size(1280, 800), false, 'en', 1.0),
      (Size(360, 780), true, 'vi', 2.0),
    ];

    for (final (size, dark, lang, scale) in cases) {
      tester.view.physicalSize = size;
      final s = AppStrings(lang);
      await tester.pumpWidget(
        _wrapInfo(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          lang: lang,
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(s.navInfo), findsOneWidget);
      expect(find.text(s.infoPurposePreserveTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Mo tab Thong tin tu sidebar desktop va bottom sheet di dong', (tester) async {
    const s = AppStrings('vi');
    SharedPreferences.setMockInitialValues({'hue_server_url': 'http://127.0.0.1:8000'});
    final server = ServerConfig();
    await server.load();

    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrapHome(server));
    await tester.pumpAndSettle();

    final sideItem = find.descendant(of: find.byType(ListView), matching: find.text(s.navInfo));
    expect(sideItem, findsOneWidget);
    await tester.tap(sideItem);
    await tester.pumpAndSettle();
    expect(find.byType(ProjectInfoScreen), findsOneWidget);

    tester.view.physicalSize = const Size(414, 896);
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.navHome));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(HueIcons.gridView));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final mobileItem = find.descendant(of: sheet, matching: find.text(s.navInfo));
    await tester.scrollUntilVisible(
      mobileItem,
      150,
      scrollable: find.descendant(of: sheet, matching: find.byType(Scrollable)),
    );
    expect(mobileItem, findsOneWidget);
    await tester.tap(mobileItem);
    await tester.pumpAndSettle();
    expect(find.byType(ProjectInfoScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
