import 'youtube_thumbnail.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../api/endpoints/heritage_api.dart';
import '../core/theme/app_theme.dart';
import '../models/heritage_item.dart';
import '../services/admin_reauth.dart';
import '../services/locale_provider.dart';
import '../services/server_config.dart';
import 'hue_icons.dart';
import 'youtube_embed_player.dart';

Future<HeritageItem?> showHeritageYoutubeEditDialog(
  BuildContext context, {
  String? id,
  String initialTitle = '',
  String initialYoutubeUrl = '',
  String initialType = '',
  String initialLyrics = '',
  String initialLyricsWithOrnaments = '',
}) async {
  final strings = context.read<LocaleProvider>().strings;
  final dio = context.read<ServerConfig>().api.dio;
  final titleCtrl = TextEditingController(text: initialTitle);
  final urlCtrl = TextEditingController(text: initialYoutubeUrl);
  final typeCtrl = TextEditingController(
    text: initialType.isNotEmpty ? initialType : strings.youtubeDefaultType,
  );
  final lyricsCtrl = TextEditingController(text: initialLyrics);
  final ornLyricsCtrl = TextEditingController(text: initialLyricsWithOrnaments);
  String? formError;
  bool saving = false;

  try {
    return await showDialog<HeritageItem>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final parsedId = YoutubeEmbedPlayer.extractVideoId(urlCtrl.text);
          final okColor = AppTheme.emeraldReadable(ctx);
          final presets = [
            strings.youtubePresetCaHue,
            strings.youtubePresetNhaNhac,
            strings.youtubePresetSolo,
          ];
          return AlertDialog(
            title: Text(id == null ? strings.youtubeAddTitle : strings.youtubeEditTitle),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (formError != null) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: Text(
                          formError!,
                          style: TextStyle(
                            color: AppTheme.statusReadable(ctx, AppStatusKind.danger),
                            fontSize: AppFontSize.sm,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    TextField(
                      controller: titleCtrl,
                      decoration: InputDecoration(
                        labelText: strings.settingsName,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      enabled: !saving,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: urlCtrl,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: strings.youtubeUrlLabel,
                        hintText: strings.youtubeUrlHint,
                        border: const OutlineInputBorder(),
                        isDense: true,
                        prefixIcon: const HueIcon(HueIcons.smartDisplay, size: 18),
                      ),
                      enabled: !saving,
                    ),
                    if (parsedId.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: YoutubeThumbnail(youtubeId: parsedId, width: double.infinity, height: double.infinity),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        children: [
                          HueIcon(HueIcons.checkCircle, size: 14, color: okColor, decorative: true),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            strings.youtubePreviewIdValid(parsedId),
                            style: TextStyle(
                              fontSize: AppFontSize.xs,
                              fontWeight: FontWeight.w600,
                              color: okColor,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        for (final preset in presets)
                          ChoiceChip(
                            label: Text(preset),
                            selected: typeCtrl.text.trim() == preset,
                            onSelected: saving
                                ? null
                                : (_) => setDialogState(() => typeCtrl.text = preset),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: typeCtrl,
                      decoration: InputDecoration(
                        labelText: strings.youtubeTypeLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      enabled: !saving,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: ornLyricsCtrl,
                      maxLines: 4,
                      decoration: InputDecoration(
                        labelText: strings.lyricsTabOrnament,
                        border: const OutlineInputBorder(),
                      ),
                      enabled: !saving,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: lyricsCtrl,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: strings.lyricsTabPlain,
                        border: const OutlineInputBorder(),
                      ),
                      enabled: !saving,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(strings.adminCancel),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final title = titleCtrl.text.trim();
                        final url = urlCtrl.text.trim();
                        if (title.isEmpty) {
                          setDialogState(() => formError = strings.settingsName);
                          return;
                        }
                        if (id == null && YoutubeEmbedPlayer.extractVideoId(url).isEmpty) {
                          setDialogState(() => formError = strings.youtubeUrlInvalid);
                          return;
                        }
                        if (url.isNotEmpty && YoutubeEmbedPlayer.extractVideoId(url).isEmpty) {
                          setDialogState(() => formError = strings.youtubeUrlInvalid);
                          return;
                        }
                        setDialogState(() {
                          saving = true;
                          formError = null;
                        });
                        try {
                          final savedItem = await runWithAdminReauth(context, () async {
                            final api = HeritageApi(dio);
                            if (id == null) {
                              return api.createYoutube(
                                title: title,
                                youtubeUrl: url,
                                type: typeCtrl.text.trim(),
                                lyrics: lyricsCtrl.text,
                                lyricsWithOrnaments: ornLyricsCtrl.text,
                              );
                            }
                            return api.update(id, {
                              'title': title,
                              'youtube_url': url,
                              'type': typeCtrl.text.trim(),
                              'lyrics': lyricsCtrl.text,
                              'lyrics_with_ornaments': ornLyricsCtrl.text,
                            });
                          });
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, savedItem);
                          }
                        } on AdminReauthCancelled {
                          if (ctx.mounted) setDialogState(() => saving = false);
                        } catch (e) {
                          if (ctx.mounted) {
                            setDialogState(() {
                              saving = false;
                              formError = ApiClient.describe(e);
                            });
                          }
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(strings.commonOk),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    unawaited(Future<void>.delayed(const Duration(milliseconds: 300), () {
      titleCtrl.dispose();
      urlCtrl.dispose();
      typeCtrl.dispose();
      lyricsCtrl.dispose();
      ornLyricsCtrl.dispose();
    }));
  }
}
