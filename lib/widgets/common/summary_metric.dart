import 'package:flutter/material.dart';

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

  const SummaryMetric({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.secondary,
    this.helpText,
    this.onHelp,
  });

  @override
  Widget build(BuildContext context) {
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: onHelp == null ? 0 : 44),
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
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyles.caption,
                ),
              ),
              if (onHelp != null) ...[
                const SizedBox(width: 4),
                Icon(Icons.help_outline, size: 13, color: iconColor),
              ],
            ],
          ),
          const SizedBox(height: 4),
          value,
          if (secondary != null) ...[const SizedBox(height: 1), secondary!],
        ],
      ),
    );
    if (onHelp == null) return content;
    return Tooltip(
      message: helpText ?? label,
      child: AppTapSurface(scaleOnPress: false, onTap: onHelp, child: content),
    );
  }
}
