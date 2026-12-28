import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/about_api.dart';
import '../../core/constants/app_constants.dart';
import '../../core/localization/about_content.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../models/heritage_item.dart';
import '../../services/about_content_provider.dart';
import '../../services/admin_reauth.dart';
import '../../services/app_lifecycle_service.dart';
import '../../services/auth_service.dart';
import '../../services/connectivity_guard.dart';
import '../../services/locale_provider.dart';
import '../../services/server_config.dart';
import '../../widgets/feature_header.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/youtube_thumbnail.dart';
import 'about_editor_dialog.dart';
import 'guide_art.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key, this.recordings = const [], this.onOpenRecording});

  final List<HeritageItem> recordings;
  final ValueChanged<HeritageItem>? onOpenRecording;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  static const _topicKeys = ['traditions', 'instruments', 'artisans'];
  static const _builtInTopics = [kAboutCards, kAboutInstruments, kAboutArtisans];

  int _topic = 0;
  bool _busy = false;
  late final AppLifecycleHooks _lifecycleHooks = AppLifecycleHooks(onResume: _syncFromServer);

  @override
  void initState() {
    super.initState();
    AppLifecycleService.instance.register(_lifecycleHooks);
    ConnectivityGuard.instance.reconnected.addListener(_syncFromServer);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFromServer());
  }

  @override
  void dispose() {
    AppLifecycleService.instance.unregister(_lifecycleHooks);
    ConnectivityGuard.instance.reconnected.removeListener(_syncFromServer);
    super.dispose();
  }

  AuthService? _maybeAuth(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<AuthService>(context, listen: listen);
    } on ProviderNotFoundException {
      return null;
    }
  }

  ServerConfig? _maybeServer(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<ServerConfig>(context, listen: listen);
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _syncFromServer({bool manual = false, bool force = false}) {
    if (!mounted) return;
    final provider = AboutContentProvider.maybeOf(context, listen: false);
    final server = _maybeServer(context, listen: false);
    if (provider == null || server == null || !server.hasServer) return;
    unawaited(provider.refresh(server.api.dio, serverUrl: server.baseUrl, silent: !manual, force: force));
  }

  void _showSnack(String text) {
    if (!mounted) return;
    if (Scaffold.maybeOf(context) == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<AboutCardData?> _openEditor(AppStrings strings, {AboutCardData? existing}) async {
    final saved = await showAboutEditorDialog(
      context,
      initialTopic: _topicKeys[_topic],
      existing: existing,
    );
    if (!mounted || saved == null) return null;
    final targetIdx = _topicKeys.indexOf(saved.topic);
    if (targetIdx >= 0 && targetIdx != _topic) {
      setState(() => _topic = targetIdx);
    }
    final provider = AboutContentProvider.maybeOf(context, listen: false);
    final pending = provider?.hasPendingSync == true || provider?.syncFailed == true;
    _showSnack(pending ? strings.aboutSavedPendingSync : strings.aboutSavedSynced);
    return saved;
  }

  Future<bool> _confirmAndDelete(AboutCardData card, AppStrings strings) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.aboutDeleteTitle),
        content: Text(strings.aboutDeleteBody(card.title(strings.isVi))),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.adminCancel),
          ),
          FilledButton(
            key: const Key('about-delete-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.aboutDeleteBtn),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    final provider = AboutContentProvider.maybeOf(context, listen: false);
    final server = _maybeServer(context, listen: false);
    if (provider == null || server == null) return false;
    setState(() => _busy = true);
    try {
      await provider.deleteEntry(server.api.dio, serverUrl: server.baseUrl, id: card.id);
      final pending = provider.hasPendingSync || provider.syncFailed;
      _showSnack(pending ? strings.aboutDeletedPendingSync : strings.aboutDeletedDone);
      return true;
    } catch (e) {
      _showSnack(ApiClient.describe(e, languageCode: strings.isVi ? 'vi' : 'en'));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _moveCard(List<AboutCardData> cards, int fromIndex, int toIndex, AppStrings strings) async {
    if (_busy || toIndex < 0 || toIndex >= cards.length || fromIndex == toIndex) return;
    final provider = AboutContentProvider.maybeOf(context, listen: false);
    final server = _maybeServer(context, listen: false);
    if (provider == null || server == null) return;
    final nextIds = cards.map((c) => c.id).toList();
    final moved = nextIds.removeAt(fromIndex);
    nextIds.insert(toIndex, moved);
    setState(() => _busy = true);
    try {
      await provider.reorder(
        server.api.dio,
        serverUrl: server.baseUrl,
        topic: _topicKeys[_topic],
        ids: nextIds,
      );
      _showSnack(strings.aboutReorderedSynced);
    } catch (e) {
      _showSnack(ApiClient.describe(e, languageCode: strings.isVi ? 'vi' : 'en'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showHistory(AppStrings strings) async {
    final server = _maybeServer(context, listen: false);
    if (server == null) return;
    final dio = server.api.dio;
    setState(() => _busy = true);
    try {
      final rows = await runWithAdminReauth(context, AboutApi(dio).history);
      if (!mounted || server.api.dio != dio || !context.read<AuthService>().isAdmin) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(strings.aboutHistory),
          content: rows.isEmpty
              ? Text(strings.aboutHistoryEmpty)
              : SizedBox(
                  width: 480,
                  height: MediaQuery.sizeOf(dialog).height * 0.56,
                  child: ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, index) => const Divider(),
                    itemBuilder: (_, i) {
                      final row = rows[i];
                      final topic = switch (row['topic']) {
                        'artisans' => strings.aboutTopicArtisans,
                        'instruments' => strings.aboutTopicInstruments,
                        'traditions' => strings.aboutTopicTraditions,
                        _ => '',
                      };
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title:
                            Text([strings.aboutHistoryAction(row['action']), if (topic.isNotEmpty) topic].join(' · ')),
                        subtitle: Text([row['title'], row['actor'], row['time']]
                            .whereType<String>()
                            .where((s) => s.isNotEmpty)
                            .join('\n')),
                      );
                    },
                  ),
                ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(strings.aboutClose))],
        ),
      );
    } on AdminReauthCancelled {
      return;
    } catch (e) {
      if (mounted) _showSnack(ApiClient.describe(e, languageCode: strings.isVi ? 'vi' : 'en'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(int index, List<AboutCardData> cards, AppStrings strings) async {
    final initialCardId = (index >= 0 && index < cards.length) ? cards[index].id : '';
    final reader = _GuideReader(
      topicIndex: _topic,
      fallbackCards: cards,
      initialIndex: index,
      initialCardId: initialCardId,
      strings: strings,
      recordings: widget.onOpenRecording == null ? const [] : widget.recordings,
      onEdit: (card) => _openEditor(strings, existing: card),
      onDelete: (card) => _confirmAndDelete(card, strings),
      onRetrySync: () => _syncFromServer(manual: true, force: true),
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
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640, maxHeight: 650), child: reader),
            ),
          );
    if (mounted && item != null && widget.recordings.any((r) => r.id == item.id)) {
      widget.onOpenRecording?.call(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final provider = AboutContentProvider.maybeOf(context);
    final auth = _maybeAuth(context);
    final server = _maybeServer(context);
    final cards = provider != null ? provider.cardsForIndex(_topic) : _builtInTopics[_topic];
    final staff = auth?.isStaff == true && server?.hasServer == true;
    final canEdit = staff && provider?.serverSupported == true && provider?.loadedServer == server?.baseUrl;
    final addLabel = _topic == 1 ? strings.aboutAddInstrument : strings.aboutAddArtisan;
    final isAdmin = (auth?.isAdmin == true) && canEdit;

    final canManage = canEdit && _topic != 0;
    final actions = canEdit
        ? <Widget>[
            IconButton(
              key: const Key('about-refresh-btn'),
              tooltip: strings.aboutRefreshBtn,
              onPressed: _busy ? null : () => _syncFromServer(manual: true),
              icon: const HueIcon(HueIcons.refresh, decorative: true),
            ),
            if (isAdmin)
              IconButton(
                key: const Key('about-history-btn'),
                tooltip: strings.aboutHistory,
                onPressed: _busy ? null : () => _showHistory(strings),
                icon: const HueIcon(HueIcons.history, decorative: true),
              ),
            if (canManage)
              FilledButton.icon(
                key: const Key('about-add-btn'),
                label: Text(addLabel),
                onPressed: _busy ? null : () => _openEditor(strings),
                icon: const HueIcon(HueIcons.addCircle, size: 18, decorative: true),
              ),
          ]
        : null;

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
            FeatureHeader(title: strings.navAbout, icon: HueIcons.menuBook, actions: actions),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, AppSpacing.md, pad, AppSpacing.xxl),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (staff && (provider?.syncFailed == true || provider?.hasPendingSync == true))
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.md,
                      children: [
                        Text(
                          provider?.hasPendingSync == true
                              ? strings.aboutSavedPendingSync
                              : (canEdit ? strings.aboutSyncFail : strings.aboutReadOnly),
                        ),
                        OutlinedButton.icon(
                          key: const Key('about-retry-sync'),
                          onPressed: provider!.isLoading ? null : () => _syncFromServer(manual: true, force: true),
                          icon: const HueIcon(HueIcons.refresh, decorative: true),
                          label: Text(strings.aboutRetrySync),
                        ),
                      ],
                    ),
                  ),
                _GuideTabs(
                  labels: [strings.aboutTraditions, strings.navInstruments, strings.aboutArtisans],
                  compact: scaledWidth < 600,
                  selected: _topic,
                  onChanged: (value) => setState(() => _topic = value),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (cards.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                    child: Column(
                      children: [
                        Text(
                          strings.aboutEmptyTopic,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: AppFontSize.md,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (canManage) ...[
                          const SizedBox(height: AppSpacing.md),
                          FilledButton.icon(
                            onPressed: _busy ? null : () => _openEditor(strings),
                            icon: const HueIcon(HueIcons.addCircle, size: 18, decorative: true),
                            label: Text(strings.aboutAddBtn),
                          ),
                        ],
                      ],
                    ),
                  )
                else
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
                                        index: start + col,
                                        total: cards.length,
                                        compact: columns == 1,
                                        vi: strings.isVi,
                                        strings: strings,
                                        canEdit: canEdit,
                                        busy: _busy,
                                        onTap: () => _open(start + col, cards, strings),
                                        onEdit:
                                            canEdit ? () => _openEditor(strings, existing: cards[start + col]) : null,
                                        onDelete:
                                            canManage ? () => _confirmAndDelete(cards[start + col], strings) : null,
                                        onMoveUp: canManage && start + col > 0
                                            ? () => _moveCard(cards, start + col, start + col - 1, strings)
                                            : null,
                                        onMoveDown: canManage && start + col < cards.length - 1
                                            ? () => _moveCard(cards, start + col, start + col + 1, strings)
                                            : null,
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
  const _GuideTabs({required this.labels, required this.selected, required this.onChanged, required this.compact});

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
                      border: Border(bottom: BorderSide(width: 3, color: active ? colors.primary : Colors.transparent)),
                    ),
              child: Center(
                  widthFactor: 1,
                  child: Text(labels[i],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: AppFontSize.lg,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: active ? (compact ? colors.onPrimary : colors.primary) : colors.onSurfaceVariant,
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
      decoration:
          BoxDecoration(color: colors.surfaceContainerHighest, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        tab(0),
        const SizedBox(height: AppSpacing.xs),
        Row(children: [Expanded(child: tab(1)), const SizedBox(width: AppSpacing.xs), Expanded(child: tab(2))]),
      ]),
    );
  }
}

class _GuideTile extends StatelessWidget {
  const _GuideTile({
    required this.card,
    required this.index,
    required this.total,
    required this.vi,
    required this.strings,
    required this.compact,
    required this.canEdit,
    required this.busy,
    required this.onTap,
    this.onEdit,
    this.onDelete,
    this.onMoveUp,
    this.onMoveDown,
  });

  final AboutCardData card;
  final int index;
  final int total;
  final bool vi;
  final AppStrings strings;
  final bool compact;
  final bool canEdit;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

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
      Text(card.subtitle(vi), style: TextStyle(fontSize: AppFontSize.md, height: 1.5, color: scheme.onSurfaceVariant)),
    ]);
    final body = Semantics(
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
    if (!canEdit) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        body,
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 2,
          children: [
            if (onDelete != null)
              IconButton(
                key: Key('about-up-${card.id}'),
                tooltip: strings.aboutMoveUp,
                visualDensity: VisualDensity.compact,
                onPressed: busy ? null : onMoveUp,
                icon: const HueIcon(HueIcons.arrowUpward, size: 18, decorative: true),
              ),
            if (onDelete != null)
              IconButton(
                key: Key('about-down-${card.id}'),
                tooltip: strings.aboutMoveDown,
                visualDensity: VisualDensity.compact,
                onPressed: busy ? null : onMoveDown,
                icon: const HueIcon(HueIcons.arrowDownward, size: 18, decorative: true),
              ),
            FilledButton.tonalIcon(
              key: Key('about-edit-${card.id}'),
              label: Text(strings.aboutEditBtn),
              onPressed: busy ? null : onEdit,
              icon: const HueIcon(HueIcons.edit, size: 18, decorative: true),
            ),
            if (onDelete != null)
              IconButton(
                key: Key('about-delete-${card.id}'),
                tooltip: strings.aboutDeleteBtn,
                visualDensity: VisualDensity.compact,
                onPressed: busy ? null : onDelete,
                icon: HueIcon(
                  HueIcons.delete,
                  size: 18,
                  color: AppTheme.statusReadable(context, AppStatusKind.danger),
                  decorative: true,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _GuideReader extends StatefulWidget {
  const _GuideReader({
    required this.topicIndex,
    required this.fallbackCards,
    required this.initialIndex,
    required this.initialCardId,
    required this.strings,
    required this.recordings,
    this.onEdit,
    this.onDelete,
    this.onRetrySync,
  });

  final int topicIndex;
  final List<AboutCardData> fallbackCards;
  final int initialIndex;
  final String initialCardId;
  final AppStrings strings;
  final List<HeritageItem> recordings;
  final Future<AboutCardData?> Function(AboutCardData card)? onEdit;
  final Future<bool> Function(AboutCardData card)? onDelete;
  final VoidCallback? onRetrySync;

  @override
  State<_GuideReader> createState() => _GuideReaderState();
}

class _GuideReaderState extends State<_GuideReader> {
  late int _index = widget.initialIndex;
  late String _activeCardId = widget.initialCardId;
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

  AuthService? _maybeAuth(BuildContext context) {
    try {
      return Provider.of<AuthService>(context);
    } on ProviderNotFoundException {
      return null;
    }
  }

  ServerConfig? _maybeServer(BuildContext context) {
    try {
      return Provider.of<ServerConfig>(context);
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Provider.of<LocaleProvider?>(context)?.strings ?? widget.strings;
    final provider = AboutContentProvider.maybeOf(context);
    final auth = _maybeAuth(context);
    final server = _maybeServer(context);
    final staff = auth?.isStaff == true && server?.hasServer == true;
    final supported = provider?.serverSupported == true && provider?.loadedServer == server?.baseUrl;
    final canEdit = staff && supported;
    final canDelete = canEdit && widget.topicIndex != 0;
    final waitingCatalog = staff && !supported && provider?.isLoading == true;
    final failedCatalog = staff && ((provider?.syncFailed == true && !supported) || provider?.hasPendingSync == true);
    final cards = provider != null ? provider.cardsForIndex(widget.topicIndex) : widget.fallbackCards;
    if (cards.isEmpty) {
      return Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          child: Row(children: [
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              tooltip: strings.aboutBack,
              icon: const HueIcon(HueIcons.close, decorative: true),
            ),
          ]),
        ),
        Expanded(child: Center(child: Text(strings.aboutEmptyTopic))),
      ]);
    }
    if (_activeCardId.isNotEmpty) {
      final foundIdx = cards.indexWhere((c) => c.id == _activeCardId);
      if (foundIdx >= 0 && foundIdx != _index) {
        _index = foundIdx;
        if (_pages.hasClients) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _pages.hasClients && _pages.page?.round() != foundIdx) {
              _pages.jumpToPage(foundIdx);
            }
          });
        }
      }
    }
    if (_index >= cards.length) {
      _index = cards.length - 1;
    }
    final activeCard = cards[_index];
    _activeCardId = activeCard.id;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        child: Row(children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            tooltip: strings.aboutBack,
            icon: const HueIcon(HueIcons.close, decorative: true),
          ),
          if (waitingCatalog)
            Flexible(
              child: Padding(
                key: const Key('about-reader-loading'),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(
                        strings.aboutReaderSyncing,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: AppFontSize.xs, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (failedCatalog && widget.onRetrySync != null)
            IconButton(
              key: const Key('about-reader-retry-sync'),
              onPressed: widget.onRetrySync,
              tooltip: strings.aboutRetrySync,
              icon: const HueIcon(HueIcons.refresh, decorative: true),
            ),
          if (canEdit && widget.onEdit != null)
            IconButton(
              key: const Key('about-reader-edit-btn'),
              onPressed: () async {
                final readerProvider = AboutContentProvider.maybeOf(context, listen: false);
                final saved = await widget.onEdit!(activeCard);
                if (!mounted || saved == null) return;
                _activeCardId = saved.id;
                final latest = readerProvider?.cardsForIndex(widget.topicIndex) ?? widget.fallbackCards;
                final nextIdx = latest.indexWhere((c) => c.id == saved.id);
                if (nextIdx >= 0 && nextIdx != _index) {
                  setState(() => _index = nextIdx);
                  if (_pages.hasClients) {
                    _pages.jumpToPage(nextIdx);
                  }
                }
              },
              tooltip: strings.aboutEditBtn,
              icon: const HueIcon(HueIcons.edit, decorative: true),
            ),
          if (canDelete && widget.onDelete != null)
            IconButton(
              key: const Key('about-reader-delete-btn'),
              onPressed: () async {
                final readerProvider = AboutContentProvider.maybeOf(context, listen: false);
                final navigator = Navigator.of(context);
                final deleted = await widget.onDelete!(activeCard);
                if (!mounted || !deleted) return;
                final latest = readerProvider?.cardsForIndex(widget.topicIndex) ?? const [];
                if (latest.isEmpty) {
                  navigator.pop();
                } else {
                  final nextIdx = _index.clamp(0, latest.length - 1);
                  setState(() {
                    _index = nextIdx;
                    _activeCardId = latest[nextIdx].id;
                  });
                  if (_pages.hasClients) {
                    _pages.jumpToPage(nextIdx);
                  }
                }
              },
              tooltip: strings.aboutDeleteBtn,
              icon: HueIcon(
                HueIcons.delete,
                color: AppTheme.statusReadable(context, AppStatusKind.danger),
                decorative: true,
              ),
            ),
          const Spacer(),
          IconButton(
            key: const Key('about-prev-btn'),
            onPressed: _index > 0 ? () => _go(_index - 1) : null,
            tooltip: strings.aboutPrevCard,
            icon: const HueIcon(HueIcons.chevronLeft, decorative: true),
          ),
          Flexible(child: Semantics(liveRegion: true, child: Text('${_index + 1}/${cards.length}'))),
          IconButton(
            key: const Key('about-next-btn'),
            onPressed: _index < cards.length - 1 ? () => _go(_index + 1) : null,
            tooltip: strings.aboutNextCard,
            icon: const HueIcon(HueIcons.chevronRight, decorative: true),
          ),
        ]),
      ),
      Expanded(
          child: PageView.builder(
        key: const Key('about-card-pageview'),
        controller: _pages,
        itemCount: cards.length,
        onPageChanged: (i) => setState(() {
          _index = i;
          if (i >= 0 && i < cards.length) _activeCardId = cards[i].id;
        }),
        itemBuilder: (context, i) => _article(cards[i], strings),
      )),
    ]);
  }

  Future<void> _openSource(String source, AppStrings strings) async {
    try {
      if (await launchUrl(Uri.parse(source), mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.aboutSourceError)));
  }

  Widget _article(AboutCardData card, AppStrings strings) {
    final theme = Theme.of(context);
    final vi = strings.isVi;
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
    final sourceLabel = card.source == null
        ? ''
        : vi
            ? (card.sourceLabel ?? card.source!)
            : (card.sourceLabelEn ?? card.sourceLabel ?? card.source!);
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
            onPressed: () => _openSource(card.source!, strings),
            icon: const HueIcon(HueIcons.openInNew, size: 18, decorative: true),
            label: Text(sourceLabel),
          ),
        ],
        if (card.updatedByUsername.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            strings.aboutUpdatedBy(card.updatedByUsername),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        if (recordings.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(strings.aboutRecordings, style: theme.textTheme.titleMedium),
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
