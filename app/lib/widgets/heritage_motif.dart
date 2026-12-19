import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class HeritageMotif extends StatelessWidget {
  final Color color;
  final double opacity;
  final double radius;
  final Widget? child;

  const HeritageMotif({
    super.key,
    required this.color,
    this.opacity = 0.1,
    this.radius = 16,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _HeritagePatternPainter(
        color: color,
        opacity: opacity,
        radius: radius,
      ),
      child: child,
    );
  }
}

class _HeritagePatternPainter extends CustomPainter {
  final Color color;
  final double opacity;
  final double radius;

  _HeritagePatternPainter({
    required this.color,
    required this.opacity,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (radius > 0) {
      final clip = Path()
        ..addRRect(
          RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
        );
      canvas.clipPath(clip);
    }
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;

    const waveWidth = 32.0;
    const waveHeight = 8.0;
    final bottom = size.height - 4.0;
    final upperWave = math.max(bottom - 10.0, size.height * 0.65);
    for (final y in [bottom, upperWave]) {
      final path = Path();
      var x = -waveWidth / 2.0;
      while (x < size.width) {
        path.moveTo(x, y);
        path.quadraticBezierTo(
            x + waveWidth / 4, y - waveHeight, x + waveWidth / 2, y);
        path.quadraticBezierTo(
            x + waveWidth * 3 / 4, y + waveHeight, x + waveWidth, y);
        x += waveWidth;
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HeritagePatternPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.opacity != opacity ||
      oldDelegate.radius != radius;
}

class DanNguyetDisc extends StatelessWidget {
  final double size;
  final Color discColor;
  final Color grooveColor;
  final Color labelColor;

  const DanNguyetDisc({
    super.key,
    required this.size,
    this.discColor = AppTheme.recordDiscDark,
    this.grooveColor = Colors.white,
    this.labelColor = AppTheme.amberGold,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _DanNguyetPainter(
        discColor: discColor,
        grooveColor: grooveColor,
        labelColor: labelColor,
      ),
    );
  }
}

class _DanNguyetPainter extends CustomPainter {
  final Color discColor;
  final Color grooveColor;
  final Color labelColor;

  _DanNguyetPainter({
    required this.discColor,
    required this.grooveColor,
    required this.labelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final body = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0xFFA85B32),
          Color(0xFF8C4A2F),
          Color(0xFF6B3520),
        ],
        stops: [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, body);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFFE8DCC8).withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, radius * 0.045),
    );

    final grain = Paint()
      ..color = grooveColor.withValues(alpha: 0.10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const grainRings = 7;
    for (var i = 1; i <= grainRings; i++) {
      final r = radius * (0.52 + 0.42 * i / grainRings);
      canvas.drawCircle(center, r, grain);
    }

    final rosetteRadius = radius * 0.34;
    canvas.drawCircle(center, rosetteRadius, Paint()..color = labelColor);
    final petal = Paint()
      ..color = discColor.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, radius * 0.018);
    const petals = 8;
    for (var i = 0; i < petals; i++) {
      final angle = i * math.pi / (petals / 2);
      final a = Offset(
        center.dx + rosetteRadius * 0.62 * math.cos(angle),
        center.dy + rosetteRadius * 0.62 * math.sin(angle),
      );
      final b = Offset(
        center.dx + rosetteRadius * 0.62 * math.cos(angle + math.pi / petals),
        center.dy + rosetteRadius * 0.62 * math.sin(angle + math.pi / petals),
      );
      canvas.drawLine(a, b, petal);
    }
    canvas.drawCircle(
      center,
      rosetteRadius,
      Paint()
        ..color = discColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, radius * 0.02),
    );
    canvas.drawCircle(center, radius * 0.05, Paint()..color = discColor);

    final stringPaint = Paint()
      ..color = const Color(0xFFF2E8D5).withValues(alpha: 0.85)
      ..strokeWidth = math.max(1.0, radius * 0.014);
    for (final dx in [-radius * 0.13, radius * 0.13]) {
      canvas.drawLine(
        Offset(center.dx + dx, center.dy - radius * 0.80),
        Offset(center.dx + dx, center.dy + radius * 0.80),
        stringPaint,
      );
    }

    final bridgeY = center.dy + radius * 0.62;
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(center.dx, bridgeY),
        width: radius * 0.52,
        height: radius * 0.09,
      ),
      Paint()..color = const Color(0xFF3B1D0E).withValues(alpha: 0.85),
    );

    final sheen = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.12),
          Colors.white.withValues(alpha: 0.0),
        ],
        transform: const GradientRotation(-math.pi / 3),
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.75;
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawCircle(center, radius * 0.72, sheen);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DanNguyetPainter oldDelegate) =>
      oldDelegate.discColor != discColor ||
      oldDelegate.grooveColor != grooveColor ||
      oldDelegate.labelColor != labelColor;
}

