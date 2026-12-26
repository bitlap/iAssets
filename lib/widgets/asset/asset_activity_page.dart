import '../common/scroll_edges.dart';
import '../common/data_load_status.dart';

import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../config/asset_config.dart';
import '../../config/institution.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../models/asset_activity.dart';
import '../../models/asset_movement.dart';
import '../../models/asset_category.dart';
import '../../models/deposit_term.dart';
import '../../services/icloud_storage.dart';
import '../../utils/asset_calculator.dart';
import '../../utils/center_toast.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_ui.dart';
import '../common/demo_scope.dart';
import '../common/dialog_utils.dart';
import '../common/empty_state_widget.dart';
import '../common/form_sheet.dart';
import '../common/portfolio_panes.dart';
import '../common/sensitive_text.dart';
import '../common/sliver_empty_state.dart';
import '../stock/stock_columns.dart';

import 'institution_picker.dart';

part 'asset_activity_card.dart';
part 'asset_activity_detail.dart';

enum _Action {
  create('activityCreate'),
  edit('activityEdit'),
  increase('movementIncrease'),
  decrease('movementDecrease'),
  transfer('movementTransfer'),
  renew('activityRenew'),
  move('activityMove'),
  delete('activityDelete');

  const _Action(this.labelKey);
  final String labelKey;
  String get label => L10n.t(labelKey);
}

class AssetActivityPage extends StatefulWidget {
  final String? assetId;
  final List<AssetBase>? inlineAssets;
  const AssetActivityPage({super.key, this.assetId, this.inlineAssets});
  @override
  State<AssetActivityPage> createState() => _AssetActivityPageState();
}

class _AssetActivityPageState extends State<AssetActivityPage> {
  List<AssetActivity> _records = [];
  List<AssetBase> _currentAssets = [];
  bool _loading = true, _failed = false, _refreshing = false;
  _Action? _action;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  int _days = 30;
  String? _asset;
  @override
  void initState() {
    super.initState();
    _asset = widget.assetId;
    _load();
  }

