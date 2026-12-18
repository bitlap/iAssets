import '../../config/asset_config.dart';
import '../../config/institution.dart';
import '../../models/deposit_term.dart';
import '../common/demo_scope.dart';
import '../../utils/date_time_util.dart';
import '../common/app_filter_dropdown.dart';
import '../common/dialog_utils.dart';
import '../common/empty_state_widget.dart';
import '../common/sliver_empty_state.dart';
import '../common/form_sheet.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../models/asset_activity.dart';
import '../../models/asset_category.dart';
import '../../services/icloud_storage.dart';
import '../../utils/asset_calculator.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/portfolio_panes.dart';
import '../common/sensitive_text.dart';
import '../../utils/center_toast.dart';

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
  bool _loading = true, _failed = false;
  String _action = 'all';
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
    try {
      // 筛选也包含尚无操作记录的现有资产，查看记录不触发自动转存。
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
            !records.any((r) => r.assetId == _asset)) {
          _asset = null;
        }
        _loading = false;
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
          _failed = true;
        });
      }
    }
  }

  String _name(AssetActivity record) {
    final data = record.after ?? record.before!;
    return (data['name'] as String?)?.isNotEmpty == true
        ? data['name'] as String
        : L10n.t(data['type'] as String);
  }

  String _amount(Map<String, dynamic>? data) {
    if (data == null) return '—';
    final asset = AssetBase.fromJson(data);
    return CurrencyUtil.formatMoney(
      AssetCalculator.getAssetValue(asset, asset.currency),
      asset.currency,
    );
  }

  String _category(Map<String, dynamic> data) {
    if (data['_categoryName'] is String) return data['_categoryName'] as String;
    final id = data['categoryId'] as String? ?? data['type'] as String;
    for (final category in AssetCategory.builtIns) {
      if (category.id == id) return L10n.t(category.labelKey);
    }
    return id;
  }

  List<Widget> _changeSummary(AssetActivity record) {
    final before = record.before, after = record.after;
    final rows = <Widget>[];
    if (before != null && after != null) {
      if (before['name'] != after['name']) {
        rows.add(
          Text(
            '${L10n.t('fieldName')}: ${before['name']?.toString().isNotEmpty == true ? before['name'] : '—'} → ${after['name']?.toString().isNotEmpty == true ? after['name'] : '—'}',
            style: TextStyles.body13,
          ),
        );
      }
      if (before['institutionId'] != after['institutionId']) {
        rows.add(
          Text(
            "${L10n.t('institution')}: ${Institution.label(before['institutionId'] as String?)} → ${Institution.label(after['institutionId'] as String?)}",
            style: TextStyles.body13,
          ),
        );
      }
      if (_category(before) != _category(after)) {
        rows.add(
          Text(
            '${L10n.t('assetCategoryName')}: ${_category(before)} → ${_category(after)}',
            style: TextStyles.body13,
          ),
        );
      }
    }
    if (rows.isEmpty || _amount(before) != _amount(after)) {
      rows.add(
        SensitiveText(
          '${_amount(before)} → ${_amount(after)}',
          style: TextStyles.body13,
        ),
      );
    }
    return rows;
  }

  IconData _icon(String action) => switch (action) {
    'create' => Icons.add_circle_outline,
    'delete' => Icons.delete_outline,
    'move' => Icons.drive_file_move_outline,
    'renew' => Icons.autorenew,
    _ => Icons.edit_outlined,
  };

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
      assets.putIfAbsent(record.assetId, () => _name(record).trim());
    }
    final assetGroups = <String, String>{};
    for (final entry in assets.entries) {
      assetGroups.putIfAbsent(entry.value, () => entry.key);
    }
    final selectedName = assets[_asset];
    final cutoff = DateTime.now().subtract(Duration(days: _days));
    final visible = _records
        .where(
          (r) =>
              (_days == 0 || !r.time.isBefore(cutoff)) &&
              (_action == 'all' || r.action == _action) &&
              (selectedName == null || assets[r.assetId] == selectedName),
        )
        .toList();
    final embedded = widget.inlineAssets != null;
    return PortfolioHistory(
      title: L10n.t('activityTitle'),
      embedded: embedded,
      child: RefreshIndicator(
        onRefresh: () => _load(notify: true),
        child: CustomScrollView(
          primary: embedded ? false : null,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final vertical =
                            constraints.maxWidth < 380 ||
                            MediaQuery.textScalerOf(context).scale(1) > 1.3;
                        Widget field(Widget child) =>
                            vertical ? child : Expanded(child: child);
                        final fields = [
                          field(
                            AppFilterDropdown<String>(
                              value: assetGroups[selectedName],
                              items: [
                                DropdownMenuItem(
                                  value: null,
                                  child: Text(
                                    L10n.t('activityAllAssets'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                ...assetGroups.entries.map(
                                  (a) => DropdownMenuItem(
                                    value: a.value,
                                    child: Text(
                                      a.key,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (value) =>
                                  setState(() => _asset = value),
                            ),
                          ),
                          SizedBox(
                            width: vertical ? 0 : 16,
                            height: vertical ? AppLayout.sectionGap : 0,
                          ),
                          field(
                            AppFilterDropdown<int>(
                              value: _days,
                              items: PortfolioHistory.timeRangeItems,
                              onChanged: (value) =>
                                  setState(() => _days = value ?? 30),
                            ),
                          ),
                        ];
                        return vertical
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: fields,
                              )
                            : Row(children: fields);
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SingleChildScrollView(
                      key: const ValueKey('asset-activity-actions'),
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: AppLayout.sectionGap,
                        children: [
                          for (final action in [
                            'all',
                            'create',
                            'edit',
                            'renew',
                            'move',
                            'delete',
                          ])
                            FilterPill(
                              label: L10n.t(
                                'activity${action[0].toUpperCase()}${action.substring(1)}',
                              ),
                              selected: _action == action,
                              onTap: () => setState(() => _action = action),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_failed)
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EmptyStateWidget(
                      icon: Icons.history,
                      title: L10n.t('activityEmpty'),
                    ),
                    if (_asset != null || _action != 'all' || _days != 0)
                      TextButton(
                        onPressed: () => setState(() {
                          _asset = null;
                          _action = 'all';
                          _days = 0;
                        }),
                        child: Text(L10n.t('activityAll')),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppLayout.sectionGap,
                      ),
                      child: Text(
                        L10n.t('activityHistoryHint'),
                        style: TextStyles.caption,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              )
            else
              SliverList.list(
                children: [
                  for (final (index, record) in visible.indexed)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        index == 0
                            ? AppLayout.sectionGap
                            : AppLayout.listItemGap,
                        16,
                        0,
                      ),
                      child: Material(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(15),
                        child: ListTile(
                          key: ValueKey('activity-card-${record.id}'),
                          minTileHeight: 0,
                          minVerticalPadding: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          leading: Icon(
                            _icon(record.action),
                            color: AppColors.accent,
                          ),
                          title: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: AppLayout.listItemGap,
                            children: [
                              Text(_name(record), style: TextStyles.subtitle),
                              ..._changeSummary(record),
                              Text(
                                '${L10n.t('activity${record.action[0].toUpperCase()}${record.action.substring(1)}')} · ${AppDateTime.timestamp(record.time)}',
                                style: TextStyles.caption,
                              ),
                            ],
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _details(record),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppLayout.sectionGap,
                    ),
                    child: Text(
                      L10n.t('activityHistoryHint'),
                      style: TextStyles.caption,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _details(AssetActivity record) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (detailContext) => Scaffold(
          appBar: AppBar(
            title: Text(
              L10n.t('activityDetails'),
              style: TextStyles.appBarTitle,
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: AppLayout.sectionGap,
            ),
            children: [
              Text(_name(record), style: TextStyles.sectionTitle),
              const SizedBox(height: AppLayout.sectionGap),
              Text(
                '${L10n.t('activity${record.action[0].toUpperCase()}${record.action.substring(1)}')} · ${AppDateTime.timestamp(record.time, seconds: true)}',
                style: TextStyles.caption,
              ),
              const SizedBox(height: AppLayout.sectionGap),
              for (final entry in [
                (L10n.t('activityBefore'), record.before),
                (L10n.t('activityAfter'), record.after),
              ]) ...[
                Text(entry.$1, style: TextStyles.subtitle),
                const SizedBox(height: AppLayout.sectionGap),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: AppLayout.sectionGap,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: entry.$2 == null
                      ? Text('—', style: TextStyles.body13Grey)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppLayout.listItemGap,
                          children: [
                            _detailRow(
                              L10n.t('fieldName'),
                              (entry.$2!['name'] as String?) ?? '',
                            ),
                            if (record.before?['institutionId'] != null ||
                                record.after?['institutionId'] != null)
                              _detailRow(
                                L10n.t('institution'),
                                Institution.label(
                                  entry.$2!['institutionId'] as String?,
                                ),
                              ),
                            _detailRow(
                              L10n.t('assetCategoryName'),
                              _category(entry.$2!),
                            ),
                            _detailRow(
                              L10n.t('feeAmountLabel'),
                              _amount(entry.$2!),
                            ),
                            for (final field in <String, String>{
                              'principal': 'fieldPrincipal',
                              'annualRate': 'fieldAnnualRate',
                              'durationMonths': 'fieldDuration',
                              'shares': 'searchShares',
                              'nav': 'fieldNav',
                              'startDate': 'fieldStartDate',
                              'autoRenew': 'depositAutoRenew',
                            }.entries)
                              if (entry.$2!.containsKey(field.key))
                                _detailRow(
                                  field.key == 'annualRate'
                                      ? AssetConfig.annualRateLabel
                                      : L10n.t(field.value),
                                  _value(
                                    field.key,
                                    entry.$2![field.key],
                                    entry.$2!['currency'] as String? ?? 'USD',
                                  ),
                                ),
                          ],
                        ),
                ),
                const SizedBox(height: AppLayout.sectionGap),
              ],
              _ActivityNoteEditor(record: record, onSaved: _load),
              const SizedBox(height: AppLayout.sectionGap),
              Text(L10n.t('activitySnapshotHint'), style: TextStyles.caption),
            ],
          ),
        ),
      ),
    );
  }

  String _value(String key, dynamic value, String currency) {
    if (value is bool) {
      return L10n.t(value ? 'activityEnabled' : 'activityDisabled');
    }
    if (key == 'startDate') {
      return DateFormat.yMd(
        L10n.intlLocale,
      ).format(DateTime.parse(value as String));
    }
    if (value is num) {
      final number = value.toDouble();
      return switch (key) {
        'principal' => CurrencyUtil.formatMoney(number, currency),
        'nav' => CurrencyUtil.formatMoney(number, currency, digits: 4),
        'annualRate' => '${CurrencyUtil.formatDecimal(number)}%',
        'shares' => CurrencyUtil.formatQuantity(number),
        'durationMonths' => CurrencyUtil.formatDecimal(number, digits: 0),
        _ => CurrencyUtil.formatDecimal(number),
      };
    }
    return value.toString();
  }

  Widget _detailRow(String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyles.caption.copyWith(height: 13 * 1.2 / 11),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: SensitiveText(
          value,
          textAlign: TextAlign.end,
          style: TextStyles.body13.copyWith(height: 1.2),
        ),
      ),
    ],
  );
}

class _ActivityNoteEditor extends StatefulWidget {
  final AssetActivity record;
  final Future<void> Function() onSaved;
  const _ActivityNoteEditor({required this.record, required this.onSaved});
  @override
  State<_ActivityNoteEditor> createState() => _ActivityNoteEditorState();
}

class _ActivityNoteEditorState extends State<_ActivityNoteEditor> {
  late final TextEditingController _note = TextEditingController(
    text: widget.record.note,
  );
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _note.addListener(_refresh);
  }

  void _refresh() => setState(() {});
  bool get _changed =>
      _note.text.trim() != widget.record.note.trim() &&
      _note.text.length <= 500;
  Future<void> _save() async {
    if (_saving || !_changed) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await (DemoScope.read(context)?.annotateAssetActivity ??
          IcloudStorage.annotateAssetActivity)(widget.record.id, _note.text);
      await widget.onSaved();
      if (mounted) {
        CenterToast.saved(context);
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        CenterToast.failure(context, error);
        setState(() {
          _saving = false;
          _error = CenterToast.failureText(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppFormFieldGroup(
        key: const ValueKey('activity-note-group'),
        label: L10n.t('activityNote'),
        child: TextField(
          controller: _note,
          maxLines: 3,
          maxLength: 500,
          style: TextStyles.inputText,
          decoration: appInputDecoration(),
        ),
      ),
      if (_error != null)
        Text(
          _error!,
          style: TextStyles.caption.copyWith(color: AppColors.danger),
        ),
      const SizedBox(height: AppFormSpacing.action),
      SizedBox(
        width: double.infinity,
        child: confirmButton(
          onTap: _saving || !_changed ? null : _save,
          text: L10n.t('btnSave'),
          bgColor: AppColors.primaryButton,
        ),
      ),
    ],
  );
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }
}
