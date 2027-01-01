import 'common/app_glass_transition.dart';
import 'common/market_time_display.dart';
import '../utils/market_hours.dart';
import 'common/scroll_edges.dart';
import 'common/data_load_status.dart';
import '../services/serde/closed_position.dart';
import '../utils/currency_util.dart';
import '../models/corporate_action.dart';
import 'stock/corporate_action_sheet.dart';
import 'stock/trading_account.dart';
import 'stock/stock_logo.dart';
import '../config/app_config.dart';
import '../models/asset_category.dart';
import '../services/serde/stock_snapshot.dart';
import '../services/serde/sync_request_history.dart';
import '../services/serde/converters.dart';
import '../services/settings_service.dart';

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../services/icloud_storage.dart';
import '../utils/center_toast.dart';
import '../utils/date_time_util.dart';
import 'common/app_action_button.dart';
import 'common/app_borders.dart';
import 'common/app_colors.dart';
import 'common/app_ui.dart';
import 'common/app_tap_surface.dart';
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
  bool _busy = false;
  SyncRequestHistory _history = const SyncRequestHistory();
  bool _historyUnavailable = false;
  Object? _error;
  List<SyncConflict> _conflicts = [];
  final Set<String> _expandedKinds = {};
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
      _history = await IcloudStorage.syncRequestHistory();
      _historyUnavailable = false;
    } catch (_) {
      _historyUnavailable = true;
    }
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
          ..addAll({
            for (final stock in stocks) stock.positionKey: stock.currency,
          });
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

  Future<void> _run(
    Future<void> Function() operation, {
    bool restore = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await operation();
      if (mounted) {
        CenterToast.saved(
          context,
          message: restore
              ? L10n.t('syncRestoreDone')
              : L10n.t('syncRetryDone'),
        );
      }
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  String _scope(String scope) => L10n.t(switch (scope) {
    'stocks' => 'tabStock',
    'assets' => 'tabAsset',
    'portfolio' => 'assetTotalAssets',
    'profits' => 'syncProfitHistory',
    _ => 'syncItemSettings',
  });

  Future<bool> _confirm(String title, Widget preview, {String? action}) async =>
      await showAppDialog<bool>(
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
                confirmText: action ?? L10n.t('syncRestoreAction'),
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
      if (settingKey == 'default_fee_value') {
        return CurrencyUtil.formatExactDecimal(value);
      }
      // 用可还原原数值的最短表示，避免强制展开小数引入浮点尾数。
      final raw = value.toString();
      return CurrencyUtil.localizeNumericText(
        raw.endsWith('.0') ? raw.substring(0, raw.length - 2) : raw,
        grouped: true,
      );
    }
    if (settingKey?.startsWith('hours_') == true) {
      final h = MarketHours.decode(value);
      if (h != null) return MarketTimeDisplay.range(h);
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
          : L10n.languages[L10n.normalizePreference(text)]!.name;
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
      for (final zone in MarketHours.presets.keys) {
        if (MarketHours.key(zone) == key) {
          return '${L10n.t("marketHours")} · ${L10n.t(MarketHours.presets[zone]!.label)}';
        }
      }
      return labels.containsKey(key)
          ? L10n.t(labels[key]!)
          : _scope(conflict.scope);
    }
    return _scope(conflict.scope);
  }

  String _positionLabel(String key) {
    final stock = _stockState?.stocks
        .where((s) => s.positionKey == key)
        .firstOrNull;
    return stock == null
        ? key.replaceFirst(RegExp(r'::[0-9a-f]{32}$'), '')
        : withAccount(stock.symbol, stock);
  }

  Widget _preview(
    Map<String, dynamic> version, {
    String? settingKey,
    String? kind,
  }) {
    if (version['deleted'] == true) {
      return Text(L10n.t('btnDelete'), style: TextStyles.bodyRegular);
    }
    final raw = version['value'];
    var value = raw is Map && raw['data'] is Map
        ? {
            ...(raw['data'] as Map),
            if (raw['symbol'] is String)
              'symbol': _positionLabel(raw['symbol'] as String),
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
            _preview({'value': item}, settingKey: settingKey, kind: kind),
        ],
      );
    }
    if (value is! Map) {
      return SensitiveText(
        _display(value, settingKey: settingKey),
        style: TextStyles.bodyRegular,
      );
    }
    if (kind == 'closed' && value['stock'] is Map) {
      final position = ClosedPosition.fromJson(value.cast<String, dynamic>());
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.listItemGap,
        children: [
          Text(
            '${withAccount(position.stock.companyName, position.stock)} · ${AppDateTime.timestamp(position.sale.date, seconds: true)}',
            style: TextStyles.body13,
          ),
          SensitiveText(
            '${L10n.t("closedNet")}  ${CurrencyUtil.formatMoney(position.net, position.stock.currency)}',
            style: TextStyles.body13,
          ),
          Text(
            '${L10n.t("recordsOpTab")} (${position.operations.length}) · ${L10n.t("dividendRecords")} (${position.dividends.length})',
            style: TextStyles.caption,
          ),
          for (final row in position.dividends)
            SensitiveText(
              '${AppDateTime.date(row.date)} · ${CurrencyUtil.formatMoney(row.afterTaxAmount, row.currency)}',
              style: TextStyles.body13,
            ),
        ],
      );
    }
    if (kind == 'profit') {
      value = {'currency': AppConfig.defaultCurrency, ...value};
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
        'companyName': withAccount(projected.companyName, projected),
      };
    }
    final fields = {
      'totalProfit': 'assetTotalProfit',
      'baseline': 'syncProfitBaseline',
      'day': 'recordsDateLabel',
      'companyName': 'fieldName',
      'name': 'fieldName',
      'symbol': 'customStockCode',
      'shares': kind == 'dividend'
          ? 'dividendEditSharesLabel'
          : 'recordsDivShares',
      'balance': 'fieldBalance',
      'principal': 'fieldPrincipal',
      'interest': 'incomeActual',
      'paidOn': 'incomeDate',
      'capitalized': 'activityRenew',
      'annualRate': 'fieldAnnualRate',
      'amount': kind == 'operation'
          ? 'editPriceHint'
          : 'recordsDivAmountPerShare',
      'currentPrice': 'customStockPrice',
      'nav': 'fieldNav',
      'fee': 'editFeeLabel',
      'date': kind == 'dividend' ? 'dividendDateLabel' : 'recordsDateLabel',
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
      'executedAt': 'entryExecutionTime',
      'time': 'recordsOperationTime',
      'action': 'syncRecordType',
      'type': kind == 'operation' ? 'syncRecordType' : 'assetCategoryName',
      '_categoryName': 'assetCategoryName',
    };
    final rows = <Widget>[
      if (stockDetails)
        Text(L10n.t('syncStockRecoveryNotice'), style: TextStyles.bodySmall),
      if (stockDetails && value['isCustom'] == true)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppLayout.listItemGap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Text(
                  L10n.t('customStockImage'),
                  style: TextStyles.bodySmall,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: StockLogo(
                        stock: stocksFromJson([value.cast<String, dynamic>()])
                            .single
                            .copyWith(customLogoSpecified: true),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
    for (final e in fields.entries) {
      final item = value[e.key];
      if (item == null) continue;
      if (e.key == 'type' && value['action'] != null) continue;
      if (e.key == 'labelKey' &&
          value['customName'] is String &&
          (value['customName'] as String).isNotEmpty) {
        continue;
      }
      final date =
          const {
            'date',
            'day',
            'startDate',
            'paidOn',
            'createdAt',
            'updatedAt',
            'operationTime',
            'executedAt',
            'time',
          }.contains(e.key)
          ? DateTime.tryParse('$item')
          : null;
      String display;
      if (date != null) {
        display = const {'date', 'day', 'startDate', 'paidOn'}.contains(e.key)
            ? AppDateTime.date(date)
            : AppDateTime.timestamp(date, seconds: true);
      } else if (e.key == 'taxRate' && item is num) {
        display = '${CurrencyUtil.formatExactDecimal(item, asPercent: true)}%';
      } else if (e.key == 'annualRate' && item is num) {
        display = '${CurrencyUtil.formatExactDecimal(item)}%';
      } else if ((e.key == 'shares' || e.key == 'beforeShares') &&
          item is num) {
        display = item is int
            ? item.toString()
            : CurrencyUtil.formatInput(item.toDouble());
      } else if (e.key == 'type') {
        const types = {
          'cash',
          'timeDeposit',
          'wealthProduct',
          'current',
          'providentFund',
        };
        display = item == 'corporateAction'
            ? L10n.t('corporateActions')
            : types.contains('$item')
            ? L10n.t('$item')
            : item == '买入'
            ? L10n.t('opBuy')
            : item == '卖出'
            ? L10n.t('opSell')
            : _display(item);
      } else if (e.key == 'action') {
        const actions = {
          'open': 'opOpenPosition',
          'add': 'opAddPosition',
          'reduce': 'opReducePosition',
          'close': 'opClosePosition',
          'adjust': 'opAdjustPosition',
          'create': 'activityCreate',
          'edit': 'activityEdit',
          'renew': 'activityRenew',
          'interest': 'depositIncome',
          'move': 'activityMove',
          'delete': 'activityDelete',
        };
        display = actions.containsKey('$item')
            ? L10n.t(actions['$item']!)
            : _display(item);
      } else if (e.key == 'labelKey') {
        display = L10n.t('$item');
      } else {
        display = _display(item);
        final currency = value['currency'];
        if (item is num &&
            const {
              'balance',
              'principal',
              'interest',
              'amount',
              'currentPrice',
              'referencePrice',
              'nav',
              'fee',
              'receivedAmount',
              'cost',
              'beforeCost',
              'totalProfit',
              'baseline',
            }.contains(e.key)) {
          // 保留冲突预览中可供比对的原始精度和千分位。
          display = CurrencyUtil.formatExactDecimal(item);
          if (currency is String && currency.isNotEmpty) {
            display = CurrencyUtil.moneyFromNumericText(
              display,
              currency,
              grouped: false,
            );
          }
        }
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppLayout.listItemGap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Text(
                  e.key == 'beforeCost'
                      ? '${L10n.t('activityBefore')} · ${L10n.t('recordsOpTotalCost')}'
                      : e.key == 'beforeShares'
                      ? '${L10n.t('activityBefore')} · ${L10n.t('recordsDivShares')}'
                      : e.key == 'annualRate'
                      ? AssetConfig.annualRateLabel
                      : L10n.t(e.value),
                  style: TextStyles.bodySmall,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: SensitiveText(
                  display,
                  textAlign: TextAlign.end,
                  style: TextStyles.bodyRegular,
                ),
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
        rows.add(
          _preview({
            'value': {
              ...(value[nested.key] as Map),
              if (value['currency'] != null) 'currency': value['currency'],
            },
          }, kind: kind),
        );
      }
    }
    if (value['corporateAction'] is Map) {
      final resolution = CorporateActionResolution.fromJson(
        (value['corporateAction'] as Map).cast<String, dynamic>(),
      );
      rows.add(
        Text(
          '${corporateActionLabel(resolution.event)} · ${corporateActionRatio(resolution.event)}',
          style: TextStyles.subtitle,
        ),
      );
      rows.add(
        Text(
          '${AppDateTime.date(resolution.event.date)} · ${L10n.t(resolution.applied ? 'corporateApply' : 'corporateHandled')}',
          style: TextStyles.bodyRegular,
        ),
      );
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

  String _kind(SyncConflict conflict) => conflict.scope == 'portfolio'
      ? 'portfolio'
      : conflict.scope == 'profits'
      ? 'profit'
      : const {
          'field/asset_categories',
          'field/asset_section_order',
        }.contains(conflict.id)
      ? 'category'
      : conflict.id.split('/').first;

  String _kindLabel(String kind) => L10n.t(switch (kind) {
    'portfolio' => 'assetTotalAssets',
    'profit' => 'syncProfitHistory',
    'closed' => 'closedPositions',
    'stock' => 'syncHoldingDetails',
    'operation' => 'syncTrades',
    'dividend' => 'dividendOverviewTitle',
    'asset' => 'tabAsset',
    'activity' => 'activityTitle',
    'category' => 'syncCategories',
    _ => 'syncItemSettings',
  });

  IconData _kindIcon(String kind) => switch (kind) {
    'profit' => Icons.timeline,
    'closed' => Icons.history,
    'stock' => Icons.show_chart,
    'operation' => Icons.swap_horiz,
    'dividend' => Icons.payments_outlined,
    'asset' => Icons.account_balance_wallet_outlined,
    'activity' => Icons.history,
    'category' => Icons.category_outlined,
    _ => Icons.settings_outlined,
  };

  String _stockLabel(Map<dynamic, dynamic> stock) {
    final symbol = stock['symbol'] as String;
    final id = stock['institutionId'];
    return id is String ? '$symbol · ${accountName(id)}' : symbol;
  }

  String _recordName(SyncConflict conflict) {
    if (conflict.scope == 'settings') return _conflictTitle(conflict);
    if (conflict.scope == 'portfolio') return conflict.id.split('/').first;
    if (conflict.scope == 'profits') {
      return L10n.t(switch (conflict.id.split('/').first) {
        'daily' => 'syncDailyProfits',
        'intraday' => 'syncIntradayProfits',
        _ => 'syncProfitBaseline',
      });
    }
    for (final version in conflict.versions) {
      final raw = version['value'];
      if (raw is Map) {
        final data = raw['data'] is Map ? raw['data'] as Map : raw;
        if (data['stock'] is Map) {
          final stock = data['stock'] as Map;
          return _stockLabel(stock);
        }
        if (data['name'] is String) return data['name'] as String;
        if (raw['symbol'] is String) {
          return _positionLabel(raw['symbol'] as String);
        }
        if (data['symbol'] is String) return _stockLabel(data);
        for (final key in ['after', 'before']) {
          if (data[key] is Map && (data[key] as Map)['name'] is String) {
            return (data[key] as Map)['name'] as String;
          }
        }
      }
    }
    return _kindLabel(_kind(conflict));
  }

  String _scopeDetails(String scope) => switch (scope) {
    'stocks' =>
      '${L10n.t('syncHoldingDetails')} · ${L10n.t('syncTrades')} · ${L10n.t('dividendOverviewTitle')}',
    'assets' => '${L10n.t('tabAsset')} · ${L10n.t('activityTitle')}',
    'profits' =>
      '${L10n.t('syncDailyProfits')} · ${L10n.t('syncIntradayProfits')} · ${L10n.t('syncProfitBaseline')}',
    _ => _scope(scope),
  };

  Widget _section(IconData icon, String title) => Row(
    children: [
      Icon(icon, size: 20, color: AppColors.accent),
      const SizedBox(width: 8),
      Expanded(child: Text(title, style: TextStyles.sectionTitle)),
    ],
  );

  Widget _conflictCard(SyncConflict conflict) => _card([
    Text(_recordName(conflict), style: TextStyles.bodyMedium),
    for (var i = 0; i < conflict.versions.length; i++) ...[
      const SizedBox(height: AppLayout.sectionGap),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppLayout.cardRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${L10n.t('versionLabel')} ${i + 1}',
              style: TextStyles.subtitle,
            ),
            const SizedBox(height: AppLayout.listItemGap),
            _preview(
              conflict.versions[i],
              settingKey: _settingKey(conflict),
              kind: _kind(conflict),
            ),
            const SizedBox(height: AppLayout.sectionGap),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                icon: const Icon(Icons.restore, size: 18),
                label: Text(L10n.t('syncRestoreAction')),
                onPressed: _busy
                    ? null
                    : () async {
                        final version = conflict.versions[i];
                        if (await _confirm(
                          L10n.t('syncRestoreAction'),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '${_kindLabel(_kind(conflict))} · ${_recordName(conflict)}',
                                style: TextStyles.subtitle,
                              ),
                              const SizedBox(height: AppLayout.sectionGap),
                              Text(
                                L10n.t('syncRestoreDescription'),
                                style: TextStyles.bodySmall,
                              ),
                              const SizedBox(height: AppLayout.sectionGap),
                              _preview(
                                version,
                                settingKey: _settingKey(conflict),
                                kind: _kind(conflict),
                              ),
                            ],
                          ),
                        )) {
                          await _run(
                            () => IcloudStorage.resolveSyncConflict(
                              conflict.scope,
                              conflict.id,
                              version,
                            ),
                            restore: true,
                          );
                        }
                      },
              ),
            ),
          ],
        ),
      ),
    ],
  ]);

  Widget _conflictGroup(String kind) {
    final records = _conflicts.where((c) => _kind(c) == kind).toList();
    final expanded = _expandedKinds.contains(kind);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: expanded,
          child: AppTapSurface(
            key: ValueKey('sync-conflict-group-$kind'),
            effect: AppPress.row,
            onTap: () => setState(() {
              if (!_expandedKinds.remove(kind)) {
                _expandedKinds.add(kind);
              }
            }),
            child: Row(
              children: [
                Icon(_kindIcon(kind), size: 18, color: AppColors.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: _kindLabel(kind)),
                        TextSpan(
                          text: ' (${records.length})',
                          style: TextStyles.body13.copyWith(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                    style: TextStyles.listTileTitle.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                    softWrap: true,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  size: 18,
                  color: AppColors.textTertiary,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          for (final conflict in records) ...[
            const SizedBox(height: AppLayout.sectionGap),
            _conflictCard(conflict),
          ],
      ],
    );
  }

  Widget _syncTime(String label, DateTime? value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(L10n.t(label), style: TextStyles.bodySmall)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            _historyUnavailable
                ? '—'
                : value == null
                ? L10n.t('cryptoNoTime')
                : AppDateTime.timestamp(value, seconds: true),
            textAlign: TextAlign.end,
            style: TextStyles.bodySmall.copyWith(color: AppColors.textPrimary),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final enabled = SettingsService.cachedSyncEnabled;
    final kinds = _conflicts.map(_kind).toSet();
    return Scaffold(
      appBar: AppBar(
        title: Text(L10n.t('syncRecovery'), style: TextStyles.appBarTitle),
      ),
      body: _loading
          ? const Center(child: DataLoadStatus())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _card([
                  _section(
                    _error != null
                        ? Icons.cloud_off_outlined
                        : enabled
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined,
                    L10n.t('sectionSync'),
                  ),
                  const SizedBox(height: AppLayout.sectionGap),
                  Text(
                    !enabled
                        ? L10n.t('syncPrivacyNote')
                        : _error == null
                        ? L10n.t('syncLocalReady')
                        : CenterToast.reason(_error!),
                    style: TextStyles.bodyRegular,
                  ),
                  if (enabled && IcloudStorage.accountChangePending) ...[
                    const SizedBox(height: AppLayout.sectionGap),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        icon: const Icon(
                          Icons.account_circle_outlined,
                          size: 18,
                        ),
                        label: Text(L10n.t('syncUseAccount')),
                        onPressed: _busy
                            ? null
                            : () async {
                                if (await _confirm(
                                  L10n.t('syncUseAccount'),
                                  Text(
                                    L10n.t('syncAccountMergeWarning'),
                                    style: TextStyles.bodyRegular,
                                  ),
                                  action: L10n.t('syncUseAccount'),
                                )) {
                                  await _run(
                                    IcloudStorage.confirmCurrentAccount,
                                  );
                                }
                              },
                      ),
                    ),
                  ],
                  if (enabled) ...[
                    const SizedBox(height: AppLayout.sectionGap),
                    _syncTime('syncLastSuccess', _history.completedAt),
                    _syncTime('syncLastAttempt', _history.attemptedAt),
                    const SizedBox(height: AppLayout.listItemGap),
                    Text(
                      L10n.t(
                        _historyUnavailable
                            ? 'syncTimeUnavailable'
                            : 'syncTimeHint',
                      ),
                      style: TextStyles.bodySmall,
                    ),
                    const SizedBox(height: AppLayout.sectionGap),
                    Text(
                      L10n.t('syncRetryDescription'),
                      style: TextStyles.bodySmall,
                    ),
                    const SizedBox(height: AppLayout.listItemGap),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        icon: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync, size: 18),
                        label: Text(L10n.t('syncRetryAction')),
                        onPressed: _busy
                            ? null
                            : () => _run(IcloudStorage.retrySync),
                      ),
                    ),
                  ],
                ]),
                for (final scope in _recoverable) ...[
                  const SizedBox(height: AppLayout.sectionGap),
                  _card([
                    _section(Icons.restore_page_outlined, _scope(scope)),
                    const SizedBox(height: AppLayout.sectionGap),
                    Text(_scopeDetails(scope), style: TextStyles.bodyRegular),
                    const SizedBox(height: AppLayout.sectionGap),
                    Text(
                      L10n.t('syncBackupDescription'),
                      style: TextStyles.bodySmall,
                    ),
                    const SizedBox(height: AppLayout.sectionGap),
                    AppActionButton(
                      text: L10n.t('syncRecoverPrevious'),
                      autoLoading: false,
                      onTap: _busy
                          ? null
                          : () async {
                              if (await _confirm(
                                L10n.t('syncRecoverPrevious'),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      _scopeDetails(scope),
                                      style: TextStyles.bodyMedium,
                                    ),
                                    const SizedBox(
                                      height: AppLayout.sectionGap,
                                    ),
                                    Text(
                                      L10n.t('syncBackupDescription'),
                                      style: TextStyles.bodySmall,
                                    ),
                                  ],
                                ),
                                action: L10n.t('syncRecoverPrevious'),
                              )) {
                                await _run(
                                  () => IcloudStorage.recoverScope(scope),
                                  restore: true,
                                );
                              }
                            },
                    ),
                  ]),
                ],
                if (_conflicts.isNotEmpty) ...[
                  const SizedBox(height: AppLayout.sectionGap),
                  Text(L10n.t('syncVersions'), style: TextStyles.sectionTitle),
                  const SizedBox(height: AppLayout.listItemGap),
                  Text(
                    L10n.t('syncRecoveryNotice'),
                    style: TextStyles.bodySmall,
                  ),
                  // 小字号说明补足段落留白；分类之间仍统一使用 sectionGap。
                  const SizedBox(height: AppLayout.listItemGap),
                ],
                for (final kind in [
                  'stock',
                  'closed',
                  'operation',
                  'dividend',
                  'profit',
                  'asset',
                  'activity',
                  'category',
                  'field',
                ])
                  if (kinds.contains(kind)) ...[
                    const SizedBox(height: AppLayout.sectionGap),
                    _conflictGroup(kind),
                  ],
              ],
            ).withScrollEdges(),
    );
  }
}
