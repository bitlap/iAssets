import 'app_press_motion.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_ui.dart';
import 'app_option_tile.dart';
import 'form_sheet.dart';
import 'sensitive_text.dart';

/// 收益、公司行动、提醒和资产分布的分组。键值行由分组控制间距，
/// 交互列表自行保证点击高度，分割线两侧不再叠加额外留白。
class DetailPanel extends StatelessWidget {
  final List<Widget> children;
  final bool options;
  const DetailPanel({super.key, required this.children}) : options = false;

  DetailPanel.options(List<Widget> items, {Key? key})
    : this.list(
        key: key,
        child: AppOptionList(children: items),
      );

  /// 直接给滚动列表传递可用高度，避免外层 Column 解除高度约束。
  DetailPanel.list({super.key, required Widget child})
    : options = true,
      children = [child];

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.symmetric(
      horizontal: AppFormSpacing.action,
      vertical: options ? 0 : AppFormSpacing.action,
    ),
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border.fromBorderSide(AppDivider.side),
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
    ),
    child: options
        ? children.single
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppLayout.sectionGap,
            children: children,
          ),
  );
}

class DetailAmount extends StatelessWidget {
  final String label, value;
  final Color? color;
  final bool sensitive;
  const DetailAmount(
    this.label,
    this.value, {
    super.key,
    this.color,
    this.sensitive = true,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextStyles.headline.copyWith(
      color: color ?? AppColors.accent,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppLayout.listItemGap,
      children: [
        Text(label, style: TextStyles.body13Grey),
        if (sensitive)
          SensitiveText(value, style: style)
        else
          Text(value, style: style),
      ],
    );
  }
}

class DetailRow extends StatelessWidget {
  final String label, value;
  final bool sensitive;
  final Color? color;
  final VoidCallback? onTap;
  const DetailRow(
    this.label,
    this.value, {
    super.key,
    this.sensitive = false,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextStyles.body13Bold.copyWith(color: color, height: 1.2);
    final name = Text(label, style: TextStyles.body13Grey);
    final amount = sensitive
        ? SensitiveText(value, textAlign: TextAlign.end, style: style)
        : Text(value, textAlign: TextAlign.end, style: style);
    final content = LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(215)) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppLayout.listItemGap,
            children: [name, amount],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: name),
            const SizedBox(width: AppLayout.sectionGap),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .60),
              child: amount,
            ),
          ],
        );
      },
    );
    if (onTap == null) return content;
    return appPressTile(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppLayout.sectionGap),
          child: Row(
            children: [
              Expanded(child: content),
              const SizedBox(width: AppLayout.listItemGap),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 收益列表的图标、名称和副标题与右侧金额整组居中。
class DetailSummaryRow extends StatelessWidget {
  const DetailSummaryRow({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.showChevron = false,
  });

  final Widget leading, trailing;
  final String title, subtitle;
  final bool showChevron;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      leading,
      const SizedBox(width: AppLayout.sectionGap),
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) => Row(
            spacing: AppLayout.sectionGap,
            children: [
              Expanded(
                child: DefaultTextHeightBehavior(
                  textHeightBehavior: const TextHeightBehavior(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyles.smallBold.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: AppLayout.listItemGap),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyles.caption,
                      ),
                    ],
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (box.maxWidth - AppLayout.sectionGap) / 2,
                ),
                child: trailing,
              ),
            ],
          ),
        ),
      ),
      if (showChevron) ...[
        const SizedBox(width: AppLayout.listItemGap),
        Icon(Icons.chevron_right, size: 18, color: AppColors.textSecondary),
      ],
    ],
  );
}

class DetailNote extends StatelessWidget {
  final String text;
  const DetailNote(this.text, {super.key});
  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyles.bodySmall, textAlign: TextAlign.start);
}

Widget detailOption(
  IconData icon,
  String title, {
  String? value,
  String? subtitle,
  Color? color,
  Widget? control,
  VoidCallback? tap,
  Key? key,
}) {
  final c = color ?? AppColors.accent;
  return appPressTile(
    key: key,
    onTap: tap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: AppFormSpacing.action),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: c.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 18, color: c),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyles.bodyMedium),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle, style: TextStyles.bodySmall),
                ],
              ],
            ),
          ),
          if (control != null)
            control
          else ...[
            if (value != null)
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: Text(
                    value,
                    style: TextStyles.body13Grey,
                    textAlign: TextAlign.end,
                  ),
                ),
              ),
            if (tap != null)
              Icon(
                Icons.chevron_right,
                color: AppColors.textSecondary,
                size: 18,
              ),
          ],
        ],
      ),
    ),
  );
}
