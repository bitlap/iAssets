import 'wallet_row.dart';
import '../../config/institution.dart';
import '../stock/trading_account.dart';

import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../services/privacy_service.dart';
import '../../utils/asset_calculator.dart';
import '../../utils/currency_exposure.dart';
import '../../utils/currency_util.dart';
import '../common/empty_state_widget.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';
import '../common/action_sheet.dart';
import '../common/detail_panel.dart';
import 'asset_style.dart';

class CurrencyDistribution extends StatefulWidget {
  final List<CurrencyExposure> groups;
  final double total;
  final String base;
  final bool wallet;
  final bool incomplete;
  final Widget types;
  final ValueChanged<int>? onViewTab;
  final ValueChanged<AssetBase>? onViewAsset;
  final String Function(AssetBase) category;
  const CurrencyDistribution({
    super.key,
    required this.groups,
    required this.total,
    required this.base,
    required this.incomplete,
    this.wallet = false,
    required this.types,
    required this.onViewTab,
    required this.onViewAsset,
    required this.category,
  });
  @override
  State<CurrencyDistribution> createState() => _DistributionState();
}

class _DistributionState extends State<CurrencyDistribution> {
  bool byCurrency = false;
  CurrencyExposure? selected;
  bool get complete =>
      !widget.incomplete &&
      widget.total.isFinite &&
      widget.groups.every((g) => g.converted.isFinite) &&
      (widget.groups.fold<double>(0, (v, g) => v + g.converted) - widget.total)
              .abs() <
          .01;
  String money(double v, [String? currency]) =>
      CurrencyUtil.formatMoney(v, currency ?? widget.base);
  String ratio(CurrencyExposure g) =>
      CurrencyUtil.formatRatio(g.converted, widget.total);
  String _assetLabel(AssetBase asset) {
    final category = widget.category(asset);
    final name = asset.name.trim();
    if (name.isEmpty) return category;
    if (name == category || name.startsWith('$category · ')) return name;
    return '$category · $name';
  }

  Widget _row(int index, CurrencyExposure group) {
    final code = group.code;
    final colors = [
      AppColors.accent,
      Colors.teal,
      AssetStyle.deposit,
      AssetStyle.current,
    ];
    final color = code == null
        ? AssetStyle.crypto
        : colors[index % colors.length];
    final showShare = complete && widget.total > 0;
    return WalletRow(
      key: ValueKey('currency-group-$code'),
      title: code ?? L10n.t('cryptoTitle'),
      amount: money(group.converted),
      color: color,
      icon: code == null
          ? Icons.currency_bitcoin
          : Icons.currency_exchange_outlined,
      trailing: showShare ? ratio(group) : null,
      sensitiveTrailing: true,
      onTap: () {
        if (code == null) {
          Navigator.pop(context);
          widget.onViewTab?.call(2);
        } else {
          setState(() => selected = group);
        }
      },
      progress: !showShare
          ? null
          : ValueListenableBuilder(
              valueListenable: PrivacyService.instance.hideAmounts,
              builder: (_, hidden, _) => LinearProgressIndicator(
                value: hidden
                    ? 0
                    : (group.converted / widget.total).clamp(0, 1),
                backgroundColor: AppColors.surfaceElevated,
                color: color,
                minHeight: 5,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
    );
  }

  List<Widget> _detail(CurrencyExposure group) {
    final code = group.code!;
    final impact = group.sensitivity(widget.base);
    return [
      DetailPanel(
        children: [
          DetailAmount(code, money(group.original, code)),
          if (code != widget.base || (complete && widget.total > 0))
            const AppDivider(height: 1),
          if (code != widget.base)
            DetailRow(widget.base, money(group.converted), sensitive: true),
          if (complete && widget.total > 0)
            DetailRow(
              L10n.t(widget.wallet ? 'walletTotal' : 'assetTotalAssets'),
              ratio(group),
              sensitive: true,
            ),
        ],
      ),
      Column(
        children: [
          for (final s in group.stocks)
            WalletRow(
              icon: Icons.show_chart,
              title: withAccount('${s.companyName} · ${s.symbol}', s),
              amount: money(s.totalValue, code),
              onTap: () {
                Navigator.pop(context);
                widget.onViewTab?.call(1);
              },
            ),
          for (final a in group.assets)
            WalletRow(
              institution: Institution.find(a.institutionId),
              title: _assetLabel(a),
              amount: money(AssetCalculator.getAssetValue(a, code), code),
              onTap: () {
                Navigator.pop(context);
                widget.onViewAsset?.call(a);
              },
            ),
        ],
      ),
      if (complete && impact != null) ...[
        DetailPanel(
          children: [
            Text(L10n.t('fxScenario'), style: TextStyles.subtitle),
            for (final sign in [1, -1])
              DetailRow(
                '$code / ${widget.base}  ${sign > 0 ? '+' : '-'}${CurrencyUtil.formatDecimal(1)}%',
                CurrencyUtil.formatMoney(
                  impact * sign,
                  widget.base,
                  showPositiveSign: true,
                ),
                sensitive: true,
                color: AppColors.accent,
              ),
          ],
        ),
        DetailNote(L10n.t('fxNote')),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final group = selected;
    return AppActionSheet(
      key: ValueKey(group?.code),
      detail: true,
      title: StockConfig.assetPositionRatioLabel,
      leading: group == null
          ? null
          : BackButton(
              color: AppColors.headerAction,
              onPressed: () => setState(() => selected = null),
            ),
      footer: confirmButton(
        onTap: () => Navigator.pop(context),
        text: AppConfig.btnClose,
        bgColor: AppColors.primaryButton,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.sectionGap,
        children: [
          if (group == null) ...[
            Wrap(
              spacing: AppLayout.sectionGap,
              runSpacing: AppLayout.listItemGap,
              alignment: WrapAlignment.center,
              children: [
                for (final curr in [false, true])
                  FilterPill(
                    label: L10n.t(curr ? 'fxCurrency' : 'fxType'),
                    selected: byCurrency == curr,
                    onTap: () => setState(() => byCurrency = curr),
                  ),
              ],
            ),
            if (!byCurrency)
              widget.types
            else if (widget.groups.isEmpty)
              EmptyStateWidget(
                icon: Icons.currency_exchange_outlined,
                title: L10n.t(
                  complete ? 'profitNoData' : 'exchangeRateCannotValue',
                ),
              )
            else ...[
              DetailPanel(
                children: [
                  DetailRow(
                    widget.base,
                    complete
                        ? money(widget.total)
                        : L10n.t('exchangeRateCannotValue'),
                    sensitive: true,
                  ),
                ],
              ),
              Column(
                children: [
                  for (final (i, g) in widget.groups.indexed) _row(i, g),
                ],
              ),
              if (widget.groups.any((g) => g.code == null))
                DetailNote(L10n.t('fxExposure')),
            ],
          ] else
            ..._detail(group),
        ],
      ),
    );
  }
}
