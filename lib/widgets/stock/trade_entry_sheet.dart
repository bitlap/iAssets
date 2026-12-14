import '../common/demo_scope.dart';
import '../../utils/center_toast.dart';
import '../common/operation_feedback_anchor.dart';
import '../../utils/date_time_util.dart';
import '../common/form_change_tracker.dart';
import 'dart:async';
import '../common/currency_selector.dart';
import 'stock_entry_header.dart';
import '../common/app_filter_dropdown.dart';
import '../common/change_preview.dart';
import '../../models/stock_search_models.dart';
import '../../services/stock_quote_service.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../services/exchange_rate_service.dart';
import '../../services/settings_service.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_number_field.dart';
import '../common/app_ui.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/dialog_utils.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';

enum TradeEntryMode { open, add, reduce, dividend }

// 沿用四位展示；公告及实际到账有更多小数时保留，不在预填或编辑时截断。
String _dividendInput(double value) =>
    NumberFormat('0.0000############', 'en_US').format(value);

/// 开仓、加仓、减仓和派息共用的记录表单。
/// 行情仅供参考，后台刷新不得覆盖用户输入。
class TradeEntrySheet extends StatefulWidget {
  final StockModel stock;
  final TradeEntryMode mode;
  final bool canSelectCurrency;
  final DividendRecord? dividend;
  final DividendRecord? initialDividend;
  final FutureOr<void> Function(
    double price,
    double shares,
    double fee,
    String currency,
  )?
  onTrade;
  final FutureOr<void> Function(DividendRecord)? onDividend;
  const TradeEntrySheet({
    super.key,
    required this.stock,
    required this.mode,
    this.canSelectCurrency = false,
    this.dividend,
    this.initialDividend,
    this.onTrade,
    this.onDividend,
  });
  @override
  State<TradeEntrySheet> createState() => _TradeEntrySheetState();
}

