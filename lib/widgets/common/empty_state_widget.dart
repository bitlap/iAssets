import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_ui.dart';

/// 图标与标题首行垂直居中，说明文字另起一行。直接放在可用区域内，
/// 空状态不绘制卡片或底色。
class EmptyStateWidget extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final double iconSize;
  final EdgeInsets padding;

  const EmptyStateWidget({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.iconSize = 28,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    final titleStyle = TextStyles.body13Grey;
    // 图标中心对齐标题第一行的行框中点，不随下方说明文字整体下移。
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(titleStyle.fontSize ?? 13) *
        (titleStyle.height ?? 1.2);
    return Center(
      child: Padding(
        padding: padding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: iconSize,
              height: lineHeight,
              child: OverflowBox(
                minWidth: iconSize,
                maxWidth: iconSize,
                minHeight: iconSize,
                maxHeight: iconSize,
                alignment: Alignment.center,
                child: Icon(icon, size: iconSize, color: AppColors.iconMuted),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(title, textAlign: TextAlign.center, style: titleStyle),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      textAlign: TextAlign.center,
                      style: TextStyles.caption,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
