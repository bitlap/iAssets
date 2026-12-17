import 'package:flutter/material.dart';

import '../common/empty_state_widget.dart';
import 'record_list.dart';

/// 记录弹窗的紧凑空状态，按说明文字的实际高度展开。
class RecordEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? note;

  const RecordEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.note,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      primary: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: constraints.hasTightHeight ? constraints.maxHeight : 0,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EmptyStateWidget(
              icon: icon,
              title: title,
              subtitle: subtitle,
              padding: note == null
                  ? const EdgeInsets.all(20)
                  : const EdgeInsets.fromLTRB(20, 20, 20, 12),
            ),
            if (note case final text?) RecordListNote(text),
          ],
        ),
      ),
    ),
  );
}
