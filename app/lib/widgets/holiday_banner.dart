import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/localization/app_strings.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/holiday_theme.dart';

class HolidayBanner extends StatelessWidget {
  const HolidayBanner({super.key, required this.theme, required this.strings});
  final HolidayTheme theme;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final (caption, title) = switch (theme) {
      HolidayTheme.standard => (
          'Hue Heritage Music',
          strings.riverGreeting
        ),
      HolidayTheme.newYear => (strings.holidayNewYear, strings.holidayGreeting),
      HolidayTheme.lunarNewYear => (
          strings.holidayLunar,
          strings.lunarGreeting
        ),
    };
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 600;
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: CustomPaint(
          painter: _RiverPainter(theme),
          child: Container(
            constraints: BoxConstraints(minHeight: wide ? 212 : 178),
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.only(
                left: wide ? AppSpacing.xxxl : AppSpacing.xl,
                right: box.maxWidth * 0.43,
                top: AppSpacing.xl,
                bottom: AppSpacing.xxxl),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(caption,
                      style: Theme.of(context)
                          .textTheme
                          .labelLarge
                          ?.copyWith(color: AppTheme.gradientAccentGold)),
                  const SizedBox(height: AppSpacing.sm),
                  ConstrainedBox(
                      constraints: BoxConstraints(
                          maxWidth: !wide &&
                                  theme == HolidayTheme.newYear &&
                                  strings.isVi
                              ? 174
                              : double.infinity),
                      child: Text(title,
                          style: Theme.of(context)
                              .textTheme
                              .headlineLarge
                              ?.copyWith(
                                  color: Colors.white,
                                  fontFamily: AppTheme.displayFontFamily,
                                  fontSize: wide
                                      ? AppFontSize.hero
                                      : AppFontSize.display,
                                  height: 1.18,
                                  fontWeight: FontWeight.w700))),
                ]),
          ),
        ),
      );
    });
  }
}

class _RiverPainter extends CustomPainter {
  const _RiverPainter(this.theme);
  final HolidayTheme theme;

