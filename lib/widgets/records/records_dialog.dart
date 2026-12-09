import '../common/form_sheet.dart';
import 'package:flutter/material.dart';
import '../../models/stock_model.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';
import 'records_op_tab.dart';
import 'records_div_tab.dart';

/// 记录弹窗（底部弹出，支持下拉关闭）
class RecordsDialog extends StatefulWidget {
  final StockModel stock;
  final List<OperationRecord> operationRecords;
  final List<DividendRecord> dividendRecords;
  final void Function(String symbol, int index)? onDeleteOperationRecord;
  final void Function(String symbol, int index, OperationRecord updated)?
  onEditOperationRecord;
  final void Function(String symbol, int index)? onDeleteDividendRecord;
  final void Function(String symbol, int index, DividendRecord updated)?
  onEditDividendRecord;

  const RecordsDialog({
    super.key,
    required this.stock,
    this.operationRecords = const [],
    this.dividendRecords = const [],
    this.onDeleteOperationRecord,
    this.onEditOperationRecord,
    this.onDeleteDividendRecord,
    this.onEditDividendRecord,
  });

  @override
  State<RecordsDialog> createState() => _RecordsDialogState();
}

class _RecordsDialogState extends State<RecordsDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int _selectedTab = 0;
  late List<OperationRecord> _operations;
  late List<DividendRecord> _dividends;
  double _dragDistance = 0;

  @override
  void initState() {
    super.initState();
    _operations = List.of(widget.operationRecords);
    _dividends = List.of(widget.dividendRecords);
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        setState(() => _selectedTab = _tabController.index);
      }
    });
  }

  @override
  void didUpdateWidget(covariant RecordsDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.operationRecords != oldWidget.operationRecords) {
      _operations = List.of(widget.operationRecords);
    }
    if (widget.dividendRecords != oldWidget.dividendRecords) {
      _dividends = List.of(widget.dividendRecords);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppFormSheet(
      title: StockConfig.stockRecord,
      subtitle:
          '${widget.stock.companyName} · ${widget.stock.symbol} · ${widget.stock.currency}',
      closeButtonOnRight: true,
      onClose: () => Navigator.pop(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppFormSpacing.inset),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
              ),
              child: TabBar(
                controller: _tabController,
                indicator: BoxDecoration(
                  color: AppColors.primaryButton,
                  borderRadius: BorderRadius.circular(10),
                ),
                indicatorPadding: const EdgeInsets.all(3),
                indicatorSize: TabBarIndicatorSize.tab,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                labelColor: AppColors.onAccent,
                unselectedLabelColor: AppColors.textSecondary,
                labelStyle: TextStyles.body13.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                unselectedLabelStyle: TextStyles.body13,
                dividerColor: Colors.transparent,
                splashBorderRadius: BorderRadius.circular(12),
                tabs: [
                  _recordTab(
                    context,
                    StockConfig.recordsOpTab,
                    0,
                    _showOpDeleteHint,
                  ),
                  _recordTab(
                    context,
                    StockConfig.recordsDivTab,
                    1,
                    _showDivDeleteHint,
                  ),
                ],
              ),
            ),
          ),
          Flexible(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => _dragDistance = 0,
              onHorizontalDragUpdate: (details) =>
                  _dragDistance += details.primaryDelta ?? 0,
              onHorizontalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity.abs() < 100 && _dragDistance.abs() < 40) return;
                final rtl = Directionality.of(context) == TextDirection.rtl;
                final direction = velocity.abs() >= 100
                    ? velocity
                    : _dragDistance;
                final next = (direction < 0) != rtl ? 1 : 0;
                _tabController.animateTo(next);
              },
              child: Stack(
                children: [
                  Offstage(
                    offstage: _selectedTab != 0,
                    child: OperationRecordsTab(
                      stock: widget.stock,
                      operationRecords: _operations,
                      dividendRecords: _dividends,
                      onDeleteRecord: (symbol, index) {
                        setState(
                          () =>
                              _operations = List.of(_operations)
                                ..removeAt(index),
                        );
                        widget.onDeleteOperationRecord?.call(symbol, index);
                      },
                      onEditRecord: (symbol, index, updated) {
                        setState(
                          () =>
                              _operations = List.of(_operations)
                                ..[index] = updated,
                        );
                        widget.onEditOperationRecord?.call(
                          symbol,
                          index,
                          updated,
                        );
                      },
                    ),
                  ),
                  Offstage(
                    offstage: _selectedTab != 1,
                    child: DividendRecordsTab(
                      stock: widget.stock,
                      dividendRecords: _dividends,
                      operationRecords: _operations,
                      onDeleteRecord: (symbol, index) {
                        setState(
                          () =>
                              _dividends = List.of(_dividends)..removeAt(index),
                        );
                        widget.onDeleteDividendRecord?.call(symbol, index);
                      },
                      onEditRecord: (symbol, index, updated) {
                        setState(
                          () =>
                              _dividends = List.of(_dividends)
                                ..[index] = updated,
                        );
                        widget.onEditDividendRecord?.call(
                          symbol,
                          index,
                          updated,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _recordTab(
    BuildContext context,
    String title,
    int index,
    VoidCallback onHelp,
  ) => Tab(
    height: 48 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
    child: Row(
      children: [
        Expanded(child: Text(title, textAlign: TextAlign.center)),
        IconButton(
          tooltip: title,
          onPressed: onHelp,
          icon: Icon(
            Icons.help_outline,
            size: 16,
            color: _selectedTab == index
                ? AppColors.onAccent
                : AppColors.accent,
          ),
        ),
      ],
    ),
  );

  void _showOpDeleteHint() {
    showHelpDialog(
      context,
      title: StockConfig.recordsOpTab,
      icon: Icons.info_outline,
      iconColor: AppColors.accent,
      content: Text(
        StockConfig.recordsDeleteHint,
        style: TextStyles.body13.copyWith(
          color: AppColors.grey400,
          height: 1.4,
        ),
      ),
    );
  }

  void _showDivDeleteHint() {
    showHelpDialog(
      context,
      title: StockConfig.recordsDivTab,
      icon: Icons.info_outline,
      iconColor: AppColors.amber,
      content: Text(
        StockConfig.recordsDivDeleteHint,
        style: TextStyles.body13.copyWith(
          color: AppColors.grey400,
          height: 1.4,
        ),
      ),
    );
  }
}
