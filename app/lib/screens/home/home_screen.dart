import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/endpoints/heritage_api.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../models/heritage_item.dart';
import '../../services/about_content_provider.dart';
import '../../services/auth_service.dart';
import '../../services/feature_flags_provider.dart';
import '../../services/history_service.dart';
import '../../services/local_ai/local_ai_controller.dart';
import '../../services/local_ai/local_creations_store.dart';
import '../../services/locale_provider.dart';
import '../../services/music_backend/music_generation_backend.dart';
import '../../services/practice_resume.dart';
import '../../services/server_config.dart';
import '../../services/session_media.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/avatar_view.dart';
import '../../widgets/empty_state.dart';
import '../../services/video_resume.dart';
import '../../widgets/heritage_motif.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/server_onboarding_dialog.dart';
import '../../widgets/staggered_entrance.dart';
import '../../widgets/status_colors.dart';
import '../../widgets/responsive_layout.dart';
import '../../widgets/youtube_thumbnail.dart';
import '../analysis/analysis_screen.dart';
import '../about/about_screen.dart';
import '../admin/admin_screen.dart';
import '../auth/login_screen.dart';
import '../creation/creation_screen.dart';
import '../heritage/heritage_list_screen.dart';
import '../history/history_screen.dart';
import '../info/project_info_screen.dart';
import '../learning/learning_screen.dart';
import '../restoration/restoration_screen.dart';
import '../settings/settings_screen.dart';
import '../transcription/transcription_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _navIndex = 0;
  int _sessionEpoch = 0;
  bool _onboardingShown = false;
  bool _mcpDialogShown = false;
  String? _trackedUser;
  String? _trackedServer;
  String? _flagsAttemptedServer;
  String? _aboutAttemptedServer;
  String? _featuredAttemptedServer;
  List<HeritageItem> _featured = const [];
  List<HeritageItem> _archive = const [];
  bool _didInitDeps = false;
  bool? _healthOk;
  bool _healthSlow = false;
  bool _checkingHealth = false;
  String? _healthAttemptedServer;

  Future<void> _checkHealth(ServerConfig server) async {
    if (!server.hasServer || _checkingHealth) return;
    final source = server.baseUrl;
    setState(() => _checkingHealth = true);
    final sw = Stopwatch()..start();
    try {
      final res = await server.api.dio.get('/health');
      sw.stop();
      if (mounted && source == server.baseUrl) {
        setState(() {
          _healthOk = res.statusCode == 200;
          _healthSlow = sw.elapsedMilliseconds > 2500;
        });
      }
    } catch (_) {
      if (mounted && source == server.baseUrl) {
        setState(() {
          _healthOk = false;
          _healthSlow = false;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _checkingHealth = false);
      }
    }
  }

  Future<void> _loadFeatured(ServerConfig server) async {
    final source = server.baseUrl;
    try {
      final page = await HeritageApi(server.api.dio).list(limit: 30);
      final picks = _pickFeatured(page.items);
      if (mounted && source == server.baseUrl) {
        setState(() {
          _featured = picks;
          _archive = page.items;
        });
      }
    } catch (_) {}
  }

  List<HeritageItem> _pickFeatured(List<HeritageItem> items) {
    if (items.isEmpty) return const [];
    final ordered = [...items]
      ..sort((a, b) => (b.hasYoutube ? 1 : 0).compareTo(a.hasYoutube ? 1 : 0));
    final nhaNhac = <HeritageItem>[];
    final caHue = <HeritageItem>[];
    final instrumental = <HeritageItem>[];
    for (final it in ordered) {
      switch (it.categoryBucket) {
        case 'nhanhac':
          nhaNhac.add(it);
        case 'khinhac':
          instrumental.add(it);
        default:
          caHue.add(it);
      }
    }
    final buckets = [caHue, nhaNhac, instrumental];
    final picked = <HeritageItem>[];
    final seenIds = <String>{};
    for (var round = 0; picked.length < 6; round++) {
      var addedInRound = false;
      for (final b in buckets) {
        if (round < b.length && picked.length < 6) {
          final cand = b[round];
          if (seenIds.add(cand.id)) {
            picked.add(cand);
            addedInRound = true;
          }
        }
      }
      if (!addedInRound) break;
    }
    for (final it in ordered) {
      if (picked.length >= 6) break;
      if (seenIds.add(it.id)) {
        picked.add(it);
      }
    }
    picked.sort((a, b) => (b.hasYoutube ? 1 : 0).compareTo(a.hasYoutube ? 1 : 0));
    return picked;
  }

  void _syncSessionBoundary(BuildContext context, AuthService auth, ServerConfig server) {
    if (server.hasServer && _flagsAttemptedServer != server.baseUrl) {
      _flagsAttemptedServer = server.baseUrl;
      final flags = FeatureFlagsProvider.maybeOf(context, listen: false);
      if (flags != null) {
        Future.microtask(() {
          if (mounted) {
            unawaited(flags.refresh(server.api.dio, serverUrl: server.baseUrl));
          }
        });
      }
    }
    if (server.hasServer && _aboutAttemptedServer != server.baseUrl) {
      _aboutAttemptedServer = server.baseUrl;
      final about = AboutContentProvider.maybeOf(context, listen: false);
      if (about != null) {
        Future.microtask(() {
          if (mounted) {
            about.resetForServerSwitch();
            unawaited(about.refresh(server.api.dio, serverUrl: server.baseUrl, silent: true));
          }
        });
      }
    }
    if (server.hasServer && _featuredAttemptedServer != server.baseUrl) {
      _archive = const [];
      _featured = const [];
      _featuredAttemptedServer = server.baseUrl;
      Future.microtask(() {
        if (mounted) {
          unawaited(_loadFeatured(server));
        }
      });
    }
    if (server.hasServer && _healthAttemptedServer != server.baseUrl) {
      _healthAttemptedServer = server.baseUrl;
      Future.microtask(() {
        if (mounted) {
          unawaited(_checkHealth(server));
        }
      });
    }
    final curUser = auth.isLoggedIn ? (auth.username ?? '') : null;
    final curServer = server.baseUrl;
    if (!_didInitDeps) {
      _didInitDeps = true;
      _trackedUser = curUser;
      _trackedServer = curServer;
      return;
    }
    final loggedOut = _trackedUser != null && curUser == null;
    final loggedIn = _trackedUser == null && curUser != null;
    final userSwitched = _trackedUser != null && curUser != null && curUser != _trackedUser;
    final serverSwitched =
        _trackedServer != null && _trackedServer!.isNotEmpty && curServer.isNotEmpty && curServer != _trackedServer;
    _trackedUser = curUser;
    _trackedServer = curServer;
    if (loggedOut || loggedIn || userSwitched || serverSwitched) {
      final clearSessionState = loggedOut || userSwitched || serverSwitched;
      final sessionMedia = clearSessionState ? context.read<SessionMedia>() : null;
      if (clearSessionState) {
        _mcpDialogShown = false;
        _sessionEpoch++;
        AvatarView.clearCache();
      }
      final history = context.read<HistoryService>();
      final localStore = LocalCreationsStore.maybeOf(context, listen: false);
      Future.microtask(() {
        if (clearSessionState) {
          PracticeResume.clear();
          VideoResume.clear();
          HeritageListScreen.pendingItemId.value = null;
          sessionMedia?.clearRecording();
        }
        if (mounted) {
          final liveServer = server.baseUrl;
          final liveUser = auth.isLoggedIn ? auth.username : null;
          final liveOrigin = ServerConfig.originOf(liveServer);
          final liveVerified = liveUser != null && liveOrigin.isNotEmpty && auth.tokenOrigin == liveOrigin;
          unawaited(history.selectAccount(liveServer, liveUser, verified: liveVerified));
          if (localStore != null) {
            unawaited(localStore.selectAccount(liveServer, liveUser, verified: liveVerified));
          }
        }
      });
    }
  }

  void _maybeShowOnboarding(BuildContext context) {
    final server = context.read<ServerConfig>();
    final localAi = LocalAiController.maybeOf(context, listen: false);
    if (!server.hasServer &&
        !_onboardingShown &&
        !ServerOnboardingDialog.dismissedThisSession &&
        localAi?.mode != MusicBackendKind.localOnDevice) {
      _onboardingShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => const ServerOnboardingDialog(),
        );
      });
    }
  }

  void _maybeShowSessionNotices(BuildContext context) {
    final auth = context.read<AuthService>();
    final strings = context.read<LocaleProvider>().strings;
    if (auth.sessionExpiredNotice) {
      auth.consumeSessionExpiredNotice();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.sessionExpired)),
        );
      });
    }
    if (auth.isLoggedIn && auth.mustChangePassword && !_mcpDialogShown) {
      _mcpDialogShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(strings.mustChangeTitle),
            content: Text(strings.mustChangeBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(strings.mustChangeLater),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                  );
                },
                child: Text(strings.mustChangeNow),
              ),
            ],
          ),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final server = context.watch<ServerConfig>();
    _syncSessionBoundary(context, auth, server);
    _maybeShowOnboarding(context);
    _maybeShowSessionNotices(context);
    late final List<NavigationDestinationItem> destinations;
    void select(String key) {
      final index = destinations.indexWhere((item) => item.labelKey == key);
      if (index >= 0) setState(() => _navIndex = index);
    }
    destinations = [
      NavigationDestinationItem(
        icon: HueIcons.home,
        selectedIcon: HueIcons.home,
        labelKey: 'home',
        screen: _HomeContent(
          featured: _featured,
          healthOk: _healthOk,
          healthSlow: _healthSlow,
          checkingHealth: _checkingHealth,
          onCheckHealth: () => unawaited(_checkHealth(server)),
          onOpenAbout: () => select('about'),
          onSelectKey: select,
        ),
        pinnedMobile: true,
      ),
      NavigationDestinationItem(
        icon: HueIcons.libraryMusic,
        selectedIcon: HueIcons.libraryMusic,
        labelKey: 'heritage',
        screen: HeritageListScreen(onNavigateToTab: select),
        group: NavGroup.listenLearn,
        pinnedMobile: true,
      ),
      const NavigationDestinationItem(
        icon: HueIcons.healing,
        selectedIcon: HueIcons.healing,
        labelKey: 'restoration',
        screen: RestorationScreen(),
        group: NavGroup.create,
        showBetaBadge: true,
      ),
      const NavigationDestinationItem(
        icon: HueIcons.mic,
        selectedIcon: HueIcons.mic,
        labelKey: 'learning',
        screen: LearningScreen(openPractice: true),
        group: NavGroup.listenLearn,
        pinnedMobile: true,
      ),
      const NavigationDestinationItem(
        icon: HueIcons.queryStats,
        selectedIcon: HueIcons.queryStats,
        labelKey: 'analysis',
        screen: AnalysisScreen(),
        group: NavGroup.listenLearn,
      ),
      const NavigationDestinationItem(
        icon: HueIcons.musicNote,
        selectedIcon: HueIcons.musicNote,
        labelKey: 'transcription',
        screen: TranscriptionScreen(),
        group: NavGroup.listenLearn,
      ),
      const NavigationDestinationItem(
        icon: HueIcons.autoAwesome,
        selectedIcon: HueIcons.autoAwesome,
        labelKey: 'creation',
        screen: CreationScreen(),
        group: NavGroup.create,
        pinnedMobile: true,
      ),
      const NavigationDestinationItem(
        icon: HueIcons.history,
        selectedIcon: HueIcons.history,
        labelKey: 'history',
        screen: HistoryScreen(),
        group: NavGroup.system,
      ),
      const NavigationDestinationItem(
        icon: HueIcons.settings,
        selectedIcon: HueIcons.settings,
        labelKey: 'settings',
        screen: SettingsScreen(),
        group: NavGroup.system,
      ),
      const NavigationDestinationItem(
        icon: HueIcons.accountCircle,
        selectedIcon: HueIcons.accountCircle,
        labelKey: 'auth',
        screen: LoginScreen(),
        group: NavGroup.system,
      ),
      NavigationDestinationItem(
        icon: HueIcons.info,
        selectedIcon: HueIcons.info,
        labelKey: 'info',
        screen: ProjectInfoScreen(onSelectKey: select),
        group: NavGroup.system,
      ),
      NavigationDestinationItem(
        icon: HueIcons.menuBook,
        selectedIcon: HueIcons.menuBook,
        labelKey: 'about',
        screen: AboutScreen(
          recordings: _archive,
          onOpenRecording: (item) {
            HeritageListScreen.pendingItemId.value = item.id;
            select('heritage');
          },
        ),
        group: NavGroup.listenLearn,
      ),
    ];

    if (auth.isStaff) {
      destinations.add(
        NavigationDestinationItem(
          icon: HueIcons.adminPanel,
          selectedIcon: HueIcons.adminPanel,
          labelKey: 'admin',
          screen: AdminScreen(key: ValueKey('admin-${auth.role}-${auth.username ?? ""}')),
          group: NavGroup.admin,
        ),
      );
    }

    if (_navIndex < 0 || _navIndex >= destinations.length) {
      _navIndex = 0;
    }

    return ResponsiveScaffold(
      destinations: destinations,
      selectedIndex: _navIndex,
      sessionEpoch: _sessionEpoch,
      onDestinationSelected: (idx) => setState(() => _navIndex = idx.clamp(0, destinations.length - 1)),
    );
  }
}

