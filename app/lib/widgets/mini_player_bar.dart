import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../services/audio_focus_coordinator.dart';
import '../services/locale_provider.dart';
import 'hue_icons.dart';

class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key});

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (h > 0) return '$h:$m:$s';
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AudioFocusCoordinator.instance,
      builder: (context, _) {
        final session = AudioFocusCoordinator.instance.active;
        if (session == null) {
          return const SizedBox.shrink();
        }
        final strings = context.watch<LocaleProvider>().strings;
        final scheme = Theme.of(context).colorScheme;
        final maxMs = session.duration.inMilliseconds;
        final progress = maxMs > 0 ? (session.position.inMilliseconds / maxMs).clamp(0.0, 1.0) : 0.0;
        return Material(
          color: scheme.surfaceContainerHighest,
          elevation: 2,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(
                value: maxMs > 0 ? progress : null,
                minHeight: 2,
                color: scheme.primary,
                backgroundColor: scheme.outlineVariant.withValues(alpha: 0.3),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  child: Row(
                    children: [
                      const HueIcon(HueIcons.musicNote, size: 20, decorative: true),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: InkWell(
                          onTap: session.onOpen,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  session.title.isNotEmpty ? session.title : strings.playBtn,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  session.duration.inMilliseconds > 0
                                      ? '${_fmt(session.position)} / ${_fmt(session.duration)}'
                                      : session.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        tooltip: session.isPlaying ? strings.audioPause : strings.playBtn,
                        icon: HueIcon(session.isPlaying ? HueIcons.pauseCircle : HueIcons.playCircle, decorative: true),
                        onPressed: session.isPlaying ? session.onPause : session.onResume,
                      ),
                      IconButton(
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        tooltip: strings.miniPlayerClose,
                        icon: const HueIcon(HueIcons.close, decorative: true),
                        onPressed: () {
                          session.onStop?.call();
                          AudioFocusCoordinator.instance.release(session.id);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
