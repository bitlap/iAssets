import 'app_glass.dart';
import 'app_tap_surface.dart';
import 'app_popup_menu.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_ui.dart';
import '../../l10n/l10n.dart';
import '../../utils/date_time_util.dart';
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
class AnimatedHomeHeader extends StatefulWidget {
  final VoidCallback? onExitDemo;
  final double page;
  final String currency;
  final ValueChanged<BuildContext> onSelectCurrency;
  final String? analysisTitle;
  final DateTime? analysisUpdatedAt;
  final String stockTitle;
  final DateTime? stockUpdatedAt;
  final String cryptoTitle;
  final DateTime? cryptoUpdatedAt;
  final String assetTitle;
  final VoidCallback? onWalletCategories;
  final DateTime? assetUpdatedAt;
  final VoidCallback onBackup;
  final VoidCallback onSettings;
  final VoidCallback onPrivacy;

  const AnimatedHomeHeader({
    super.key,
    this.onExitDemo,
    required this.page,
    this.analysisTitle,
    required this.currency,
    required this.onSelectCurrency,
    this.analysisUpdatedAt,
    required this.stockTitle,
    this.stockUpdatedAt,
    required this.cryptoTitle,
    this.cryptoUpdatedAt,
    required this.assetTitle,
    this.onWalletCategories,
    this.assetUpdatedAt,
    required this.onBackup,
    required this.onSettings,
    required this.onPrivacy,
  });

  @override
  State<AnimatedHomeHeader> createState() => _AnimatedHomeHeaderState();
}

