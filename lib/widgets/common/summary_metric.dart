import 'package:material_ui/material_ui.dart';

import 'app_tap_surface.dart';
import 'app_ui.dart';

/// 首页汇总项共用标签与数值间距；帮助入口使用整项触控，不撑高标签行。
class SummaryMetric extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final Widget value;
  final Widget? secondary;
  final String? helpText;
  final VoidCallback? onHelp;
  final VoidCallback? onDetails;

  /// 等高行内的长标题可换行，金额和百分比保持底部对齐。
  final bool alignValues;

  const SummaryMetric({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.secondary,
    this.helpText,
    this.onHelp,
    this.onDetails,
    this.alignValues = false,
  }) : assert(onDetails == null || onHelp == null);

  @override
  Widget build(BuildContext context) {
    final action = onDetails ?? onHelp;
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: action == null ? 0 : 44),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 10, color: iconColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: alignValues ? null : 2,
                  overflow: alignValues
                      ? TextOverflow.clip
                      : TextOverflow.ellipsis,
                  style: TextStyles.caption,
                ),
              ),
              if (action != null) ...[
                const SizedBox(width: 4),
                Icon(
                  onDetails == null ? Icons.help_outline : Icons.chevron_right,
                  size: 13,
                  color: iconColor,
                ),
              ],
            ],
          ),
          if (alignValues) const Spacer(),
          const SizedBox(height: 4),
          value,
          if (secondary != null) ...[const SizedBox(height: 1), secondary!],
        ],
      ),
    );
    if (action == null) return content;
    final button = AppTapSurface(
      effect: AppPress.row,
      onTap: action,
      child: content,
    );
    if (onDetails != null) return button;
    return Tooltip(message: helpText ?? label, child: button);
  }
}
