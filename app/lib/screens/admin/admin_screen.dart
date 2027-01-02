import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart' show DioException;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/admin_endpoints.dart';
import '../../api/endpoints/auth_endpoints.dart';
import '../../api/endpoints/lesson_api.dart';
import '../../core/constants/app_constants.dart';
import '../../core/localization/app_strings.dart';
import '../../core/query_epoch.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/holiday_theme.dart';
import '../../models/lesson.dart';
import '../../services/admin_reauth.dart';
import '../../services/auth_service.dart';
import '../../services/feature_flags_provider.dart';
import '../../services/locale_provider.dart';
import '../../services/server_config.dart';
import '../../widgets/audio_player_bar.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/heritage_youtube_dialog.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/skeleton_loader.dart';
import '../auth/account_manager_section.dart';
import '../auth/invite_manager_section.dart';
import 'security_section.dart';
import '../creation/colab_screen.dart';
import '../../widgets/hue_icons.dart';

bool _isAdminViewer(BuildContext context, {bool listen = true}) {
  try {
    return Provider.of<AuthService>(context, listen: listen).isAdmin;
  } on ProviderNotFoundException {
    return false;
  }
}

String formatBytes(num bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> with TickerProviderStateMixin {
  TabController? _tabController;
  final Set<TabController> _pendingDispose = {};
  List<String> _tabKeys = const [];
  bool? _isWorker;

  List<String> _keysForRole(bool isWorker) => isWorker
      ? ['dashboard', 'users', 'invites', 'storage']
      : ['dashboard', 'users', 'invites', 'storage', 'learning', 'security', 'crash'];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isWorker = context.watch<AuthService>().role == 'worker';
    if (_isWorker == isWorker && _tabController != null) return;
    _isWorker = isWorker;
    final nextKeys = _keysForRole(isWorker);
    final oldCtrl = _tabController;
    final prevIdx = oldCtrl?.index ?? 0;
    _tabKeys = nextKeys;
    _tabController = TabController(
      length: nextKeys.length,
      vsync: this,
      initialIndex: prevIdx.clamp(0, nextKeys.length - 1),
    );
    if (oldCtrl != null) {
      _pendingDispose.add(oldCtrl);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pendingDispose.remove(oldCtrl)) {
          oldCtrl.dispose();
        }
      });
    }
  }

  @override
  void dispose() {
    for (final ctrl in _pendingDispose) {
      ctrl.dispose();
    }
    _pendingDispose.clear();
    _tabController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final labels = {
      'dashboard': strings.adminTabDashboard,
      'users': strings.adminTabUsers,
      'invites': strings.adminTabInvites,
      'storage': strings.adminTabStorage,
      'learning': strings.adminTabLearning,
      'security': strings.adminTabSecurity,
      'crash': strings.adminTabCrash,
    };
    final views = {
      'dashboard': const _DashboardTab(),
      'users': const _UsersTab(),
      'invites': const _InvitesTab(),
      'storage': const _StorageTab(),
      'learning': const LearningSamplesTab(),
      'security': const SecuritySection(),
      'crash': const _CrashTab(),
    };
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text(strings.adminTitle, style: Theme.of(context).textTheme.headlineMedium),
        automaticallyImplyLeading: false,
      ),
      body: Column(
        children: [
          Material(
            color: Colors.transparent,
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [for (final k in _tabKeys) Tab(text: labels[k]!)],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [for (final k in _tabKeys) views[k]!],
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardTab extends StatefulWidget {
  const _DashboardTab();

  @override
  State<_DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<_DashboardTab> with AutomaticKeepAliveClientMixin {
  late Future<AdminStats> _future;
  AdminStats? _last;
  bool _togglingFeature = false;
  VocalPreviewStatus? _vocalStatus;
  bool _vocalBusy = false;
  int _vocalRequest = 0;
  bool _fallbackCreationEnabled = true;
  bool _fallbackTranscriptionEnabled = true;
  bool _fallbackHeritageAudioPublic = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<AdminStats> _load() async {
    final server = context.read<ServerConfig>();
    final dio = server.api.dio;
    final flags = FeatureFlagsProvider.maybeOf(context, listen: false);
    if (flags != null) {
      unawaited(flags.refresh(dio, serverUrl: server.baseUrl));
    }
    if (_isAdminViewer(context, listen: false) && !_vocalBusy) {
      unawaited(_loadVocalStatus());
    }
    return AdminEndpoints(dio).stats();
  }

  Future<void> _loadVocalStatus() async {
    final request = ++_vocalRequest;
    final api = AdminEndpoints(context.read<ServerConfig>().api.dio);
    VocalPreviewStatus? status;
    try {
      status = await api.vocalPreview();
    } catch (_) {
      status = null;
    }
    if (mounted && request == _vocalRequest) setState(() => _vocalStatus = status);
  }

  Future<void> _toggleVocal(bool enabled) async {
    if (_vocalBusy) return;
    final api = AdminEndpoints(context.read<ServerConfig>().api.dio);
    final strings = context.read<LocaleProvider>().strings;
    _vocalRequest++;
    setState(() => _vocalBusy = true);
    try {
      final status = await runWithAdminReauth(context, () => api.vocalPreview(enabled: enabled));
      if (mounted) setState(() => _vocalStatus = status);
    } on AdminReauthCancelled {
      return;
    } catch (e) {
      if (!mounted) return;
      final message = enabled && e is DioException && e.response?.statusCode == 503
          ? strings.vocalPreviewFailed
          : ApiClient.describe(e);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      await _loadVocalStatus();
    } finally {
      if (mounted) setState(() => _vocalBusy = false);
    }
  }

  Future<void> _changeHoliday(HolidayTheme theme) async {
    final flags = context.read<FeatureFlagsProvider>();
    if (_togglingFeature || flags.holidayTheme == theme) return;
    final server = context.read<ServerConfig>();
    final sourceUrl = server.baseUrl;
    final api = AdminEndpoints(server.api.dio);
    setState(() => _togglingFeature = true);
    try {
      await runWithAdminReauth(context, () => api.updateHolidayTheme(theme.value));
      if (!mounted || server.baseUrl != sourceUrl) return;
      flags.applyHoliday(theme);
    } on AdminReauthCancelled {
      return;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
      }
    } finally {
      if (mounted) setState(() => _togglingFeature = false);
    }
  }

  Future<void> _toggleFeature({
    bool? creationEnabled,
    bool? transcriptionEnabled,
    bool? heritageAudioPublic,
  }) async {
    if (_togglingFeature) return;
    final strings = context.read<LocaleProvider>().strings;
    final server = context.read<ServerConfig>();
    final sourceUrl = server.baseUrl;
    final dio = server.api.dio;
    final flags = FeatureFlagsProvider.maybeOf(context, listen: false);
    setState(() => _togglingFeature = true);
    try {
      final updated = await runWithAdminReauth(
        context,
        () => AdminEndpoints(dio).updateFeatures(
          creationEnabled: creationEnabled,
          transcriptionEnabled: transcriptionEnabled,
          heritageAudioPublic: heritageAudioPublic,
        ),
      );
      if (!mounted || server.baseUrl != sourceUrl) return;
      final cVal = updated['creation_enabled'] ?? true;
      final tVal = updated['transcription_enabled'] ?? true;
      final pVal = updated['heritage_audio_public'] ?? false;
      flags?.applyLocal(
        creationEnabled: cVal,
        transcriptionEnabled: tVal,
        heritageAudioPublic: pVal,
      );
      setState(() {
        _fallbackCreationEnabled = cVal;
        _fallbackTranscriptionEnabled = tVal;
        _fallbackHeritageAudioPublic = pVal;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.featureToggleUpdated)),
      );
    } on AdminReauthCancelled {
      return;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ApiClient.describe(e))),
      );
    } finally {
      if (mounted) setState(() => _togglingFeature = false);
    }
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final strings = context.watch<LocaleProvider>().strings;
    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: FutureBuilder<AdminStats>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done && _last == null) {
            return const SkeletonList(itemCount: 5, itemHeight: 84);
          }
          if (snap.hasError || !snap.hasData) {
            if (_last != null) {
              return _buildStats(_last!, strings);
            }
            return ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                const SizedBox(height: 32),
                ErrorPanel(message: strings.adminLoadFail, onRetry: _reload),
              ],
            );
          }
          _last = snap.data!;
          return _buildStats(_last!, strings);
        },
      ),
    );
  }

  Widget _buildStats(AdminStats s, dynamic strings) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        if (s.visits.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(strings.visitTitle, style: Theme.of(context).textTheme.titleMedium)),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
                    onPressed: _reload,
                    icon: const HueIcon(HueIcons.refresh),
                  ),
                ]),
                Row(children: [
                  for (final (label, key) in [
                    (strings.visitToday, 'today'),
                    (strings.visitWeek, 'last_7_days'),
                    (strings.visitTotal, 'total'),
                  ])
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: Theme.of(context).textTheme.labelMedium),
                      FittedBox(fit: BoxFit.scaleDown, child: Text('${s.visits[key] ?? 0}',
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Theme.of(context).colorScheme.primary))),
                    ])),
                ]),
                const SizedBox(height: AppSpacing.sm),
                Text(strings.visitNote, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ),
        if (_isAdminViewer(context)) const ColabEntry(admin: true),
        Card(
          color: (s.engineOnline
                  ? AppTheme.emeraldReadable(context)
                  : AppTheme.statusReadable(context, AppStatusKind.danger))
              .withValues(alpha: 0.12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          child: ListTile(
            leading: HueIcon(
              HueIcons.dns,
              color: s.engineOnline
                  ? AppTheme.emeraldReadable(context)
                  : AppTheme.statusReadable(context, AppStatusKind.danger),
            ),
            title: Text(
              s.engineOnline ? strings.adminEngineOnline : strings.adminEngineOffline,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: s.engineOnline
                    ? AppTheme.emeraldReadable(context)
                    : AppTheme.statusReadable(context, AppStatusKind.danger),
              ),
            ),
            subtitle: s.engineOnline ? null : Text(strings.adminEngineOfflineHint),
          ),
        ),
        const SizedBox(height: 12),
        if (_isAdminViewer(context)) ...[
          if (FeatureFlagsProvider.maybeOf(context) case final flags?) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(strings.holidayTitle, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(spacing: AppSpacing.sm, children: [
                    for (final theme in HolidayTheme.values)
                      ChoiceChip(
                        label: Text(switch (theme) {
                          HolidayTheme.standard => strings.holidayDefault,
                          HolidayTheme.newYear => strings.holidayNewYear,
                          HolidayTheme.lunarNewYear => strings.holidayLunar,
                        }),
                        selected: flags.holidayTheme == theme,
                        onSelected: _togglingFeature || !flags.isLoaded ? null : (_) => _changeHoliday(theme),
                      ),
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          _buildFeatureMaintenanceCard(context, strings),
          const SizedBox(height: 12),
        ],
        GridView.count(
          crossAxisCount: MediaQuery.of(context).size.width >= AppBreakpoints.medium ? 4 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: MediaQuery.of(context).size.width >= AppBreakpoints.medium ? 2.4 : 2.0,
          children: [
            _StatCard(
              icon: HueIcons.peopleAlt,
              label: strings.adminStatUsers,
              value: '${s.usersTotal}',
              sub: '${strings.adminStatActive}: ${s.usersActive}',
            ),
            _StatCard(
              icon: HueIcons.engineering,
              label: strings.adminStatWorkers,
              value: '${s.workersActive}',
              sub: '${strings.adminStatWorkerCap}: 5',
            ),
            _StatCard(
              icon: HueIcons.confirmationNumber,
              label: strings.adminStatInvites,
              value: '${s.invitesTotal}',
              sub: '${strings.adminStatUnused}: ${s.invitesUnused}',
            ),
            _StatCard(
              icon: HueIcons.libraryMusic,
              label: strings.adminStatItems,
              value: '${s.itemsTotal}',
              sub: formatBytes(s.itemsBytes),
            ),
            _StatCard(
              icon: HueIcons.graphicEq,
              label: strings.adminStatDerived,
              value: '${s.derivedFiles}',
              sub: formatBytes(s.derivedBytes),
            ),
            _StatCard(
              icon: HueIcons.autoAwesome,
              label: strings.adminStatGenerated,
              value: formatBytes(s.generatedBytes),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _TaskGroupCard(title: strings.adminStatTasks, counts: s.tasksByStatus),
        const SizedBox(height: 10),
        _TaskGroupCard(title: strings.adminStatTasksKind, counts: s.tasksByKind),
      ],
    );
  }

  Widget _buildFeatureMaintenanceCard(BuildContext context, dynamic strings) {
    final flags = FeatureFlagsProvider.maybeOf(context);
    final vocal = _vocalStatus;
    final vocalLabel = switch (vocal) {
      null => strings.practiceAiUnavailable,
      (enabled: false, ready: _) => strings.vocalPreviewOff,
      (enabled: true, ready: true) => strings.vocalPreviewOn,
      _ => strings.practiceAiUnavailable,
    };
    final creationOn = flags?.creationEnabled ?? _fallbackCreationEnabled;
    final transcriptionOn = flags?.transcriptionEnabled ?? _fallbackTranscriptionEnabled;
    final publicAudioOn = flags?.heritageAudioPublic ?? _fallbackHeritageAudioPublic;
    final scheme = Theme.of(context).colorScheme;
    final okColor = AppTheme.emeraldReadable(context);
    final warnColor = AppTheme.statusReadable(context, AppStatusKind.warning);

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                HueIcon(HueIcons.build, size: 18, color: scheme.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    strings.featureToggleTitle,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.md),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              strings.featureToggleSubtitle,
              style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: AppSpacing.sm),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: HueIcon(
                HueIcons.autoAwesome,
                size: 20,
                color: creationOn ? okColor : warnColor,
              ),
              title: Text(
                strings.featureToggleCreationLabel,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: AppFontSize.md),
              ),
              subtitle: Text(
                creationOn ? strings.featureStatusActive : strings.featureStatusMaintenance,
                style: TextStyle(
                  fontSize: AppFontSize.xs,
                  fontWeight: FontWeight.w600,
                  color: creationOn ? okColor : warnColor,
                ),
              ),
              value: creationOn,
              onChanged: _togglingFeature ? null : (v) => _toggleFeature(creationEnabled: v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: HueIcon(
                HueIcons.musicNote,
                size: 20,
                color: transcriptionOn ? okColor : warnColor,
              ),
              title: Text(
                strings.featureToggleTranscriptionLabel,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: AppFontSize.md),
              ),
              subtitle: Text(
                transcriptionOn ? strings.featureStatusActive : strings.featureStatusMaintenance,
                style: TextStyle(
                  fontSize: AppFontSize.xs,
                  fontWeight: FontWeight.w600,
                  color: transcriptionOn ? okColor : warnColor,
                ),
              ),
              value: transcriptionOn,
              onChanged: _togglingFeature ? null : (v) => _toggleFeature(transcriptionEnabled: v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: _vocalBusy
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : vocal == null
                      ? IconButton(
                          tooltip: strings.practiceCheckEngine,
                          icon: const HueIcon(HueIcons.refresh, size: 20),
                          onPressed: _loadVocalStatus,
                        )
                      : HueIcon(HueIcons.autoAwesome, size: 20, color: vocal.ready ? okColor : scheme.onSurfaceVariant),
              title: Text(strings.vocalPreviewAdminTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: AppFontSize.md)),
              subtitle: Text(vocalLabel, style: TextStyle(
                fontSize: AppFontSize.xs,
                color: vocal?.ready == true ? okColor : scheme.onSurfaceVariant,
              )),
              value: vocal?.enabled ?? false,
              onChanged: _vocalBusy || vocal == null ? null : _toggleVocal,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: HueIcon(
                publicAudioOn ? HueIcons.audioFile : HueIcons.musicOff,
                size: 20,
                color: publicAudioOn ? warnColor : okColor,
              ),
              title: Text(
                strings.featureTogglePublicAudioLabel,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: AppFontSize.md),
              ),
              subtitle: Text(
                publicAudioOn ? strings.featureStatusPublic : strings.featureStatusHiddenCopyright,
                style: TextStyle(
                  fontSize: AppFontSize.xs,
                  fontWeight: FontWeight.w600,
                  color: publicAudioOn ? warnColor : okColor,
                ),
              ),
              value: publicAudioOn,
              onChanged: _togglingFeature ? null : (v) => _toggleFeature(heritageAudioPublic: v),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String? sub;

  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    this.sub,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  HueIcon(icon, size: 18, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: const TextStyle(fontSize: AppFontSize.title, fontWeight: FontWeight.w700),
              ),
              if (sub != null)
                Text(
                  sub!,
                  maxLines: 1,
                  style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskGroupCard extends StatelessWidget {
  final String title;
  final Map<String, int> counts;

  const _TaskGroupCard({required this.title, required this.counts});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.md)),
            const SizedBox(height: 8),
            if (entries.isEmpty)
              Text('—', style: TextStyle(color: scheme.onSurfaceVariant))
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in entries)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                      child: Text(
                        '${e.key}: ${e.value}',
                        style: const TextStyle(fontSize: AppFontSize.sm, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _UsersTab extends StatelessWidget {
  const _UsersTab();

  @override
  Widget build(BuildContext context) {
    final viewerWorker = context.watch<AuthService>().role == 'worker';
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        if (!viewerWorker) ...[
          const _CreateUserCard(),
          const SizedBox(height: 12),
        ],
        const AccountManagerSection(),
      ],
    );
  }
}

