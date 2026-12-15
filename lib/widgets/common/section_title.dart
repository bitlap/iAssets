import 'app_borders.dart';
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
  final VoidCallback? onBackup;

  const SectionTitle({
    super.key,
    required this.title,
    required this.subtitle,
    this.onAdd,
    this.onSettings,
    this.onBackup,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _HeaderTitle(title: title, subtitle: subtitle),
        ),
        if (onBackup != null || onSettings != null) ...[
          const SizedBox(width: 8),
          _HomeActionsMenu(onBackup: onBackup, onSettings: onSettings),
        ],
      ],
    ),
  );
}

/// 首页各页标题共用相同位置和字号，切换页面时仅交叉淡入文字。
class AnimatedHomeHeader extends StatelessWidget {
  final VoidCallback? onExitDemo;
  final double page;
  final Widget? analysisAction;
  final String? analysisTitle;
  final String? analysisSubtitle;
  final String stockTitle;
  final String stockSubtitle;
  final String cryptoTitle;
  final String cryptoSubtitle;
  final String assetTitle;
  final String assetSubtitle;
  final VoidCallback onBackup;
  final VoidCallback onSettings;
  final VoidCallback onPrivacy;

  const AnimatedHomeHeader({
    super.key,
    this.onExitDemo,
    required this.page,
    this.analysisTitle,
    this.analysisAction,
    this.analysisSubtitle,
    required this.stockTitle,
    required this.stockSubtitle,
    required this.cryptoTitle,
    required this.cryptoSubtitle,
    required this.assetTitle,
    required this.assetSubtitle,
    required this.onBackup,
    required this.onSettings,
    required this.onPrivacy,
  });

