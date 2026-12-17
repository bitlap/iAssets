import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../common/action_sheet.dart';
import '../common/app_button_style.dart';
import '../common/detail_panel.dart';
import '../common/app_ui.dart';
import '../common/form_sheet.dart';

enum IncomeSource {
  all('incomeAll', reviewKey: 'marketAll'),
  dividend('incomeDividends', reviewKey: 'recordsDivLabel'),
  interest('depositIncome');

  const IncomeSource(this.key, {this.reviewKey});
  final String key;
  final String? reviewKey;
  String get label => L10n.t(key);
  String get reviewLabel => L10n.t(reviewKey ?? key);
}

typedef IncomeReviewItem = ({
  DateTime date,
  IncomeSource source,
  WidgetBuilder row,
  VoidCallback open,
});

Future<void> showIncomeReview(
  BuildContext context,
  List<IncomeReviewItem> items,
) async {
  final selected = await showAppBottomSheet<IncomeReviewItem>(
    context: context,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      child: _ReviewSheet(items),
    ),
  );
  if (context.mounted) selected?.open();
}

class _ReviewSheet extends StatefulWidget {
  final List<IncomeReviewItem> items;
  const _ReviewSheet(this.items);

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  IncomeSource source = IncomeSource.all;

  @override
  Widget build(BuildContext context) {
    final rows = source == IncomeSource.all
        ? widget.items
        : widget.items.where((e) => e.source == source).toList();
    final filters = [
      for (final value in IncomeSource.values)
        FilterPill(
          label: value.reviewLabel,
          selected: value == source,
          onTap: () => setState(() => source = value),
        ),
    ];
    return AppFormSheet(
      title: L10n.t('incomeReviewTitle'),
      onClose: () => Navigator.pop(context),
      child: Padding(
        padding: AppFormSpacing.bodyPadding,
        child: LayoutBuilder(
          builder: (context, box) {
            // 标题和安全区已占用部分高度。大字或横屏时为记录留下滚动空间。
            final compact =
                box.maxHeight <
                320 * MediaQuery.textScalerOf(context).scale(14) / 14;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppLayout.sectionGap,
              children: [
                if (compact)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: AppLayout.sectionGap,
                      children: filters,
                    ),
                  )
                else
                  Wrap(
                    spacing: AppLayout.sectionGap,
                    runSpacing: AppLayout.listItemGap,
                    children: filters,
                  ),
                Flexible(
                  child: AnimatedSize(
                    duration: AppButtonStyle.duration(context, 220),
                    alignment: Alignment.topCenter,
                    curve: Curves.easeOut,
                    child: DetailPanel.list(
                      child: ListView.separated(
                        key: ValueKey(source),
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: rows.isEmpty ? 1 : rows.length,
                        separatorBuilder: (_, _) => const AppDivider(height: 1),
                        itemBuilder: (context, index) {
                          if (rows.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                L10n.t('profitNoData'),
                                style: TextStyles.body13Grey,
                                textAlign: TextAlign.center,
                              ),
                            );
                          }
                          final item = rows[index];
                          return InkWell(
                            onTap: () => Navigator.pop(context, item),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppFormSpacing.action,
                              ),
                              child: item.row(context),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                DetailNote(L10n.t('incomeReviewHint')),
              ],
            );
          },
        ),
      ),
    );
  }
}
