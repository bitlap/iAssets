import '../common/scroll_edges.dart';
import 'trading_account.dart';
import '../common/sensitive_text.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_number_field.dart';
import '../common/app_ui.dart';
import '../common/change_preview.dart';
import '../common/dialog_utils.dart';
import '../common/form_sheet.dart';
import 'stock_entry_header.dart';
import '../../utils/center_toast.dart';
import '../common/operation_feedback_anchor.dart';

/// 校正最终持仓，不创建虚构买卖。保存失败保留输入，成功后由弹窗关闭。
class PositionAdjustmentSheet extends StatefulWidget {
  final StockModel stock;
  final double initialCost;
  final List<StockModel> holdings;
  final Future<void> Function(double shares, double cost, String? account)
  onSave;
  const PositionAdjustmentSheet({
    super.key,
    required this.stock,
    required this.initialCost,
    required this.onSave,
    this.holdings = const [],
  });
  @override
  State<PositionAdjustmentSheet> createState() =>
      _PositionAdjustmentSheetState();
}

class _PositionAdjustmentSheetState extends State<PositionAdjustmentSheet> {
  late final shares = TextEditingController(
    text: CurrencyUtil.formatInput(widget.stock.shares),
  );
  late final cost = TextEditingController(
    text: CurrencyUtil.formatInput(widget.initialCost),
  );
  late String? _account = widget.stock.institutionId;
  bool get _accountChanged => _account != widget.stock.institutionId;
  bool get _duplicate => positionExists(
    widget.holdings,
    widget.stock.symbol,
    _account,
    except: widget.stock.positionKey,
  );
  bool _saving = false;
  String? _saveError;
  bool _edited = false;
  double? get _shares => CurrencyUtil.parseInput(shares.text);
  double? get _cost => CurrencyUtil.parseInput(cost.text);
  bool get _valid =>
      _shares != null &&
      _shares! > 0 &&
      _cost != null &&
      (_cost! / _shares!).isFinite &&
      PositionAdjustment(
        beforeShares: widget.stock.shares,
        beforeCost: widget.initialCost,
        shares: _shares!,
        cost: _cost!,
        referencePrice: widget.stock.currentPrice,
      ).isValid;
  bool get _changed =>
      !_duplicate &&
      _valid &&
      (_accountChanged ||
          _shares != widget.stock.shares ||
          _cost != widget.initialCost);

  @override
  void initState() {
    super.initState();
    shares.addListener(_update);
    cost.addListener(_update);
  }

