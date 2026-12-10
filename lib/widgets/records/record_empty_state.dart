import 'package:flutter/material.dart';

import '../common/empty_state_widget.dart';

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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      primary: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: constraints.hasTightHeight ? constraints.maxHeight : 0,
        ),
        child: EmptyStateWidget(icon: icon, title: title, subtitle: subtitle),
      ),
    ),
  );
}
