import '../common/change_preview.dart';
import '../../models/stock_search_models.dart';
import '../../services/stock_quote_service.dart';
import 'stock_style.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../services/exchange_rate_service.dart';
import '../../services/settings_service.dart';
import '../../utils/currency_util.dart';
import '../../utils/market_util.dart';
import '../common/app_colors.dart';
import '../common/app_number_field.dart';
import '../common/app_ui.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/dialog_utils.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';

enum TradeEntryMode { open, add, reduce, dividend }

/// 开仓、加仓、减仓和派息共用的记录表单。
/// 行情仅供参考，后台刷新不得覆盖用户输入。
class TradeEntrySheet extends StatefulWidget {
  final StockModel stock;
  final TradeEntryMode mode;
  final bool canSelectCurrency;
  final DividendRecord? dividend;
  final void Function(double price, double shares, double fee, String currency)?
  onTrade;
  final ValueChanged<DividendRecord>? onDividend;
  const TradeEntrySheet({
    super.key,
    required this.stock,
    required this.mode,
    this.canSelectCurrency = false,
    this.dividend,
    this.onTrade,
    this.onDividend,
  });
  @override
  State<TradeEntrySheet> createState() => _TradeEntrySheetState();
}

class _TradeEntrySheetState extends State<TradeEntrySheet> {
  late final TextEditingController _price, _shares, _fee;
  late String _currency;
  late DateTime _date;
  double _tax = .1;
  String _feeType = SettingsService.feeTypeFixed;
  double _defaultFee = 0;
  bool _manualFee = false,
      _changingFee = false,
      _submitted = false,
      _saving = false;
  bool get _dividend => widget.mode == TradeEntryMode.dividend;
  bool get _sell => widget.mode == TradeEntryMode.reduce;
  double? get _p => CurrencyUtil.parseInput(_price.text);
  double? get _q => CurrencyUtil.parseInput(_shares.text);
  double? get _f => _fee.text.isEmpty ? 0 : CurrencyUtil.parseInput(_fee.text);
  bool get _closed =>
      _sell && _q != null && (_q! - widget.stock.shares).abs() < 1e-9;
  String get _title => _dividend
      ? (widget.dividend == null
            ? StockConfig.dividendTitle
            : StockConfig.dividendEditTitle)
      : _closed
      ? StockConfig.opClosePosition
      : switch (widget.mode) {
          TradeEntryMode.open => StockConfig.opOpenPosition,
          TradeEntryMode.add => StockConfig.opAddPosition,
          _ => StockConfig.opReducePosition,
        };

  @override
  void initState() {
    super.initState();
    final record = widget.dividend;
    _currency = record?.currency ?? widget.stock.currency;
    _date = record?.date ?? DateTime.now();
    _tax = record?.taxRate ?? .1;
    _price = TextEditingController(
      text: _dividend
          ? record == null
                ? ''
                : CurrencyUtil.formatInput(record.amount)
          : widget.stock.currentPrice > 0
          ? CurrencyUtil.formatInput(widget.stock.currentPrice)
          : '',
    );
    _shares = TextEditingController(
      text: _dividend
          ? CurrencyUtil.formatInput(record?.shares ?? widget.stock.shares)
          : '',
    );
    _fee = TextEditingController();
    _price.addListener(_changed);
    _shares.addListener(_changed);
    _fee.addListener(_feeChanged);
    if (!_dividend) _loadFee();
  }

  Future<void> _loadFee() async {
    final type = await SettingsService.getDefaultFeeType();
    final value = await SettingsService.getDefaultFeeValue();
    if (!mounted) return;
    _feeType = type;
    _defaultFee = value;
    if (!_manualFee) _prefillFee();
    setState(() {});
  }

  void _prefillFee() {
    final amount = _feeType == SettingsService.feeTypePercentage
        ? (_p ?? 0) * (_q ?? 0) * _defaultFee / 100
        : _defaultFee;
    _changingFee = true;
    _fee.text = CurrencyUtil.formatInput(amount);
    _changingFee = false;
  }

  void _changed() {
    if (!_manualFee && !_dividend) _prefillFee();
    setState(() {});
  }

  void _feeChanged() {
    if (_changingFee) return;
    _manualFee = true;
    setState(() {});
  }