class _HomeContent extends StatelessWidget {
  final List<HeritageItem> featured;
  final bool? healthOk;
  final bool healthSlow;
  final bool checkingHealth;
  final VoidCallback onCheckHealth;
  final VoidCallback onOpenAbout;
  final void Function(String) onSelectKey;

  const _HomeContent({
    required this.featured,
    required this.onSelectKey,
    required this.onOpenAbout,
    this.healthOk,
    this.healthSlow = false,
    this.checkingHealth = false,
    required this.onCheckHealth,
  });

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final server = context.watch<ServerConfig>();
    final flags = FeatureFlagsProvider.maybeOf(context);
    final creationMaintenance = flags != null && !flags.creationEnabled;

    final quickActions = [
      _QuickAction(
        icon: HueIcons.libraryMusic,
        color: AppTheme.featureAccent(context, 0),
        label: strings.featHeritageTitle,
        tabKey: 'heritage',
      ),
      _QuickAction(
        icon: HueIcons.mic,
        color: AppTheme.featureAccent(context, 2),
        label: strings.featLearningTitle,
        tabKey: 'learning',
      ),
      _QuickAction(
        icon: HueIcons.autoAwesome,
        color: AppTheme.featureAccent(context, 5),
        label: strings.featCreationTitle,
        tabKey: 'creation',
        maintenance: creationMaintenance,
      ),
      _QuickAction(
        icon: HueIcons.healing,
        color: AppTheme.featureAccent(context, 1),
        label: strings.navRestoration,
        tabKey: 'restoration',
      ),
    ];