  @override
  void paint(Canvas c, Size size) {
    final colors = switch (theme) {
      HolidayTheme.standard => AppTheme.dusk,
      HolidayTheme.newYear => AppTheme.midnight,
      HolidayTheme.lunarNewYear => AppTheme.spring,
    };
    final lunar = theme == HolidayTheme.lunarNewYear;
    final night = theme == HolidayTheme.newYear;
    final ink = colors.last;
    const gold = AppTheme.gradientAccentGold;
    final rng = math.Random(47);
    final w = size.width;
    final h = size.height;
    final s = math.min(h / 180, w / 350);
    final horizon = h * .74;
    final x = w * .815;
    final sun = Offset(w * .69, h * .49);
    final rect = Offset.zero & size;
    void line(Offset a, Offset b, Color color, [double width = 1]) =>
        c.drawLine(
            a,
            b,
            Paint()
              ..color = color
              ..strokeWidth = width
              ..strokeCap = StrokeCap.round);
    void dot(Offset p, double r, Color color) =>
        c.drawCircle(p, r, Paint()..color = color);
    void box(double left, double top, double width, double height,
            Color color) =>
        c.drawRect(
            Rect.fromLTWH(left, top, width, height), Paint()..color = color);
    c.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [colors[0], colors[1], colors[2], colors[1], ink],
              stops: const [0, .43, .735, .74, 1]).createShader(rect));
    for (var i = 0; i < w / 4; i++) {
      dot(Offset(rng.nextDouble() * w, rng.nextDouble() * h * .7),
          rng.nextDouble() * s, gold.withValues(alpha: rng.nextDouble() * .8));
    }
    if (!night) {
      for (final r in [43, 35, 28]) {
        dot(sun, r * s, gold.withValues(alpha: r == 28 ? 1 : .13));
      }
    }
    for (var layer = 0; layer < 3; layer++) {
      final path = Path()..moveTo(0, horizon);
      for (double a = 0; a <= w + 2; a += 2) {
        final v = math.sin(a * .022 + layer * 3) * 8 +
            math.sin(a * .061 + layer) * 3 +
            math.sin(a * .13) * 1.2;
        path.lineTo(a, horizon - (26 - layer * 9 + v) * s);
      }
      path.lineTo(w, horizon);
      c.drawPath(
          path, Paint()..color = ink.withValues(alpha: .22 + layer * .12));
    }
    for (var i = 0; i < 190; i++) {
      final y = rng.nextDouble();
      final a = i < 65
          ? sun.dx + (rng.nextDouble() - .5) * (16 + y * 52) * s
          : rng.nextDouble() * w;
      final p = Offset(a, horizon + y * (h - horizon));
      line(p, p + Offset(rng.nextDouble() * 15 * s, 0),
          gold.withValues(alpha: (i < 65 ? .7 : .25) * (1 - y)), s);
    }
    c.save();
    c.translate(x, horizon);
    c.scale(s);
    for (var i = 0; i < 7; i++) {
      final y = -9.0 - i * 10;
      final r = 16.0 - i * 1.35;
      box(-r, y - 8, r * 2, 11, ink);
      for (final j in [-1, 0, 1]) {
        box(j * r * .59 - 1, y - 6, 2, 4, gold.withValues(alpha: .85));
      }
      final roof = Path()
        ..moveTo(-r - 6, y - 12)
        ..quadraticBezierTo(-r - 4, y - 6, 0, y - 15)
        ..quadraticBezierTo(r + 4, y - 6, r + 6, y - 12)
        ..lineTo(r, y - 7)
        ..lineTo(-r, y - 7)
        ..close();
      c.drawPath(roof, Paint()..color = ink);
      line(Offset(-r, y - 7), Offset(r, y - 7), colors[2], .65);
    }
    line(const Offset(0, -82), const Offset(0, -94), ink, 1.6);
    dot(const Offset(0, -91), 2, ink);
    for (var i = -45; i < (w - x) / s + 4; i++) {
      final y = math.max(0, i - 20) * .24 + 4 + 3 * math.sin(i * .15);
      dot(Offset(i.toDouble(), -y), 3 + rng.nextDouble() * 4, ink);
      box(i.toDouble(), -y, 2, y + 1, ink);
    }
    c.restore();
    c.save();
    c.translate(w * .56, h * .88);
    c.scale(s);
    c.drawPath(
        Path()
          ..moveTo(-30, -5)
          ..quadraticBezierTo(0, 0, 30, -5)
          ..lineTo(21, 1)
          ..lineTo(-21, 1)
          ..close(),
        Paint()..color = ink);
    c.drawArc(const Rect.fromLTWH(-16, -13, 29, 21), math.pi, math.pi, true,
        Paint()..color = ink);
    for (var i = -10; i < 12; i += 5) {
      box(i.toDouble(), -8, 3, 4, gold);
    }
    line(const Offset(17, -9), const Offset(30, 6), ink);
    c.restore();
    c.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(colors: [
            colors.first,
            colors.first.withValues(alpha: .84),
            colors.first.withValues(alpha: 0)
          ], stops: const [
            0,
            .32,
            .69
          ]).createShader(rect));
    if (night) {
      for (final (dx, dy, r) in [
        (.675, .285, 39.0),
        (.92, .25, 28.0),
        (.55, .13, 12.0)
      ]) {
        c.save();
        c.translate(w * dx, h * dy);
        c.scale(s);
        for (var i = 0; i < 46; i++) {
          c.rotate(math.pi / 23);
          final radius = r * (.48 + rng.nextDouble() * .52);
          final color = i % 3 == 0 ? colors[2] : gold;
          line(Offset(0, radius * .22), Offset(0, radius * .84),
              color.withValues(alpha: .82), .85);
          dot(Offset(0, radius), 1.1, color);
        }
        c.restore();
      }
    }
    if (lunar) {
      c.save();
      c.translate(w, 0);
      c.scale(s);
      for (final (a, b, r) in [(-29.0, 55.0, 15.0), (-58.0, 22.0, 8.0)]) {
        line(Offset(a, 0), Offset(a, b + 2 * r), gold);
        box(a - 1.5, b + r, 3, r, gold);
        final oval = Rect.fromCenter(
            center: Offset(a, b), width: 2 * r, height: 2.35 * r);
        c.drawOval(
            oval,
            Paint()
              ..shader = const RadialGradient(
                      colors: [AppTheme.amberGold, AppTheme.silkRed])
                  .createShader(oval));
        for (final k in [.43, .76, 1.0]) {
          c.drawOval(
              Rect.fromCenter(
                  center: oval.center, width: r * 2 * k, height: r * 2.35),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = .65
                ..color = gold);
        }
        for (final k in [-1, 1]) {
          box(a - r * .4, b + k * r * 1.13 - 1, r * .8, 3, gold);
        }
      }
      c.drawPath(
          Path()
            ..moveTo(0, 3)
            ..quadraticBezierTo(-78, -8, -156, 42)
            ..moveTo(-93, 13)
            ..lineTo(-113, 48),
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3);
      for (final (a, b, r) in [
        (-141, 34, 5),
        (-122, 24, 9),
        (-104, 39, 6),
        (-88, 12, 8),
        (-50, 6, 5),
        (-157, 43, 3),
        (-112, 51, 3)
      ]) {
        c.save();
        c.translate(a.toDouble(), b.toDouble());
        for (var i = 0; i < 5; i++) {
          c.rotate(math.pi * .4);
          dot(Offset(0, -r * .85), r * .68,
              i.isEven ? gold : AppTheme.amberGold);
        }
        dot(Offset.zero, r * .35, AppTheme.silkRed);
        c.restore();
      }
      c.restore();
    }
  }

  @override
  bool shouldRepaint(_RiverPainter oldDelegate) => theme != oldDelegate.theme;
}
