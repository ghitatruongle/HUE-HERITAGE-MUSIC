import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../api/endpoints/auth_endpoints.dart';
import '../../services/admin_reauth.dart';
import '../../services/auth_service.dart';
import '../../services/clipboard_helper.dart';
import '../../core/theme/app_theme.dart';
import '../../services/locale_provider.dart';
import '../../core/query_epoch.dart';
import '../../services/server_config.dart';
import '../../widgets/avatar_view.dart';
import '../../widgets/error_panel.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/hue_icons.dart';
import '../../widgets/skeleton_loader.dart';

class AccountManagerSection extends StatefulWidget {
  const AccountManagerSection({super.key});

  @override
  State<AccountManagerSection> createState() => _AccountManagerSectionState();
}

class _AccountManagerSectionState extends State<AccountManagerSection> {
  final TextEditingController _searchCtrl = TextEditingController();
  final List<AccountEntry> _accounts = [];
  final Set<String> _busyIds = {};
  String _betaFilter = 'all';
  String _query = '';
  int _total = 0;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasError = false;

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

  final QueryEpoch _queryEpoch = QueryEpoch();

  Future<void> _reload() async {
    final epoch = _queryEpoch.next();
    setState(() {
      _loading = true;
      _hasError = false;
    });
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final page = await AuthEndpoints(dio).listAccounts(beta: _betaFilter, q: _query);
      if (!mounted || !_queryEpoch.isCurrent(epoch)) return;
      setState(() {
        _accounts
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
    if (_loadingMore || _accounts.length >= _total) return;
    setState(() => _loadingMore = true);
    final epoch = _queryEpoch.value;
    try {
      final dio = context.read<ServerConfig>().api.dio;
      final page = await AuthEndpoints(dio).listAccounts(offset: _accounts.length, beta: _betaFilter, q: _query);
      if (!mounted || !_queryEpoch.isCurrent(epoch)) return;
      final known = _accounts.map((e) => e.id).toSet();
      setState(() {
        for (final acc in page.items) {
          if (!known.contains(acc.id)) _accounts.add(acc);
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

  void _replaceLocal(AccountEntry updated) {
    final idx = _accounts.indexWhere((e) => e.id == updated.id);
    if (idx >= 0 && mounted) {
      setState(() => _accounts[idx] = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final viewerWorker = context.watch<AuthService>().role == 'worker';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            HueIcon(HueIcons.manageAccounts, size: 18, color: AppTheme.statusReadable(context, AppStatusKind.warning)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${strings.accountManagerTitle} ($_total)',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: AppFontSize.lg),
              ),
            ),
            IconButton(
              tooltip: strings.adminRefresh,
              onPressed: _loading ? null : _reload,
              icon: const HueIcon(HueIcons.refresh, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          viewerWorker ? strings.accountManagerHintWorker : strings.accountManagerHint,
          style: TextStyle(fontSize: AppFontSize.sm, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            hintText: strings.accountSearchHint,
            isDense: true,
            border: const OutlineInputBorder(),
            prefixIcon: const HueIcon(HueIcons.search, size: 18),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const HueIcon(HueIcons.close, size: 16),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                      _reload();
                    },
                  )
                : IconButton(
                    icon: const HueIcon(HueIcons.search, size: 16),
                    onPressed: () {
                      setState(() => _query = _searchCtrl.text.trim());
                      _reload();
                    },
                  ),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (v) {
            setState(() => _query = v.trim());
            _reload();
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final item in <(String, String)>[
              ('all', strings.accountBetaFilterAll),
              ('beta', strings.accountBetaFilterOnly),
              ('non_beta', strings.accountBetaFilterNone),
            ])
              ChoiceChip(
                label: Text(item.$2),
                selected: _betaFilter == item.$1,
                onSelected: (_) {
                  if (_betaFilter == item.$1) return;
                  setState(() => _betaFilter = item.$1);
                  _reload();
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_loading && _accounts.isEmpty)
          const Column(
            children: [
              SkeletonLoader(height: 68),
              SkeletonLoader(height: 68),
              SkeletonLoader(height: 68),
            ],
          )
        else if (_hasError && _accounts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: ErrorPanel(message: strings.accountManagerLoadFail, onRetry: _loading ? null : _reload),
          )
        else ...[
          if (_hasError)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: ErrorPanel(message: strings.accountManagerLoadFail, onRetry: _loading ? null : _reload),
            ),
          if (_accounts.isEmpty)
            EmptyState(icon: HueIcons.accountCircle, title: strings.accountEmpty),
          for (final acc in _accounts)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Card(
                margin: EdgeInsets.zero,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final info = Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: AppSpacing.md, right: AppSpacing.sm),
                          child: AvatarView(
                            url: acc.avatar,
                            size: 36,
                            icon: acc.role == 'admin'
                                ? HueIcons.adminPanel
                                : (acc.role == 'worker' ? HueIcons.engineering : HueIcons.person),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 2,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(acc.username, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: AppFontSize.md)),
                                    if (acc.role == 'admin')
                                      HueIcon(HueIcons.adminPanel, size: 13, color: AppTheme.statusReadable(context, AppStatusKind.warning))
                                    else if (acc.role == 'worker')
                                      HueIcon(HueIcons.engineering, size: 13, color: AppTheme.statusReadable(context, AppStatusKind.info))
                                    else
                                      HueIcon(HueIcons.person, size: 13, color: AppTheme.statusReadable(context, AppStatusKind.info)),
                                    if (acc.isBeta)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 0),
                                        decoration: BoxDecoration(
                                          color: AppTheme.goldReadable(context).withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(AppRadius.xs),
                                          border: Border.all(
                                            color: AppTheme.goldReadable(context).withValues(alpha: 0.6),
                                          ),
                                        ),
                                        child: Text(
                                          strings.authBetaBadge,
                                          style: TextStyle(
                                            fontSize: AppFontSize.xs,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.goldReadable(context),
                                          ),
                                        ),
                                      ),
                                    if (!acc.active)
                                      HueIcon(HueIcons.block, size: 13, color: AppTheme.statusReadable(context, AppStatusKind.danger)),
                                  ],
                                ),
                                if (acc.email.isNotEmpty)
                                  Text(
                                    acc.email,
                                    softWrap: true,
                                    style: TextStyle(fontSize: AppFontSize.sm, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                    final rowBusy = _busyIds.contains(acc.id);
                    if (viewerWorker) {
                      if (acc.role != 'user') {
                        return info;
                      }
                      final betaBtn = IconButton(
                        icon: HueIcon(
                          acc.isBeta ? HueIcons.verified : HueIcons.workspacePremium,
                          size: 16,
                          color: acc.isBeta
                              ? AppTheme.goldReadable(context)
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        tooltip: acc.isBeta ? strings.accountRevokeBeta : strings.accountGrantBeta,
                        onPressed: rowBusy ? null : () => _toggleAccountBeta(acc, viewerWorker: true),
                      );
                      return Row(
                        children: [
                          Expanded(child: info),
                          betaBtn,
                        ],
                      );
                    }
                    final controls = <Widget>[
                      if (acc.role == 'user')
                        IconButton(
                          icon: HueIcon(
                            acc.isBeta ? HueIcons.verified : HueIcons.workspacePremium,
                            size: 16,
                            color: acc.isBeta
                                ? AppTheme.goldReadable(context)
                                : Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          tooltip: acc.isBeta ? strings.accountRevokeBeta : strings.accountGrantBeta,
                          onPressed: rowBusy ? null : () => _toggleAccountBeta(acc, viewerWorker: false),
                        ),
                      IconButton(
                        icon: HueIcon(
                          acc.role == 'worker' ? HueIcons.person : HueIcons.engineering,
                          size: 16,
                          color: acc.role == 'admin'
                              ? null
                              : AppTheme.statusReadable(
                                  context,
                                  acc.role == 'worker' ? AppStatusKind.info : AppStatusKind.warning,
                                ),
                        ),
                        tooltip: acc.role == 'worker' ? strings.accountRevokeWorker : strings.accountMakeWorker,
                        onPressed: acc.role == 'admin' || rowBusy ? null : () => _toggleAccountRole(acc),
                      ),
                      IconButton(
                        icon: const HueIcon(HueIcons.vpnKey, size: 16),
                        tooltip: strings.accountResetPassword,
                        onPressed: rowBusy ? null : () => _resetAccountPassword(acc),
                      ),
                      IconButton(
                        icon: HueIcon(HueIcons.personRemove, size: 16, color: AppTheme.statusReadable(context, AppStatusKind.danger)),
                        tooltip: strings.accountDeleteTitle,
                        onPressed: acc.role == 'admin' || rowBusy ? null : () => _deleteAccount(acc),
                      ),
                      Switch(
                        value: acc.active,
                        onChanged: acc.role == 'admin' || rowBusy ? null : (v) => _toggleAccountActive(acc, v),
                      ),
                    ];
                    if (constraints.maxWidth < 460) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          info,
                          Padding(
                            padding: const EdgeInsets.only(right: AppSpacing.sm, bottom: AppSpacing.xs),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Wrap(
                                spacing: AppSpacing.xs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: controls,
                              ),
                            ),
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: info),
                        ...controls,
                      ],
                    );
                  },
                ),
              ),
            ),
          if (_accounts.length < _total)
            Padding(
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
            ),
        ],
      ],
    );
  }

