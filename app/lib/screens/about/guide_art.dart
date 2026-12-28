import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';
import 'package:provider/provider.dart';

import '../../core/localization/about_content.dart';
import '../../core/theme/app_theme.dart';
import '../../services/server_config.dart';

final _drawings = <GuideMotif, Path>{
  GuideMotif.gate: parseSvgPathData(
      'M13 76H147M25 76V56H135V76M28 60H132M64 76V65Q80 51 96 65V76M39 76V68Q45 60 51 68V76M109 76V68Q115 60 121 68V76M32 56V44H128V56M36 45V55M44 45V55M51 45V55M62 45V55M72 45V55M88 45V55M98 45V55M109 45V55M116 45V55M124 45V55M17 37Q30 43 41 33H58L65 28H95L102 33H119Q130 43 143 37L131 44H29ZM57 32V24H103V32M45 18Q55 24 68 14H92Q105 24 115 18L104 24H56ZM68 14L65 10M92 14L95 10M80 12V7M80 45V55M55 76H105M60 72H100M62 68H98M44 80H116M53 84H94'),
  GuideMotif.moon: parseSvgPathData(
      'M63 53L115 14L119 19L67 58M111 17L118 9L127 8L123 17L117 21M116 13L112 8M121 16L126 20M104 21L109 28M96 27L101 34M88 33L93 40M81 38L86 45M74 44L79 51M65 48A21 21 0 1 0 70 55M62 50A17.5 17.5 0 1 0 67 57M38 64L49 78M42 69L116 14M45 72L118 17M50 85L48 89'),
  GuideMotif.boat: parseSvgPathData(
      'M11 58Q38 65 144 54Q137 63 122 67H37Q18 66 11 58ZM37 60Q43 39 53 39H97Q107 40 112 57M55 39Q64 42 66 60M61 39Q70 43 72 59M69 39Q77 43 79 59M77 39Q86 43 87 58M87 39Q95 43 96 58M48 48H57L60 59M118 56L120 36M111 40L120 35L129 40ZM116 41L111 50L119 54M124 41L127 49L120 52M102 45L143 74M18 72H95M100 72H125M44 77H107M23 82H53M68 83H86M18 29Q22 28 25 32Q27 28 32 27M32 20Q37 20 39 23Q42 18 47 18'),
  GuideMotif.incense: parseSvgPathData(
      'M53 46H107L103 53Q114 64 93 69H67Q46 64 57 53ZM57 52H103M64 69L61 76H67L70 69M96 69L99 76H93L90 69M54 48Q31 33 42 56Q45 61 54 60M106 48Q129 33 118 56Q115 61 106 60M72 46L66 22M80 46V16M88 46L94 22M68 17Q59 13 67 7M92 17Q101 13 93 7M68 60Q80 69 92 60Q84 62 80 55Q76 62 68 60M37 77H123M48 81H112M60 85H100'),
  GuideMotif.lotus: parseSvgPathData(
      'M80 68Q54 44 80 13Q106 44 80 68ZM79 68Q51 64 45 29Q57 32 68 42M81 68Q109 64 115 29Q103 32 92 42M80 68Q49 76 27 49Q42 47 53 52M80 68Q111 76 133 49Q118 47 107 52M80 68V28M33 74H125M19 79H55M78 79H143M51 84H107'),
  GuideMotif.stage: parseSvgPathData(
      'M80 73Q38 79 18 46Q31 40 42 26Q60 27 80 11Q100 27 118 26Q129 40 142 46Q122 79 80 73ZM80 73L18 46M80 73L31 37M80 73L42 26M80 73L61 22M80 73V11M80 73L99 22M80 73L118 26M80 73L129 37M80 73L142 46M34 53Q80 4 126 53M65 66Q80 49 95 66M66 84L80 73L94 84M76 82Q80 77 84 82L86 89H74Z'),
  GuideMotif.fiddle: parseSvgPathData(
      'M62 63L88 12L94 8L96 10L91 15L65 69M80 21L99 28M76 29L95 36M46 60L69 69L63 83L40 73ZM49 61L43 74M54 62L48 76M64 69L58 81M53 68L86 20M56 69L87 23M34 31Q64 62 129 71L130 74L32 34Z'),
  GuideMotif.zither: parseSvgPathData(
      'M12 57L131 28L147 50L26 80ZM26 80V84L147 54V50M12 57V61L26 84M19 58L132 31M21 62L135 35M24 66L138 39M26 70L141 43M29 74L144 47M47 51L50 45L54 49M57 54L60 47L64 52M67 56L70 50L74 55M77 58L80 52L84 56M87 60L90 54L94 58M117 32L132 53M29 53L43 76'),
  GuideMotif.pear: parseSvgPathData(
      'M82 44C71 51 70 72 51 79C31 86 14 64 29 48C40 36 58 45 76 37L108 12L116 18ZM108 12L117 6L125 11L116 18M102 13L112 24M94 20L104 31M86 26L96 37M77 33L88 45M66 41L78 56M58 44L72 62M32 58L45 73M35 61L108 13M38 64L110 15M40 67L112 16M43 70L114 18'),
  GuideMotif.mono: parseSvgPathData(
      'M17 59Q80 53 140 60V73H17ZM17 63Q80 57 140 64M28 60Q32 29 19 11M28 49L132 56V60M22 47Q8 39 22 32L32 31Q48 36 35 46ZM22 73V77H34V73M123 73V77H135V73M37 68H117'),
  GuideMotif.flute: parseSvgPathData(
      'M17 68L136 15L141 25L22 78ZM23 65L28 75M29 63L34 73M126 20L131 29M131 18L136 27M42 63a2 2 0 1 0 0 .1M65 53a1.6 1.6 0 1 0 0 .1M74 49a1.6 1.6 0 1 0 0 .1M83 45a1.6 1.6 0 1 0 0 .1M94 40a1.6 1.6 0 1 0 0 .1M103 36a1.6 1.6 0 1 0 0 .1M112 32a1.6 1.6 0 1 0 0 .1M120 34Q128 47 122 54L116 67H130L124 54'),
};

