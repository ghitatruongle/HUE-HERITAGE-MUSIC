import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../services/locale_provider.dart';
import 'hue_icons.dart';

class MaintenanceBanner extends StatelessWidget {
  final String? featureName;
  final VoidCallback? onRefresh;

  const MaintenanceBanner({
    super.key,
    this.featureName,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final scheme = Theme.of(context).colorScheme;
    final warningColor = AppTheme.statusReadable(context, AppStatusKind.warning);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Card(
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              side: BorderSide(color: warningColor.withValues(alpha: 0.4)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: BoxDecoration(
                      color: warningColor.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: HueIcon(
                      HueIcons.build,
                      size: 32,
                      color: warningColor,
                      decorative: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    strings.featureMaintenanceTitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                  ),
                  if (featureName != null && featureName!.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      featureName!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: AppFontSize.sm,
                        fontWeight: FontWeight.w600,
                        color: warningColor,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    strings.featureMaintenanceBody,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.45,
                        ),
                  ),
                  if (onRefresh != null) ...[
                    const SizedBox(height: AppSpacing.lg),
                    OutlinedButton.icon(
                      onPressed: onRefresh,
                      icon: const HueIcon(HueIcons.refresh, size: 18, decorative: true),
                      label: Text(strings.featureMaintenanceCheckBtn),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
