import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../core/theme/app_theme.dart';
import '../core/youtube_source.dart';
import '../services/audio_focus_coordinator.dart';
import '../services/locale_provider.dart';
import '../services/video_resume.dart';
import 'hue_icons.dart';
import 'media_visibility.dart';
import 'youtube_embed_stub.dart' if (dart.library.js_interop) 'youtube_embed_web.dart';
import 'youtube_thumbnail.dart';

class YoutubeEmbedPlayer extends StatelessWidget {
  final double? startSeconds;
  final double? endSeconds;
  final double playbackRate;
  final String youtubeUrl;
  final String youtubeId;
  final String title;
  final int playRequest;

  const YoutubeEmbedPlayer({
    super.key,
    required this.youtubeUrl,
    this.youtubeId = '',
    this.title = '',
    this.playRequest = 0,
    this.startSeconds,
    this.endSeconds,
    this.playbackRate = 1,
  });

  static String extractVideoId(String url) => YoutubeSource.extractVideoId(url);

  String get _effectiveId => YoutubeSource.resolve(youtubeId, youtubeUrl);

  String get _effectiveUrl => _effectiveId.isEmpty ? '' : 'https://www.youtube.com/watch?v=$_effectiveId';

  String get _link => startSeconds == null ? _effectiveUrl : '$_effectiveUrl&t=${startSeconds!.floor()}s';

