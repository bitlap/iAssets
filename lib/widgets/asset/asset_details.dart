import '../../utils/asset_calculator.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/detail_panel.dart';
import '../common/floating_bottom_bar.dart';
import '../common/form_sheet.dart';

class AssetDetails extends StatelessWidget {
  const AssetDetails({
    super.key,
    required this.asset,
    required this.name,
    required this.onClose,
    this.embedded = false,
    this.actions,
  });

  final AssetBase asset;
  final String name;
  final VoidCallback onClose;
  final bool embedded;
  final Widget? actions;

  static bool supports(AssetBase asset) =>
      asset is TimeDeposit || asset is WealthProduct;

  @override
  Widget build(BuildContext context) {
    final calendar = DateFormat.yMd(L10n.intlLocale);
    String money(double value) =>
        CurrencyUtil.formatMoney(value, asset.currency);
    final rows = switch (asset) {
      TimeDeposit deposit => [
        DetailAmount(
          L10n.t('depositMaturityAmount'),
          money(deposit.totalValue),
        ),
        const AppDivider(height: 1),
        DetailRow(
          AssetConfig.fieldPrincipal,
          money(deposit.principal),
          sensitive: true,
        ),
        DetailRow(
          AssetConfig.annualRateLabel,
          '${CurrencyUtil.formatDecimal(deposit.annualRate)}%',
          sensitive: true,
        ),
        DetailRow(
          AssetConfig.fieldStartDate,
          calendar.format(deposit.startDate),
          sensitive: true,
        ),
        DetailRow(
          L10n.t('incomeMaturity'),
          calendar.format(deposit.endDate),
          sensitive: true,
        ),
        DetailRow(
          AssetConfig.depositAutoRenew,
          L10n.t(deposit.autoRenew ? 'activityEnabled' : 'activityDisabled'),
        ),
      ],
      WealthProduct product => [
        DetailAmount(L10n.t('recordsOpLabel'), money(product.totalValue)),
        const AppDivider(height: 1),
        DetailRow(
          AssetConfig.fieldNav,
          CurrencyUtil.formatPrice(product.nav),
          sensitive: true,
        ),
        DetailRow(
          AssetConfig.fieldShares,
          CurrencyUtil.formatQuantity(product.shares),
          sensitive: true,
        ),
      ],
      _ => [
        DetailAmount(
          L10n.t('assetCategoryValueBalance'),
          money(AssetCalculator.getAssetValue(asset, asset.currency)),
        ),
      ],
    };
    final body = AppSheetBody(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppFormSpacing.inputField,
        children: [
          if (rows.isNotEmpty) DetailPanel(children: rows),
          ?actions,
        ],
      ),
    );
    if (!embedded) {
      return AppFormSheet(title: name, onClose: onClose, child: body);
    }
    return Material(
      color: AppColors.surface,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: FloatingBottomBar.contentInset(context),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppFormSpacing.inset,
              ),
              child: Row(
                spacing: AppFormSpacing.label,
                children: [
                  BackButton(color: AppColors.headerAction, onPressed: onClose),
                  Expanded(child: Text(name, style: TextStyles.sectionTitle)),
                ],
              ),
            ),
            const AppDivider(height: 1),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
