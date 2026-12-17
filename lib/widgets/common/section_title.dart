import 'app_borders.dart';
import 'package:flutter/material.dart';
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
class AnimatedHomeHeader extends StatelessWidget {
  final VoidCallback? onExitDemo;
  final double page;
  final Widget? analysisAction;
  final String? analysisTitle;
  final DateTime? analysisUpdatedAt;
  final String stockTitle;
  final DateTime? stockUpdatedAt;
  final String cryptoTitle;
  final DateTime? cryptoUpdatedAt;
  final String assetTitle;
  final DateTime? assetUpdatedAt;
  final VoidCallback onBackup;
  final VoidCallback onSettings;
  final VoidCallback onPrivacy;

  const AnimatedHomeHeader({
    super.key,
    this.onExitDemo,
    required this.page,
    this.analysisTitle,
    this.analysisAction,
    this.analysisUpdatedAt,
    required this.stockTitle,
    this.stockUpdatedAt,
    required this.cryptoTitle,
    this.cryptoUpdatedAt,
    required this.assetTitle,
    this.assetUpdatedAt,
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
    final demo = onExitDemo != null;
    Widget title(int index, String text, DateTime? updatedAt) {
      final opacity = (1 - (progress - index).abs()).clamp(0.0, 1.0);
      if (opacity == 0) return const SizedBox.shrink();
      return ExcludeSemantics(
        excluding: progress.round() != index,
        child: IgnorePointer(
          ignoring: progress != index,
          child: Opacity(
            opacity: opacity,
            child: demo
                ? _HeaderTitle(
                    title: text,
                    subtitle: compactDemo ? null : L10n.t('demoHint'),
                    demo: true,
                  )
                : _UpdateTitle(
                    key: ValueKey((index, progress == index)),
                    title: text,
                    updatedAt: updatedAt,
                  ),
          ),
        ),
      );
    }

    return Padding(
      padding: demo
          ? const EdgeInsets.fromLTRB(16, 8, 16, 0)
          : const EdgeInsetsDirectional.only(start: 16, end: 8),
      child: Row(
        children: [
          Expanded(
            child: Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                if (analysisTitle != null)
                  title(-1, analysisTitle!, analysisUpdatedAt),
                title(0, stockTitle, stockUpdatedAt),
                title(1, cryptoTitle, cryptoUpdatedAt),
                title(2, assetTitle, assetUpdatedAt),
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
                    heightFactor: 1,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        analysisAction!,
                        if (demo)
                          const SizedBox(width: 8)
                        else
                          Container(
                            width: 1,
                            height: 14,
                            color: AppColors.headerAction.withValues(
                              alpha: .18,
                            ),
                          ),
                      ],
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

/// 只在标题旁有足够空间时展开，避免长译文、分屏或大字体挤动内容。
class _UpdateTitle extends StatefulWidget {
  const _UpdateTitle({super.key, required this.title, required this.updatedAt});
  final String title;
  final DateTime? updatedAt;

  @override
  State<_UpdateTitle> createState() => _UpdateTitleState();
}

class _UpdateTitleState extends State<_UpdateTitle> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final time = widget.updatedAt;
    final label = L10n.t('homeSubtitleRefresh').replaceAll(
      '{time}',
      time == null
          ? '-'
          : AppDateTime.headerTime(
              time,
              use24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
            ),
    );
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
        bool fits() =>
            width(widget.title, titleStyle) +
                gap +
                icon +
                spacing +
                width(label, detailStyle) <=
            bounds.maxWidth;
        final visible = _expanded && fits();
        final content = ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(widget.title, style: titleStyle)),
              const SizedBox(width: gap),
              Icon(
                Icons.schedule_rounded,
                size: icon,
                color: visible ? AppColors.accent : AppColors.textSecondary,
              ),
              if (visible) ...[
                const SizedBox(width: spacing),
                Text(label, style: detailStyle),
              ],
            ],
          ),
        );
        return Semantics(
          button: true,
          header: true,
          expanded: visible,
          value: visible ? null : label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (fits()) {
                setState(() => _expanded = !_expanded);
              } else {
                _showUpdate(context, label);
              }
            },
            child: content,
          ),
        );
      },
    );
  }

  void _showUpdate(BuildContext context, String label) {
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
    showMenu<void>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(
          origin.dx,
          origin.dy + box.size.height,
          box.size.width,
          0,
        ),
        Offset.zero & overlay.size,
      ),
      color: AppColors.surfaceMenu,
      surfaceTintColor: Colors.transparent,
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
          backgroundColor: Colors.transparent,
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