  Future<void> _openExternal(BuildContext context) async {
    final strings = context.read<LocaleProvider>().strings;
    final url = _link;
    if (url.isEmpty) return;
    final opened = await openExternalYoutubeUrl(url);
    if (!context.mounted) return;
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.youtubeCopiedNotice)),
      );
    }
  }

  Future<void> _copyLink(BuildContext context) async {
    final strings = context.read<LocaleProvider>().strings;
    final url = _link;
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
    final vid = _effectiveId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (vid.isNotEmpty)
          _VideoSurface(
            key: ValueKey((vid, startSeconds, endSeconds)),
            id: vid,
            title: title,
            playRequest: playRequest,
            startSeconds: startSeconds,
            endSeconds: endSeconds,
            playbackRate: playbackRate,
          )
        else
          Text(strings.youtubeUrlInvalid),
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

class _VideoSurface extends StatefulWidget {
  const _VideoSurface({
    super.key,
    required this.id,
    required this.title,
    required this.playRequest,
    required this.startSeconds,
    required this.endSeconds,
    required this.playbackRate,
  });

  final double? startSeconds;
  final double? endSeconds;
  final double playbackRate;
  final int playRequest;
  final String id;
  final String title;

  @override
  State<_VideoSurface> createState() => _VideoSurfaceState();
}

class _VideoSurfaceState extends State<_VideoSurface> with WidgetsBindingObserver {
  late final String _focusId = 'yt_${identityHashCode(this)}';
  YoutubePlayerController? _controller;
  StreamSubscription<YoutubeVideoState>? _position;
  StreamSubscription<YoutubePlayerValue>? _events;
  Future<void> Function()? _closeWindow;
  bool _busy = false;
  bool _failed = false;
  bool _visible = true;
  String _channel = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _handleRequest();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      unawaited(_controller?.pauseVideo());
      unawaited(_closeWindow?.call());
      _closeWindow = null;
    }
  }

  @override
  void didUpdateWidget(_VideoSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playRequest != widget.playRequest) _handleRequest();
    if (oldWidget.playbackRate != widget.playbackRate && _controller != null) {
      unawaited(_controller!.setPlaybackRate(widget.playbackRate));
    }
  }

  void _claimFocus() {
    AudioFocusCoordinator.instance.claimFocus(
      AudioFocusSession(
        id: _focusId,
        title: widget.title.isNotEmpty ? widget.title : 'YouTube',
        subtitle: _channel.isNotEmpty ? 'YouTube · $_channel' : 'YouTube',
        isPlaying: true,
        onPause: () {
          unawaited(_controller?.pauseVideo());
          unawaited(_closeWindow?.call());
          _closeWindow = null;
        },
        onResume: () {
          unawaited(_controller?.playVideo());
        },
        onStop: _release,
      ),
    );
  }

  void _handleRequest() {
    if (widget.playRequest == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_visible || widget.playRequest == 0) return;
      if (_controller != null && !_failed) {
        _claimFocus();
        unawaited(_controller!.playVideo());
      } else {
        _release();
        unawaited(_start());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = MediaVisibility.of(context);
    if (_visible && !active) {
      _controller?.pauseVideo();
      unawaited(_closeWindow?.call());
      _closeWindow = null;
    }
    _visible = active;
  }

  Future<void> _start() async {
    if (_busy) return;
    final language = context.read<LocaleProvider>().strings.isVi ? 'vi' : 'en';
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      _claimFocus();
      if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux)) {
        await _closeWindow?.call();
        final time = widget.startSeconds == null ? '' : '&t=${widget.startSeconds!.floor()}s';
        final close = await openVideoWindow('https://www.youtube.com/watch?v=${widget.id}$time');
        if (!mounted || !_visible) {
          await close();
        } else {
          _closeWindow = close;
        }
        return;
      }
      final origin = kIsWeb ? null : 'https://${(await PackageInfo.fromPlatform()).packageName.toLowerCase()}';
      if (!mounted || !_visible) return;
      final controller = YoutubePlayerController.fromVideoId(
        videoId: widget.id,
        autoPlay: true,
        startSeconds: widget.startSeconds ?? VideoResume.position(widget.id).toDouble(),
        endSeconds: widget.endSeconds,
        params: YoutubePlayerParams(
          origin: origin,
          interfaceLanguage: language,
          captionLanguage: language,
          showFullscreenButton: true,
          strictRelatedVideos: true,
          videoStateUpdateInterval: 1000,
        ),
      );
      _controller = controller;
      var rateSet = false;
      _events = controller.stream.listen((value) {
        if (!mounted || controller != _controller) return;
        if (!_visible && value.playerState == PlayerState.playing) unawaited(controller.pauseVideo());
        if (value.playerState == PlayerState.playing) {
          _claimFocus();
        } else if (value.playerState == PlayerState.paused || value.playerState == PlayerState.ended) {
          AudioFocusCoordinator.instance.updatePlayback(_focusId, isPlaying: false);
        }
        if (widget.startSeconds == null && value.playerState == PlayerState.ended) VideoResume.finish(widget.id);
        if (!rateSet && widget.playbackRate != 1 && value.playerState == PlayerState.playing) {
          rateSet = true;
          unawaited(controller.setPlaybackRate(widget.playbackRate));
        }
        if (_failed != value.hasError || _channel != value.metaData.author) {
          setState(() {
            _failed = value.hasError;
            _channel = value.metaData.author;
          });
        }
      });
      _position = controller.videoStateStream.listen((state) {
        if (widget.startSeconds == null &&
            _visible &&
            controller.value.playerState == PlayerState.playing &&
            controller.value.metaData.videoId == widget.id) {
          VideoResume.update(widget.id, state.position.inSeconds);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _release() {
    AudioFocusCoordinator.instance.release(_focusId);
    unawaited(_events?.cancel());
    unawaited(_position?.cancel());
    unawaited(_controller?.close());
    _controller = null;
    unawaited(_closeWindow?.call());
    _closeWindow = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final controller = _controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (controller != null)
          LayoutBuilder(
            builder: (context, bounds) => YoutubePlayer(
              controller: controller,
              thumbnailFormat: ThumbnailFormat.jpeg,
              autoFullScreen: false,
              keepAlive: true,
              aspectRatio: (bounds.maxWidth / 200).clamp(1.0, 16 / 9),
            ),
          )
        else
          InkWell(
            onTap: _busy ? null : _start,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: YoutubeThumbnail(youtubeId: widget.id, width: double.infinity, height: double.infinity),
                ),
                const SizedBox(height: AppSpacing.sm),
                ValueListenableBuilder<String?>(
                  valueListenable: VideoResume.latest,
                  builder: (context, _, __) => FilledButton.icon(
                    onPressed: _busy ? null : _start,
                    icon: const HueIcon(HueIcons.playArrow, decorative: true),
                    label: Text(
                      widget.startSeconds == null && VideoResume.position(widget.id) > 0
                          ? strings.resumeVideo
                          : strings.viewVideo,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_channel.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text('YouTube · $_channel', style: Theme.of(context).textTheme.bodyLarge),
          ),
        if (_failed) ...[
          Text(strings.videoUnavailable),
          TextButton(
            onPressed: () {
              _release();
              unawaited(_start());
            },
            child: Text(strings.learnRetry),
          ),
        ],
      ],
    );
  }
}