    final recent = context.watch<HistoryService>().entries;
    final resume = PracticeResume.pickLatest(recent);
    final scheme = Theme.of(context).colorScheme;
    final quick = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(strings.quickAccessTitle, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final action in quickActions)
              _QuickActionChip(action: action, onSelect: () => onSelectKey(action.tabKey)),
          ],
        ),
      ],
    );
    final study = resume != null
        ? _ResumeTile(
            title: resume.title,
            onTap: () {
              PracticeResume.request(resume);
              onSelectKey('learning');
            },
          )
        : Material(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: ListTile(
              leading: HueIcon(HueIcons.mic, color: scheme.primary, decorative: true),
              title: Text(strings.navLearning, style: Theme.of(context).textTheme.titleLarge),
              subtitle: Text(strings.practiceTabTitle),
              trailing: const HueIcon(HueIcons.arrowForward, decorative: true),
              onTap: () => onSelectKey('learning'),
            ),
          );
    return LayoutBuilder(builder: (context, bounds) {
      final wide = bounds.maxWidth >= 700;
      final low = bounds.maxHeight < 480 && bounds.maxWidth >= 570;
      return SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: wide ? AppSpacing.xxxl : AppSpacing.lg, vertical: AppSpacing.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _buildHeroHeader(context, strings, server),
          const SizedBox(height: AppSpacing.lg),
          quick,
          const SizedBox(height: AppSpacing.lg),
          if (featured.isNotEmpty)
            ValueListenableBuilder<String?>(
              valueListenable: VideoResume.latest,
              builder: (context, id, _) {
                final first = featured.where((item) => item.youtubeId == id).firstOrNull ?? featured.first;
                final rest = featured.where((item) => item.id != first.id).toList();
                final lead = _spotlight(context, first, strings);
                final list = _trackList(context, rest, strings);
                if (low) {
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Column(children: [lead, const SizedBox(height: AppSpacing.md), study])),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(child: list),
                  ]);
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  lead,
                  const SizedBox(height: AppSpacing.xl),
                  if (wide)
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(flex: 3, child: list),
                      const SizedBox(width: AppSpacing.xxl),
                      Expanded(flex: 2, child: study),
                    ])
                  else ...[study, const SizedBox(height: AppSpacing.md), list],
                ]);
              },
            )
          else if (resume != null) study,
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: HueIcon(HueIcons.menuBook, color: scheme.primary, decorative: true),
            title: Text(strings.navAbout),
            subtitle: Text(strings.aboutOverview),
            trailing: const HueIcon(HueIcons.chevronRight, decorative: true),
            onTap: onOpenAbout,
          ),
          const SizedBox(height: AppSpacing.xl),
          _buildRecentSection(context, strings),
          const SizedBox(height: AppSpacing.xxl),
          Text('Hue Heritage Music · ${strings.versionLabel} ${AppConstants.appVersion}',
            textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        ]),
      );
    });
  }

  void _open(HeritageItem item) {
    HeritageListScreen.pendingItemId.value = item.id;
    onSelectKey('heritage');
  }

  Widget _spotlight(BuildContext context, HeritageItem item, dynamic strings) {
    final theme = Theme.of(context);
    final resume = VideoResume.position(item.youtubeId) > 0;
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        onTap: () => _open(item),
        child: LayoutBuilder(builder: (context, bounds) {
          final wide = bounds.maxWidth >= 540;
          final cover = AspectRatio(
            aspectRatio: 16 / 9,
            child: item.youtubeId.isEmpty
                ? const RiverScene()
                : YoutubeThumbnail(youtubeId: item.youtubeId, width: double.infinity, height: double.infinity),
          );
          final info = Padding(
            padding: EdgeInsets.all(wide ? AppSpacing.xxl : AppSpacing.lg),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (item.type.isNotEmpty || item.artist.isNotEmpty)
                Text([item.type, item.artist].where((s) => s.isNotEmpty).join(' · '),
                  style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
              const SizedBox(height: AppSpacing.xs),
              Semantics(button: true, child: Text(item.title, style: wide ? theme.textTheme.headlineLarge : theme.textTheme.headlineMedium)),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                icon: HueIcon(item.hasYoutube ? HueIcons.playArrow : HueIcons.menuBook, decorative: true),
                onPressed: () => _open(item),
                label: Text(resume ? strings.resumeVideo : item.hasYoutube ? strings.viewVideo : strings.viewDetails),
              ),
            ]),
          );
          return wide
              ? Row(children: [Expanded(flex: 4, child: info), Expanded(flex: 5, child: cover)])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [cover, info]);
        }),
      ),
    );
  }

  Widget _trackList(BuildContext context, List<HeritageItem> items, dynamic strings) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(strings.homeFeaturedTitle, style: theme.textTheme.headlineSmall)),
        TextButton(onPressed: () => onSelectKey('heritage'), child: Text(strings.homeFeaturedViewAll)),
      ]),
      for (final item in items) ...[
        InkWell(
          onTap: () => _open(item),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Row(children: [
              if (item.youtubeId.isNotEmpty)
                YoutubeThumbnail(youtubeId: item.youtubeId, width: 80, height: 48)
              else
                const SizedBox(width: 80, height: 48, child: RiverScene()),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge),
                Text([item.artist, item.type].where((s) => s.isNotEmpty).join(' · '),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
              ])),
              HueIcon(item.hasYoutube ? HueIcons.playArrow : HueIcons.chevronRight, color: theme.colorScheme.primary, decorative: true),
            ]),
          ),
        ),
        const Divider(height: 1),
      ],
    ]);
  }

  Widget _buildRecentSection(BuildContext context, dynamic strings) {
    final entries = context.watch<HistoryService>().entries;
    final recent = entries.take(3).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: Text(
              strings.recentActivityTitle,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            )),
            if (entries.isNotEmpty)
              TextButton.icon(
                onPressed: () => onSelectKey('history'),
                icon: const HueIcon(HueIcons.arrowForward, size: 15),
                label: Text(strings.taskHistoryTitle),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  textStyle: Theme.of(context).textTheme.labelMedium,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (recent.isEmpty)
          EmptyState(icon: HueIcons.historyToggleOff, title: strings.recentActivityEmpty)
        else
          Column(
            children: [
              for (var i = 0; i < recent.length; i++)
                StaggeredEntrance(
                  index: i,
                  child: _RecentTile(
                    entry: recent[i],
                    onTap: () => onSelectKey('history'),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildHeroHeader(BuildContext context, dynamic strings, ServerConfig server) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dotColor = !server.hasServer
        ? AppTheme.statusDangerDark
        : (healthOk == false
            ? AppTheme.statusDangerDark
            : (healthSlow ? AppTheme.statusWarning : AppTheme.emeraldBright));
    final statusText = !server.hasServer
        ? strings.serverOffline
        : (checkingHealth
            ? strings.homeHealthChecking
            : (healthOk == false
                ? strings.homeHealthDown
                : (healthSlow ? strings.homeHealthWarn : strings.serverOnline)));
    final statusPill = InkWell(
      borderRadius: BorderRadius.circular(AppRadius.xl),
      onTap: server.hasServer ? onCheckHealth : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          color: AppTheme.darkBg.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(
            color: dotColor.withValues(alpha: 0.75),
            width: 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                statusText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: dotColor,
                  fontSize: AppFontSize.xs,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final auth = context.watch<AuthService>();
    void account() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoginScreen()));
    return LayoutBuilder(builder: (context, bounds) {
      final wide = bounds.maxWidth >= 650;
      final actions = Wrap(
        spacing: AppSpacing.sm, crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          statusPill,
          if (!auth.isLoggedIn)
            TextButton(onPressed: account, child: Text(strings.homeLoginPromptBtn))
          else
            Text(strings.homeGreeting(auth.username ?? strings.authDefaultUser), style: theme.textTheme.labelMedium),
        ],
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (MediaQuery.sizeOf(context).width < AppBreakpoints.desktop) ...[
            const AppLogo(size: 36),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(child: Text(wide ? strings.navHome : strings.appTitle, style: theme.textTheme.headlineMedium)),
          if (wide) Flexible(child: actions),
          IconButton(
            tooltip: auth.isLoggedIn ? (auth.username ?? strings.authTooltipLoggedIn) : strings.authTooltipGuest,
            onPressed: account,
            icon: auth.isLoggedIn && auth.avatar.isNotEmpty
                ? AvatarView(url: auth.avatar, size: 34)
                : HueIcon(HueIcons.accountCircle, size: 28, color: scheme.primary),
          ),
        ]),
        if (!wide) actions,
      ]);
    });
  }
}