class _CreateUserCard extends StatefulWidget {
  const _CreateUserCard();

  @override
  State<_CreateUserCard> createState() => _CreateUserCardState();
}

class _CreateUserCardState extends State<_CreateUserCard> {
  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _busy = false;
  String? _message;
  String _role = 'user';

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  bool _validEmail(String email) {
    if (email.contains('..') || email.contains('.@') || email.contains('@.')) return false;
    return RegExp(r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$').hasMatch(email);
  }

  Future<void> _submit() async {
    if (_busy) return;
    final strings = context.read<LocaleProvider>().strings;
    final username = _usernameCtrl.text.trim();
    final email = _emailCtrl.text.trim().toLowerCase();
    if (username.length < 3) {
      setState(() => _message = strings.authErrUsernameShort);
      return;
    }
    if (_emailCtrl.text.trim().isNotEmpty && !_validEmail(email)) {
      setState(() => _message = strings.authErrEmail);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final api = AuthEndpoints(dio);
      final created = await runWithAdminReauth(
        context,
        () => api.createUser(
          username: username,
          email: email,
          password: _passwordCtrl.text,
          role: _role,
        ),
      );
      if (!mounted) return;
      setState(() {
        _message = strings.adminCreateUserDone(created.username, created.tempPassword);
        _usernameCtrl.clear();
        _emailCtrl.clear();
        _passwordCtrl.clear();
      });
    } on AdminReauthCancelled {
      if (!mounted) return;
      setState(() => _message = strings.adminReauthCancelled);
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = '${strings.adminCreateUserFail}: ${ApiClient.describe(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.adminCreateUserTitle,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.lg),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _usernameCtrl,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: strings.adminCreateUserUsername,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _emailCtrl,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: strings.adminCreateUserEmail,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _passwordCtrl,
              enabled: !_busy,
              obscureText: true,
              decoration: InputDecoration(
                labelText: strings.adminCreateUserPassword,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _role,
              isExpanded: true,
              isDense: true,
              decoration: InputDecoration(
                labelText: strings.adminCreateUserRole,
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(value: 'user', child: Text(strings.adminRoleUser, style: const TextStyle(fontSize: AppFontSize.md))),
                DropdownMenuItem(value: 'worker', child: Text(strings.adminRoleWorker, style: const TextStyle(fontSize: AppFontSize.md))),
              ],
              onChanged: _busy ? null : (v) => setState(() => _role = v ?? 'user'),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 12),
                  ),
                  onPressed: _busy ? null : _submit,
                  icon: _busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const HueIcon(HueIcons.personAdd, size: 18),
                  label: Text(strings.adminCreateUserButton),
                ),
                if (_message != null)
                  Text(
                    _message!,
                    style: const TextStyle(fontSize: AppFontSize.sm, fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InvitesTab extends StatelessWidget {
  const _InvitesTab();

  @override
  Widget build(BuildContext context) {
    final viewerWorker = context.watch<AuthService>().role == 'worker';
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        InviteManagerSection(workerMode: viewerWorker),
      ],
    );
  }
}

class _StorageTab extends StatefulWidget {
  const _StorageTab();

  @override
  State<_StorageTab> createState() => _StorageTabState();
}

class _StorageTabState extends State<_StorageTab> with AutomaticKeepAliveClientMixin {
  final QueryEpoch _queryEpoch = QueryEpoch();
  final _searchCtrl = TextEditingController();
  final List<StorageEntry> _items = [];
  final Set<String> _busyIds = {};
  int _total = 0;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasError = false;
  bool _cleaning = false;
  String _query = '';
  String _filter = 'all';

  List<StorageEntry> get _filteredItems {
    switch (_filter) {
      case 'missing_yt':
        return _items.where((e) => !e.hasYoutube).toList();
      case 'has_yt':
        return _items.where((e) => e.hasYoutube).toList();
      case 'has_audio':
        return _items.where((e) => e.hasAudio).toList();
      default:
        return _items;
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final epoch = _queryEpoch.next();
    setState(() {
      _loading = true;
      _hasError = false;
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final page = await AdminEndpoints(dio).storage(q: _query, limit: 200);
      if (!mounted || !_queryEpoch.isCurrent(epoch)) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _total = page.total;
      });
    } catch (_) {
      if (mounted && _queryEpoch.isCurrent(epoch)) setState(() => _hasError = true);
    } finally {
      if (mounted && _queryEpoch.isCurrent(epoch)) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _items.length >= _total) return;
    final epoch = _queryEpoch.value;
    setState(() => _loadingMore = true);
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final page = await AdminEndpoints(dio).storage(q: _query, limit: 50, offset: _items.length);
      if (!mounted || !_queryEpoch.isCurrent(epoch)) return;
      final known = _items.map((e) => e.id).toSet();
      setState(() {
        for (final entry in page.items) {
          if (!known.contains(entry.id)) _items.add(entry);
        }
        _total = page.total;
      });
    } catch (e) {
      if (mounted && _queryEpoch.isCurrent(epoch)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ApiClient.describe(e))),
        );
      }
    } finally {
      if (mounted && _queryEpoch.isCurrent(epoch)) setState(() => _loadingMore = false);
    }
  }

  Future<void> _confirmDelete(StorageEntry entry) async {
    if (_busyIds.contains(entry.id)) return;
    setState(() => _busyIds.add(entry.id));
    final strings = context.read<LocaleProvider>().strings;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(entry.title),
          content: Text(strings.adminStorageDeleteConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(strings.adminCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(strings.adminDelete),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      final dio = context.read<ServerConfig>().api.dio;
      await runWithAdminReauth(context, () => AdminEndpoints(dio).deleteStorageItem(entry.id));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.adminStorageDeleted)));
      setState(() {
        _items.removeWhere((e) => e.id == entry.id);
        _total = _total > 0 ? _total - 1 : 0;
      });
    } on AdminReauthCancelled {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.adminReauthCancelled)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
        _reload();
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(entry.id));
    }
  }

  Future<void> _toggleVisibility(StorageEntry entry, bool adminOnly) async {
    if (_busyIds.contains(entry.id)) return;
    final strings = context.read<LocaleProvider>().strings;
    final newVisibility = adminOnly ? 'admin_only' : 'public';
    final idx = _items.indexWhere((e) => e.id == entry.id);
    setState(() {
      _busyIds.add(entry.id);
      if (idx >= 0) {
        _items[idx] = entry.copyWith(visibility: newVisibility);
      }
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      await runWithAdminReauth(context, () => AdminEndpoints(dio).setVisibility(entry.id, newVisibility));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            adminOnly ? strings.adminVisibilityNowAdminOnly : strings.adminVisibilityNowPublic,
          ),
        ),
      );
    } on AdminReauthCancelled {
      if (!mounted) return;
      final curIdx = _items.indexWhere((e) => e.id == entry.id);
      if (curIdx >= 0) {
        setState(() => _items[curIdx] = entry);
      }
    } catch (e) {
      if (!mounted) return;
      final curIdx = _items.indexWhere((e) => e.id == entry.id);
      if (curIdx >= 0) {
        setState(() => _items[curIdx] = entry);
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
    } finally {
      if (mounted) setState(() => _busyIds.remove(entry.id));
    }
  }

  Future<void> _confirmCleanup() async {
    final strings = context.read<LocaleProvider>().strings;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.adminCleanupTitle),
        content: Text(strings.adminCleanupConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.adminCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings.adminCleanupRun),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _cleaning = true);
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final result = await runWithAdminReauth(context, () => AdminEndpoints(dio).cleanup());
      if (!mounted) return;
      final groupLabels = <String, String>{
        'generated': strings.adminCleanupGroupGenerated,
        'practice_midi': strings.adminCleanupGroupPracticeMidi,
        'lesson_cache': strings.adminCleanupGroupLessonCache,
        'analysis': strings.adminCleanupGroupAnalysis,
      };
      final breakdown = result.groupBytes.entries
          .map((e) => '${groupLabels[e.key] ?? e.key}: ${formatBytes(e.value)}')
          .join(' · ');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${strings.adminCleanupDonePrefix} ${formatBytes(result.freedBytes)}'
                ' · ${strings.adminCleanupTasksDeleted(result.tasksDeleted)}',
              ),
              if (breakdown.isNotEmpty)
                Text(breakdown, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      );
      _reload();
    } on AdminReauthCancelled {
      return;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.adminCleanupFail)));
      }
    } finally {
      if (mounted) setState(() => _cleaning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final strings = context.watch<LocaleProvider>().strings;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xs),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onSubmitted: (v) {
                    _query = v.trim();
                    _reload();
                  },
                  decoration: InputDecoration(
                    hintText: strings.adminSearchHint,
                    isDense: true,
                    prefixIcon: const HueIcon(HueIcons.search, size: 20),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              IconButton(
                tooltip: strings.adminRefresh,
                onPressed: _loading ? null : _reload,
                icon: const HueIcon(HueIcons.refresh),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xs),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in <(String, String)>[
                    ('all', strings.libraryFilterAll),
                    ('missing_yt', strings.libraryFilterMissingYoutube),
                    ('has_yt', strings.libraryFilterHasYoutube),
                    ('has_audio', strings.libraryFilterHasAudio),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.sm),
                      child: ChoiceChip(
                        label: Text(entry.$2),
                        selected: _filter == entry.$1,
                        onSelected: (_) => setState(() => _filter = entry.$1),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _buildList(strings),
        ),
      ],
    );
  }

  Widget _buildList(dynamic strings) {
    if (_loading && _items.isEmpty) {
      return const SkeletonList(itemCount: 6, itemHeight: 72);
    }
    if (_hasError && _items.isEmpty) {
      return Center(child: ErrorPanel(message: strings.adminLoadFail, onRetry: _loading ? null : _reload));
    }
    final isAdmin = _isAdminViewer(context);
    if (_items.isEmpty) {
      return Center(
        child: EmptyState(
          icon: HueIcons.libraryMusic,
          title: strings.adminStorageEmpty,
          ctaLabel: isAdmin ? strings.youtubeAddTitle : null,
          onCta: isAdmin ? () => _showYoutubeDialog() : null,
        ),
      );
    }
    final visible = _filteredItems;
    final hasMore = _items.length < _total && _filter == 'all';
    final list = ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: visible.length + 1 + (hasMore ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildAddYoutubeCard(strings),
              const SizedBox(height: AppSpacing.sm),
              _buildCleanupCard(strings),
            ],
          );
        }
        final rowIndex = index - 1;
        if (rowIndex < visible.length) {
          return _buildStorageRow(visible[rowIndex], strings);
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Center(
            child: _loadingMore
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  )
                : OutlinedButton.icon(
                    onPressed: _loadMore,
                    icon: const HueIcon(HueIcons.expandMore, size: 16),
                    label: Text('${strings.adminLoadMore} ($_total)'),
                  ),
          ),
        );
      },
    );
    if (_hasError) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
            child: ErrorPanel(message: strings.adminLoadFail, onRetry: _loading ? null : _reload),
          ),
          Expanded(child: list),
        ],
      );
    }
    return list;
  }

  Widget _buildAddYoutubeCard(dynamic strings) {
    final scheme = Theme.of(context).colorScheme;
    final isAdmin = _isAdminViewer(context);
    final withYt = _items.where((e) => e.hasYoutube).length;
    final missingYt = _items.length - withYt;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.primaryContainer.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                HueIcon(HueIcons.libraryMusic, color: scheme.primary, size: 20),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    strings.libraryStatsSummary(_items.length, withYt, missingYt),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.md),
                  ),
                ),
              ],
            ),
            if (isAdmin) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () => _showYoutubeDialog(),
                    icon: const HueIcon(HueIcons.addCircle, size: 18, decorative: true),
                    label: Text(strings.youtubeAddTitle),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showYoutubeDialog({StorageEntry? existing}) async {
    final strings = context.read<LocaleProvider>().strings;
    final saved = await showHeritageYoutubeEditDialog(
      context,
      id: existing?.id,
      initialTitle: existing?.title ?? '',
      initialYoutubeUrl: existing?.youtubeUrl ?? '',
      initialType: existing?.type ?? '',
      initialLyrics: existing?.lyrics ?? '',
      initialLyricsWithOrnaments: existing?.lyricsWithOrnaments ?? '',
    );
    if (saved != null && mounted) {
      await _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.librarySavedNotice)),
        );
      }
    }
  }

  Widget _buildCleanupCard(dynamic strings) {
    return Card(
      margin: EdgeInsets.zero,
      color: AppTheme.amberGold.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      child: ListTile(
        leading: HueIcon(HueIcons.cleaningServices, color: AppTheme.goldReadable(context)),
        title: Text(
          strings.adminCleanupTitle,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.md),
        ),
        subtitle: Text(
          strings.adminCleanupHint,
          style: const TextStyle(fontSize: AppFontSize.sm),
        ),
        trailing: FilledButton.tonal(
          onPressed: _cleaning ? null : _confirmCleanup,
          child: _cleaning
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(strings.adminCleanupRun),
        ),
      ),
    );
  }

  Widget _buildStorageRow(StorageEntry entry, dynamic strings) {
    final scheme = Theme.of(context).colorScheme;
    final adminOnly = entry.adminOnly;
    final rowBusy = _busyIds.contains(entry.id);
    final isAdmin = _isAdminViewer(context);
    final subtitleText = entry.filename.isNotEmpty
        ? '${entry.filename} · ${formatBytes(entry.size)}'
            '${entry.derivedBytes > 0 ? ' + ${formatBytes(entry.derivedBytes)}' : ''}'
        : [
            if (entry.type.isNotEmpty) entry.type else strings.adminDefaultModelLabel,
            entry.hasYoutube ? entry.youtubeUrl : strings.youtubeWaitingBadge,
          ].join(' · ');

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.md),
                      ),
                      Text(
                        subtitleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: AppFontSize.sm),
                      ),
                    ],
                  ),
                ),
                if (entry.hasYoutube)
                  Tooltip(
                    message: entry.youtubeUrl,
                    child: HueIcon(HueIcons.smartDisplay, color: AppTheme.goldReadable(context), size: 20),
                  )
                else if (!entry.originalExists)
                  Tooltip(
                    message: strings.youtubeWaitingBadge,
                    child: HueIcon(HueIcons.link, color: scheme.onSurfaceVariant, size: 20),
                  ),
                if (isAdmin)
                  IconButton(
                    tooltip: strings.youtubeEditTitle,
                    icon: HueIcon(HueIcons.edit, size: 20, color: scheme.primary),
                    onPressed: rowBusy ? null : () => _showYoutubeDialog(existing: entry),
                  ),
                IconButton(
                  tooltip: strings.adminDelete,
                  icon: HueIcon(HueIcons.delete, color: AppTheme.statusReadable(context, AppStatusKind.danger)),
                  onPressed: rowBusy ? null : () => _confirmDelete(entry),
                ),
              ],
            ),
            if (isAdmin || entry.hasAudio) ...[
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (entry.hasAudio)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HueIcon(HueIcons.audioFile, size: 14, color: scheme.onSurfaceVariant, decorative: true),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          strings.libraryHasAudioChip,
                          style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  if (isAdmin)
                    FilledButton.tonalIcon(
                      onPressed: rowBusy ? null : () => _showYoutubeDialog(existing: entry),
                      icon: HueIcon(
                        entry.hasYoutube ? HueIcons.edit : HueIcons.smartDisplay,
                        size: 16,
                        decorative: true,
                      ),
                      label: Text(entry.hasYoutube ? strings.libraryEditYoutubeBtn : strings.libraryAttachYoutubeBtn),
                    ),
                ],
              ),
            ],
            Row(
              children: [
                HueIcon(
                  adminOnly ? HueIcons.lock : HueIcons.language,
                  size: 15,
                  color: adminOnly ? AppTheme.goldReadable(context) : AppTheme.emeraldReadable(context),
                ),
                const SizedBox(width: 6),
                Text(
                  adminOnly ? strings.adminVisibilityAdminOnly : strings.adminVisibilityPublic,
                  style: TextStyle(
                    fontSize: AppFontSize.sm,
                    fontWeight: FontWeight.w700,
                    color: adminOnly ? AppTheme.goldReadable(context) : AppTheme.emeraldReadable(context),
                  ),
                ),
                if (entry.ownerUsername.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    entry.ownerUsername,
                    style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
                  ),
                ],
                const Spacer(),
                Tooltip(
                  message: strings.adminVisibilityToggleHint,
                  child: Switch(
                    value: adminOnly,
                    onChanged: rowBusy ? null : (v) => _toggleVisibility(entry, v),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class LearningSamplesTab extends StatefulWidget {
  const LearningSamplesTab({super.key});

  @override
  State<LearningSamplesTab> createState() => _LearningSamplesTabState();
}

class _LearningSamplesTabState extends State<LearningSamplesTab> with AutomaticKeepAliveClientMixin {
  final QueryEpoch _queryEpoch = QueryEpoch();
  List<Lesson> _lessons = [];
  Lesson? _selected;
  LessonDetail? _detail;
  bool _loading = false;
  bool _rebuilding = false;
  int _busySection = -2;
  int _sampleRev = 0;
  int _previewEpoch = 0;
  int? _previewSection;
  int? _loadingPreviewSection;
  Uint8List? _previewBytes;
  String? _error;
  LearningStats? _stats;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final epoch = _queryEpoch.next();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final lessons = await LessonApi(dio).list();
      LearningStats? stats;
      try {
        stats = await AdminEndpoints(dio).learningStats();
      } catch (_) {}
      if (!mounted || !_queryEpoch.isCurrent(epoch)) return;
      final prevId = _selected?.id;
      final still = prevId != null ? lessons.where((l) => l.id == prevId).firstOrNull : null;
      setState(() {
        _lessons = lessons;
        _stats = stats;
        if (prevId != null && still == null) {
          _selected = null;
          _detail = null;
        }
      });
      if (still != null) {
        await _openLesson(still);
        return;
      }
      if (mounted && _queryEpoch.isCurrent(epoch)) setState(() => _loading = false);
    } catch (e) {
      if (mounted && _queryEpoch.isCurrent(epoch)) {
        setState(() {
          _error = ApiClient.describe(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _openLesson(Lesson lesson) async {
    final epoch = _queryEpoch.next();
    _previewEpoch++;
    setState(() {
      _loading = true;
      _error = null;
      _selected = lesson;
      _detail = null;
      _previewSection = null;
      _previewBytes = null;
      _loadingPreviewSection = null;
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final detail = await LessonApi(dio).detail(lesson.id);
      if (!mounted || !_queryEpoch.isCurrent(epoch)) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (e) {
      if (mounted && _queryEpoch.isCurrent(epoch)) {
        setState(() {
          _error = ApiClient.describe(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _uploadSample(int section) async {
    final lesson = _selected;
    if (lesson == null || _busySection >= 0) return;
    final strings = context.read<LocaleProvider>().strings;
    setState(() => _busySection = section);
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: strings.adminLearningPickWav,
        type: FileType.custom,
        allowedExtensions: ['wav'],
        withData: kIsWeb,
      );
      if (picked == null || picked.files.isEmpty) {
        if (mounted) setState(() => _busySection = -2);
        return;
      }
      final file = picked.files.first;
      final bytes = file.bytes;
      if (bytes == null && file.path == null) {
        if (mounted) setState(() => _busySection = -2);
        return;
      }
      final data = bytes ?? await File(file.path!).readAsBytes();
      if (!mounted) return;
      final dio = context.read<ServerConfig>().api.dio;
      final api = LessonApi(dio);
      final detail = await runWithAdminReauth(
        context,
        () => api.uploadSample(lesson.id, section, data, file.name),
      );
      if (!mounted) return;
      if (_selected?.id != lesson.id) {
        setState(() => _busySection = -2);
        return;
      }
      setState(() {
        _detail = detail;
        _busySection = -2;
        _sampleRev++;
        if (_previewSection == section) {
          _previewSection = null;
          _previewBytes = null;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${strings.adminLearningUploaded} ${section + 1}')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busySection = -2);
      if (e is AdminReauthCancelled) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ApiClient.describe(e))),
      );
    }
  }

  Future<void> _deleteSample(int section) async {
    final lesson = _selected;
    if (lesson == null || _busySection >= 0) return;
    final strings = context.read<LocaleProvider>().strings;
    setState(() => _busySection = section);
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final api = LessonApi(dio);
      final detail = await runWithAdminReauth(
        context,
        () => api.deleteSample(lesson.id, section),
      );
      if (!mounted) return;
      if (_selected?.id != lesson.id) {
        setState(() => _busySection = -2);
        return;
      }
      setState(() {
        _detail = detail;
        _busySection = -2;
        _sampleRev++;
        if (_previewSection == section) {
          _previewSection = null;
          _previewBytes = null;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${strings.adminLearningDeleted} ${section + 1}')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busySection = -2);
      if (e is AdminReauthCancelled) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ApiClient.describe(e))),
      );
    }
  }

  Future<void> _rebuildLesson() async {
    final lesson = _selected;
    if (lesson == null || _rebuilding || _busySection >= 0) return;
    final strings = context.read<LocaleProvider>().strings;
    setState(() => _rebuilding = true);
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final detail = await runWithAdminReauth(
        context,
        () => LessonApi(dio).rebuildLesson(lesson.id),
      );
      if (!mounted || _selected?.id != lesson.id) return;
      setState(() {
        _detail = detail;
        _previewEpoch++;
        _previewSection = null;
        _previewBytes = null;
        _loadingPreviewSection = null;
        _sampleRev++;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.adminLearningRebuildDone)),
      );
    } catch (e) {
      if (!mounted || e is AdminReauthCancelled) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ApiClient.describe(e))),
      );
    } finally {
      if (mounted) setState(() => _rebuilding = false);
    }
  }

  Future<void> _togglePreviewSection(LessonSection section) async {
    final lesson = _selected;
    if (lesson == null) return;
    final pEpoch = ++_previewEpoch;
    if (_previewSection == section.index) {
      setState(() {
        _previewSection = null;
        _previewBytes = null;
        _loadingPreviewSection = null;
      });
      return;
    }
    setState(() {
      _loadingPreviewSection = section.index;
      _previewSection = null;
      _previewBytes = null;
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final bytes = await LessonApi(dio).fetchAdminSectionAudio(lesson.id, section.index);
      if (!mounted || _selected?.id != lesson.id || pEpoch != _previewEpoch) return;
      setState(() {
        _previewSection = section.index;
        _previewBytes = bytes;
      });
    } catch (e) {
      if (!mounted || pEpoch != _previewEpoch) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ApiClient.describe(e))),
      );
    } finally {
      if (mounted && pEpoch == _previewEpoch) setState(() => _loadingPreviewSection = null);
    }
  }

  Future<void> _saveSectionsList(List<Map<String, dynamic>> payload) async {
    final lesson = _selected;
    if (lesson == null || _rebuilding || _busySection >= 0) return;
    final strings = context.read<LocaleProvider>().strings;
    setState(() => _rebuilding = true);
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final detail = await runWithAdminReauth(
        context,
        () => LessonApi(dio).updateSections(lesson.id, payload),
      );
      if (!mounted || _selected?.id != lesson.id) return;
      setState(() {
        _detail = detail;
        _previewEpoch++;
        _previewSection = null;
        _previewBytes = null;
        _loadingPreviewSection = null;
        _sampleRev++;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.adminLearningSectionsSaved)),
      );
    } catch (e) {
      if (!mounted || e is AdminReauthCancelled) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ApiClient.describe(e))),
      );
    } finally {
      if (mounted) setState(() => _rebuilding = false);
    }
  }

  Future<void> _openEditSectionDialog({LessonSection? existing}) async {
    final detail = _detail;
    if (detail == null) return;
    final strings = context.read<LocaleProvider>().strings;
    final lastEnd = detail.sections.isNotEmpty ? detail.sections.last.end : 0.0;
    final maxDur = detail.audioDuration > 0 ? detail.audioDuration : lastEnd + 30.0;
    final double initStart;
    final double initEnd;
    if (existing != null) {
      initStart = existing.start;
      initEnd = existing.end;
    } else if (lastEnd >= maxDur - 0.5) {
      initStart = (maxDur - 5.0).clamp(0.0, maxDur);
      initEnd = maxDur;
    } else {
      initStart = lastEnd;
      initEnd = (initStart + 10.0).clamp(initStart + 0.5, maxDur);
    }

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _SectionEditDialog(
        title: existing != null
            ? strings.adminLearningEditSectionTitle(existing.index + 1)
            : strings.adminLearningAddSection,
        initStart: initStart,
        initEnd: initEnd,
        initLyrics: existing?.lyrics ?? '',
        maxDur: maxDur,
        canDelete: existing != null && detail.sections.length > 1,
        strings: strings,
      ),
    );

    if (!mounted || result == null || _selected?.id != detail.id) return;
    final action = result['action'];
    if (action == 'delete' && existing != null) {
      final list = [
        for (final sec in detail.sections)
          if (sec.index != existing.index)
            {'start': sec.start, 'end': sec.end, 'lyrics': sec.lyrics},
      ];
      await _saveSectionsList(list);
      return;
    }
    if (action == 'save') {
      final startVal = result['start'] as double?;
      final endVal = result['end'] as double?;
      final lyricsVal = (result['lyrics'] as String?) ?? '';
      if (startVal == null ||
          endVal == null ||
          startVal < 0 ||
          endVal - startVal < 0.5 ||
          endVal > maxDur + 0.05) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.adminLearningInvalidBounds)),
        );
        return;
      }
      final list = <Map<String, dynamic>>[];
      for (final sec in detail.sections) {
        if (existing != null && sec.index == existing.index) {
          list.add({'start': startVal, 'end': endVal, 'lyrics': lyricsVal});
        } else {
          list.add({'start': sec.start, 'end': sec.end, 'lyrics': sec.lyrics});
        }
      }
      if (existing == null) {
        list.add({'start': startVal, 'end': endVal, 'lyrics': lyricsVal});
      }
      await _saveSectionsList(list);
    }
  }

  String _alignmentModeLabel(LessonDetail detail, AppStrings strings) {
    if (detail.manualAligned || detail.alignmentMode == 'manual') {
      return strings.adminLearningModeManual;
    }
    if (detail.alignmentMode == 'demucs') {
      return strings.adminLearningModeDemucs;
    }
    return strings.adminLearningModeDsp;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final strings = context.watch<LocaleProvider>().strings;
    final scheme = Theme.of(context).colorScheme;
    if (_loading && _lessons.isEmpty) {
      return const SkeletonList(itemCount: 6, itemHeight: 88);
    }
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Text(strings.adminLearningHint, style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant)),
        if (_stats != null) ...[
          const SizedBox(height: 8),
          Text(
            strings.adminLearningStatLine(_stats!.totalSessions, _stats!.activeUsers, _stats!.sessionsLast7d),
            style: TextStyle(fontSize: AppFontSize.sm, color: AppTheme.emeraldReadable(context)),
          ),
        ],
        const SizedBox(height: 12),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: ErrorPanel(message: _error!, onRetry: _loading ? null : _reload),
          ),
        if (_lessons.isEmpty && _error == null)
          EmptyState(
            icon: HueIcons.school,
            title: strings.practiceNoLessons,
            ctaLabel: strings.adminRefresh,
            onCta: _loading ? null : _reload,
          )
        else if (_lessons.isNotEmpty)
          DropdownButtonFormField<String>(
          key: ValueKey(_selected?.id),
          initialValue: _selected?.id,
          isExpanded: true,
          decoration: InputDecoration(labelText: strings.adminLearningPickLesson, border: const OutlineInputBorder()),
          items: [
            for (final l in _lessons)
              DropdownMenuItem(value: l.id, child: Text(l.title, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (id) {
            if (id == null) return;
            for (final l in _lessons) {
              if (l.id == id) {
                _openLesson(l);
                break;
              }
            }
          },
        ),
        if (_loading && _selected != null)
          const Padding(padding: EdgeInsets.all(AppSpacing.lg), child: Center(child: CircularProgressIndicator())),
        if (_detail != null) ...[
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Chip(
                avatar: HueIcon(
                  _detail!.manualAligned ? HueIcons.edit : HueIcons.waves,
                  size: 16,
                  color: _detail!.manualAligned
                      ? AppTheme.goldReadable(context)
                      : AppTheme.emeraldReadable(context),
                ),
                label: Text(
                  _detail!.audioDuration > 0
                      ? '${_alignmentModeLabel(_detail!, strings)} · ${_detail!.audioDuration.toStringAsFixed(0)}s'
                      : _alignmentModeLabel(_detail!, strings),
                ),
              ),
              OutlinedButton.icon(
                icon: _rebuilding
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const HueIcon(HueIcons.autoFixHigh, size: 16),
                label: Text(_rebuilding ? strings.adminLearningRebuilding : strings.adminLearningRebuildBtn),
                onPressed: _rebuilding || _busySection >= 0 ? null : _rebuildLesson,
              ),
              OutlinedButton.icon(
                icon: const HueIcon(HueIcons.addCircle, size: 16),
                label: Text(strings.adminLearningAddSection),
                onPressed: _rebuilding || _busySection >= 0 ? null : () => _openEditSectionDialog(),
              ),
            ],
          ),
          for (final s in _detail!.sections)
            Card(
              margin: const EdgeInsets.only(top: AppSpacing.sm),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        HueIcon(
                          s.hasSample ? HueIcons.recordVoiceOver : HueIcons.musicNote,
                          size: 18,
                          color: s.hasSample ? AppTheme.emeraldReadable(context) : scheme.onSurfaceVariant,
                        ),
                        Text(
                          strings.adminLearningPhrase(s.index + 1),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.md),
                        ),
                        Text(
                          '${s.start.toStringAsFixed(1)}s – ${s.end.toStringAsFixed(1)}s',
                          style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
                        ),
                        Text(
                          s.hasSample ? '· ${strings.adminLearningHasSample}' : '',
                          style: TextStyle(fontSize: AppFontSize.xs, color: AppTheme.emeraldReadable(context)),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      s.lyrics.trim().isNotEmpty ? s.lyrics : strings.adminLearningEmptyLyrics,
                      style: TextStyle(
                        fontSize: AppFontSize.sm,
                        height: 1.4,
                        fontStyle: s.lyrics.trim().isEmpty ? FontStyle.italic : FontStyle.normal,
                        color: s.lyrics.trim().isEmpty ? scheme.onSurfaceVariant : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        OutlinedButton.icon(
                          icon: _loadingPreviewSection == s.index
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                              : HueIcon(
                                  _previewSection == s.index ? HueIcons.stop : HueIcons.headphones,
                                  size: 16,
                                ),
                          label: Text(
                            _previewSection == s.index
                                ? strings.adminLearningStopPreview
                                : strings.adminLearningPreviewAudio,
                          ),
                          onPressed: _loadingPreviewSection != null ? null : () => _togglePreviewSection(s),
                        ),
                        OutlinedButton.icon(
                          icon: const HueIcon(HueIcons.edit, size: 16),
                          label: Text(strings.adminLearningEditSection),
                          onPressed: _rebuilding || _busySection >= 0 ? null : () => _openEditSectionDialog(existing: s),
                        ),
                        OutlinedButton.icon(
                          icon: _busySection == s.index
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                              : const HueIcon(HueIcons.uploadFile, size: 16),
                          label: Text(s.hasSample ? strings.adminLearningReplace : strings.adminLearningUpload),
                          onPressed: _rebuilding || _busySection >= 0 ? null : () => _uploadSample(s.index),
                        ),
                        if (s.hasSample)
                          OutlinedButton.icon(
                            icon: const HueIcon(HueIcons.delete, size: 16),
                            label: Text(strings.adminLearningDelete),
                            onPressed: _rebuilding || _busySection >= 0 ? null : () => _deleteSample(s.index),
                          ),
                      ],
                    ),
                    if (_previewSection == s.index && _previewBytes != null)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: AudioPlayerBar(
                          key: ValueKey('adm_cut_${_detail!.id}_${s.index}_$_sampleRev'),
                          bytes: _previewBytes,
                          autoPlay: true,
                          compact: true,
                          label: '${strings.adminLearningPhrase(s.index + 1)} (${s.start.toStringAsFixed(1)}s–${s.end.toStringAsFixed(1)}s)',
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _CrashTab extends StatefulWidget {
  const _CrashTab();

  @override
  State<_CrashTab> createState() => _CrashTabState();
}

class _CrashTabState extends State<_CrashTab> {
  final QueryEpoch _queryEpoch = QueryEpoch();
  final List<CrashReportEntry> _items = [];
  final Set<String> _openingIds = {};
  bool _loading = false;
  bool _clearing = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final epoch = _queryEpoch.next();
    setState(() {
      _loading = true;
      _hasError = false;
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final items = await AdminEndpoints(dio).crashReports(limit: 100);
      if (!mounted || !_queryEpoch.isCurrent(epoch)) return;
      setState(() {
        _items
          ..clear()
          ..addAll(items);
      });
    } catch (_) {
      if (mounted && _queryEpoch.isCurrent(epoch)) setState(() => _hasError = true);
    } finally {
      if (mounted && _queryEpoch.isCurrent(epoch)) setState(() => _loading = false);
    }
  }

  Future<void> _deleteAll() async {
    if (_clearing) return;
    setState(() => _clearing = true);
    final strings = context.read<LocaleProvider>().strings;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(strings.crashDeleteAll),
          content: Text(strings.crashDeleteConfirm),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(strings.adminCancel)),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(strings.crashDeleteAll),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      final dio = context.read<ServerConfig>().api.dio;
      await runWithAdminReauth(context, () => AdminEndpoints(dio).clearCrashReports());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.crashDeleted)));
      _reload();
    } on AdminReauthCancelled {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.adminReauthCancelled)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
        _reload();
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _openDetail(CrashReportEntry entry) async {
    if (_openingIds.contains(entry.id)) return;
    setState(() => _openingIds.add(entry.id));
    final strings = context.read<LocaleProvider>().strings;
    String detail = entry.summary;
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final full = await AdminEndpoints(dio).crashReportDetail(entry.id);
      detail = full.detail.isEmpty ? full.summary : full.detail;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
      }
    } finally {
      if (mounted) setState(() => _openingIds.remove(entry.id));
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.crashDetailTitle),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: SelectableText(
              '${entry.createdAt}\n${entry.platform} · ${entry.appVersion}\n${strings.adminCrashUserLabel}: ${entry.userId.isEmpty ? '-' : entry.userId}\n\n$detail',
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(strings.closeBtn)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text(strings.adminTabCrash),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const HueIcon(HueIcons.refresh),
            tooltip: strings.adminRefresh,
            onPressed: (_loading || _clearing) ? null : _reload,
          ),
          IconButton(
            icon: const HueIcon(HueIcons.deleteSweep),
            tooltip: strings.crashDeleteAll,
            onPressed: (_items.isEmpty || _clearing) ? null : _deleteAll,
          ),
        ],
      ),
      body: _buildBody(strings),
    );
  }

  Widget _buildBody(AppStrings strings) {
    if (_loading && _items.isEmpty) {
      return const SkeletonList(itemCount: 6, itemHeight: 72);
    }
    if (_hasError && _items.isEmpty) {
      return ErrorPanel(message: strings.crashLoadFail, onRetry: _loading ? null : _reload);
    }
    if (_items.isEmpty) {
      return EmptyState(
        icon: HueIcons.bugReport,
        title: strings.crashEmpty,
        ctaLabel: strings.adminRefresh,
        onCta: _loading ? null : _reload,
      );
    }
    final list = RefreshIndicator(
      onRefresh: _reload,
      child: ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final e = _items[index];
          return Card(
            child: ListTile(
              leading: HueIcon(HueIcons.bugReport, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
              title: Text(
                e.summary.isEmpty ? '-' : e.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${e.platform.isEmpty ? '-' : e.platform} · ${e.appVersion.isEmpty ? '-' : e.appVersion} · ${e.createdAt}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: _openingIds.contains(e.id) ? null : () => _openDetail(e),
            ),
          );
        },
      ),
    );
    if (_hasError) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
            child: ErrorPanel(message: strings.crashLoadFail, onRetry: _loading ? null : _reload),
          ),
          Expanded(child: list),
        ],
      );
    }
    return list;
  }
}