  @override
  void didUpdateWidget(AssetActivityPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.inlineAssets, oldWidget.inlineAssets)) {
      _load(useSnapshot: true);
    }
  }

  int _generation = 0;

  Future<void> _load({bool notify = false, bool useSnapshot = false}) async {
    final generation = ++_generation;
    if (notify || (_failed && _records.isEmpty)) {
      setState(() {
        _refreshing = notify;
        if (_failed && _records.isEmpty) _loading = true;
      });
    }
    try {
      // 筛选也包含尚无变更记录的现有资产，查看记录不触发自动转存。
      final demo = DemoScope.read(context);
      final assets =
          widget.inlineAssets ??
          await (demo?.loadAssets ?? IcloudStorage.loadAssets)(
            renewDeposits: false,
          );
      // 左栏保存或刷新后，直接使用该次读取的记录副本，避免再次访问存储。
      final snapshot = widget.inlineAssets == null || !useSnapshot
          ? null
          : IcloudStorage.assetSnapshotFor(assets);
      final records =
          snapshot?.activity.toList() ??
          await (demo?.loadAssetActivity ?? IcloudStorage.loadAssetActivity)();
      if (!mounted || generation != _generation) return;
      records.removeWhere((row) => row.action == DepositTerm.action);
      records.sort((a, b) => b.time.compareTo(a.time));
      setState(() {
        _records = records;
        _currentAssets = assets;
        if (_asset != null &&
            !assets.any((a) => a.id == _asset) &&
            !records.any(
              (r) => r.assetId == _asset || r.destinationId == _asset,
            )) {
          _asset = null;
        }
        _loading = false;
        _refreshing = false;
        _failed = false;
      });
      if (notify) {
        CenterToast.success(context, L10n.t('operationCompleted'));
      }
    } catch (error) {
      if (mounted && generation == _generation) {
        if (notify) CenterToast.failure(context, error);
        setState(() {
          _loading = false;
          _refreshing = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _details(_ActivityDisplay item) async {
    FocusScope.of(context).unfocus();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _ActivityDetail(item: item, onSaved: _load),
      ),
    );
  }

  Widget _filters(Map<String, String> assetGroups, String? selectedName) {
    final action = AppFilterDropdown<_Action>(
      key: const ValueKey('asset-activity-actions'),
      value: _action,
      wrapSelectedLabel: true,
      items: [
        DropdownMenuItem(child: Text(L10n.t('activityAllActions'))),
        for (final kind in _Action.values)
          DropdownMenuItem(value: kind, child: Text(kind.label)),
      ],
      onChanged: (value) => setState(() => _action = value),
    );
    final time = AppFilterDropdown<int>(
      value: _days,
      wrapSelectedLabel: true,
      items: PortfolioHistory.timeRangeItems,
      onChanged: (value) => setState(() => _days = value ?? 0),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.sectionGap,
        children: [
          TextField(
            key: const ValueKey('activity-search'),
            controller: _search,
            decoration:
                appInputDecoration(
                  hintText: L10n.t('activitySearch'),
                  prefixIcon: const Icon(Icons.search),
                ).copyWith(
                  hintMaxLines: 3,
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: MaterialLocalizations.of(context)
                              .clearButtonTooltip,
                          icon: const Icon(Icons.cancel, size: 18),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
            onChanged: (_) => setState(() {}),
          ),
          AppFilterDropdown<String>(
            value: assetGroups[selectedName],
            items: [
              DropdownMenuItem(child: Text(L10n.t('activityAllAssets'))),
              for (final e in assetGroups.entries)
                DropdownMenuItem(value: e.value, child: Text(e.key)),
            ],
            onChanged: (value) => setState(() => _asset = value),
          ),
          LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth < MediaQuery.textScalerOf(context).scale(270)) {
                return Column(
                  spacing: AppLayout.sectionGap,
                  children: [action, time],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppLayout.sectionGap,
                  children: [
                    Expanded(child: action),
                    Expanded(child: time),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assets = <String, String>{
      for (final asset in _currentAssets)
        asset.id: asset.name.trim().isNotEmpty
            ? asset.name.trim()
            : L10n.t(asset.type.name),
    };
    // 已删除资产使用最新快照；同名资产共用选项，并保留全部相关记录。
    for (final record in _records) {
      assets.putIfAbsent(
        record.assetId,
        () => _assetName(record.after ?? record.before!),
      );
      if (record.destinationId case final id?) {
        assets.putIfAbsent(
          id,
          () =>
              _assetName(record.destinationAfter ?? record.destinationBefore!),
        );
      }
    }
    final assetGroups = <String, String>{};
    for (final entry in assets.entries) {
      assetGroups.putIfAbsent(entry.value, () => entry.key);
    }
    final selectedName = assets[_asset];
    final cutoff = DateTime.now().subtract(Duration(days: _days));

    final query = _search.text.trim().toLowerCase();
    final institutions = query.isEmpty
        ? const <String>{}
        : Institution.search(query).map((item) => item.id).toSet();
    bool matches(AssetActivity row) {
      if (query.isEmpty ||
          row.note.toLowerCase().contains(query) ||
          (assets[row.assetId]?.toLowerCase().contains(query) ?? false)) {
        return true;
      }
      for (final snapshot in [
        ?row.before,
        ?row.after,
        ?row.destinationBefore,
        ?row.destinationAfter,
      ]) {
        final id = snapshot['institutionId'] as String?;
        if (_assetName(snapshot).toLowerCase().contains(query) ||
            (id != null &&
                (institutions.contains(id) ||
                    Institution.label(id).toLowerCase().contains(query)))) {
          return true;
        }
      }
      return false;
    }

    final visible = _records
        .where(
          (r) =>
              (_days == 0 || !r.time.isBefore(cutoff)) &&
              (_action == null || r.action == _action!.name) &&
              (selectedName == null ||
                  assets[r.assetId] == selectedName ||
                  assets[r.destinationId] == selectedName) &&
              matches(r),
        )
        .toList();
    final embedded = widget.inlineAssets != null;
    return PortfolioHistory(
      title: L10n.t('activityTitle'),
      embedded: embedded,
      refreshing: _refreshing && !_loading,
      child: RefreshIndicator(
        onRefresh: () => _load(notify: true),
        child: CustomScrollView(
          primary: embedded ? false : null,
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: _filters(assetGroups, selectedName)),
            if (_loading)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: DataLoadStatus(
                    phase: _refreshing
                        ? DataLoadPhase.refreshing
                        : DataLoadPhase.reading,
                  ),
                ),
              )
            else if (_failed && visible.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: TextButton(
                    onPressed: () => _load(notify: true),
                    child: Text(L10n.t('activityRetry')),
                  ),
                ),
              )
            else if (visible.isEmpty)
              SliverEmptyState(
                child: EmptyStateWidget(
                  icon: Icons.history_outlined,
                  title: L10n.t('activityEmpty'),
                ),
              )
            else ...[
              if (_failed)
                SliverToBoxAdapter(
                  child: Center(
                    child: TextButton(
                      onPressed: () => _load(notify: true),
                      child: Text(L10n.t('activityRetry')),
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, i) {
                    final row = visible[i];
                    final date = row.time.toLocal();
                    final first =
                        i == 0 ||
                        !DateUtils.isSameMonth(
                          date,
                          visible[i - 1].time.toLocal(),
                        );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (first)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppLayout.sectionGap,
                            ),
                            child: Text(
                              DateFormat.yMMMM(L10n.intlLocale).format(date),
                              style: TextStyles.subtitle,
                            ),
                          )
                        else
                          const SizedBox(height: AppLayout.listItemGap),
                        AssetActivityCard(
                          key: ValueKey('activity-card-${row.id}'),
                          record: row,
                          onTap: () => _details(_ActivityDisplay(row)),
                        ),
                      ],
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Text(
                    L10n.t('activityHistoryHint'),
                    style: TextStyles.caption,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
