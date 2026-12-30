import 'wallet_bank_cards.dart';
import 'wallet_account.dart';
import 'wallet_row.dart';
import 'wallet_section_heading.dart';
import '../common/record_card_frame.dart';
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
import '../common/app_tap_surface.dart';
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
  final WalletAccount? account;
  final Map<String, String> walletDisplay;
  final bool recent;
  final bool allAccounts;
  final String? assetId;
  final List<AssetBase>? inlineAssets;
  const AssetActivityPage({
    super.key,
    this.assetId,
    this.inlineAssets,
    this.account,
    this.walletDisplay = const {},
    this.recent = false,
    this.allAccounts = false,
  });
  @override
  State<AssetActivityPage> createState() => _AssetActivityPageState();
}

class _AssetActivityPageState extends State<AssetActivityPage> {
  static const _previewCount = 3;
  bool _showAllRecent = false;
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
    if (widget.account != null || widget.allAccounts) _days = 0;
    _load(useSnapshot: widget.inlineAssets != null);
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
      // 双栏首次展示及左栏更新时共用一份快照，手动刷新记录时重新读取。
      final snapshot = widget.inlineAssets == null || !useSnapshot
          ? null
          : IcloudStorage.assetSnapshotFor(assets);
      final records =
          snapshot?.activity.toList() ??
          await (demo?.loadAssetActivity ?? IcloudStorage.loadAssetActivity)();
      if (!mounted || generation != _generation) return;
      records.removeWhere(
        (row) =>
            row.action == DepositTerm.action ||
            (widget.account != null && !widget.account!.includes(row)),
      );
      records.sort((a, b) => b.time.compareTo(a.time));
      setState(() {
        _records = records;
        if (records.length <= _previewCount) _showAllRecent = false;
        _currentAssets = widget.account?.assets ?? assets;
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

  Widget _recent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WalletSectionHeading(
          L10n.t('walletRecent'),
          actions: [
            TextButton(
              key: const ValueKey('wallet-history'),
              onPressed: () async {
                await Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AssetActivityPage(
                      account: widget.account,
                      walletDisplay: widget.walletDisplay,
                    ),
                  ),
                );
                if (mounted) await _load();
              },
              child: Text(L10n.t('activityAll')),
            ),
          ],
        ),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_failed)
          TextButton(
            onPressed: () => _load(),
            child: Text(L10n.t('activityRetry')),
          )
        else if (_records.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              L10n.t('activityEmpty'),
              style: TextStyles.body13Grey,
              textAlign: TextAlign.center,
            ),
          )
        else ...[
          for (final row
              in _showAllRecent ? _records : _records.take(_previewCount))
            _recentRow(_ActivityDisplay(row, widget.walletDisplay)),
          if (_records.length > _previewCount)
            TextButton.icon(
              key: const ValueKey('wallet-toggle-recent'),
              onPressed: () => setState(() => _showAllRecent = !_showAllRecent),
              icon: Icon(
                _showAllRecent
                    ? Icons.keyboard_arrow_up
                    : Icons.keyboard_arrow_down,
              ),
              label: Text(
                _showAllRecent
                    ? L10n.t('profitCollapse')
                    : "${L10n.t('profitExpand')} · ${NumberFormat.decimalPattern(L10n.intlLocale).format(_records.length)}",
              ),
            ),
        ],
      ],
    );
  }

  Widget _recentRow(_ActivityDisplay item) {
    final row = item.row;
    var change = item.delta;
    if (item.transfer) {
      final account = widget.account!;
      final incoming = account.owns(row.destinationAfter);
      final outgoing = account.owns(row.after);
      final amount = item.movedAmount;
      change = incoming == outgoing || amount == null
          ? null
          : "${incoming ? '+' : '-'}$amount";
    }
    return WalletRow(
      key: ValueKey('wallet-activity-${row.id}'),
      icon: change == null
          ? (item.transfer ? Icons.swap_horiz : Icons.receipt_long_outlined)
          : change.startsWith('+')
          ? Icons.south_west
          : Icons.north_east,
      title: item.title,
      subtitle: '${item.action.label} · ${AppDateTime.timestamp(row.time)}',
      amount: change ?? item.movedAmount ?? item.amount(item.asset),
      color: change == null
          ? null
          : change.startsWith('+')
          ? AppColors.success
          : AppColors.danger,
      onTap: () => _details(item),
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
    if (widget.recent) return _recent();
    final assets = <String, String>{
      for (final asset in _currentAssets)
        asset.id: asset.name.trim().isNotEmpty
            ? asset.name.trim()
            : L10n.t(asset.type.name),
    };
    // 已删除资产使用最新快照；同名资产共用选项，并保留全部相关记录。
    for (final record in _records) {
      for (final snapshot in [
        ?record.after,
        ?record.before,
        ?record.destinationAfter,
        ?record.destinationBefore,
      ]) {
        if (widget.account?.owns(snapshot) == false) continue;
        if (snapshot['id'] case final String id) {
          assets.putIfAbsent(id, () => _assetName(snapshot));
        }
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
      title: L10n.t(widget.allAccounts ? 'walletAllActivity' : 'activityTitle'),
      embedded: embedded,
      phase: _refreshing
          ? DataLoadPhase.refreshing
          : _loading && !embedded
          ? DataLoadPhase.reading
          : null,
      child: RefreshIndicator.noSpinner(
        onRefresh: () => _load(notify: true),
        child: CustomScrollView(
          primary: embedded ? false : null,
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: _filters(assetGroups, selectedName)),
            if (_loading)
              const SliverToBoxAdapter()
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
                          walletDisplay: widget.walletDisplay,
                          onTap: () => _details(
                            _ActivityDisplay(row, widget.walletDisplay),
                          ),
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
