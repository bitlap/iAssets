import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'app_ui.dart';
import '../../l10n/l10n.dart';
import '../../services/privacy_service.dart';

class SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback? onAdd;
  final VoidCallback? onSettings;
  final VoidCallback? onDividendOverview;
  final VoidCallback? onBackup;

  const SectionTitle({
    super.key,
    required this.title,
    required this.subtitle,
    this.onAdd,
    this.onSettings,
    this.onDividendOverview,
    this.onBackup,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: Text(title, style: TextStyles.headline)),
                    if (onDividendOverview != null) ...[
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: onDividendOverview,
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.payments_outlined,
                            color: AppColors.textPrimary,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyles.body13.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onBackup != null)
                GestureDetector(
                  onTap: onBackup,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.backup_outlined,
                      color: AppColors.textPrimary,
                      size: 18,
                    ),
                  ),
                ),
              if (onBackup != null && onSettings != null)
                const SizedBox(width: 8),
              if (onSettings != null)
                GestureDetector(
                  onTap: onSettings,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.settings,
                      color: AppColors.textPrimary,
                      size: 18,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 固定在 PageView 外层的首页标题栏。
///
/// 右侧操作按钮保持静止，左侧标题在同一位置根据页面滑动进度交叉淡入。
class AnimatedHomeHeader extends StatelessWidget {
  final double page;
  final String stockTitle;
  final String stockSubtitle;
  final String cryptoTitle;
  final String cryptoSubtitle;
  final String assetTitle;
  final String assetSubtitle;
  final VoidCallback onDividendOverview;
  final VoidCallback onBackup;
  final VoidCallback onSettings;
  final VoidCallback onPrivacy;

  const AnimatedHomeHeader({
    super.key,
    required this.page,
    required this.stockTitle,
    required this.stockSubtitle,
    required this.cryptoTitle,
    required this.cryptoSubtitle,
    required this.assetTitle,
    required this.assetSubtitle,
    required this.onDividendOverview,
    required this.onBackup,
    required this.onSettings,
    required this.onPrivacy,
  });

  @override
  Widget build(BuildContext context) {
    final progress = page.clamp(0.0, 2.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final title = Stack(
            alignment: AlignmentDirectional.topStart,
            children: [
              _buildTitle(
                title: stockTitle,
                subtitle: stockSubtitle,
                opacity: (1 - progress).clamp(0.0, 1.0),
                showDividend: true,
              ),
              _buildTitle(
                title: cryptoTitle,
                subtitle: cryptoSubtitle,
                opacity: (1 - (progress - 1).abs()).clamp(0.0, 1.0),
              ),
              _buildTitle(
                title: assetTitle,
                subtitle: assetSubtitle,
                opacity: (progress - 1).clamp(0.0, 1.0),
              ),
            ],
          );
          final tools = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _circleButton(Icons.backup_outlined, onBackup),
              const SizedBox(width: 8),
              ValueListenableBuilder<bool>(
                valueListenable: PrivacyService.instance.hideAmounts,
                builder: (context, hidden, _) => Semantics(
                  button: true,
                  toggled: hidden,
                  label: L10n.t(
                    hidden ? 'privacyShowAmounts' : 'privacyHideAmounts',
                  ),
                  child: Tooltip(
                    message: L10n.t(
                      hidden ? 'privacyShowAmounts' : 'privacyHideAmounts',
                    ),
                    child: _circleButton(
                      hidden ? Icons.shield : Icons.shield_outlined,
                      onPrivacy,
                      tooltip: L10n.t(
                        hidden ? 'privacyShowAmounts' : 'privacyHideAmounts',
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _circleButton(Icons.settings, onSettings),
            ],
          );
          final vertical =
              constraints.maxWidth < 360 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.3;
          return vertical
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    title,
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: tools,
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 8),
                    tools,
                  ],
                );
        },
      ),
    );
  }

  Widget _buildTitle({
    required String title,
    required String subtitle,
    required double opacity,
    bool showDividend = false,
  }) {
    return Opacity(
      opacity: opacity,
      child: IgnorePointer(
        ignoring: opacity < 0.5,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      style: TextStyles.headline.copyWith(
                        fontSize: 22,
                        height: 1.2,
                      ),
                    ),
                  ),
                  if (showDividend) ...[
                    const SizedBox(width: 8),
                    Opacity(
                      opacity: opacity,
                      child: _circleButton(
                        Icons.payments_outlined,
                        onDividendOverview,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _circleButton(IconData icon, VoidCallback onTap, {String? tooltip}) =>
      IconButton(
        onPressed: onTap,
        tooltip:
            tooltip ??
            (icon == Icons.settings
                ? L10n.t('settingsTitle')
                : icon == Icons.backup_outlined
                ? L10n.t('backupTitle')
                : icon == Icons.payments_outlined
                ? L10n.t('dividendOverviewTitle')
                : L10n.t('privacyHideAmounts')),
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: const EdgeInsets.all(10),
        style: IconButton.styleFrom(backgroundColor: AppColors.surfaceElevated),
        icon: Icon(icon, color: AppColors.textPrimary, size: 18),
      );
}