class _QuickAction {
  final IconData icon;
  final Color color;
  final String label;
  final String tabKey;
  final bool maintenance;

  const _QuickAction({
    required this.icon,
    required this.color,
    required this.label,
    required this.tabKey,
    this.maintenance = false,
  });
}

class _QuickActionChip extends StatelessWidget {
  final _QuickAction action;
  final VoidCallback onSelect;

  const _QuickActionChip({required this.action, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final strings = context.read<LocaleProvider>().strings;
    final scheme = Theme.of(context).colorScheme;
    final warnColor = AppTheme.statusReadable(context, AppStatusKind.warning);
    return Semantics(
      button: true,
      label: action.label,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),

        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: HueIcon(action.icon, size: 19, color: scheme.primary, decorative: true),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    action.label,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                if (action.maintenance) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: warnColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      border: Border.all(color: warnColor.withValues(alpha: 0.45), width: 0.8),
                    ),
                    child: Text(
                      strings.featureBadgeMaintenance,
                      style: TextStyle(
                        fontSize: AppFontSize.xs,
                        fontWeight: FontWeight.w700,
                        color: warnColor,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: AppSpacing.xs),
                HueIcon(
                  HueIcons.arrowForwardIos,
                  size: 11,
                  color: scheme.onSurfaceVariant,
                  decorative: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentTile extends StatelessWidget {
  final HistoryEntry entry;
  final VoidCallback onTap;

  const _RecentTile({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final locale = context.watch<LocaleProvider>();
    final strings = locale.strings;
    final tileTitle = entry.title.isEmpty ? _kindLabel(entry.kind, strings) : entry.title;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Semantics(
        button: true,
        label: tileTitle,
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary.withValues(alpha: AppAlpha.hover + 0.04),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: HueIcon(_kindIcon(entry.kind), color: Theme.of(context).colorScheme.primary, size: 19, decorative: true),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tileTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${_kindLabel(entry.kind, strings)} · ${_formatDate(entry.at)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _statusChip(context, entry.status, strings),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusChip(BuildContext context, String status, dynamic strings) {
    final color = statusColor(context, status);
    final label = switch (status) {
      'done' => strings.historyStatusDone,
      'error' => strings.historyStatusError,
      'running' => strings.historyStatusRunning,
      _ => status,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: AppAlpha.hover + 0.06),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 0.8),
      ),
      child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: AppFontSize.xs)),
    );
  }

  IconData _kindIcon(String kind) => switch (kind) {
        'transcribe' => HueIcons.musicNote,
        'restore' || 'restore-upload' => HueIcons.healing,
        'instruments' => HueIcons.piano,
        'generate' => HueIcons.autoAwesome,
        'cover' => HueIcons.shuffle,
        'compare' || 'compare-tune' => HueIcons.compareArrows,
        'analyze-pitch' => HueIcons.queryStats,
        'practice' => HueIcons.school,
        'sing_original' || 'sing_new_lyrics' => HueIcons.autoAwesome,
        _ => HueIcons.task,
      };

  String _kindLabel(String kind, dynamic strings) => switch (kind) {
        'transcribe' => strings.featTranscriptionTitle,
        'restore' || 'restore-upload' => strings.navRestoration,
        'instruments' => strings.navInstruments,
        'generate' => strings.navCreation,
        'cover' => strings.navCover,
        'compare' => strings.navLearning,
        'compare-tune' => strings.restorationTabCompare,
        'analyze-pitch' => strings.featAnalysisTitle,
        'practice' => strings.historyFilterPractice,
        'sing_original' || 'sing_new_lyrics' => strings.navCreation,
        _ => kind.isEmpty ? strings.taskHistoryTitle : kind,
      };

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

class _ResumeTile extends StatelessWidget {
  final String title;
  final VoidCallback onTap;

  const _ResumeTile({required this.title, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    return Semantics(
      button: true,
      label: '${strings.homeResumeCta}: $title',
      child: Material(
        color: AppTheme.primaryPurple.withValues(alpha: AppAlpha.selected),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.goldReadable(context), width: 1.2),
                    color: AppTheme.goldReadable(context).withValues(alpha: AppAlpha.hover + 0.06),
                  ),
                  child: HueIcon(HueIcons.playArrow, size: 18, color: AppTheme.goldReadable(context), decorative: true),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        strings.homeResumeCta,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppTheme.goldReadable(context),
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                HueIcon(
                  HueIcons.arrowForward,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  decorative: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
