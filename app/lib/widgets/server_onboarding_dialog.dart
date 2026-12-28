import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'package:provider/provider.dart';

import '../services/locale_provider.dart';
import '../services/server_config.dart';

class ServerOnboardingDialog extends StatefulWidget {
  static bool dismissedThisSession = false;

  const ServerOnboardingDialog({super.key});

  @override
  State<ServerOnboardingDialog> createState() => _ServerOnboardingDialogState();
}

class _ServerOnboardingDialogState extends State<ServerOnboardingDialog> {
  final _ctrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_saving) return;
    final strings = context.read<LocaleProvider>().strings;
    final url = _ctrl.text.trim();
    if (url.isEmpty) {
      setState(() => _error = strings.onboardingEnterUrl);
      return;
    }
    if (ServerConfig.normalize(url).isEmpty) {
      setState(() => _error = strings.onboardingInvalidUrl);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await context.read<ServerConfig>().saveServerUrl(url);
      if (!mounted) return;
      if (!saved) {
        setState(() => _error = strings.onboardingInvalidUrl);
        return;
      }
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _error = strings.onboardingSaveFail);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    return AlertDialog(
      title: Text(strings.onboardingTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings.onboardingHint, style: const TextStyle(fontSize: AppFontSize.sm)),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            enabled: !_saving,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: strings.onboardingUrlLabel,
              hintText: 'http://192.0.2.10:8000',
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _connect(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: AppTheme.statusReadable(context, AppStatusKind.danger), fontSize: AppFontSize.sm)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving
              ? null
              : () {
                  ServerOnboardingDialog.dismissedThisSession = true;
                  Navigator.of(context).pop(false);
                },
          child: Text(strings.onboardingLater),
        ),
        FilledButton(
          onPressed: _saving ? null : _connect,
          child: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(strings.onboardingConnect),
        ),
      ],
    );
  }
}