class GuideArt extends StatelessWidget {
  const GuideArt(
    this.card, {
    super.key,
    this.height = 104,
    this.numbered = true,
    this.previewBytes,
    this.hideRemoteImage = false,
  });

  final AboutCardData card;
  final double height;
  final bool numbered;
  final Uint8List? previewBytes;
  final bool hideRemoteImage;

  String? _resolveImageUrl(BuildContext context) {
    if (hideRemoteImage || !card.hasImage) return null;
    final raw = card.imageUrl.trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    ServerConfig? server;
    try {
      server = Provider.of<ServerConfig>(context, listen: false);
    } on ProviderNotFoundException {
      server = null;
    }
    if (server == null || !server.hasServer) return null;
    return raw.startsWith('/') ? '${server.baseUrl}$raw' : '${server.baseUrl}/$raw';
  }

  Widget _badge(Color ink, bool onPhoto) {
    final text = Text(
      card.indexLabel,
      style: TextStyle(
        fontFamily: AppTheme.displayFontFamily,
        fontStyle: FontStyle.italic,
        fontSize: AppFontSize.md,
        color: onPhoto ? Colors.white : ink,
      ),
    );
    if (!onPhoto) return text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: text,
    );
  }

  Widget _vector(Color ink) {
    return CustomPaint(
      painter: _GuidePainter(card.motif, ink),
      child: numbered
          ? Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Align(
                alignment: Alignment.topLeft,
                child: _badge(ink, false),
              ),
            )
          : null,
    );
  }

  Widget _photoWrap(Widget image, Color ink) {
    return Stack(
      fit: StackFit.expand,
      children: [
        image,
        if (numbered)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Align(
              alignment: Alignment.topLeft,
              child: _badge(ink, true),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = switch (card.accentIndex) {
      0 || 5 => AppTheme.amberGoldReadable(context),
      2 || 4 => AppTheme.emeraldReadable(context),
      _ => theme.colorScheme.primary,
    };
    final resolvedUrl = previewBytes == null ? _resolveImageUrl(context) : null;
    final Widget content;
    if (previewBytes != null && previewBytes!.isNotEmpty) {
      content = _photoWrap(
        Image.memory(
          previewBytes!,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _vector(ink),
        ),
        ink,
      );
    } else if (resolvedUrl != null) {
      content = _photoWrap(
        Image.network(
          resolvedUrl,
          fit: BoxFit.cover,
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
          errorBuilder: (_, __, ___) => _vector(ink),
        ),
        ink,
      );
    } else {
      content = _vector(ink);
    }
    return ExcludeSemantics(
      child: Container(
        width: double.infinity,
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Color.alphaBlend(ink.withValues(alpha: 0.1), theme.colorScheme.surface),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: content,
      ),
    );
  }
}

class _GuidePainter extends CustomPainter {
  const _GuidePainter(this.motif, this.ink);

  final GuideMotif motif;
  final Color ink;
  static final _hills = parseSvgPathData('M-180 36Q-46 20 12 52T103 63Q153 11 209 35T340 43V94H-180Z');
  static final _clouds = parseSvgPathData('M-70 76H18M139 76H215M-15 32H14M122 27H183M134 31H153');

  @override
  void paint(Canvas canvas, Size size) {
    final scale = (size.width / 160).clamp(0.0, size.height / 94);
    final landscape =
        const {GuideMotif.boat, GuideMotif.gate, GuideMotif.incense, GuideMotif.lotus}.contains(motif);
    canvas.save();
    canvas.translate((size.width - 160 * scale) / 2, (size.height - 94 * scale) / 2);
    canvas.scale(scale);
    final paint = Paint()..color = ink.withValues(alpha: .13);
    if (landscape) {
      canvas.drawCircle(const Offset(108, 31), 19, paint);
      canvas.drawPath(_hills, paint..color = ink.withValues(alpha: .075));
      canvas.drawPath(
          _clouds,
          paint
            ..style = PaintingStyle.stroke
            ..color = ink.withValues(alpha: .31));
    } else {
      canvas.drawCircle(const Offset(77, 47), 35, paint);
      canvas.drawCircle(
          const Offset(77, 47),
          39,
          paint
            ..style = PaintingStyle.stroke
            ..color = ink.withValues(alpha: .21));
    }
    canvas.drawPath(
        _drawings[motif]!,
        paint
          ..color = ink
          ..strokeWidth = 1.65
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GuidePainter oldDelegate) => oldDelegate.motif != motif || oldDelegate.ink != ink;
}