  @override
  Widget build(BuildContext context) {
    final progress = page.clamp(analysisTitle == null ? 0.0 : -1.0, 2.0);
    final compactDemo =
        onExitDemo != null &&
        MediaQuery.sizeOf(context).width /
                MediaQuery.textScalerOf(context).scale(13) <
            24;
    Widget title(String text, String subtitle, double opacity) =>
        ExcludeSemantics(
          excluding: opacity < .5,
          child: Opacity(
            opacity: opacity,
            child: _HeaderTitle(
              title: text,
              subtitle: onExitDemo == null
                  ? subtitle
                  : compactDemo
                  ? null
                  : L10n.t('demoHint'),
              demo: onExitDemo != null,
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              alignment: AlignmentDirectional.topStart,
              children: [
                if (analysisTitle != null)
                  title(
                    analysisTitle!,
                    analysisSubtitle ?? '',
                    (1 - (progress + 1).abs()).clamp(0.0, 1.0),
                  ),
                title(
                  stockTitle,
                  stockSubtitle,
                  (1 - progress.abs()).clamp(0.0, 1.0),
                ),
                title(
                  cryptoTitle,
                  cryptoSubtitle,
                  (1 - (progress - 1).abs()).clamp(0.0, 1.0),
                ),
                title(
                  assetTitle,
                  assetSubtitle,
                  (progress - 1).clamp(0.0, 1.0),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (progress < 0 && analysisAction != null)
            IgnorePointer(
              ignoring: progress > -.5,
              child: Opacity(
                opacity: -progress,
                child: ClipRect(
                  child: Align(
                    widthFactor: -progress,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: analysisAction,
                    ),
                  ),
                ),
              ),
            ),
          if (compactDemo)
            IconButton(
              tooltip: L10n.t('demoExit'),
              icon: Icon(Icons.close_rounded, color: AppColors.accent),
              onPressed: onExitDemo,
            )
          else if (onExitDemo != null)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .35,
              ),
              child: TextButton(
                onPressed: onExitDemo,
                child: Text(
                  L10n.t('demoExit'),
                  textAlign: TextAlign.center,
                  style: TextStyles.body13.copyWith(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          else
            _HomeActionsMenu(
              onBackup: onBackup,
              onSettings: onSettings,
              onPrivacy: onPrivacy,
            ),
        ],
      ),
    );
  }
}

class _HeaderTitle extends StatelessWidget {
  final String title;
  final String? subtitle;

  final bool demo;
  const _HeaderTitle({
    required this.title,
    required this.subtitle,
    this.demo = false,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            title,
            style: TextStyles.headline.copyWith(fontSize: 22, height: 1.2),
          ),
          if (demo)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Tooltip(
                message: L10n.t('demoHint'),
                child: Text(
                  L10n.t('demoTitle'),
                  style: TextStyles.caption.copyWith(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
      if (subtitle != null) ...[
        const SizedBox(height: AppLayout.listItemGap),
        Text(
          subtitle!,
          style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
        ),
      ],
    ],
  );
}

enum _HomeAction { backup, privacy, settings }

/// 首页快捷入口统一收进原生下拉菜单，保留键盘、返回和主题行为。
class _HomeActionsMenu extends StatelessWidget {
  final VoidCallback? onBackup;
  final VoidCallback? onPrivacy;
  final VoidCallback? onSettings;

  const _HomeActionsMenu({this.onBackup, this.onPrivacy, this.onSettings});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: PrivacyService.instance.hideAmounts,
    builder: (context, hidden, _) {
      final maxWidth = (MediaQuery.sizeOf(context).width - 32).clamp(
        0.0,
        320.0,
      );
      final actions = [
        if (onBackup != null)
          (
            _HomeAction.backup,
            Icons.import_export,
            L10n.t('homeMenuImportExport'),
            onBackup!,
          ),
        if (onPrivacy != null)
          (
            _HomeAction.privacy,
            hidden ? Icons.shield : Icons.shield_outlined,
            L10n.t(hidden ? 'privacyShowAmounts' : 'privacyHideAmounts'),
            onPrivacy!,
          ),
        if (onSettings != null)
          (
            _HomeAction.settings,
            Icons.settings_outlined,
            L10n.t('homeMenuSettings'),
            onSettings!,
          ),
      ];
      final textStyle = DefaultTextStyle.of(
        context,
      ).style.merge(TextStyles.bodyRegular);
      // 原生菜单默认按 56 点递增宽度；按最长文案计算，避免右侧多出空白。
      var textWidth = 0.0;
      for (final action in actions) {
        final painter = TextPainter(
          text: TextSpan(text: action.$3, style: textStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout();
        if (painter.width > textWidth) textWidth = painter.width;
        painter.dispose();
      }
      // 两侧各 12 点，图标 20 点，图文间隔 8 点；长文本仍受屏宽约束。
      final menuWidth = (textWidth.ceilToDouble() + 52).clamp(0.0, maxWidth);
      return PopupMenuButton<_HomeAction>(
        key: const ValueKey('home-actions-menu'),
        tooltip: L10n.t('opMoreActions'),
        position: PopupMenuPosition.under,
        offset: const Offset(0, 8),
        color: AppColors.surfaceMenu,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: AppColors.overlayBorder,
            width: AppBorders.width,
          ),
        ),
        constraints: BoxConstraints(
          minWidth: menuWidth,
          maxWidth: menuWidth,
          maxHeight: MediaQuery.sizeOf(context).height * .65,
        ),
        style: IconButton.styleFrom(
          minimumSize: const Size(44, 44),
          fixedSize: const Size(44, 44),
          padding: EdgeInsets.zero,
          backgroundColor: AppColors.surfaceElevated,
          shape: const CircleBorder(),
        ),
        icon: Icon(Icons.more_horiz, color: AppColors.textPrimary, size: 20),
        onSelected: (value) => actions.firstWhere((a) => a.$1 == value).$4(),
        itemBuilder: (_) => [
          for (final action in actions)
            PopupMenuItem(
              value: action.$1,
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(action.$2, color: AppColors.textPrimary, size: 20),
                  const SizedBox(width: 8),
                  Flexible(child: Text(action.$3, style: textStyle)),
                ],
              ),
            ),
        ],
      );
    },
  );
}
