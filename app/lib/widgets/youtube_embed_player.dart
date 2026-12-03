import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../services/locale_provider.dart';
import 'hue_icons.dart';
import 'youtube_embed_stub.dart'
    if (dart.library.js_interop) 'youtube_embed_web.dart';

class YoutubeEmbedPlayer extends StatelessWidget {
  final String youtubeUrl;
  final String youtubeId;
  final String title;

  const YoutubeEmbedPlayer({
    super.key,
    required this.youtubeUrl,
    this.youtubeId = '',
    this.title = '',
  });

  static final RegExp _idRegExp = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static String extractVideoId(String url) {
    final raw = url.trim();
    if (raw.isEmpty) return '';
    final normalized = (!raw.contains('://') &&
            (raw.startsWith('youtube.com/') ||
                raw.startsWith('www.youtube.com/') ||
                raw.startsWith('m.youtube.com/') ||
                raw.startsWith('music.youtube.com/') ||
                raw.startsWith('youtu.be/')))
        ? 'https://$raw'
        : raw;
    final uri = Uri.tryParse(normalized);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '';
    }
    final host = uri.host.toLowerCase();
    const hosts = {
      'youtube.com',
      'www.youtube.com',
      'm.youtube.com',
      'music.youtube.com',
      'youtu.be',
      'youtube-nocookie.com',
      'www.youtube-nocookie.com',
    };
    if (!hosts.contains(host)) return '';
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    String candidate = '';
    if (host == 'youtu.be') {
      if (segs.isNotEmpty) candidate = segs.first;
    } else if (segs.isNotEmpty && segs.first == 'watch') {
      candidate = uri.queryParameters['v'] ?? '';
    } else if (segs.length >= 2 &&
        (segs.first == 'embed' ||
            segs.first == 'shorts' ||
            segs.first == 'live' ||
            segs.first == 'v')) {
      candidate = segs[1];
    } else if (segs.isEmpty) {
      candidate = uri.queryParameters['v'] ?? '';
    }
    return _idRegExp.hasMatch(candidate) ? candidate : '';
  }

  String get _effectiveId =>
      youtubeId.isNotEmpty ? youtubeId : extractVideoId(youtubeUrl);

  String get _effectiveUrl => _effectiveId.isNotEmpty
      ? 'https://www.youtube.com/watch?v=$_effectiveId'
      : youtubeUrl.trim();

  Future<void> _openExternal(BuildContext context) async {
    final strings = context.read<LocaleProvider>().strings;
    final url = _effectiveUrl;
    if (url.isEmpty) return;
    final opened = await openExternalYoutubeUrl(url);
    if (!context.mounted) return;
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.youtubeCopiedNotice)),
      );
    }
  }

  Future<void> _copyLink(BuildContext context) async {
    final strings = context.read<LocaleProvider>().strings;
    final url = _effectiveUrl;
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.youtubeCopiedNotice)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final scheme = Theme.of(context).colorScheme;
    final vid = _effectiveId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kIsWeb && vid.isNotEmpty)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: buildYoutubeIframeView(vid),
                ),
              ),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: scheme.outline.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                HueIcon(
                  HueIcons.smartDisplay,
                  size: 32,
                  color: AppTheme.goldReadable(context),
                  decorative: true,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title.isNotEmpty ? title : strings.youtubeBadgeLabel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: AppFontSize.md,
                        ),
                      ),
                      if (_effectiveUrl.isNotEmpty)
                        Text(
                          _effectiveUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppFontSize.xs,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            FilledButton.tonalIcon(
              onPressed: _effectiveUrl.isEmpty ? null : () => unawaited(_openExternal(context)),
              icon: const HueIcon(HueIcons.openInNew, size: 16, decorative: true),
              label: Text(strings.youtubeOpenBtn),
            ),
            OutlinedButton.icon(
              onPressed: _effectiveUrl.isEmpty ? null : () => unawaited(_copyLink(context)),
              icon: const HueIcon(HueIcons.copy, size: 16, decorative: true),
              label: Text(strings.youtubeCopyLinkBtn),
            ),
          ],
        ),
      ],
    );
  }
}
