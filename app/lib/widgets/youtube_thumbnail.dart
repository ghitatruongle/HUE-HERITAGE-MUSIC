import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'heritage_motif.dart';
import 'hue_icons.dart';

class YoutubeThumbnail extends StatelessWidget {
  final String youtubeId;
  final int? fallbackIndex;
  final double width;
  final double height;
  final bool selected;
  final double borderRadius;

  const YoutubeThumbnail({
    super.key,
    required this.youtubeId,
    this.fallbackIndex,
    this.width = 64,
    this.height = 42,
    this.selected = false,
    this.borderRadius = AppRadius.sm,
  });

  Widget _buildFallback(BuildContext context) {
    if (youtubeId.isNotEmpty && height >= 60) return const RiverScene();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: width.isFinite ? width : null,
      height: height,
      decoration: BoxDecoration(
        gradient: selected ? AppTheme.brandGradientOf(context) : null,
        color: selected ? null : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Center(
        child: fallbackIndex != null && youtubeId.isEmpty
            ? Text(
                '$fallbackIndex',
                style: TextStyle(
                  fontSize: AppFontSize.sm,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : scheme.onSurfaceVariant,
                ),
              )
            : HueIcon(
                youtubeId.isNotEmpty ? HueIcons.smartDisplay : HueIcons.musicNote,
                size: height >= 60 ? 28 : 20,
                color: selected ? Colors.white : scheme.primary,
                decorative: true,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (youtubeId.isEmpty) {
      return _buildFallback(context);
    }
    final quality = width > 320 ? 'hqdefault' : 'mqdefault';
    final thumbUrl = 'https://i.ytimg.com/vi/$youtubeId/$quality.jpg';
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: width.isFinite ? width : null,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              thumbUrl,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
              webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
              errorBuilder: (_, __, ___) => _buildFallback(context),
            ),
            Positioned(
              right: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.xs),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: const HueIcon(
                  HueIcons.playArrow,
                  size: 12,
                  color: Colors.white,
                  decorative: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