  Future<void> _deleteAccount(AccountEntry acc) async {
    if (_busyIds.contains(acc.id)) return;
    setState(() => _busyIds.add(acc.id));
    final strings = context.read<LocaleProvider>().strings;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(strings.accountDeleteTitle),
          content: Text('${strings.accountDeleteConfirm}: ${acc.username}? ${strings.accountDeleteIrreversible}'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(strings.closeBtn)),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(strings.commonOk),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final dio = context.read<ServerConfig>().api.dio;
      await runWithAdminReauth(context, () => AuthEndpoints(dio).deleteAccount(acc.id));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${strings.accountDeleted}: ${acc.username}')),
      );
      setState(() {
        _accounts.removeWhere((e) => e.id == acc.id);
        _total = _total > 0 ? _total - 1 : 0;
      });
    } on AdminReauthCancelled {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.adminReauthCancelled)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(acc.id));
    }
  }

  Future<void> _toggleAccountActive(AccountEntry acc, bool active) async {
    if (_busyIds.contains(acc.id)) return;
    setState(() => _busyIds.add(acc.id));
    final strings = context.read<LocaleProvider>().strings;
    try {
      final dio = context.read<ServerConfig>().api.dio;
      await runWithAdminReauth(context, () => AuthEndpoints(dio).setAccountActive(acc.id, active));
      if (!mounted) return;
      _replaceLocal(AccountEntry(
        id: acc.id,
        username: acc.username,
        email: acc.email,
        role: acc.role,
        isBeta: acc.isBeta,
        betaSource: acc.betaSource,
        active: active,
        mustChangePassword: acc.mustChangePassword,
        avatar: acc.avatar,
      ));
    } on AdminReauthCancelled {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.adminReauthCancelled)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(acc.id));
    }
  }

  Future<void> _toggleAccountBeta(AccountEntry acc, {required bool viewerWorker}) async {
    if (_busyIds.contains(acc.id) || acc.role != 'user') return;
    setState(() => _busyIds.add(acc.id));
    final strings = context.read<LocaleProvider>().strings;
    final targetBeta = !acc.isBeta;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(targetBeta ? strings.accountGrantBeta : strings.accountRevokeBeta),
          content: Text(
            '${targetBeta ? strings.accountBetaGrantConfirm : strings.accountBetaRevokeConfirm}: ${acc.username}?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(strings.closeBtn)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(strings.commonOk)),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final dio = context.read<ServerConfig>().api.dio;
      final res = viewerWorker
          ? await AuthEndpoints(dio).setAccountBeta(acc.id, targetBeta)
          : await runWithAdminReauth(
              context,
              () => AuthEndpoints(dio).setAccountBeta(acc.id, targetBeta),
            );
      if (!mounted) return;
      final nextBeta = res['is_beta'] == true;
      final nextSource = res['beta_source']?.toString() ?? acc.betaSource;
      _replaceLocal(AccountEntry(
        id: acc.id,
        username: acc.username,
        email: acc.email,
        role: acc.role,
        isBeta: nextBeta,
        betaSource: nextSource,
        active: acc.active,
        mustChangePassword: acc.mustChangePassword,
        avatar: acc.avatar,
      ));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${strings.accountBetaUpdated}: ${acc.username} (${nextBeta ? strings.authBetaBadge : strings.adminRoleUser})',
          ),
        ),
      );
    } on AdminReauthCancelled {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.adminReauthCancelled)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(acc.id));
    }
  }

  Future<void> _toggleAccountRole(AccountEntry acc) async {
    if (_busyIds.contains(acc.id) || acc.role == 'admin') return;
    setState(() => _busyIds.add(acc.id));
    final strings = context.read<LocaleProvider>().strings;
    final targetRole = acc.role == 'worker' ? 'user' : 'worker';
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(strings.accountRoleChangeTitle),
          content: Text(
            '${targetRole == 'worker' ? strings.accountRolePromoteConfirm : strings.accountRoleDemoteConfirm}: ${acc.username}?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(strings.closeBtn)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(strings.commonOk)),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final dio = context.read<ServerConfig>().api.dio;
      final updatedRole = await runWithAdminReauth(
        context,
        () => AuthEndpoints(dio).setAccountRole(acc.id, targetRole),
      );
      if (!mounted) return;
      _replaceLocal(AccountEntry(
        id: acc.id,
        username: acc.username,
        email: acc.email,
        role: updatedRole,
        isBeta: acc.isBeta,
        betaSource: acc.betaSource,
        active: acc.active,
        mustChangePassword: acc.mustChangePassword,
        avatar: acc.avatar,
      ));
      final roleLabel = updatedRole == 'worker' ? strings.adminRoleWorker : strings.adminRoleUser;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${strings.accountRoleUpdated}: ${acc.username} ($roleLabel)')),
      );
    } on AdminReauthCancelled {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.adminReauthCancelled)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(acc.id));
    }
  }

  Future<void> _resetAccountPassword(AccountEntry acc) async {
    if (_busyIds.contains(acc.id)) return;
    setState(() => _busyIds.add(acc.id));
    final strings = context.read<LocaleProvider>().strings;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(strings.accountResetPassword),
          content: Text('${strings.accountResetConfirm}: ${acc.username}?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(strings.closeBtn)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(strings.commonOk)),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final dio = context.read<ServerConfig>().api.dio;
      final temp = await runWithAdminReauth(context, () => AuthEndpoints(dio).resetAccountPassword(acc.id));
      final copied = await copyText(temp);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 10),
          content: Text(
            '${strings.accountTempPassword}: $temp${copied ? ' (${strings.authInviteCopied.toLowerCase()})' : ''}',
          ),
        ),
      );
    } on AdminReauthCancelled {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.adminReauthCancelled)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiClient.describe(e))));
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(acc.id));
    }
  }
}
