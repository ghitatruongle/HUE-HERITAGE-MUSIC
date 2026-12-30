import 'dart:async';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/endpoints/auth_endpoints.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../services/auth_service.dart';
import '../../services/connectivity_guard.dart';
import '../../services/local_ai/hardware_probe_service.dart';
import '../../services/local_ai/local_ai_controller.dart';
import '../../services/local_ai/local_model_manager.dart';
import '../../services/local_ai/local_model_manifest.dart';
import '../../services/locale_provider.dart';
import '../../services/music_backend/music_generation_backend.dart';
import '../../services/server_config.dart';
import '../../services/theme_provider.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/avatar_view.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/hue_button.dart';
import '../../widgets/hue_chip.dart';
import '../../widgets/server_onboarding_dialog.dart';
import '../../widgets/storage_quota_card.dart';
import '../../widgets/hue_icons.dart';

class SettingsScreen extends StatefulWidget {
  final Future<HardwareProbeResult> Function()? probeOverride;
  final bool? isDesktopOverride;

  const SettingsScreen({super.key, this.probeOverride, this.isDesktopOverride});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _avatarBusy = false;
  HardwareProbeResult? _hardwareProbe;
  bool _probingHardware = false;
  bool? _serverReachable;
  bool _probingServer = false;
  String _probedServerUrl = '';

