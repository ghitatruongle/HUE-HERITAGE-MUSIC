import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/app_constants.dart';
import '../../core/localization/about_content.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../models/heritage_item.dart';
import '../../services/locale_provider.dart';
import '../../widgets/feature_header.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/youtube_thumbnail.dart';
import 'guide_art.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key, this.recordings = const [], this.onOpenRecording});

  final List<HeritageItem> recordings;
  final ValueChanged<HeritageItem>? onOpenRecording;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  static const topics = [kAboutCards, kAboutInstruments, kAboutArtisans];
  int _topic = 0;

  Future<void> _open(int index, AppStrings strings) async {
    final reader = _GuideReader(
      cards: topics[_topic],
      initialIndex: index,
      strings: strings,
      recordings: widget.onOpenRecording == null ? const [] : widget.recordings,
    );
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.medium;
    final item = compact
        ? await showModalBottomSheet<HeritageItem>(
            context: context,
            useSafeArea: true,
            isScrollControlled: true,
            builder: (context) => FractionallySizedBox(heightFactor: .92, child: SafeArea(child: reader)),
          )
        : await showDialog<HeritageItem>(
            context: context,
            builder: (context) => Dialog(
              insetPadding: const EdgeInsets.all(AppSpacing.lg),
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640, maxHeight: 650), child: reader),
            ),
          );
    if (mounted && item != null && widget.recordings.any((r) => r.id == item.id)) {
      widget.onOpenRecording?.call(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final cards = topics[_topic];
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: LayoutBuilder(builder: (context, bounds) {
        final scaledWidth = bounds.maxWidth / MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
        final columns = scaledWidth >= 738
            ? 3
            : scaledWidth >= 500
                ? 2
                : 1;
        final pad = bounds.maxWidth >= AppBreakpoints.wide ? AppSpacing.xxl : AppSpacing.lg;
        return SingleChildScrollView(
          key: PageStorageKey('about-topic-$_topic'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FeatureHeader(title: strings.navAbout, icon: HueIcons.menuBook),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, AppSpacing.md, pad, AppSpacing.xxl),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _GuideTabs(
                  labels: [strings.aboutTraditions, strings.navInstruments, strings.aboutArtisans],
                  compact: scaledWidth < 600,
                  selected: _topic,
                  onChanged: (value) => setState(() => _topic = value),
                ),
                const SizedBox(height: AppSpacing.lg),
                Column(
                  key: Key(columns == 1 ? 'about-list' : 'about-desktop-grid'),
                  children: [
                    for (var start = 0; start < cards.length; start += columns) ...[
                      if (start > 0)
                        if (columns == 1)
                          const Divider(height: AppSpacing.xxl)
                        else
                          const SizedBox(height: AppSpacing.xxl),
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (var col = 0; col < columns; col++) ...[
                          if (col != 0) const SizedBox(width: AppSpacing.lg),
                          Expanded(
                              child: start + col < cards.length
                                  ? _GuideTile(
                                      card: cards[start + col],
                                      compact: columns == 1,
                                      vi: strings.isVi,
                                      onTap: () => _open(start + col, strings),
                                    )
                                  : const SizedBox.shrink()),
                        ],
                      ]),
                    ],
                  ],
                ),
              ]),
            ),
          ]),
        );
      }),
    );
  }
}

class _GuideTabs extends StatelessWidget {
  const _GuideTabs(
      {required this.labels, required this.selected, required this.onChanged, required this.compact});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget tab(int i) {
      final active = i == selected;
      final radius = BorderRadius.circular(compact ? AppRadius.sm : 0);
      return Semantics(
        selected: active,
        button: true,
        child: Material(
          color: compact && active ? colors.primary : Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            key: Key('about-topic-button-$i'),
            borderRadius: radius,
            onTap: () => onChanged(i),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm, horizontal: AppSpacing.sm),
              decoration: compact
                  ? null
                  : BoxDecoration(
                      border: Border(
                          bottom: BorderSide(width: 3, color: active ? colors.primary : Colors.transparent)),
                    ),
              child: Center(
                  widthFactor: 1,
                  child: Text(labels[i],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: AppFontSize.lg,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color:
                            active ? (compact ? colors.onPrimary : colors.primary) : colors.onSurfaceVariant,
                      ))),
            ),
          ),
        ),
      );
    }

    if (!compact) {
      return DecoratedBox(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: colors.outlineVariant))),
        child: Wrap(spacing: AppSpacing.lg, children: [for (var i = 0; i < labels.length; i++) tab(i)]),
      );
    }
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xs),
      decoration: BoxDecoration(
          color: colors.surfaceContainerHighest, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        tab(0),
        const SizedBox(height: AppSpacing.xs),
        Row(children: [
          Expanded(child: tab(1)),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: tab(2))
        ]),
      ]),
    );
  }
}

class _GuideTile extends StatelessWidget {
  const _GuideTile({required this.card, required this.vi, required this.compact, required this.onTap});