class _AnimatedHomeHeaderState extends State<AnimatedHomeHeader> {
  // 所有主页共享本次会话的显示选择，滑动和数据刷新不重置。
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final progress = widget.page.clamp(
      widget.analysisTitle == null ? 0.0 : -1.0,
      2.0,
    );
    final compactDemo =
        widget.onExitDemo != null &&
        MediaQuery.sizeOf(context).width /
                MediaQuery.textScalerOf(context).scale(13) <
            24;
    final demo = widget.onExitDemo != null;
    Widget title(int index, String text, DateTime? updatedAt) {
      final opacity = (1 - (progress - index).abs()).clamp(0.0, 1.0);
      if (opacity == 0) return const SizedBox.shrink();
      return ExcludeSemantics(
        excluding: progress.round() != index,
        child: IgnorePointer(
          ignoring: progress != index,
          child: Opacity(
            opacity: opacity,
            child: _UpdateTitle(
              expanded: _expanded,
              onToggle: () => setState(() => _expanded = !_expanded),
              title: text,
              updatedAt: updatedAt,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    if (widget.analysisTitle != null)
                      title(
                        -1,
                        widget.analysisTitle!,
                        widget.analysisUpdatedAt,
                      ),
                    title(0, widget.stockTitle, widget.stockUpdatedAt),
                    title(1, widget.cryptoTitle, widget.cryptoUpdatedAt),
                    title(2, widget.assetTitle, widget.assetUpdatedAt),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // 三字母币种在窄屏大字号下按可用宽度缩放，保留标题和菜单的空间。
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .17,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.currency,
                    style: TextStyles.body13.copyWith(
                      color: AppColors.headerAction,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _HomeActionsMenu(
                onSelectCurrency: widget.onSelectCurrency,
                onWalletCategories: progress.round() == 2
                    ? widget.onWalletCategories
                    : null,
                onBackup: demo ? null : widget.onBackup,
                onSettings: demo ? null : widget.onSettings,
                onPrivacy: demo ? null : widget.onPrivacy,
              ),
            ],
          ),
          if (demo)
            Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: L10n.t('demoHint'),
                    child: Text(
                      L10n.t(compactDemo ? 'demoTitle' : 'demoHint'),
                      style: TextStyles.body13Grey,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (compactDemo)
                  IconButton(
                    tooltip: L10n.t('demoExit'),
                    icon: Icon(Icons.close_rounded, color: AppColors.accent),
                    onPressed: widget.onExitDemo,
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .4,
                    ),
                    child: TextButton(
                      onPressed: widget.onExitDemo,
                      child: Text(
                        L10n.t('demoExit'),
                        textAlign: TextAlign.end,
                        style: TextStyles.body13Bold.copyWith(
                          color: AppColors.accent,
                        ),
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

/// 优先保留完整时间，跨日不能省略日期。无记录或空间不足时按需查看。
class _UpdateTitle extends StatelessWidget {
  const _UpdateTitle({
    required this.title,
    required this.updatedAt,
    required this.expanded,
    required this.onToggle,
  });
  final String title;
  final DateTime? updatedAt;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final time = updatedAt == null ? null : AppDateTime.headerTime(updatedAt!);
    final label = L10n.t('homeSubtitleRefresh')
        .replaceAll('{time}', time ?? '-');
    final titleStyle = TextStyles.headline.copyWith(fontSize: 22, height: 1.2);
    final detailStyle = TextStyles.body13.copyWith(
      color: AppColors.textSecondary,
    );
    double width(String text, TextStyle style) => TextPainter.computeWidth(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    ).ceilToDouble();
    return LayoutBuilder(
      builder: (context, bounds) {
        const gap = 7.0;
        const icon = 16.0;
        const spacing = 5.0;
        final available = bounds.maxWidth - width(title, titleStyle);
        // 窄屏大字先保留完整标题，时间仍可点按标题查看。
        final showClock = available >= gap + icon;
        final room = available - gap - icon - spacing;
        final detail = time == null || width(time, detailStyle) > room
            ? null
            : width(label, detailStyle) <= room
            ? label
            : time;
        final visible = expanded && detail != null;
        final content = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: Text(title, style: titleStyle)),
            if (showClock) ...[
              const SizedBox(width: gap),
              Icon(
                Icons.schedule_rounded,
                size: icon,
                color: visible ? AppColors.accent : AppColors.textSecondary,
              ),
            ],
            if (visible) ...[
              const SizedBox(width: spacing),
              Text(detail, style: detailStyle),
            ],
          ],
        );
        final toggle = detail == null
            ? () => _showUpdate(context, label)
            : onToggle;
        return Semantics(
          button: true,
          header: true,
          expanded: detail == null ? null : visible,
          label: title,
          value: label,
          excludeSemantics: true,
          onTap: toggle,
          child: AppTapSurface(
            onTap: toggle,
            scaleOnPress: false,
            child: content,
          ),
        );
      },
    );
  }

  void _showUpdate(BuildContext context, String label) {
    showAppMenu<void>(
      context: context,
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width - 16,
      ),
      menuPadding: EdgeInsets.zero,
      items: [
        PopupMenuItem<void>(
          enabled: false,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(label, style: TextStyles.bodyRegular),
        ),
      ],
    );
  }
}

class _HeaderTitle extends StatelessWidget {
  final String title;
  final String? subtitle;

  const _HeaderTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        title,
        style: TextStyles.headline.copyWith(fontSize: 22, height: 1.2),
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

enum _HomeAction { currency, categories, backup, privacy, settings }

/// 首页快捷入口统一收进玻璃下拉菜单，保留键盘、返回和主题行为。
class _HomeActionsMenu extends StatelessWidget {
  final VoidCallback? onWalletCategories;
  final VoidCallback? onBackup;
  final VoidCallback? onPrivacy;
  final VoidCallback? onSettings;

  final ValueChanged<BuildContext>? onSelectCurrency;

  const _HomeActionsMenu({
    this.onWalletCategories,
    this.onBackup,
    this.onPrivacy,
    this.onSettings,
    this.onSelectCurrency,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: PrivacyService.instance.hideAmounts,
    builder: (context, hidden, _) {
      final maxWidth = (MediaQuery.sizeOf(context).width - 32).clamp(
        0.0,
        320.0,
      );
      final actions = [
        if (onSelectCurrency != null)
          (
            _HomeAction.currency,
            Icons.currency_exchange_rounded,
            L10n.t('homeMenuDisplayCurrency'),
            () => onSelectCurrency!(context),
          ),
        if (onWalletCategories != null)
          (
            _HomeAction.categories,
            Icons.category_outlined,
            L10n.t('assetCategoryManage'),
            onWalletCategories!,
          ),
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
      final textStyle = DefaultTextStyle.of(context).style
          .merge(TextStyles.bodyRegular);
      // 按最长文案计算菜单宽度，避免右侧多出空白。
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
      return AppGlass(
        borderRadius: BorderRadius.circular(100),
        child: AppPopupMenuButton<_HomeAction>(
          key: const ValueKey('home-actions-menu'),
          tooltip: L10n.t('opMoreActions'),
          constraints: BoxConstraints(
            minWidth: menuWidth,
            maxWidth: menuWidth,
            maxHeight: MediaQuery.sizeOf(context).height * .65,
          ),
          icon: Icon(
            Icons.more_horiz_rounded,
            color: AppColors.headerAction,
            size: 19,
          ),
          onSelected: (value) => actions.firstWhere((a) => a.$1 == value).$4(),
          itemBuilder: (_) => [
            for (final action in actions)
              PopupMenuItem(
                value: action.$1,
                height: 48,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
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
        ),
      );
    },
  );
}
