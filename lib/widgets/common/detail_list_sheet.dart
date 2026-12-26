import 'ordered_notes.dart';
import 'scroll_edges.dart';

import 'package:material_ui/material_ui.dart';

import 'app_borders.dart';
import 'app_colors.dart';
import 'app_tap_surface.dart';
import 'app_ui.dart';
import 'detail_panel.dart';
import 'empty_state_widget.dart';
import 'form_sheet.dart';

/// 收益明细弹窗共用标题、卡片列表和底部说明。空间不足时整段正文一起滚动。
class DetailListSheet extends StatelessWidget {
  const DetailListSheet({
    super.key,
    required this.title,
    required this.header,
    this.headerGap = AppLayout.sectionGap,
    required this.note,
    this.showNoteWhenEmpty = false,
    this.numberNotes = false,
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
  final bool numberNotes;
  Widget get _notes => numberNotes
      ? OrderedNotes([note], style: TextStyles.bodySmall)
      : DetailNote(note);
  final bool showNoteWhenEmpty;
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
                children: [?header, empty, if (showNoteWhenEmpty) _notes],
              ),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppFormSpacing.action,
              ),
              child: LayoutBuilder(
                builder: (context, box) {
                  final compact =
                      box.maxHeight <
                      320 * MediaQuery.textScalerOf(context).scale(14) / 14;
                  // 每条记录一张与交易记录一致的圆角边框卡片。
                  final list = ListView.builder(
                    key: listKey,
                    shrinkWrap: true,
                    primary: false,
                    physics: compact
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    padding: EdgeInsets.zero,
                    itemCount: itemCount,
                    itemBuilder: (context, index) {
                      final card = Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(
                            AppLayout.cardRadius,
                          ),
                          border: Border.all(
                            color: AppColors.border,
                            width: AppBorders.width,
                          ),
                        ),
                        child: itemBuilder(context, index),
                      );
                      final tap = onItemTap;
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          AppLayout.listItemGap,
                        ),
                        child: tap == null
                            ? card
                            : AppTapSurface(
                                onTap: () => tap(index),
                                borderRadius: BorderRadius.circular(
                                  AppLayout.cardRadius,
                                ),
                                child: card,
                              ),
                      );
                    },
                  );
                  final body = Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (header != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppFormSpacing.inset,
                          ),
                          child: header,
                        ),
                      if (header != null && headerGap > 0)
                        SizedBox(height: headerGap),
                      compact ? list : Flexible(child: list.withScrollEdges()),
                      const SizedBox(height: AppLayout.sectionGap),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppFormSpacing.inset,
                        ),
                        child: _notes,
                      ),
                    ],
                  );
                  return compact
                      ? SingleChildScrollView(child: body).withScrollEdges()
                      : body;
                },
              ),
            ),
    ),
  );
}
