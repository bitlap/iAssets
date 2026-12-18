import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'detail_panel.dart';
import 'empty_state_widget.dart';
import 'form_sheet.dart';

/// 收益明细弹窗共用标题、列表卡片和底部说明。空间不足时整段正文一起滚动。
class DetailListSheet extends StatelessWidget {
  const DetailListSheet({
    super.key,
    required this.title,
    required this.header,
    this.headerGap = AppLayout.sectionGap,
    required this.note,
    required this.empty,
    required this.itemCount,
    required this.itemBuilder,
    this.onItemTap,
    this.listKey,
  });

  final String title;
  final Widget? header;
  final double headerGap;
  final String note;
  final EmptyStateWidget empty;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ValueChanged<int>? onItemTap;
  final Key? listKey;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .85,
    ),
    child: AppFormSheet(
      title: title,
      onClose: () => Navigator.pop(context),
      // 空列表沿用弹窗底色，筛选栏和底部安全区之间的留白对称。
      child: itemCount == 0
          ? AppSheetBody(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppFormSpacing.action,
                children: [?header, empty],
              ),
            )
          : Padding(
              padding: AppFormSpacing.bodyPadding,
              child: LayoutBuilder(
                builder: (context, box) {
                  final compact =
                      box.maxHeight <
                      320 * MediaQuery.textScalerOf(context).scale(14) / 14;
                  final list = DetailPanel.list(
                    child: ListView.separated(
                      key: listKey,
                      shrinkWrap: true,
                      primary: false,
                      physics: compact
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      padding: EdgeInsets.zero,
                      itemCount: itemCount,
                      separatorBuilder: (_, _) => const AppDivider(height: 1),
                      itemBuilder: (context, index) {
                        final row = Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppFormSpacing.action,
                          ),
                          child: itemBuilder(context, index),
                        );
                        final tap = onItemTap;
                        return tap == null
                            ? row
                            : InkWell(onTap: () => tap(index), child: row);
                      },
                    ),
                  );
                  final body = Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?header,
                      if (header != null && headerGap > 0)
                        SizedBox(height: headerGap),
                      compact ? list : Flexible(child: list),
                      const SizedBox(height: AppLayout.sectionGap),
                      DetailNote(note),
                    ],
                  );
                  return compact ? SingleChildScrollView(child: body) : body;
                },
              ),
            ),
    ),
  );
}