class ImperialTabBar extends StatelessWidget implements PreferredSizeWidget {
  final TabController? controller;
  final List<Widget> tabs;
  final EdgeInsetsGeometry margin;
  final bool isScrollable;

  const ImperialTabBar({
    super.key,
    this.controller,
    required this.tabs,
    this.margin = EdgeInsets.zero,
    this.isScrollable = false,
  });

  @override
  Size get preferredSize => const Size.fromHeight(74);

  @override
  Widget build(BuildContext context) {
    final gold = AppTheme.goldReadable(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: margin,
      child: TabBar(
        controller: controller,
        isScrollable: isScrollable,
        tabAlignment: isScrollable ? TabAlignment.center : TabAlignment.fill,
        indicatorSize: TabBarIndicatorSize.label,
        indicatorColor: gold,
        indicatorWeight: 2.6,
        dividerColor: Colors.transparent,
        labelColor: gold,
        unselectedLabelColor: scheme.onSurfaceVariant,
        labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: AppFontSize.md),
        tabs: tabs,
      ),
    );
  }
}

class RiverScene extends StatelessWidget {
  const RiverScene({super.key});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppRadius.sm),
    child: const RepaintBoundary(child: CustomPaint(painter: _RiverPainter(), size: Size.infinite)),
  );
}

class _RiverPainter extends CustomPainter {
  const _RiverPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 400, size.height / 225);
    final paint = Paint();
    void rect(double x, double y, double w, double h, int color) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), paint..color = Color(color));
    void shape(Path path, int color) => canvas.drawPath(path, paint..color = Color(color));
    rect(0, 0, 400, 225, 0xfff3e2c6);
    canvas.drawCircle(const Offset(154, 77), 35, paint..color = const Color(0xffd17450));
    shape(Path()..moveTo(0, 64)..lineTo(161, 117)..lineTo(225, 69)..lineTo(293, 97)..lineTo(400, 52)..lineTo(400, 160)..lineTo(0, 160), 0xffb5b49f);
    shape(Path()..moveTo(0, 104)..quadraticBezierTo(58, 70, 115, 117)..quadraticBezierTo(171, 150, 228, 110)..lineTo(400, 64)..lineTo(400, 160)..lineTo(0, 160), 0xff77958a);
    shape(Path()..moveTo(0, 103)..lineTo(171, 145)..quadraticBezierTo(245, 111, 400, 109)..lineTo(400, 160)..lineTo(0, 160), 0xff4b7069);
    rect(0, 146, 400, 79, 0xffadc1b2);
    for (var i = 0; i < 66; i++) {
      rect((i * 113 % 399).toDouble(), 147 + (i * 31 % 77).toDouble(), 4 + (i * 7 % 37).toDouble(), 1, i.isEven ? 0x76fff1cf : 0x44396058);
    }
    const ink = 0xff273f39;
    for (var i = 0; i < 7; i++) {
      final y = 41.0 + i * 12;
      final w = 9.0 + i;
      rect(292 - w, y, w * 2, 13, 0xffb06c42);
      rect(288, y, 5, 12, ink);
      rect(294, y, 3, 12, 0xffefbb77);
      shape(Path()..moveTo(284 - w, y - 2)..lineTo(292, y - 6)..lineTo(300 + w, y - 2)..lineTo(296 + w, y + 3)..lineTo(288 - w, y + 3), ink);
    }
    rect(291, 27, 2, 12, ink);
    shape(Path()..moveTo(216, 152)..lineTo(292, 121)..lineTo(400, 102)..lineTo(400, 164), 0xff274c43);
    for (var i = 0; i < 25; i++) {
      final x = 318.0 + i * 4;
      final y = 126 - i * 2.1 - (i * 11 % 19);
      rect(x, y, 2, 42, ink);
      canvas.drawCircle(Offset(x, y), 9 + (i % 6).toDouble(), paint..color = Color(i.isEven ? 0xff31564b : 0xff406554));
    }
    shape(Path()..moveTo(285, 124)..lineTo(297, 124)..lineTo(272, 154)..lineTo(245, 152), 0xffd5a569);
    shape(Path()..moveTo(86, 185)..quadraticBezierTo(138, 191, 185, 185)..lineTo(171, 193)..lineTo(98, 193), ink);
    shape(Path()..moveTo(101, 186)..lineTo(108, 173)..lineTo(143, 173)..lineTo(152, 186), 0xff915137);
    for (final x in [109.0, 121.0, 133.0]) {
      rect(x, 177, 9, 9, ink);
    }
    rect(160, 176, 6, 11, ink);
    shape(Path()..moveTo(154, 176)..lineTo(162, 169)..lineTo(171, 176), 0xfff0c17e);
    canvas.drawLine(const Offset(161, 178), const Offset(182, 199), paint..color = const Color(ink)..strokeWidth = 1.6);
  }

  @override
  bool shouldRepaint(_RiverPainter oldDelegate) => false;
}
