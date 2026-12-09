import 'package:flutter/material.dart';

import '../common/app_colors.dart';
import '../common/app_ui.dart';

/// 记录弹窗的紧凑空状态，按说明文字的实际高度展开。
class RecordEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const RecordEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    primary: false,
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
    child: Row(
      children: [
        Icon(icon, size: 28, color: AppColors.iconMuted),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyles.body13Grey),
              const SizedBox(height: 4),
              Text(subtitle, style: TextStyles.caption),
            ],
          ),
        ),
      ],
    ),
  );
}
