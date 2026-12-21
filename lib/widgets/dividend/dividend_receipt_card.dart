import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../../utils/market_util.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import '../stock/stock_card_identity.dart';
import 'dividend_accounts.dart';
import 'dividend_record_sheet.dart';

typedef DividendReceiptEntry = (StockModel, DividendRecord);

/// 金额由调用方沿用原有汇总口径，记录保留各自账户与持仓周期。
class DividendReceiptAccount {
  final String? institutionId;
  final String total;
  final List<DividendReceiptEntry> entries;
  const DividendReceiptAccount({
    required this.institutionId,
    required this.total,
    required this.entries,
  });
}

List<DividendReceiptAccount> dividendReceiptAccounts(
  Iterable<DividendReceiptEntry> entries,
  String Function(List<DividendRecord>) totalFor,
) {
  final accounts = <String?, List<DividendReceiptEntry>>{};
  for (final entry in entries) {
    (accounts[entry.$1.institutionId] ??= []).add(entry);
  }
  return [
    for (final account in accounts.entries)
      DividendReceiptAccount(
        institutionId: account.key,
        total: totalFor([for (final e in account.value) e.$2]),
        entries: account.value,
      ),
  ];
}

/// 股息记录按股票分组，默认折叠账户明细；年度贡献由 AnnualDividendCard 展示。
class DividendReceiptCard extends StatefulWidget {
  final StockModel stock;
  final String total;
  final List<DividendReceiptAccount> accounts;
  final void Function(StockModel, DividendRecord)? onRecordTap;
  final VoidCallback? onHoldings;
  // 宽屏由页面控制选中项，账户内容显示在右栏。
  final bool? expanded;
  final ValueChanged<bool>? onExpansionChanged;
  final bool showDetails;
  final bool initiallyExpanded;
  const DividendReceiptCard({
    super.key,
    required this.stock,
    required this.total,
    required this.accounts,
    this.onRecordTap,
    this.onHoldings,
    this.expanded,
    this.onExpansionChanged,
    this.showDetails = true,
    this.initiallyExpanded = false,
  });
  int get recordCount =>
      accounts.fold(0, (n, account) => n + account.entries.length);
  @override
  State<DividendReceiptCard> createState() => _DividendReceiptCardState();
}

class _DividendReceiptCardState extends State<DividendReceiptCard> {
  late bool _localExpanded;
  @override
  void initState() {
    super.initState();
    _localExpanded = widget.initiallyExpanded;
  }

  bool get _expanded => widget.expanded ?? _localExpanded;
  String count(int n) {
    final label = L10n.t('incomeEntryCount');
    return label == '{n}'
        ? '$n ${L10n.counted('dividendRecordCount', n)}'
        : label.replaceAll('{n}', '$n');
  }

  Widget amount(String total, int n) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    mainAxisSize: MainAxisSize.min,
    spacing: 2,
    children: [
      SensitiveText(
        total,
        style: TextStyles.subtitle.copyWith(color: AppColors.warningText),
        textAlign: TextAlign.end,
        fitWidth: true,
      ),
      Text(count(n), style: TextStyles.caption, textAlign: TextAlign.end),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppLayout.cardRadius);
    final closed = widget.accounts.every(
      (account) => account.entries.every((entry) => entry.$1.shares <= 0),
    );
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.fromBorderSide(
          AppBorders.side(
            color: _expanded && !widget.showDetails ? AppColors.accent : null,
          ),
        ),
        color: AppColors.surface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            expanded: _expanded,
            child: InkWell(
              key: ValueKey(
                'dividend-receipt-toggle-${widget.stock.securityKey}',
              ),
              borderRadius: radius,
              onTap: () {
                final expanded = !_expanded;
                final onChanged = widget.onExpansionChanged;
                if (onChanged != null) {
                  onChanged(expanded);
                } else {
                  setState(() => _localExpanded = expanded);
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final identity = StockCardIdentity(
                            stock: widget.stock,
                            subtitle:
                                '${widget.stock.symbol} · ${MarketUtil.marketLabel(widget.stock.marketType)}${closed ? ' · ${L10n.t('closedScope')}' : ''}',
                          );
                          final summary = amount(
                            widget.total,
                            widget.recordCount,
                          );
                          return box.maxWidth <
                                  MediaQuery.textScalerOf(context).scale(240)
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 8,
                                  children: [identity, summary],
                                )
                              : Row(
                                  spacing: 12,
                                  children: [
                                    Expanded(flex: 5, child: identity),
                                    Expanded(flex: 4, child: summary),
                                  ],
                                );
                        },
                      ),
                    ),
                    Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_expanded && widget.showDetails)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppLayout.listItemGap,
                children: [
                  for (final account in widget.accounts)
                    DividendAccounts(
                      children: [
                        DividendAccountRow(
                          institutionId: account.institutionId,
                          subtitle:
                              account.entries.every(
                                (entry) => entry.$1.shares <= 0,
                              )
                              ? L10n.t('closedScope')
                              : null,
                          trailing: amount(
                            account.total,
                            account.entries.length,
                          ),
                        ),
                        for (final entry
                            in (account.entries.toList()
                              ..sort((a, b) => b.$2.date.compareTo(a.$2.date))))
                          _DividendReceiptRow(
                            entry: entry,
                            onTap: () {
                              final open = widget.onRecordTap;
                              if (open != null) {
                                open(entry.$1, entry.$2);
                              } else {
                                showDividendRecordDetails(
                                  context,
                                  stock: entry.$1,
                                  record: entry.$2,
                                );
                              }
                            },
                          ),
                      ],
                    ),
                  if (widget.onHoldings != null)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        key: const ValueKey('dividend-holdings'),
                        onPressed: widget.onHoldings,
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(44, 0),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: TextStyles.body13Bold,
                        ),
                        child: Text(L10n.t('dividendViewHoldings')),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DividendReceiptRow extends StatelessWidget {
  final DividendReceiptEntry entry;
  final VoidCallback onTap;
  const _DividendReceiptRow({required this.entry, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final row = entry.$2;
    final content = Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat.yMMMd(L10n.intlLocale).format(row.date),
                      style: TextStyles.body13Grey,
                    ),
                    if (entry.$1.shares <= 0)
                      Text(L10n.t('closedScope'), style: TextStyles.caption),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SensitiveText(
                      CurrencyUtil.formatMoney(
                        row.afterTaxAmount,
                        row.currency,
                      ),
                      textAlign: TextAlign.end,
                      fitWidth: true,
                      style: TextStyles.body13Bold.copyWith(
                        color: AppColors.warningText,
                      ),
                    ),
                    Text(
                      L10n.t('analysisAfterTaxReceived'),
                      style: TextStyles.caption,
                      textAlign: TextAlign.end,
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ],
      ),
    );
    return InkWell(
      key: ValueKey('dividend-receipt-${row.id}'),
      onTap: onTap,
      child: content,
    );
  }
}
