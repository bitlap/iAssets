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
import '../common/sensitive_text.dart';
import 'asset_style.dart';

class CurrencyDistribution extends StatefulWidget {
  final List<CurrencyExposure> groups;
  final double total;
  final String base;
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
    return InkWell(
      key: ValueKey('currency-group-$code'),
      onTap: () {
        if (code == null) {
          Navigator.pop(context);
          widget.onViewTab?.call(2);
        } else {
          setState(() => selected = group);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    code ?? L10n.t('cryptoTitle'),
                    style: TextStyles.body13Bold,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: SensitiveText(
                    money(group.converted),
                    textAlign: TextAlign.end,
                    style: TextStyles.body13,
                  ),
                ),
                if (showShare) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: SensitiveText(
                      ratio(group),
                      style: TextStyles.body13Bold,
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
                Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
            if (showShare) ...[
              const SizedBox(height: 8),
              ValueListenableBuilder(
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
            ],
          ],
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
              L10n.t('assetTotalAssets'),
              ratio(group),
              sensitive: true,
            ),
        ],
      ),
      DetailPanel.options([
        for (final s in group.stocks)
          DetailRow(
            withAccount('${s.companyName} · ${s.symbol}', s),
            money(s.totalValue, code),
            sensitive: true,
            onTap: () {
              Navigator.pop(context);
              widget.onViewTab?.call(1);
            },
          ),
        for (final a in group.assets)
          DetailRow(
            [widget.category(a), if (a.name.isNotEmpty) a.name].join(' · '),
            money(AssetCalculator.getAssetValue(a, code), code),
            sensitive: true,
            onTap: () {
              Navigator.pop(context);
              widget.onViewAsset?.call(a);
            },
          ),
      ]),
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
          : IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () => setState(() => selected = null),
              icon: Icon(Icons.chevron_left, color: AppColors.accent),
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
                  const AppDivider(height: 1),
                  Column(
                    children: [
                      for (final (i, g) in widget.groups.indexed) _row(i, g),
                    ],
                  ),
                ],
              ),
              DetailNote(L10n.t('fxExposure')),
            ],
          ] else
            ..._detail(group),
        ],
      ),
    );
  }
}