  final AboutCardData card;
  final bool vi;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final copy = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: Text(card.title(vi),
                style: TextStyle(
                  fontFamily: AppTheme.displayFontFamily,
                  fontFamilyFallback: const [AppTheme.bodyFontFamily],
                  fontSize: compact ? AppFontSize.title : AppFontSize.heading,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                  color: scheme.onSurface,
                ))),
        const SizedBox(width: AppSpacing.xs),
        HueIcon(HueIcons.chevronRight, size: 18, color: scheme.primary, decorative: true),
      ]),
      const SizedBox(height: AppSpacing.sm),
      Text(card.subtitle(vi),
          style: TextStyle(fontSize: AppFontSize.md, height: 1.5, color: scheme.onSurfaceVariant)),
    ]);
    return Semantics(
      button: true,
      child: InkWell(
        key: Key('about-card-${card.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: compact
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Flexible(flex: 3, child: GuideArt(card, height: 88, numbered: false)),
                const SizedBox(width: AppSpacing.md),
                Expanded(flex: 7, child: copy),
              ])
            : Column(children: [GuideArt(card), const SizedBox(height: AppSpacing.md), copy]),
      ),
    );
  }
}

class _GuideReader extends StatefulWidget {
  const _GuideReader(
      {required this.cards, required this.initialIndex, required this.strings, required this.recordings});

  final List<AboutCardData> cards;
  final int initialIndex;
  final AppStrings strings;
  final List<HeritageItem> recordings;

  @override
  State<_GuideReader> createState() => _GuideReaderState();
}

class _GuideReaderState extends State<_GuideReader> {
  late int _index = widget.initialIndex;
  late final _pages = PageController(initialPage: _index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int index) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(index, duration: AppMotion.base, curve: AppMotion.standard);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        child: Row(children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            tooltip: strings.aboutBack,
            icon: const HueIcon(HueIcons.close, decorative: true),
          ),
          const Spacer(),
          IconButton(
            key: const Key('about-prev-btn'),
            onPressed: _index > 0 ? () => _go(_index - 1) : null,
            tooltip: strings.aboutPrevCard,
            icon: const HueIcon(HueIcons.chevronLeft, decorative: true),
          ),
          Flexible(child: Semantics(liveRegion: true, child: Text('${_index + 1}/${widget.cards.length}'))),
          IconButton(
            key: const Key('about-next-btn'),
            onPressed: _index < widget.cards.length - 1 ? () => _go(_index + 1) : null,
            tooltip: strings.aboutNextCard,
            icon: const HueIcon(HueIcons.chevronRight, decorative: true),
          ),
        ]),
      ),
      Expanded(
          child: PageView.builder(
        key: const Key('about-card-pageview'),
        controller: _pages,
        itemCount: widget.cards.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) => _article(widget.cards[i]),
      )),
    ]);
  }

  Future<void> _openSource(String source) async {
    try {
      if (await launchUrl(Uri.parse(source), mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.strings.aboutSourceError)));
  }

  Widget _article(AboutCardData card) {
    final theme = Theme.of(context);
    final vi = widget.strings.isVi;
    final recordings = widget.recordings
        .where((item) =>
            item.hasYoutube &&
            card.matches(
              title: item.title,
              genre: '${item.type} ${item.genre}',
              instruments: item.instruments,
              credits: '${item.artisans} ${item.performers} ${item.artist}',
            ))
        .take(3)
        .toList();
    return SingleChildScrollView(
      key: PageStorageKey('about-article-${card.id}'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.xxl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GuideArt(card, height: 132, numbered: false),
        const SizedBox(height: AppSpacing.lg),
        if (card.tag(vi).isNotEmpty)
          Text(card.tag(vi).toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.primary)),
        Semantics(header: true, child: Text(card.title(vi), style: theme.textTheme.headlineSmall)),
        const SizedBox(height: AppSpacing.sm),
        Text(card.subtitle(vi), style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        Text(card.summary(vi), style: theme.textTheme.bodyLarge?.copyWith(height: 1.55)),
        for (final line in card.highlights(vi))
          Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ', style: TextStyle(color: theme.colorScheme.primary)),
                  Expanded(child: Text(line))
                ],
              )),
        if (card.source != null) ...[
          const SizedBox(height: AppSpacing.md),
          TextButton.icon(
            onPressed: () => _openSource(card.source!),
            icon: const HueIcon(HueIcons.openInNew, size: 18, decorative: true),
            label: Text(widget.strings.isVi ? card.sourceLabel! : (card.sourceLabelEn ?? card.sourceLabel!)),
          ),
        ],
        if (recordings.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(widget.strings.aboutRecordings, style: theme.textTheme.titleMedium),
          for (final item in recordings)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: YoutubeThumbnail(youtubeId: item.youtubeId),
              title: Text(item.title),
              trailing: const HueIcon(HueIcons.playArrow, decorative: true),
              onTap: () => Navigator.of(context).pop(item),
            ),
        ],
      ]),
    );
  }
}
