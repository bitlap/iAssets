import 'package:material_ui/material_ui.dart';

import '../common/empty_state_widget.dart';

/// 弹窗按内容展开，固定高度时在剩余空间居中。
class RecordEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;

  const RecordEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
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
