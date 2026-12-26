import '../common/scroll_edges.dart';

import 'package:material_ui/material_ui.dart';

import '../common/app_ui.dart';

/// 说明跟随最后一张卡片滚动，短列表按实际内容高度展示。
class RecordList extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final String note;

  const RecordList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.note,
  });

  @override
  Widget build(BuildContext context) => ListView.builder(
    shrinkWrap: true,
    primary: false,
    padding: const EdgeInsets.only(top: AppLayout.sectionGap),
    itemCount: itemCount + 1,
    itemBuilder: (context, index) => index == itemCount
        ? RecordListNote(note)
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: itemBuilder(context, index),
          ),
  ).withScrollEdges();
}

class RecordListNote extends StatelessWidget {
  const RecordListNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    // 卡片底部已有 4 点外边距，补足与平仓记录一致的 8 点间隔。
    padding: const EdgeInsets.fromLTRB(
      16,
      AppLayout.sectionGap - AppLayout.listItemGap,
      16,
      16,
    ),
    child: Text(text, style: TextStyles.caption),
  );
}