  bool get _showLocalAiBeta =>
      widget.isDesktopOverride ?? HardwareProbeService.isLocalAiSupported;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = context.read<AuthService>();
      final config = context.read<ServerConfig>();
      if (auth.isLoggedIn && config.hasServer) {
        auth.validateSession(config.baseUrl, dio: config.api.dio);
      }
      if (config.hasServer) {
        unawaited(_probeServer(config));
      }
      if (_showLocalAiBeta && (widget.probeOverride != null || HardwareProbeService.shouldAutoProbe)) {
        if (widget.probeOverride != null) {
          _runHardwareProbe();
        } else {
          final localAi = LocalAiController.maybeOf(context, listen: false);
          if (localAi != null) {
            unawaited(localAi.inspectDiskState());
            if (localAi.probeResult == null) {
              _runHardwareProbe();
            }
          } else {
            _runHardwareProbe();
          }
        }
      }
    });
  }

  Future<void> _runHardwareProbe() async {
    if (_probingHardware) return;
    setState(() => _probingHardware = true);
    try {
      HardwareProbeResult res;
      if (widget.probeOverride != null) {
        res = await widget.probeOverride!();
      } else {
        final localAi = LocalAiController.maybeOf(context, listen: false);
        if (localAi != null) {
          await localAi.probeHardware();
          res = localAi.probeResult ?? await HardwareProbeService.probe();
        } else {
          res = await HardwareProbeService.probe();
        }
      }
      if (mounted) {
        setState(() => _hardwareProbe = res);
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _probingHardware = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeProvider>();
    final locale = context.watch<LocaleProvider>();
    final auth = context.watch<AuthService>();
    final strings = locale.strings;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Row(children: [
          AppLogo(size: 42, borderRadius: 12, iconSize: 30, iconColor: scheme.primary),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(strings.settingsTitle, style: Theme.of(context).textTheme.headlineMedium)),
        ]),
        const SizedBox(height: AppSpacing.xl),
        if (auth.isLoggedIn) ...[
          _sectionLabel(context, strings.accountAvatarTitle),
          _buildAccountCard(context, strings, auth),
          const SizedBox(height: 20),
        ],
        _sectionLabel(context, strings.languageTitle),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'en',
                      icon: const HueIcon(HueIcons.language),
                      label: Text(strings.langEnglish),
                    ),
                    ButtonSegment(
                      value: 'vi',
                      icon: const HueIcon(HueIcons.flag),
                      label: Text(strings.langVietnamese),
                    ),
                  ],
                  selected: {locale.languageCode},
                  onSelectionChanged: (sel) {
                    locale.setLocale(sel.first);
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        _sectionLabel(context, strings.themeModeTitle),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<ThemeMode>(
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: const HueIcon(HueIcons.settingsSuggest),
                      label: Text(strings.themeSystem),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: const HueIcon(HueIcons.lightMode),
                      label: Text(strings.themeLight),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: const HueIcon(HueIcons.darkMode),
                      label: Text(strings.themeDark),
                    ),
                  ],
                  selected: {theme.mode},
                  onSelectionChanged: (selection) {
                    context.read<ThemeProvider>().setMode(selection.first);
                  },
                ),
              ],
            ),
          ),
        ),
        if (auth.isLoggedIn && auth.isStaff) ...[
          const SizedBox(height: 20),
          _buildServerSection(context, strings),
        ],
        if (_showLocalAiBeta) ...[
          const SizedBox(height: 20),
          _buildLocalAiBetaSection(context, strings),
        ],
        if (auth.isLoggedIn && auth.storageUsedBytes != null) ...[
          const SizedBox(height: 20),
          _sectionLabel(context, strings.storageTitle),
          StorageQuotaCard(
            strings: strings,
            usedBytes: auth.storageUsedBytes ?? 0,
            quotaBytes: auth.storageQuotaBytes,
          ),
        ],
        const SizedBox(height: 20),
        _sectionLabel(context, strings.projectInfoTitle),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    HueIcon(HueIcons.info, size: 20, color: scheme.primary),
                    const SizedBox(width: 8),
                    Text(strings.settingsAppInfo, style: const TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 10),
                _infoRow(context, strings.settingsName, AppConstants.appName),
                _infoRow(context, strings.versionLabel, AppConstants.appVersion),
                _infoRow(context, strings.settingsDescription, strings.appSubtitle),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildAccountCard(BuildContext context, dynamic strings, AuthService auth) {
    final scheme = Theme.of(context).colorScheme;
    final roleLabel = auth.role == 'admin'
        ? strings.adminRoleAdmin
        : auth.role == 'worker'
            ? strings.adminRoleWorker
            : strings.adminRoleUser;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final infoRow = Row(
              children: [
                AvatarView(
                  url: auth.avatar,
                  size: 56,
                  icon: auth.role == 'worker' ? HueIcons.engineering : HueIcons.accountCircle,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        auth.username ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.xl),
                      ),
                      if ((auth.email ?? '').isNotEmpty)
                        Text(
                          auth.email!,
                          style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
                        ),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(AppRadius.xs),
                            ),
                            child: Text(
                              roleLabel,
                              style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (auth.isBeta)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                              decoration: BoxDecoration(
                                color: AppTheme.goldReadable(context).withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(AppRadius.xs),
                                border: Border.all(color: AppTheme.goldReadable(context).withValues(alpha: 0.6)),
                              ),
                              child: Text(
                                strings.authBetaBadge,
                                style: TextStyle(
                                  fontSize: AppFontSize.xs,
                                  color: AppTheme.goldReadable(context),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            );
            if (!auth.isStaff) {
              return infoRow;
            }
            final avatarButton = HueButton(
              label: strings.accountAvatarChange,
              icon: HueIcons.edit,
              variant: HueButtonVariant.ghost,
              size: HueButtonSize.small,
              loading: _avatarBusy,
              onPressed: _avatarBusy ? null : () => _changeAvatar(strings, auth),
            );
            if (constraints.maxWidth < 400) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  infoRow,
                  const SizedBox(height: AppSpacing.md),
                  Align(alignment: Alignment.centerRight, child: avatarButton),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: infoRow),
                const SizedBox(width: AppSpacing.sm),
                avatarButton,
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _changeAvatar(dynamic strings, AuthService auth) async {
    if (_avatarBusy) return;
    setState(() => _avatarBusy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      final file = picked?.files.single;
      final bytes = file?.bytes;
      if (!mounted) return;
      if (file == null || bytes == null || bytes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.accountAvatarPickFail)));
        return;
      }
      final lower = file.name.toLowerCase();
      final contentType = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
      final dio = context.read<ServerConfig>().api.dio;
      final url = await AuthEndpoints(dio).uploadAvatar(
        bytes: bytes,
        filename: file.name,
        contentType: contentType,
      );
      if (!mounted) return;
      if (url.isNotEmpty) {
        AvatarView.evict(url);
        auth.setAvatar(url);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.accountAvatarUpdated)));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.accountAvatarFail)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.accountAvatarFail)));
      }
    } finally {
      if (mounted) {
        setState(() => _avatarBusy = false);
      }
    }
  }

  Color _tierStatusColor(BuildContext context, LocalAiTier tier) {
    return switch (tier) {
      LocalAiTier.optimal => AppTheme.statusReadable(context, AppStatusKind.success),
      LocalAiTier.minimum => AppTheme.statusReadable(context, AppStatusKind.info),
      LocalAiTier.cpuSlow => AppTheme.statusReadable(context, AppStatusKind.warning),
      LocalAiTier.unsupported => AppTheme.statusReadable(context, AppStatusKind.danger),
    };
  }

  String _tierText(dynamic strings, LocalAiTier tier) {
    return switch (tier) {
      LocalAiTier.optimal => strings.localAiTierOptimal,
      LocalAiTier.minimum => strings.localAiTierMinimum,
      LocalAiTier.cpuSlow => strings.localAiTierCpuSlow,
      LocalAiTier.unsupported => strings.localAiTierUnsupported,
    };
  }

  Widget _buildLocalAiBetaSection(BuildContext context, dynamic strings) {
    final scheme = Theme.of(context).colorScheme;
    final localAi = LocalAiController.maybeOf(context);
    final probe = _hardwareProbe ?? localAi?.probeResult;
    final gold = AppTheme.goldReadable(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel(context, strings.localAiSectionTitle),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    HueIcon(HueIcons.computer, size: 20, color: scheme.primary),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        strings.localAiSectionTitle,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                      decoration: BoxDecoration(
                        color: gold.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                        border: Border.all(color: gold, width: 0.8),
                      ),
                      child: Text(
                        strings.localAiBetaBadge,
                        style: TextStyle(
                          color: gold,
                          fontSize: AppFontSize.xs,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  strings.localAiBetaNotice,
                  style: TextStyle(fontSize: AppFontSize.sm, color: scheme.onSurfaceVariant),
                ),
                if (localAi != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    strings.localAiModeTitle,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: AppFontSize.sm),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      HueChip(
                        label: strings.localAiModeRemote,
                        icon: HueIcons.cloud,
                        selected: localAi.mode == MusicBackendKind.remoteServer,
                        onTap: () => unawaited(localAi.setMode(MusicBackendKind.remoteServer)),
                      ),
                      Opacity(
                        opacity: localAi.canUseLocalAi ? 1.0 : 0.55,
                        child: HueChip(
                          label: strings.localAiModeLocal,
                          icon: HueIcons.smartphone,
                          selected: localAi.mode == MusicBackendKind.localOnDevice,
                          onTap: localAi.canUseLocalAi
                              ? () => unawaited(localAi.setMode(MusicBackendKind.localOnDevice))
                              : null,
                        ),
                      ),
                    ],
                  ),
                  if (!localAi.canUseLocalAi) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppTheme.statusReadable(context, AppStatusKind.warning).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                        border: Border.all(
                          color: AppTheme.statusReadable(context, AppStatusKind.warning).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        strings.localAiPlatformSupportNotice,
                        style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurface),
                      ),
                    ),
                  ],
                ],
                if (probe != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Builder(
                    builder: (ctx) {
                      final statusColor = _tierStatusColor(ctx, probe.tier);
                      final gpuText = probe.gpuName.isNotEmpty
                          ? (probe.vramGb != null && probe.vramGb! > 0
                              ? '${probe.gpuName} (${probe.vramGb!.toStringAsFixed(1)} GB)'
                              : probe.gpuName)
                          : strings.localAiVramUnknown;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              border: Border.all(color: statusColor.withValues(alpha: 0.45)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                HueIcon(HueIcons.memory, size: 18, color: statusColor, decorative: true),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _tierText(strings, probe.tier),
                                        style: TextStyle(
                                          color: statusColor,
                                          fontWeight: FontWeight.w600,
                                          fontSize: AppFontSize.sm,
                                        ),
                                      ),
                                      if (probe.recommendedQuant.isNotEmpty) ...[
                                        const SizedBox(height: AppSpacing.xs),
                                        Text(
                                          strings.localAiTierRecommendation(
                                            probe.recommendedQuant,
                                            probe.estimatedDownloadGb,
                                          ),
                                          style: TextStyle(
                                            color: scheme.onSurface,
                                            fontSize: AppFontSize.xs,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          _infoRow(
                            context,
                            strings.localAiChipLabel,
                            probe.cpuModel.isNotEmpty ? probe.cpuModel : probe.arch,
                          ),
                          _infoRow(context, strings.localAiGpuLabel, gpuText),
                          _infoRow(
                            context,
                            strings.localAiRamLabel,
                            '${probe.ramGb.toStringAsFixed(1)} GB',
                          ),
                          if ((probe.availableMemoryMb ?? 0) > 0)
                            _infoRow(
                              context,
                              strings.localAiAvailMemLabel,
                              '${probe.availableMemoryMb!.toStringAsFixed(0)} MB',
                            ),
                          _infoRow(
                            context,
                            strings.localAiDiskLabel,
                            '${probe.freeDiskGb.toStringAsFixed(1)} GB',
                          ),
                          _infoRow(
                            context,
                            strings.localAiEngineStatusLabel,
                            probe.nativeEngineAvailable
                                ? (probe.backendName.isNotEmpty
                                    ? '${strings.localAiEngineReady} (${probe.backendName})'
                                    : strings.localAiEngineReady)
                                : strings.localAiEngineMissing,
                          ),
                          if (probe.reasons.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xs),
                            for (final code in probe.reasons)
                              Padding(
                                padding: const EdgeInsets.only(top: AppSpacing.xs),
                                child: Text(
                                  '- ${strings.localAiReasonLabel(code)}',
                                  style: TextStyle(
                                    fontSize: AppFontSize.xs,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      );
                    },
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                HueButton(
                  label: _probingHardware ? strings.localAiChecking : strings.localAiCheckHardwareBtn,
                  icon: HueIcons.memory,
                  variant: HueButtonVariant.gold,
                  size: HueButtonSize.small,
                  loading: _probingHardware,
                  onPressed: _probingHardware ? null : _runHardwareProbe,
                ),
                if (localAi != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  _buildHuggingFaceModelManager(context, strings, localAi, probe?.recommendedBundleId ?? ''),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHuggingFaceModelManager(
    BuildContext context,
    dynamic strings,
    LocalAiController localAi,
    String recommendedBundleId,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final gold = AppTheme.goldReadable(context);
    final successColor = AppTheme.statusReadable(context, AppStatusKind.success);
    final warnColor = AppTheme.statusReadable(context, AppStatusKind.warning);
    final usedGb = localAi.totalDiskUsedBytes / (1024 * 1024 * 1024);
    final bundles = localAi.manifest.bundles;
    final dl = localAi.activeDownload;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            HueIcon(HueIcons.storage, size: 18, color: scheme.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                strings.localAiHfSectionTitle,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: AppFontSize.md),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          strings.localAiWifiNotice,
          style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              strings.localAiDiskUsedLabel(usedGb),
              style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
            ),
            HueButton(
              label: strings.localAiHfRefreshBtn,
              icon: HueIcons.refresh,
              variant: HueButtonVariant.ghost,
              size: HueButtonSize.small,
              loading: localAi.refreshingManifest,
              onPressed: localAi.refreshingManifest ? null : () => unawaited(localAi.refreshManifest()),
            ),
          ],
        ),
        if (localAi.lastError != null && localAi.lastError!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          ErrorPanel(message: strings.localAiErrorText(localAi.lastError!)),
        ],
        const SizedBox(height: AppSpacing.sm),
        for (final LocalBundleSpec bundle in bundles)
          _buildBundleCard(
            context: context,
            strings: strings,
            localAi: localAi,
            bundle: bundle,
            showModelFamily: localAi.availableModelIds.length > 1,
            status: localAi.bundleStatuses[bundle.id],
            isRecommended: bundle.id == recommendedBundleId,
            isSelected: bundle.id == localAi.selectedBundleId,
            activeProgress: (localAi.downloading && dl?.bundleId == bundle.id) ? dl : null,
            gold: gold,
            successColor: successColor,
            warnColor: warnColor,
          ),
      ],
    );
  }

  Future<void> _startBundleDownload(
    BuildContext context,
    dynamic strings,
    LocalAiController localAi,
    LocalBundleSpec bundle,
  ) async {
    final cellular = await ConnectivityGuard.instance.isCellular;
    if (cellular && context.mounted) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(strings.localAiCellularTitle),
          content: Text(strings.localAiCellularConfirm(bundle.totalGib)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(strings.cancelBtn),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(strings.localAiCellularContinueBtn),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await localAi.downloadBundle(bundle.id);
  }

  String _formatEta(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final rem = s % 60;
    if (h > 0) {
      return '${h}h${m.toString().padLeft(2, '0')}m';
    }
    return '${m.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
  }

  Widget _buildBundleCard({
    required BuildContext context,
    required dynamic strings,
    required LocalAiController localAi,
    required LocalBundleSpec bundle,
    bool showModelFamily = false,
    required LocalBundleStatus? status,
    required bool isRecommended,
    required bool isSelected,
    required LocalDownloadProgress? activeProgress,
    required Color gold,
    required Color successColor,
    required Color warnColor,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final state = status?.state ?? LocalBundleInstallState.notInstalled;
    final isInstalled = state == LocalBundleInstallState.installed;
    final isPartial = state == LocalBundleInstallState.partial;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(
          color: isSelected
              ? gold
              : (isRecommended ? gold.withValues(alpha: 0.55) : scheme.outlineVariant),
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                strings.localAiBundleTitle(bundle.id, bundle.quant),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: AppFontSize.sm,
                  color: scheme.onSurface,
                ),
              ),
              Text(
                '${bundle.totalGib.toStringAsFixed(2)} GiB',
                style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
              ),
              if (isRecommended)
                _miniTag(context, strings.localAiRecommendedBadge, gold),
              if (isInstalled)
                _miniTag(context, strings.localAiInstalledBadge, successColor),
              if (isPartial && activeProgress == null)
                _miniTag(context, strings.localAiPartialBadge, warnColor),
              if (isSelected && isInstalled)
                _miniTag(context, strings.localAiActiveBadge, scheme.primary),
              if (showModelFamily)
                _miniTag(context, bundle.modelName, scheme.secondary),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            strings.localAiBundleDesc(bundle.id),
            style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
          ),
          if (activeProgress != null) ...[
            const SizedBox(height: AppSpacing.sm),
            LinearProgressIndicator(
              value: activeProgress.verifyingChecksum && activeProgress.verifyFraction > 0
                  ? activeProgress.verifyFraction
                  : activeProgress.fraction,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              activeProgress.verifyingChecksum
                  ? (activeProgress.verifyFraction > 0
                      ? strings.localAiVerifyingShaProgress(
                          (activeProgress.verifyFraction * 100).round(),
                        )
                      : strings.localAiVerifyingSha)
                  : strings.localAiDownloadProgressText(
                      activeProgress.currentFileName,
                      activeProgress.fileIndex,
                      activeProgress.fileCount,
                      activeProgress.bytesReceived / (1024 * 1024),
                      activeProgress.bytesTotal / (1024 * 1024),
                    ),
              style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
            ),
            if (!activeProgress.verifyingChecksum && activeProgress.bytesPerSecond > 1024)
              Text(
                strings.localAiDownloadSpeedMeta(
                  activeProgress.bytesPerSecond / (1024 * 1024),
                  activeProgress.etaSeconds != null ? _formatEta(activeProgress.etaSeconds!) : '',
                ),
                style: TextStyle(fontSize: AppFontSize.xs, color: scheme.onSurfaceVariant),
              ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              if (activeProgress != null)
                HueButton(
                  label: strings.cancelBtn,
                  icon: HueIcons.close,
                  variant: HueButtonVariant.ghost,
                  size: HueButtonSize.small,
                  onPressed: localAi.cancelDownload,
                )
              else if (!isInstalled)
                HueButton(
                  label: isPartial ? strings.localAiResumeBtn : strings.localAiDownloadBtn,
                  icon: HueIcons.download,
                  variant: isRecommended ? HueButtonVariant.primary : HueButtonVariant.gold,
                  size: HueButtonSize.small,
                  onPressed: (localAi.downloading || !localAi.canUseLocalAi)
                      ? null
                      : () => unawaited(_startBundleDownload(context, strings, localAi, bundle)),
                ),
              if (isInstalled && !isSelected)
                HueButton(
                  label: strings.localAiUseBtn,
                  icon: HueIcons.checkCircle,
                  variant: HueButtonVariant.gold,
                  size: HueButtonSize.small,
                  onPressed: localAi.canUseLocalAi
                      ? () => unawaited(localAi.selectBundle(bundle.id))
                      : null,
                ),
              if ((isInstalled || isPartial) && activeProgress == null)
                HueButton(
                  label: strings.localAiDeleteBtn,
                  icon: HueIcons.delete,
                  variant: HueButtonVariant.ghost,
                  size: HueButtonSize.small,
                  onPressed: localAi.downloading
                      ? null
                      : () => unawaited(_confirmDeleteBundle(context, strings, localAi, bundle)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteBundle(
    BuildContext context,
    dynamic strings,
    LocalAiController localAi,
    LocalBundleSpec bundle,
  ) async {
    final name = strings.localAiBundleTitle(bundle.id, bundle.quant);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.localAiDeleteBundleTitle),
        content: Text(strings.localAiDeleteBundleConfirm(name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.cancelBtn),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.deleteBtn),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await localAi.deleteBundle(bundle.id);
    }
  }

  Widget _miniTag(BuildContext context, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadius.xs),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: AppFontSize.xs,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Future<void> _probeServer(ServerConfig server) async {
    final target = server.baseUrl;
    if (target.isEmpty) {
      if (mounted) {
        setState(() {
          _probedServerUrl = '';
          _serverReachable = null;
          _probingServer = false;
        });
      }
      return;
    }
    setState(() {
      _probingServer = true;
      _probedServerUrl = target;
    });
    bool ok = false;
    try {
      final res = await server.api.dio.get(
        '/health',
        options: Options(
          extra: const {'__retry': 99},
          sendTimeout: const Duration(seconds: 3),
          receiveTimeout: const Duration(seconds: 3),
        ),
      );
      ok = res.statusCode == 200;
    } catch (_) {
      ok = false;
    }
    if (!mounted || server.baseUrl != target || _probedServerUrl != target) return;
    setState(() {
      _probingServer = false;
      _serverReachable = ok;
    });
  }

  Widget _buildServerSection(BuildContext context, dynamic strings) {
    final scheme = Theme.of(context).colorScheme;
    final server = context.watch<ServerConfig>();
    if (server.hasServer && _probedServerUrl != server.baseUrl && !_probingServer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && server.baseUrl != _probedServerUrl) {
          unawaited(_probeServer(server));
        }
      });
    }
    final Color dotColor;
    final String statusText;
    if (!server.hasServer) {
      dotColor = AppTheme.statusReadable(context, AppStatusKind.danger);
      statusText = strings.serverNotConfigured;
    } else if (_probingServer) {
      dotColor = AppTheme.goldReadable(context);
      statusText = strings.serverChecking;
    } else if (_serverReachable == true) {
      dotColor = AppTheme.emeraldReadable(context);
      statusText = strings.serverConnected;
    } else {
      dotColor = AppTheme.statusReadable(context, AppStatusKind.danger);
      statusText = strings.serverUnreachable;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel(context, strings.serverSectionTitle),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    HueIcon(HueIcons.dns, size: 20, color: scheme.primary),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        statusText,
                        key: const Key('settings-server-status'),
                        style: TextStyle(
                          fontSize: AppFontSize.sm,
                          fontWeight: FontWeight.w600,
                          color: dotColor,
                        ),
                      ),
                    ),
                    Container(
                      key: const Key('settings-server-dot'),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dotColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _infoRow(
                  context,
                  strings.onboardingUrlLabel,
                  server.hasServer ? server.baseUrl : '—',
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    HueButton(
                      label: strings.serverChangeAction,
                      variant: HueButtonVariant.gold,
                      icon: HueIcons.edit,
                      size: HueButtonSize.small,
                      onPressed: () async {
                        final cfg = context.read<ServerConfig>();
                        final changed = await showDialog<bool>(
                          context: context,
                          builder: (_) => const ServerOnboardingDialog(),
                        );
                        if (changed == true && mounted) {
                          unawaited(_probeServer(cfg));
                        }
                      },
                    ),
                    if (server.hasServer)
                      OutlinedButton.icon(
                        key: const Key('settings-server-check-btn'),
                        onPressed: _probingServer ? null : () => unawaited(_probeServer(server)),
                        icon: const HueIcon(HueIcons.refresh, size: 16, decorative: true),
                        label: Text(strings.serverCheckBtn),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xs, 0, AppSpacing.xs, AppSpacing.sm),
      child: Text(
        text,
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }

  Widget _infoRow(BuildContext context, String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}