  String? get _error {
    if (_p == null || _p! <= 0 || _q == null || _q! <= 0) {
      return StockConfig.editInvalidInput;
    }
    if (_sell && _q! > widget.stock.shares) return StockConfig.editOverflow;
    if (!_dividend && (_f == null || _f! < 0)) return L10n.t('entryInvalidFee');
    final gross = _p! * _q!;
    final net = _dividend
        ? gross * (1 - _tax)
        : _sell
        ? gross - _f!
        : gross + _f!;
    if (!gross.isFinite || !net.isFinite || net < 0) {
      return L10n.t('entryInvalidFee');
    }
    return null;
  }

  Future<void> _useReference() async {
    final entered = _price.text;
    if (widget.stock.secid.isEmpty || widget.stock.isCustom) {
      if (widget.stock.currentPrice > 0) {
        _price.text = CurrencyUtil.formatInput(widget.stock.currentPrice);
      }
      return;
    }
    final request = StockSearchResult(
      code: widget.stock.symbol,
      name: widget.stock.companyName,
      market: widget.stock.marketType,
      secid: widget.stock.secid,
    );
    try {
      final quotes = await StockQuoteService().getStockQuotesBatch([request]);
      if (!mounted || _price.text != entered) return;
      final quote = quotes[widget.stock.secid];
      if (quote == null || quote.currentPrice <= 0) return;
      final rate =
          ExchangeRateService().cachedConversionRate(
            quote.currency,
            _currency,
          ) ??
          await ExchangeRateService().conversionRate(quote.currency, _currency);
      if (mounted && _price.text == entered && rate != null) {
        _price.text = CurrencyUtil.formatInput(quote.currentPrice * rate);
      }
    } catch (_) {
      // 刷新或汇率换算不可用时，保留用户输入的价格及币种。
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() => _submitted = true);
    if (_error != null) return;
    _saving = true;
    try {
      FocusScope.of(context).unfocus();
      if (_closed) {
        final confirmed = await ConfirmDeleteDialog.show(
          context,
          title: StockConfig.opClosePosition,
          content: StockConfig.closeRemovesData,
          icon: Icons.sell_outlined,
          confirmText: AppConfig.btnSave,
        );
        if (!mounted || !confirmed) return;
      }
      if (_dividend) {
        final old = widget.dividend;
        widget.onDividend?.call(
          old == null
              ? DividendRecord(
                  date: _date,
                  amount: _p!,
                  shares: _q!,
                  taxRate: _tax,
                  currency: _currency,
                )
              : old.copyWith(
                  date: _date,
                  amount: _p!,
                  shares: _q!,
                  taxRate: _tax,
                  currency: _currency,
                ),
        );
      } else {
        widget.onTrade?.call(_p!, _q!, _f!, _currency);
      }
    } finally {
      _saving = false;
    }
  }

