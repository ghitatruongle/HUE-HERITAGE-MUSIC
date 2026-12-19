import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../services/locale_provider.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/feature_header.dart';
import '../../widgets/hue_icons.dart';

class ProjectInfoScreen extends StatelessWidget {
  final ValueChanged<String>? onSelectKey;

  const ProjectInfoScreen({super.key, this.onSelectKey});

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<LocaleProvider>().strings;
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.surface,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
          final scaledWidth = bounds.maxWidth / textScale;
          final pad = bounds.maxWidth >= AppBreakpoints.wide ? AppSpacing.xxl : AppSpacing.lg;
          final twoColFeatures = scaledWidth >= 680;
          final purposes = _purposeItems(strings);
          final features = _featureItems(strings);

          return SingleChildScrollView(
            key: const PageStorageKey('project-info-scroll'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FeatureHeader(
                  title: strings.navInfo,
                  subtitle: strings.infoSubtitle,
                  icon: HueIcons.info,
                ),
                Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(pad, AppSpacing.lg, pad, AppSpacing.xxl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _OverviewCard(strings: strings),
                          const SizedBox(height: AppSpacing.xl),
                          _SectionHeading(label: strings.infoPurposeHeading),
                          const SizedBox(height: AppSpacing.sm),
                          _PurposeCard(items: purposes),
                          const SizedBox(height: AppSpacing.xl),
                          _SectionHeading(label: strings.infoFeaturesHeading),
                          const SizedBox(height: AppSpacing.sm),
                          _FeaturesGrid(
                            items: features,
                            columns: twoColFeatures ? 2 : 1,
                            onSelectKey: onSelectKey,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<_InfoRowData> _purposeItems(AppStrings strings) => [
        _InfoRowData(
          icon: HueIcons.verified,
          title: strings.infoPurposePreserveTitle,
          description: strings.infoPurposePreserveDesc,
        ),
        _InfoRowData(
          icon: HueIcons.school,
          title: strings.infoPurposeLearnTitle,
          description: strings.infoPurposeLearnDesc,
        ),
        _InfoRowData(
          icon: HueIcons.autoAwesome,
          title: strings.infoPurposeCreateTitle,
          description: strings.infoPurposeCreateDesc,
        ),
      ];

  List<_InfoRowData> _featureItems(AppStrings strings) => [
        _InfoRowData(
          keyName: 'about',
          icon: HueIcons.menuBook,
          title: strings.navAbout,
          description: strings.infoFeatureAboutDesc,
        ),
        _InfoRowData(
          keyName: 'heritage',
          icon: HueIcons.libraryMusic,
          title: strings.navHeritage,
          description: strings.infoFeatureHeritageDesc,
        ),
        _InfoRowData(
          keyName: 'learning',
          icon: HueIcons.mic,
          title: strings.navLearning,
          description: strings.infoFeatureLearningDesc,
        ),
        _InfoRowData(
          keyName: 'analysis',
          icon: HueIcons.queryStats,
          title: strings.infoFeatureAnalysisTitle,
          description: strings.infoFeatureAnalysisDesc,
        ),
        _InfoRowData(
          keyName: 'creation',
          icon: HueIcons.autoAwesome,
          title: strings.navCreation,
          description: strings.infoFeatureCreationDesc,
        ),
        _InfoRowData(
          keyName: 'restoration',
          icon: HueIcons.healing,
          title: strings.navRestoration,
          description: strings.infoFeatureRestorationDesc,
        ),
      ];
}

class _InfoRowData {
  final String? keyName;
  final IconData icon;
  final String title;
  final String description;

  const _InfoRowData({
    this.keyName,
    required this.icon,
    required this.title,
    required this.description,
  });
}

class _SectionHeading extends StatelessWidget {
  final String label;

  const _SectionHeading({required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      label.toUpperCase(),
      style: TextStyle(
        fontSize: AppFontSize.sm,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}

class _OverviewCard extends StatelessWidget {
  final AppStrings strings;

  const _OverviewCard({required this.strings});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: scheme.outline),
                ),
                child: AppLogo(
                  size: 48,
                  borderRadius: AppRadius.md,
                  iconSize: 24,
                  iconColor: scheme.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppConstants.appName,
                      style: TextStyle(
                        fontFamily: AppTheme.displayFontFamily,
                        fontFamilyFallback: const [AppTheme.bodyFontFamily],
                        fontSize: AppFontSize.heading,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: isDark ? 0.22 : 0.12),
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                          ),
                          child: Text(
                            strings.infoVersionBadge(AppConstants.appVersion),
                            style: TextStyle(
                              fontSize: AppFontSize.xs,
                              fontWeight: FontWeight.w700,
                              color: isDark ? AppTheme.primaryPurpleGlow : AppTheme.primaryPurple,
                            ),
                          ),
                        ),
                        Text(
                          strings.infoOverviewHeading,
                          style: TextStyle(
                            fontSize: AppFontSize.sm,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            strings.infoOverviewBody,
            style: TextStyle(
              fontSize: AppFontSize.lg,
              height: 1.5,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _PurposeCard extends StatelessWidget {
  final List<_InfoRowData> items;

  const _PurposeCard({required this.items});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, color: scheme.outline),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: isDark ? 0.20 : 0.10),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: HueIcon(
                      items[i].icon,
                      size: 20,
                      color: isDark ? AppTheme.primaryPurpleGlow : AppTheme.primaryPurple,
                      decorative: true,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items[i].title,
                          style: TextStyle(
                            fontSize: AppFontSize.xl,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          items[i].description,
                          style: TextStyle(
                            fontSize: AppFontSize.md,
                            height: 1.45,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FeaturesGrid extends StatelessWidget {
  final List<_InfoRowData> items;
  final int columns;
  final ValueChanged<String>? onSelectKey;

  const _FeaturesGrid({
    required this.items,
    required this.columns,
    required this.onSelectKey,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var start = 0; start < items.length; start += columns) ...[
          if (start > 0) const SizedBox(height: AppSpacing.md),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var col = 0; col < columns; col++) ...[
                  if (col > 0) const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: start + col < items.length
                        ? _FeatureTile(
                            item: items[start + col],
                            onTap: onSelectKey != null && items[start + col].keyName != null
                                ? () => onSelectKey!(items[start + col].keyName!)
                                : null,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _FeatureTile extends StatelessWidget {
  final _InfoRowData item;
  final VoidCallback? onTap;

  const _FeatureTile({required this.item, this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: onTap != null,
      child: Material(
        color: scheme.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: scheme.outline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: isDark ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: HueIcon(
                      item.icon,
                      size: 20,
                      color: isDark ? AppTheme.primaryPurpleGlow : AppTheme.primaryPurple,
                      decorative: true,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: TextStyle(
                            fontSize: AppFontSize.lg,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          item.description,
                          style: TextStyle(
                            fontSize: AppFontSize.md,
                            height: 1.4,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(width: AppSpacing.xs),
                    HueIcon(
                      HueIcons.chevronRight,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                      decorative: true,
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
