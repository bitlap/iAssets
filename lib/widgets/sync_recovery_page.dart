import '../config/asset_config.dart';
import '../models/asset_category.dart';
import '../services/serde/stock_snapshot.dart';
import '../services/serde/converters.dart';
import 'package:intl/intl.dart';
import '../services/settings_service.dart';
import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../services/icloud_storage.dart';
import '../utils/center_toast.dart';
import '../utils/date_time_util.dart';
import 'common/app_action_button.dart';
import 'common/app_borders.dart';
import 'common/app_colors.dart';
import 'common/app_ui.dart';
import 'common/dialog_utils.dart';
import 'common/sensitive_text.dart';

typedef SyncConflict = ({
  String scope,
  String id,
  List<Map<String, dynamic>> versions,
});

/// 普通读取不擅自回退金额；用户可明确选择冲突版本或上一完整保存。
class SyncRecoveryPage extends StatefulWidget {
  const SyncRecoveryPage({super.key});
  @override
  State<SyncRecoveryPage> createState() => _SyncRecoveryPageState();
}

class _SyncRecoveryPageState extends State<SyncRecoveryPage> {
  bool _loading = true;
  Object? _error;
  List<SyncConflict> _conflicts = [];
  List<String> _recoverable = [];
  final Map<String, String> _stockCurrencies = {};
  StockSnapshot? _stockState;
  final Map<String, String> _categoryLabels = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final recovery = await IcloudStorage.recoverableScopes();
      // 损坏文档先提供恢复入口，禁止以空集合代替。
      final conflicts = recovery.isEmpty
          ? await IcloudStorage.syncConflicts()
          : <SyncConflict>[];
      if (recovery.isEmpty) {
        final snapshot = await IcloudStorage.loadStockSnapshot();
        _stockState = snapshot;
        final stocks = snapshot.stocks;
        if (conflicts.any(
          (c) => c.scope == 'settings' && c.id == 'field/asset_section_order',
        )) {
          final settings = await IcloudStorage.pullSettingsFromCloud();
          final stored = settings['asset_categories'];
          final categories = [
            ...AssetCategory.builtIns,
            if (stored is List)
              ...stored.map(AssetCategory.fromJson).whereType<AssetCategory>(),
          ];
          _categoryLabels
            ..clear()
            ..addAll({
              for (final c in categories) c.id: AssetConfig.labelForCategory(c),
            });
        }
        _stockCurrencies
          ..clear()
          ..addAll({for (final stock in stocks) stock.symbol: stock.currency});
      }
      if (mounted) {
        setState(() {
          _recoverable = recovery;
          _conflicts = conflicts;
          _error = IcloudStorage.pendingCloudError;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() operation) async {
    try {
      await operation();
      if (mounted) CenterToast.saved(context);
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    }
    await _load();
  }

  String _scope(String scope) => L10n.t(switch (scope) {
    'stocks' => 'syncItemStocks',
    'assets' => 'tabAsset',
    _ => 'syncItemSettings',
  });

  Future<bool> _confirm(String title, Widget preview) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => dialogFrame(
          context: context,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: TextStyles.dialogTitle),
              const SizedBox(height: 16),
              preview,
              const SizedBox(height: 16),
              actionButtonRow(
                onCancel: () => Navigator.pop(context, false),
                onConfirm: () => Navigator.pop(context, true),
                confirmText: L10n.t('btnSave'),
              ),
            ],
          ),
        ),
      ) ??
      false;

  String _display(Object? value, {String? settingKey}) {
    if (value is bool) {
      if (settingKey == 'sort_ascending' ||
          settingKey == 'asset_sort_ascending') {
        return L10n.t(value ? 'sortAscending' : 'sortDescending');
      }
      return L10n.t(value ? 'activityEnabled' : 'activityDisabled');
    }
    if (value is num) {
      final format = NumberFormat.decimalPattern(L10n.intlLocale)
        ..maximumFractionDigits = 16;
      return format.format(value);
    }
    final text = '$value';
    if (settingKey == 'theme_mode') {
      return L10n.t(switch (text) {
        'light' => 'themeLight',
        'dark' => 'themeDark',
        _ => 'themeSystem',
      });
    }
    if (settingKey == 'preferred_language') {
      return text == 'system'
          ? L10n.t('languageAuto')
          : (L10n.languages[text]?.name ?? text);
    }
    if (settingKey == 'default_fee_type') {
      return L10n.t(
        text == 'percentage' ? 'feeTypePercentage' : 'feeTypeFixed',
      );
    }
    if (settingKey == 'sort_column' || settingKey == 'asset_sort_column') {
      const labels = {
        'profit': 'sortByProfit',
        'holdings': 'sortByHoldings',
        'name': 'sortByName',
        'manual': 'sortByManual',
        'amount': 'sortByAssetAmount',
      };
      if (labels.containsKey(text)) return L10n.t(labels[text]!);
    }
    if (settingKey == 'asset_section_order') {
      return _categoryLabels[text] ?? text;
    }
    return text; // 用户填写的名称不按翻译键改写。
  }

  String? _settingKey(SyncConflict conflict) => conflict.scope == 'settings'
      ? Uri.decodeComponent(conflict.id.substring('field/'.length))
      : null;

  String _conflictTitle(SyncConflict conflict) {
    const labels = {
      'default_currency': 'sectionCurrency',
      'sort_column': 'sortLabel',
      'sort_ascending': 'sortDirectionLabel',
      'default_fee_type': 'feeTypeLabel',
      'default_fee_value': 'sectionFee',
      'asset_sort_column': 'sortLabel',
      'asset_sort_ascending': 'sortDirectionLabel',
      'asset_section_order': 'tabAsset',
      'asset_categories': 'tabAsset',
      'preferred_language': 'languageLabel',
      'theme_mode': 'themeLabel',
      'red_up_green_down': 'redUpGreenDown',
    };
    if (conflict.scope == 'settings') {
      final key = Uri.decodeComponent(conflict.id.substring('field/'.length));
      return labels.containsKey(key)
          ? L10n.t(labels[key]!)
          : _scope(conflict.scope);
    }
    return _scope(conflict.scope);
  }

  Widget _preview(Map<String, dynamic> version, {String? settingKey}) {
    if (version['deleted'] == true) {
      return Text(L10n.t('btnDelete'), style: TextStyles.bodyRegular);
    }
    final raw = version['value'];
    var value = raw is Map && raw['data'] is Map
        ? {
            ...(raw['data'] as Map),
            if (raw['symbol'] is String) 'symbol': raw['symbol'],
            if ((raw['data'] as Map)['currency'] == null &&
                _stockCurrencies[raw['symbol']] != null)
              'currency': _stockCurrencies[raw['symbol']],
          }
        : raw;
    if (value is List) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in value)
            _preview({'value': item}, settingKey: settingKey),
        ],
      );
    }
    if (value is! Map) {
      return SensitiveText(
        _display(value, settingKey: settingKey),
        style: TextStyles.bodyRegular,
      );
    }
    final stockDetails =
        value['companyName'] is String && value['symbol'] is String;
    if (stockDetails && _stockState != null) {
      final current = _stockState!;
      final projected = StockSnapshot(
        stocksFromJson([value.cast<String, dynamic>()]),
        current.operations,
        current.dividends,
        revision: current.revision,
      ).recalculated.stocks.single;
      value = {
        ...value,
        'shares': projected.shares,
        'companyName': projected.companyName,
      };
    }
    const fields = {
      'companyName': 'fieldName',
      'name': 'fieldName',
      'symbol': 'customStockCode',
      'shares': 'recordsDivShares',
      'balance': 'fieldBalance',
      'principal': 'fieldPrincipal',
      'annualRate': 'fieldAnnualRate',
      'amount': 'recordsDivAmountPerShare',
      'currentPrice': 'customStockPrice',
      'nav': 'fieldNav',
      'fee': 'editFeeLabel',
      'date': 'recordsDateLabel',
      'startDate': 'fieldStartDate',
      'customName': 'fieldName',
      'labelKey': 'fieldName',
      'currency': 'customStockCurrency',
      'durationMonths': 'fieldDuration',
      'autoRenew': 'depositAutoRenew',
      'taxRate': 'dividendTaxRateLabel',
      'receivedAmount': 'dividendReceivedAmount',
      'cost': 'recordsOpTotalCost',
      'beforeCost': 'activityBefore',
      'beforeShares': 'activityBefore',
      'referencePrice': 'customStockPrice',
      'note': 'activityNote',
      'createdAt': 'recordsDateLabel',
      'updatedAt': 'recordsOperationTime',
      'operationTime': 'recordsOperationTime',
    };
    final rows = <Widget>[
      if (stockDetails)
        Text(L10n.t('syncStockRecoveryNotice'), style: TextStyles.bodySmall),
    ];
    for (final e in fields.entries) {
      final item = value[e.key];
      if (item == null) continue;
      if (e.key == 'labelKey' &&
          value['customName'] is String &&
          (value['customName'] as String).isNotEmpty) {
        continue;
      }
      final date =
          const {
            'date',
            'startDate',
            'createdAt',
            'updatedAt',
            'operationTime',
          }.contains(e.key)
          ? DateTime.tryParse('$item')
          : null;
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Wrap(
            spacing: 8,
            children: [
              Text(L10n.t(e.value), style: TextStyles.bodySmall),
              SensitiveText(
                date == null
                    ? '${e.key == 'labelKey' ? L10n.t('$item') : _display(item)}${item is num && const {'balance', 'principal', 'amount', 'currentPrice', 'nav', 'fee'}.contains(e.key) && value['currency'] != null ? ' ${value['currency']}' : ''}'
                    : const {'date', 'startDate'}.contains(e.key)
                    ? AppDateTime.date(date)
                    : AppDateTime.timestamp(date, seconds: true),
                style: TextStyles.bodyRegular,
              ),
            ],
          ),
        ),
      );
    }
    for (final nested in {
      'before': 'activityBefore',
      'after': 'activityAfter',
      'adjustment': 'opAdjustPosition',
    }.entries) {
      if (value[nested.key] is Map) {
        rows.add(Text(L10n.t(nested.value), style: TextStyles.subtitle));
        rows.add(_preview({'value': value[nested.key]}));
      }
    }
    // 设置冲突显示保留值，不展示路径、设备标识或版本向量。
    if (rows.isEmpty) {
      for (final item in value.values.where(
        (v) => v is String || v is num || v is bool,
      )) {
        rows.add(SensitiveText(_display(item), style: TextStyles.bodyRegular));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }

  Widget _card(List<Widget> children) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      border: Border.all(color: AppColors.border, width: AppBorders.width),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(L10n.t('syncRecovery'), style: TextStyles.appBarTitle),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _card([
                Text(
                  !SettingsService.cachedSyncEnabled
                      ? L10n.t('syncPrivacyNote')
                      : _error == null
                      ? L10n.t('syncLocalReady')
                      : CenterToast.reason(_error!),
                  style: TextStyles.bodyRegular,
                ),
                const SizedBox(height: AppLayout.sectionGap),
                AppActionButton(
                  onTap: () => _run(IcloudStorage.retrySync),
                  text: L10n.t('analysisRetry'),
                ),
              ]),
              for (final scope in _recoverable) ...[
                const SizedBox(height: AppLayout.sectionGap),
                _card([
                  Text(_scope(scope), style: TextStyles.sectionTitle),
                  const SizedBox(height: AppLayout.sectionGap),
                  AppActionButton(
                    text: L10n.t('syncRecoverPrevious'),
                    onTap: () async {
                      if (await _confirm(
                        L10n.t('syncRecoverPrevious'),
                        Text(_scope(scope), style: TextStyles.bodyRegular),
                      )) {
                        await _run(() => IcloudStorage.recoverScope(scope));
                      }
                    },
                  ),
                ]),
              ],
              if (_conflicts.isNotEmpty) ...[
                const SizedBox(height: AppLayout.sectionGap),
                Text(L10n.t('syncVersions'), style: TextStyles.sectionTitle),
                const SizedBox(height: AppLayout.sectionGap),
                Text(L10n.t('syncRecoveryNotice'), style: TextStyles.bodySmall),
              ],
              for (final conflict in _conflicts) ...[
                const SizedBox(height: AppLayout.sectionGap),
                _card([
                  Text(
                    _conflictTitle(conflict),
                    style: TextStyles.sectionTitle,
                  ),
                  for (var i = 0; i < conflict.versions.length; i++) ...[
                    const SizedBox(height: AppLayout.sectionGap),
                    Text(
                      '${L10n.t('versionLabel')} ${i + 1}',
                      style: TextStyles.subtitle,
                    ),
                    _preview(
                      conflict.versions[i],
                      settingKey: _settingKey(conflict),
                    ),
                    const SizedBox(height: AppLayout.listItemGap),
                    AppActionButton(
                      text: L10n.t('btnSave'),
                      onTap: () async {
                        final version = conflict.versions[i];
                        if (await _confirm(
                          L10n.t('syncVersions'),
                          _preview(version, settingKey: _settingKey(conflict)),
                        )) {
                          await _run(
                            () => IcloudStorage.resolveSyncConflict(
                              conflict.scope,
                              conflict.id,
                              version,
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ]),
              ],
            ],
          ),
  );
}