  void _update() => setState(() {
    _edited = true;
    _saveError = null;
  });
  @override
  void dispose() {
    shares.dispose();
    cost.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_changed) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.onSave(_shares!, _cost!, _account);
      if (mounted) {
        CenterToast.saved(context);
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        CenterToast.error(
          context,
          e is PositionChangedException
              ? L10n.t('positionAdjustmentStale')
              : CenterToast.failureText(e),
        );
      }
      if (mounted) {
        setState(
          () => _saveError = e is PositionChangedException
              ? L10n.t('positionAdjustmentStale')
              : CenterToast.failureText(e),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: _saving ? (_) {} : null,
      child: AppFormSheet(
        title: L10n.t('opAdjustPosition'),
        onClose: _saving ? null : () => Navigator.pop(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: AbsorbPointer(
                absorbing: _saving,
                child: SingleChildScrollView(
                  padding: AppFormSpacing.bodyWithFooterPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppFormSpacing.inputField,
                    children: [
                      StockEntryHeader(stock: widget.stock),
                      TradingAccountField(
                        value: _account,
                        holdings: widget.holdings,
                        symbol: widget.stock.symbol,
                        duplicate: _duplicate,
                        onChanged: (v) => setState(() {
                          _account = v;
                          _saveError = null;
                        }),
                      ),
                      AppFormFieldGroup(
                        label: L10n.t('positionFinalShares'),
                        child: AppNumberField(
                          key: const ValueKey('position-shares'),
                          controller: shares,
                          hintText: L10n.t('positionSharesHint'),
                        ),
                      ),
                      AppFormFieldGroup(
                        label: L10n.t('positionTotalCost'),
                        helper: L10n.t('positionCostHelper'),
                        child: AppNumberField(
                          key: const ValueKey('position-cost'),
                          controller: cost,
                          allowNegative: true,
                          hintText: L10n.t('positionCostHint'),
                        ),
                      ),
                      if (!_changed ||
                          (_shares == widget.stock.shares &&
                              _cost == widget.initialCost))
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                L10n.t('positionAverageCost'),
                                style: TextStyles.body13Grey,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: SensitiveText(
                                _valid
                                    ? changePreviewNumber(
                                        _cost! / _shares!,
                                        currency: widget.stock.currency,
                                      )
                                    : '—',
                                textAlign: TextAlign.end,
                                style: TextStyles.bodyRegular,
                              ),
                            ),
                          ],
                        ),
                      if (_changed)
                        PositionAdjustmentPreview(
                          stock: widget.stock,
                          account: _account,
                          beforeShares: widget.stock.shares,
                          beforeCost: widget.initialCost,
                          shares: _shares!,
                          cost: _cost!,
                        ),
                      Tooltip(
                        message: L10n.t('positionPerformanceHint'),
                        child: Text(
                          L10n.t('positionAdjustmentHint'),
                          style: TextStyles.caption,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ).withScrollEdges(footer: true),
              ),
            ),
            const AppDivider(height: 1),
            OperationFeedbackAnchor(
              child: Padding(
                padding: AppFormSpacing.footerPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_saveError != null || (_edited && !_valid)) ...[
                      Text(
                        _saveError ?? L10n.t('positionInvalidInput'),
                        style: TextStyles.body13.copyWith(
                          color: AppColors.danger,
                        ),
                      ),
                      const SizedBox(height: AppFormSpacing.label),
                    ],
                    confirmButton(
                      key: const ValueKey('position-save'),
                      onTap: _changed && !_saving ? _save : null,
                      loading: _saving,
                      autoLoading: false,
                      text: AppConfig.btnSave,
                      bgColor: AppColors.primaryButton,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 校正时使用的原始快照，后续交易不会改写这份对照。
class PositionAdjustmentPreview extends StatelessWidget {
  final StockModel stock;
  final String? account;
  final double beforeShares, beforeCost, shares, cost;
  const PositionAdjustmentPreview({
    super.key,
    required this.stock,
    this.account,
    required this.beforeShares,
    required this.beforeCost,
    required this.shares,
    required this.cost,
  });
  ChangePreviewRow _row(
    String id,
    String label,
    double? before,
    double after, {
    String? currency,
    int digits = 4,
    bool summary = false,
  }) {
    String format(double? v) => currency == null && digits == 4
        ? CurrencyUtil.formatQuantity(v)
        : changePreviewNumber(v, currency: currency, digits: digits);
    // 微小校正不能因显示位数相同而隐藏；普通金额仍使用原来的两位小数。
    while (before != after && format(before) == format(after) && digits < 16) {
      digits += 2;
    }
    String exact(double? value) => currency == null
        ? '$value'
        : CurrencyUtil.moneyFromNumericText('$value', currency);
    final roundedSame = before != after && format(before) == format(after);
    return ChangePreviewRow(
      id: id,
      label: label,
      before: roundedSame ? exact(before) : format(before),
      after: roundedSame ? exact(after) : format(after),
      summary: summary,
    );
  }

  @override
  Widget build(BuildContext context) => ChangePreview(
    namespace: 'position',
    rows: [
      if (stock.institutionId != account)
        ChangePreviewRow(
          id: 'account',
          label: L10n.t('tradingAccount'),
          before: accountName(stock.institutionId),
          after: accountName(account),
          sensitive: false,
        ),
      _row('shares', L10n.t('recordsDivShares'), beforeShares, shares),
      _row(
        'cost',
        L10n.t('positionTotalCost'),
        beforeCost,
        cost,
        currency: stock.currency,
        digits: 2,
      ),
      _row(
        'average',
        L10n.t('positionAverageCost'),
        beforeShares > 0 ? beforeCost / beforeShares : null,
        cost / shares,
        currency: stock.currency,
        summary: true,
      ),
    ],
  );
}

class PositionChangedException implements Exception {}