  ButtonStyle get _inlineActionStyle => TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(vertical: 4),
    minimumSize: const Size(0, 28),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    foregroundColor: AppColors.accent,
  );

  String _money(double value) =>
      '${CurrencyUtil.getSymbol(_currency)}${CurrencyUtil.formatDecimal(value)}';
  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(label, style: TextStyles.caption)),
        const SizedBox(width: 12),
        Flexible(
          child: SensitiveText(
            value,
            textAlign: TextAlign.end,
            style: TextStyles.body13,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final valid = _error == null;
    final gross = valid ? _p! * _q! : double.nan;
    final fee = _dividend ? gross * _tax : _f ?? 0;
    final total = _dividend || _sell ? gross - fee : gross + fee;
    final after =
        (widget.mode == TradeEntryMode.open ? 0.0 : widget.stock.shares) +
        (_sell ? -(_q ?? 0.0) : _q ?? 0.0);
    return AppFormSheet(
      title: _title,
      onClose: () => Navigator.pop(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppFormSpacing.inset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppFormSpacing.field,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.show_chart,
                              color: AppColors.accent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.stock.companyName,
                                  style: TextStyles.subtitle,
                                ),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    Text(
                                      widget.stock.symbol,
                                      style: TextStyles.caption,
                                    ),
                                    Text(
                                      MarketUtil.marketLabel(
                                        widget.stock.marketType,
                                      ),
                                      key: const ValueKey('entry-market'),
                                      style: TextStyles.caption.copyWith(
                                        color: StockStyle.marketColor(
                                          widget.stock.marketType,
                                        ),
                                      ),
                                    ),
                                    Text(_currency, style: TextStyles.caption),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  L10n.t('entryCurrentShares'),
                                  textAlign: TextAlign.end,
                                  style: TextStyles.caption,
                                ),
                                SensitiveText(
                                  CurrencyUtil.formatDecimal(
                                    widget.stock.shares,
                                    digits: 4,
                                  ),
                                  textAlign: TextAlign.end,
                                  style: TextStyles.body13,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (widget.canSelectCurrency)
                        AppFormFieldGroup(
                          label: L10n.t('customStockCurrency'),
                          child: DropdownButtonFormField<String>(
                            initialValue: _currency,
                            decoration: appInputDecoration(),
                            items: ExchangeRateService.supportedCurrencies
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(c),
                                  ),
                                )
                                .toList(),
                            onChanged: (c) {
                              if (c != null) setState(() => _currency = c);
                            },
                          ),
                        ),
                      if (_dividend)
                        AppFormFieldGroup(
                          label: StockConfig.dividendDateLabel,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () async {
                              final date = await showDatePickerDialog(
                                context,
                                initialDate: _date,
                              );
                              if (mounted && date != null) {
                                setState(() => _date = date);
                              }
                            },
                            child: InputDecorator(
                              decoration: appInputDecoration(),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      DateFormat(
                                        StockConfig.recordsDatePattern,
                                      ).format(_date),
                                      style: TextStyles.inputText,
                                    ),
                                  ),
                                  Icon(
                                    Icons.calendar_today_outlined,
                                    size: 20,
                                    color: AppColors.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      AppFormFieldGroup(
                        key: const ValueKey('trade-price-group'),
                        label:
                            '${_dividend ? StockConfig.dividendAmountLabel : StockConfig.editPriceHint} · $_currency',
                        action: _dividend
                            ? null
                            : TextButton(
                                onPressed: _useReference,
                                style: _inlineActionStyle,
                                child: Text(
                                  '${L10n.t('entryReferencePrice')}: ${_money(widget.stock.currentPrice)}',
                                  textAlign: TextAlign.end,
                                  style: TextStyles.body13.copyWith(
                                    color: AppColors.accent,
                                  ),
                                ),
                              ),
                        child: AppNumberField(
                          controller: _price,
                          hintText: _dividend
                              ? StockConfig.dividendAmountHint
                              : StockConfig.editPricePlaceholder,
                        ),
                      ),
                      AppFormFieldGroup(
                        key: const ValueKey('trade-shares-group'),
                        label: _dividend
                            ? StockConfig.dividendEditSharesLabel
                            : _sell
                            ? StockConfig.editReduceSharesLabel
                            : widget.mode == TradeEntryMode.open
                            ? StockConfig.searchShares
                            : StockConfig.editAddSharesLabel,
                        action: _sell
                            ? TextButton(
                                key: const ValueKey('trade-sell-all'),
                                onPressed: () => _shares.text = widget
                                    .stock
                                    .shares
                                    .toString(),
                                style: _inlineActionStyle,
                                child: Text(
                                  L10n.t('entrySellAll'),
                                  style: TextStyles.body13.copyWith(
                                    color: AppColors.accent,
                                  ),
                                ),
                              )
                            : null,
                        helper: _dividend
                            ? L10n.t('entryDividendSharesHint')
                            : null,
                        child: AppNumberField(
                          controller: _shares,
                          hintText: StockConfig.searchSharesHint,
                        ),
                      ),
                      AppFormFieldGroup(
                        key: const ValueKey('trade-fee-group'),
                        label: _dividend
                            ? L10n.t('dividendTaxRateLabel')
                            : '${StockConfig.editFeeLabel} · $_currency',
                        child: _dividend
                            ? DropdownButtonFormField<double>(
                                initialValue: _tax,
                                decoration: appInputDecoration(),
                                items:
                                    ([
                                          ...{0.0, .05, .1, .15, .2, .3, _tax},
                                        ]..sort())
                                        .map(
                                          (rate) => DropdownMenuItem(
                                            value: rate,
                                            child: Text(
                                              '${CurrencyUtil.formatDecimal(rate * 100)}%',
                                            ),
                                          ),
                                        )
                                        .toList(),
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() => _tax = value);
                                  }
                                },
                              )
                            : AppNumberField(
                                controller: _fee,
                                hintText: StockConfig.editFeePlaceholder,
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppFormSpacing.section),
                  if (_dividend && widget.dividend != null)
                    _dividendComparison(valid, gross, fee, total)
                  else
                    Container(
                      key: const ValueKey('trade-summary'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        L10n.t(
                                          _dividend
                                              ? 'entryGrossDividend'
                                              : 'entryTradeAmount',
                                        ),
                                        style: TextStyles.caption,
                                      ),
                                      SensitiveText(
                                        valid ? _money(gross) : '—',
                                        style: TextStyles.body13,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        _dividend
                                            ? L10n.t('entryTax')
                                            : StockConfig.editFeeLabel,
                                        style: TextStyles.caption,
                                        textAlign: TextAlign.end,
                                      ),
                                      SensitiveText(
                                        valid
                                            ? '${_dividend || _sell ? '−' : '+'} ${_money(fee)}'
                                            : '—',
                                        style: TextStyles.body13,
                                        textAlign: TextAlign.end,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Divider(color: AppColors.border, height: 16),
                          ],
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${L10n.t(_dividend
                                      ? 'assetAfterTaxDividendsLabel'
                                      : _sell
                                      ? 'entrySellNet'
                                      : 'entryBuyTotal')} · $_currency',
                                  style: TextStyles.caption,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: SensitiveText(
                                    valid ? _money(total) : '—',
                                    key: const ValueKey('trade-net'),
                                    style: TextStyles.sectionTitle.copyWith(
                                      fontSize: 26,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (!_dividend)
                            _row(
                              L10n.t('entrySharesAfter'),
                              valid
                                  ? '${CurrencyUtil.formatDecimal(widget.stock.shares, digits: 4)} → ${CurrencyUtil.formatDecimal(after, digits: 4)}'
                                  : '—',
                            ),
                        ],
                      ),
                    ),
                  if (_closed)
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppFormSpacing.action,
                      ),
                      child: Text(
                        StockConfig.closeRemovesData,
                        style: TextStyles.caption.copyWith(
                          color: AppColors.warning,
                        ),
                      ),
                    ),
                  if (_submitted && _error != null)
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppFormSpacing.action,
                      ),
                      child: Text(
                        _error!,
                        key: const ValueKey('trade-error'),
                        style: TextStyles.body13.copyWith(
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                  const SizedBox(height: AppFormSpacing.action),
                  Text(
                    L10n.t(_sell ? 'entryCashHint' : 'entryRecordOnly'),
                    textAlign: TextAlign.center,
                    style: TextStyles.caption,
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: AppColors.border),
          Padding(
            padding: const EdgeInsets.all(AppFormSpacing.inset),
            child: SizedBox(
              width: double.infinity,
              child: Semantics(
                key: const ValueKey('trade-submit'),
                button: true,
                child: confirmButton(
                  onTap: _submit,
                  bgColor: AppColors.primaryButton,
                  text: AppConfig.btnSave,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dividendComparison(bool valid, double gross, double tax, double net) {
    final original = widget.dividend!;
    String money(double? value) =>
        changePreviewNumber(value, currency: original.currency, digits: 2);
    return ChangePreview(
      key: const ValueKey('dividend-edit-comparison'),
      namespace: 'dividend',
      rows: [
        ChangePreviewRow(
          id: 'date',
          label: StockConfig.dividendDateLabel,
          before: DateFormat.yMd(L10n.intlLocale).format(original.date),
          after: DateFormat.yMd(L10n.intlLocale).format(_date),
          sensitive: false,
        ),
        ChangePreviewRow(
          id: 'price',
          label: StockConfig.dividendAmountLabel,
          before: changePreviewNumber(
            original.amount,
            currency: original.currency,
          ),
          after: changePreviewNumber(
            _p != null && _p! > 0 ? _p : null,
            currency: original.currency,
          ),
        ),
        ChangePreviewRow(
          id: 'shares',
          label: StockConfig.dividendEditSharesLabel,
          before: changePreviewNumber(original.shares),
          after: changePreviewNumber(_q != null && _q! > 0 ? _q : null),
        ),
        ChangePreviewRow(
          id: 'rate',
          label: StockConfig.dividendTaxRateLabel,
          before: '${changePreviewNumber(original.taxRate * 100, digits: 2)}%',
          after: '${changePreviewNumber(_tax * 100, digits: 2)}%',
        ),
        ChangePreviewRow(
          id: 'gross',
          label: L10n.t('entryGrossDividend'),
          before: money(original.totalAmount),
          after: money(valid ? gross : null),
        ),
        ChangePreviewRow(
          id: 'tax',
          label: L10n.t('entryTax'),
          before: money(original.totalAmount * original.taxRate),
          after: money(valid ? tax : null),
        ),
        ChangePreviewRow(
          id: 'net',
          label: '${StockConfig.dividendTotalAfterTax} · ${original.currency}',
          before: money(original.afterTaxAmount),
          after: money(valid ? net : null),
          summary: true,
        ),
      ],
    );
  }

  @override
  void dispose() {
    _price.dispose();
    _shares.dispose();
    _fee.dispose();
    super.dispose();
  }
}
