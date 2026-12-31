import 'package:material_ui/material_ui.dart';

import '../../config/institution.dart';
import '../../config/stock_config.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../asset/institution_picker.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_ui.dart';

String accountName(String? id) => id == null || id.isEmpty
    ? L10n.t('unassignedAccount')
    : Institution.label(id);

String withAccount(String label, StockModel stock) =>
    stock.institutionId == null
    ? label
    : '$label · ${accountName(stock.institutionId)}';

bool positionExists(
  Iterable<StockModel> stocks,
  String symbol,
  String? account, {
  String? except,
}) => stocks.any(
  (s) =>
      s.positionKey != except &&
      s.symbol.trim().toUpperCase() == symbol.trim().toUpperCase() &&
      s.institutionId == account,
);

List<Institution> recentTradingInstitutions(
  String? current,
  List<StockModel> holdings,
) => {
  ?Institution.find(current),
  for (final stock in holdings.reversed) ?Institution.find(stock.institutionId),
}.take(4).toList();

String duplicatePositionMessage(String symbol, String? account) =>
    '${accountName(account)} · ${StockConfig.searchAlreadyExists.replaceAll("{code}", symbol)}';

class TradingAccountField extends StatelessWidget {
  final String? value;
  final List<StockModel> holdings;
  final String symbol;
  final bool duplicate;
  final ValueChanged<String?> onChanged;
  const TradingAccountField({
    super.key,
    required this.value,
    required this.holdings,
    required this.symbol,
    required this.duplicate,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InstitutionField(
          value: value,
          recent: recentTradingInstitutions(value, holdings),
          trading: true,
          onChanged: onChanged,
        ),
        if (duplicate)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              duplicatePositionMessage(symbol, value),
              style: TextStyles.body13.copyWith(color: AppColors.danger),
            ),
          ),
      ],
    );
  }
}

class TradingAccountLabel extends StatelessWidget {
  const TradingAccountLabel(
    this.id, {
    super.key,
    this.size = 20,
    this.style,
    this.end = false,
  });
  final String? id;
  final double size;
  final TextStyle? style;
  final bool end;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (Institution.find(id) case final item?)
        InstitutionIcon(item, size: size)
      else
        Icon(
          Icons.account_balance_outlined,
          size: size,
          color: AppColors.textSecondary,
        ),
      SizedBox(width: size < 20 ? 4 : 8),
      Flexible(
        child: Text(
          accountName(id),
          style: style ?? TextStyles.body13,
          textAlign: end ? TextAlign.end : TextAlign.start,
        ),
      ),
    ],
  );
}

/// null 表示所有持仓，空串只在筛选器中表示未指定；存储仍用 null。
class TradingAccountFilter extends StatelessWidget {
  final String? value;
  final List<StockModel> holdings;
  final ValueChanged<String?> onChanged;
  const TradingAccountFilter({
    super.key,
    required this.value,
    required this.holdings,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) {
    final ids = holdings.map((s) => s.institutionId ?? '').toSet().toList()
      ..sort(
        (a, b) => a == b
            ? 0
            : a.isEmpty
            ? 1
            : b.isEmpty
            ? -1
            : (Institution.find(a)?.secondary ?? a).toLowerCase().compareTo(
                (Institution.find(b)?.secondary ?? b).toLowerCase(),
              ),
      );
    return AppFilterDropdown<String>(
      accountAccent: AppColors.accent,
      value: value,
      onChanged: onChanged,
      items: [
        DropdownMenuItem(value: null, child: Text(L10n.allStockAccounts)),
        for (final id in ids)
          DropdownMenuItem(
            value: id,
            child: AccountFilterLabel(
              name: accountName(id),
              icon: switch (Institution.find(id)) {
                final item? => InstitutionIcon(item, size: 20),
                null => Icon(
                  Icons.account_balance_outlined,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              },
            ),
          ),
      ],
    );
  }
}