class _TradeEntrySheetState extends State<TradeEntrySheet> {
  late final TextEditingController _price, _shares, _fee, _received;
  late String _currency, _referenceCurrency;
  late double _referencePrice;
  int _priceRevision = 0, _referenceRequest = 0;
  late final FormChangeTracker _changes;
  List<Object?> get _draft => [
    _p,
    _q,
    _f,
    _currency,
    if (_dividend) ...[DateUtils.dateOnly(_date), _tax, _actualReceived],
  ];
  bool get _canSave => _changes.hasChanges(_draft) && _error == null;
  String? _saveError;
  late DateTime _date;
  double _tax = .1;
  String _feeType = SettingsService.feeTypeFixed;
  double _defaultFee = 0;
  bool _manualFee = false,
      _changingFee = false,
      _submitted = false,
      _saving = false,
      _confirming = false;
  bool get _dividend => widget.mode == TradeEntryMode.dividend;
  bool get _sell => widget.mode == TradeEntryMode.reduce;
  double? get _p => CurrencyUtil.parseInput(_price.text);
  double? get _q => CurrencyUtil.parseInput(_shares.text);
  double? get _actualReceived => _received.text.trim().isEmpty
      ? null
      : CurrencyUtil.parseInput(_received.text);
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
    final record = widget.dividend ?? widget.initialDividend;
    _currency = record?.currency ?? widget.stock.currency;
    _referencePrice = widget.stock.currentPrice;
    _referenceCurrency = widget.stock.currency;
    _date = record?.date ?? DateTime.now();
    _tax = record?.taxRate ?? .1;
    _price = TextEditingController(
      text: _dividend
          ? record == null
                ? ''
                : _dividendInput(record.amount)
          : widget.stock.currentPrice > 0
          ? CurrencyUtil.formatInput(widget.stock.currentPrice)
          : '',
    );
    _shares = TextEditingController(
      text: _dividend
          ? record == null && widget.stock.shares == 0
                ? ''
                : _dividendInput(record?.shares ?? widget.stock.shares)
          : '',
    );
    _fee = TextEditingController();
    _received = TextEditingController(
      text: record?.receivedAmount == null
          ? ''
          : _dividendInput(record!.receivedAmount!),
    );
    _received.addListener(_changed);
    _price.addListener(_priceChanged);
    _shares.addListener(_changed);
    _fee.addListener(_feeChanged);
    _changes = FormChangeTracker(
      widget.initialDividend == null ? _draft : const [],
    );
    if (!_dividend) _loadFee();
  }

  Future<void> _loadFee() async {
    if (DemoScope.read(context) != null) return;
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

  void _priceChanged() {
    _priceRevision++;
    _changed();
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
    if (_dividend &&
        _received.text.trim().isNotEmpty &&
        (_actualReceived == null || _actualReceived! < 0)) {
      return StockConfig.editInvalidInput;
    }
    if (_dividend &&
        widget.initialDividend != null &&
        DateUtils.dateOnly(_date).isAfter(DateUtils.dateOnly(DateTime.now()))) {
      return L10n.t('analysisReceiptDateError');
    }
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

  String get _referenceLabel {
    if (_referencePrice <= 0) return L10n.t("entryReferencePrice");
    final rate = ExchangeRateService().cachedConversionRate(
      _referenceCurrency,
      _currency,
    );
    // 缺少汇率时显示原报价币种，不能只替换货币符号。
    final currency = rate == null ? _referenceCurrency : _currency;
    final price = rate == null ? _referencePrice : _referencePrice * rate;
    return '${L10n.t('entryReferencePrice')}: ${CurrencyUtil.formatMoney(price, currency, digits: 4)}';
  }

  Future<void> _useReference() async {
    final revision = _priceRevision;
    final requestId = ++_referenceRequest;
    final currency = _currency;
    bool canApply() =>
        mounted &&
        requestId == _referenceRequest &&
        revision == _priceRevision &&
        currency == _currency;
    var price = _referencePrice;
    var sourceCurrency = _referenceCurrency;
    try {
      if (DemoScope.read(context) == null &&
          widget.stock.secid.isNotEmpty &&
          !widget.stock.isCustom) {
        final request = StockSearchResult(
          code: widget.stock.symbol,
          name: widget.stock.companyName,
          market: widget.stock.marketType,
          secid: widget.stock.secid,
        );
        final quotes = await StockQuoteService().getStockQuotesBatch([request]);
        if (!canApply() || !mounted) return;
        final quote = quotes[widget.stock.secid];
        if (quote == null) {
          CenterToast.warning(
            context,
            '${L10n.t('entryReferencePrice')}\n${L10n.t('analysisUnavailable')}',
          );
          return;
        }
        price = quote.currentPrice;
        sourceCurrency = quote.currency;
      }
      if (!price.isFinite || price <= 0) return;
      final rate =
          ExchangeRateService().cachedConversionRate(
            sourceCurrency,
            currency,
          ) ??
          await ExchangeRateService().conversionRate(sourceCurrency, currency);
      if (!canApply() || !mounted) return;
      if (rate == null) {
        CenterToast.warning(
          context,
          '${L10n.t('entryReferencePrice')}\n${L10n.t('exchangeRateMissing')}',
        );
        return;
      }
      final converted = price * rate;
      if (!converted.isFinite || converted <= 0) return;
      // 按钮与输入框使用同一份行情、币种和精度，避免刷新后显示旧参考价。
      _referencePrice = converted;
      _referenceCurrency = currency;
      _price.text = CurrencyUtil.formatInput(converted);
      setState(() {});
      CenterToast.success(context, L10n.t('operationCompleted'));
    } catch (error) {
      if (mounted && canApply()) CenterToast.failure(context, error);
      // 刷新或汇率换算不可用时，保留用户输入的价格及币种。
    }
  }

  Future<void> _submit() async {
    if (_saving || !_canSave) return;
    setState(() => _submitted = true);
    if (_error != null) return;
    setState(() {
      _saving = true;
      _saveError = null;
      _confirming = _closed;
    });
    try {
      FocusScope.of(context).unfocus();
      if (_closed) {
        final confirmed = await ConfirmDeleteDialog.show(
          context,
          title: L10n.t("confirmClose"),
          content:
              '${StockConfig.closeArchiveHint}\n${L10n.t("entryCashHint")}',
          iconColor: AppColors.accent,
          confirmColor: AppColors.primaryButton,
          icon: Icons.sell_outlined,
          confirmText: StockConfig.opClosePosition,
        );
        if (!mounted || !confirmed) return;
        setState(() => _confirming = false);
      }
      if (_dividend) {
        final old = widget.dividend;
        await widget.onDividend?.call(
          old == null
              ? DividendRecord(
                  receivedAmount: _actualReceived,
                  announcementId: widget.initialDividend?.announcementId,
                  date: _date,
                  amount: _p!,
                  shares: _q!,
                  taxRate: _tax,
                  currency: _currency,
                )
              : old.copyWith(
                  receivedAmount: _actualReceived,
                  clearReceivedAmount: _actualReceived == null,
                  date: _date,
                  amount: _p!,
                  shares: _q!,
                  taxRate: _tax,
                  currency: _currency,
                ),
        );
      } else {
        await widget.onTrade?.call(_p!, _q!, _f!, _currency);
      }
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _confirming = false;
        });
      }
    }
  }

  ButtonStyle get _inlineActionStyle => TextButton.styleFrom(
    // 行内操作随文字增高，不用按钮最小高度把字段标题上方撑空。
    padding: EdgeInsets.zero,
    minimumSize: const Size(44, 0),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    alignment: AlignmentDirectional.bottomEnd,
    foregroundColor: AppColors.accent,
  );

  String _money(double value) => CurrencyUtil.formatMoney(value, _currency);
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
    final total = _dividend
        ? _actualReceived ?? gross - fee
        : _sell
        ? gross - fee
        : gross + fee;
    final after =
        (widget.mode == TradeEntryMode.open ? 0.0 : widget.stock.shares) +
        (_sell ? -(_q ?? 0.0) : _q ?? 0.0);
    final priceField = AppNumberField(
      controller: _price,
      hintText: _dividend
          ? StockConfig.dividendAmountHint
          : StockConfig.editPricePlaceholder,
    );
    return PopScope(
      canPop: !_saving,
      child: AppFormSheet(
        title: _title,
        onClose: _saving ? null : () => Navigator.pop(context),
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
                        StockEntryHeader(
                          stock: widget.stock,
                          currency: _currency,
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
                                        AppDateTime.date(_date),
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
                          label: _dividend
                              ? StockConfig.dividendAmountLabel
                              : StockConfig.editPriceHint,
                          action:
                              _dividend ||
                                  (_referencePrice <= 0 &&
                                      (widget.stock.isCustom ||
                                          widget.stock.secid.isEmpty))
                              ? null
                              : Tooltip(
                                  message: _referenceLabel,
                                  child: TextButton(
                                    key: const ValueKey(
                                      'trade-reference-price',
                                    ),
                                    onPressed: _useReference,
                                    style: _inlineActionStyle,
                                    child: Text(
                                      L10n.t('entryReferencePrice'),
                                      textAlign: TextAlign.end,
                                      style: TextStyles.body13.copyWith(
                                        color: AppColors.accent,
                                      ),
                                    ),
                                  ),
                                ),
                          child: widget.canSelectCurrency
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: priceField),
                                    const SizedBox(width: 8),
                                    CompactCurrencySelector(
                                      currency: _currency,
                                      onChanged: (c) => setState(() {
                                        _referenceRequest++;
                                        _currency = c;
                                      }),
                                    ),
                                  ],
                                )
                              : priceField,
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
                              : StockConfig.editFeeLabel,
                          child: _dividend
                              ? AppFilterDropdown<double>(
                                  value: _tax,
                                  style: TextStyles.inputText,
                                  items:
                                      ([
                                            ...{
                                              0.0,
                                              .05,
                                              .1,
                                              .15,
                                              .2,
                                              .3,
                                              _tax,
                                            },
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
                    if (_dividend) ...[
                      const SizedBox(height: AppFormSpacing.field),
                      AppFormFieldGroup(
                        label: L10n.t('dividendReceivedAmount'),
                        helper: L10n.t('dividendReceivedHint'),
                        child: AppNumberField(
                          key: const ValueKey('dividend-received-amount'),
                          controller: _received,
                          hintText: L10n.t('dividendReceivedAmount'),
                        ),
                      ),
                    ],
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
                                              ? CurrencyUtil.formatMoney(
                                                  _dividend || _sell
                                                      ? -fee
                                                      : fee,
                                                  _currency,
                                                  showPositiveSign: true,
                                                )
                                              : '—',
                                          style: TextStyles.body13,
                                          textAlign: TextAlign.end,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const AppDivider(height: 16),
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
                          StockConfig.closeArchiveHint,
                          textAlign: TextAlign.center,
                          style: TextStyles.caption,
                        ),
                      ),
                    if ((_submitted || widget.initialDividend != null) &&
                        _error != null)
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
            const AppDivider(height: 1),
            OperationFeedbackAnchor(
              onFailure: (text) {
                if (_saving && mounted) setState(() => _saveError = text);
              },
              child: Padding(
                padding: const EdgeInsets.all(AppFormSpacing.inset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_saveError != null) ...[
                      Text(
                        _saveError!,
                        style: TextStyles.body13.copyWith(
                          color: AppColors.danger,
                        ),
                      ),
                      const SizedBox(height: AppFormSpacing.label),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: Semantics(
                        key: const ValueKey('trade-submit'),
                        button: true,
                        child: confirmButton(
                          onTap: _saving || !_canSave ? null : _submit,
                          loading: _saving && !_confirming,
                          autoLoading: false,
                          bgColor: AppColors.primaryButton,
                          text: AppConfig.btnSave,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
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
    _received.dispose();
    super.dispose();
  }
}