class _SectionEditDialog extends StatefulWidget {
  final String title;
  final double initStart;
  final double initEnd;
  final String initLyrics;
  final double maxDur;
  final bool canDelete;
  final AppStrings strings;

  const _SectionEditDialog({
    required this.title,
    required this.initStart,
    required this.initEnd,
    required this.initLyrics,
    required this.maxDur,
    required this.canDelete,
    required this.strings,
  });

  @override
  State<_SectionEditDialog> createState() => _SectionEditDialogState();
}

class _SectionEditDialogState extends State<_SectionEditDialog> {
  late final TextEditingController _startCtrl;
  late final TextEditingController _endCtrl;
  late final TextEditingController _lyricsCtrl;

  @override
  void initState() {
    super.initState();
    _startCtrl = TextEditingController(text: widget.initStart.toStringAsFixed(2));
    _endCtrl = TextEditingController(text: widget.initEnd.toStringAsFixed(2));
    _lyricsCtrl = TextEditingController(text: widget.initLyrics);
  }

  @override
  void dispose() {
    _startCtrl.dispose();
    _endCtrl.dispose();
    _lyricsCtrl.dispose();
    super.dispose();
  }

  void _nudge(TextEditingController ctrl, double delta) {
    final cur = double.tryParse(ctrl.text.trim()) ?? 0.0;
    final cap = widget.maxDur > 0 ? widget.maxDur : 999.0;
    final next = (cur + delta).clamp(0.0, cap);
    setState(() => ctrl.text = next.toStringAsFixed(2));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _startCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: s.adminLearningStartSec,
                border: const OutlineInputBorder(),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(onPressed: () => _nudge(_startCtrl, -0.5), child: const Text('-0.5s')),
                    TextButton(onPressed: () => _nudge(_startCtrl, 0.5), child: const Text('+0.5s')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _endCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: s.adminLearningEndSec,
                border: const OutlineInputBorder(),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(onPressed: () => _nudge(_endCtrl, -0.5), child: const Text('-0.5s')),
                    TextButton(onPressed: () => _nudge(_endCtrl, 0.5), child: const Text('+0.5s')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _lyricsCtrl,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: s.adminLearningLyricsLabel,
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.canDelete)
          TextButton(
            onPressed: () => Navigator.of(context).pop(const {'action': 'delete'}),
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.statusReadable(context, AppStatusKind.danger),
            ),
            child: Text(s.adminLearningDeleteSection),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.adminCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop({
            'action': 'save',
            'start': double.tryParse(_startCtrl.text.trim()),
            'end': double.tryParse(_endCtrl.text.trim()),
            'lyrics': _lyricsCtrl.text.trim(),
          }),
          child: Text(s.adminLearningSaveSection),
        ),
      ],
    );
  }
}
