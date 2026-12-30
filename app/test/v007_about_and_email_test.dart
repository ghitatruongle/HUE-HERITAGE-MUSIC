import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:hue_heritage_music/api/api_client.dart';
import 'package:hue_heritage_music/core/constants/app_constants.dart';
import 'package:hue_heritage_music/core/localization/about_content.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/models/heritage_item.dart';
import 'package:hue_heritage_music/screens/about/about_screen.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';

Widget _wrapAbout(Widget child) {
  return ChangeNotifierProvider<LocaleProvider>(
    create: (_) => LocaleProvider(),
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: child,
    ),
  );
}

void main() {
  test('AppConstants version is 0.0.10-alpha', () {
    expect(AppConstants.appVersion, '0.0.10-alpha');
  });

  test('About content defines exactly 6 distinct bilingual cards', () {
    expect(kAboutCards.length, 6);
    final ids = kAboutCards.map((c) => c.id).toSet();
    expect(ids.length, 6);
    for (final card in kAboutCards) {
      expect(card.title(true), isNotEmpty);
      expect(card.title(false), isNotEmpty);
      expect(card.summary(true), isNotEmpty);
      expect(card.summary(false), isNotEmpty);
      expect(card.highlights(true), isNotEmpty);
      expect(card.highlights(false), isNotEmpty);
    }
  });

  testWidgets('AboutScreen shows all 6 cards in grid on wide desktop screen', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrapAbout(const AboutScreen()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('about-desktop-grid')), findsOneWidget);
    expect(find.byKey(const Key('about-card-pageview')), findsNothing);
    expect(find.text('Các loại hình âm nhạc truyền thống'), findsOneWidget);
    expect(find.text('Nhạc cụ'), findsOneWidget);
    expect(find.text('Nghệ nhân'), findsOneWidget);
    for (final card in kAboutCards) {
      expect(find.byKey(Key('about-card-${card.id}')), findsOneWidget);
    }

    await tester.tap(find.byKey(Key('about-card-${kAboutCards.first.id}')));
    await tester.pumpAndSettle();
    expect(find.text(kAboutCards.first.highlightsVi.last), findsOneWidget);
  });

  testWidgets('Compact list opens a swipeable reader with previous and next controls', (tester) async {
    tester.view.physicalSize = const Size(414, 896);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrapAbout(const AboutScreen()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('about-list')), findsOneWidget);
    await tester.tap(find.byKey(const Key('about-card-court')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('about-card-pageview')), findsOneWidget);
    expect(find.byKey(const Key('about-desktop-grid')), findsNothing);
    expect(find.text('1/6'), findsOneWidget);

    await tester.tap(find.byKey(const Key('about-next-btn')));
    await tester.pumpAndSettle();
    expect(find.text('2/6'), findsOneWidget);

    await tester.drag(find.byKey(const Key('about-card-pageview')), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(find.text('3/6'), findsOneWidget);

    await tester.tap(find.byKey(const Key('about-prev-btn')));
    await tester.pumpAndSettle();
    expect(find.text('2/6'), findsOneWidget);
  });

  testWidgets('Instrument selection survives rotation and switching to English', (tester) async {
    tester.view.physicalSize = const Size(740, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrapAbout(const AboutScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nhạc cụ'));
    await tester.pumpAndSettle();
    for (final card in kAboutInstruments) {
      expect(find.text(card.titleVi), findsOneWidget);
    }
    await tester.tap(find.text('Đàn nguyệt'));
    await tester.pumpAndSettle();
    expect(find.text(kAboutInstruments.first.summaryVi), findsOneWidget);
    tester.view.physicalSize = const Size(896, 414);
    await tester.pumpAndSettle();
    expect(find.text('1/6'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    tester.element(find.byType(AboutScreen)).read<LocaleProvider>().setLocale('en');
    await tester.pumpAndSettle();
    expect(find.text(kAboutInstruments.first.titleEn), findsOneWidget);
    await tester.tap(find.text('Artisans'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Minh Mẫn'));
    await tester.pumpAndSettle();
    expect(find.text(kAboutArtisans.first.summaryEn), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('All topics fit narrow screens with large text in dark mode', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrapAbout(Theme(
      data: AppTheme.darkTheme,
      child: const MediaQuery(
          data: MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.6)),
          child: AboutScreen()),
    )));
    for (final (label, cards) in [
      ('Các loại hình âm nhạc truyền thống', kAboutCards),
      ('Nhạc cụ', kAboutInstruments),
      ('Nghệ nhân', kAboutArtisans)
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      final last = find.byKey(Key('about-card-${cards.last.id}'));
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.text(cards.last.summaryVi), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại danh sách'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Related music opens the matching YouTube item from the archive', (tester) async {
    final track = HeritageItem.fromJson(
        {'id': 'song1', 'genre': 'Nhã nhạc', 'title': 'Long Ngâm', 'youtube_id': '12345678901'});
    final other = HeritageItem.fromJson(
        {'id': 'song2', 'genre': 'Dân ca', 'title': 'Hò giã gạo', 'youtube_id': '12345678902'});
    final noVideo = HeritageItem.fromJson({'id': 'song3', 'genre': 'Nhã nhạc', 'title': 'No video'});
    HeritageItem? chosen;
    await tester.pumpWidget(_wrapAbout(AboutScreen(
      recordings: [track, other, noVideo],
      onOpenRecording: (item) => chosen = item,
    )));
    await tester.tap(find.byKey(const Key('about-card-court')));
    await tester.pumpAndSettle();
    expect(find.text('No video'), findsNothing);
    expect(find.text(other.title), findsNothing);
    await tester.ensureVisible(find.text(track.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(track.title));
    await tester.pumpAndSettle();
    expect(chosen, same(track));
    expect(find.byKey(const Key('about-card-pageview')), findsNothing);
  });

  test('ApiClient maps real-email backend errors to friendly Vietnamese messages', () {
    final details = [
      'disposable email domain is not allowed',
      'reserved email domain is not allowed',
      'email domain looks mistyped',
      'email domain cannot receive mail',
      'email domain verification failed',
    ];
    for (final d in details) {
      final err = DioException(
        requestOptions: RequestOptions(path: '/api/auth/register'),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: RequestOptions(path: '/api/auth/register'),
          statusCode: 400,
          data: {'detail': d},
        ),
      );
      final msg = ApiClient.describe(err);
      expect(msg, isNot('Máy chủ từ chối yêu cầu. Thử lại sau ít phút.'));
      expect(msg.toLowerCase(), contains('email'));
    }
  });
}
