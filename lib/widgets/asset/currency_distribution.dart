import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../services/privacy_service.dart';
import '../../utils/asset_calculator.dart';
import '../../utils/currency_exposure.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';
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
      '${CurrencyUtil.formatDecimal(100 * g.converted / widget.total, digits: 1)}%';
  static const gap = SizedBox(height: 12);
  Widget _title(Widget child) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(Icons.pie_chart, color: AppColors.accent, size: 20),
      const SizedBox(width: 8),
      Flexible(child: child),
    ],
  );
  Widget _amount(
    String name,
    String amount, {
    VoidCallback? tap,
    bool accent = false,
  }) => InkWell(
    onTap: tap,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: tap == null ? 34 : 44),
      child: LayoutBuilder(
        builder: (context, box) {
          final label = Text(name, style: TextStyles.body13Grey);
          final value = SensitiveText(
            amount,
            textAlign: TextAlign.end,
            style: TextStyles.body13Bold.copyWith(
              color: accent ? AppColors.accent : null,
            ),
          );
          final arrow = Icon(
            Icons.chevron_right,
            size: 16,
            color: AppColors.textSecondary,
          );
          if (MediaQuery.textScalerOf(context).scale(13) > 18 ||
              box.maxWidth < 225) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: label),
                      if (tap != null) arrow,
                    ],
                  ),
                  const SizedBox(height: 4),
                  value,
                ],
              ),
            );
          }
          return Row(
            children: [
              Expanded(child: label),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .55),
                child: value,
              ),
              if (tap != null) arrow,
            ],
          );
        },
      ),
    ),
  );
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
      Row(
        children: [
          IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => setState(() => selected = null),
            icon: Icon(Icons.chevron_left, color: AppColors.accent),
          ),
          Expanded(
            child: Text(
              code,
              textAlign: TextAlign.center,
              style: TextStyles.subtitle,
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
      gap,
      SensitiveText(money(group.original, code), style: TextStyles.headline),
      if (code != widget.base) _amount(widget.base, money(group.converted)),
      if (complete && widget.total > 0)
        _amount("${L10n.t('assetTotalAssets')} (%)", ratio(group)),
      const AppDivider(),
      for (final s in group.stocks)
        _amount(
          '${s.companyName} · ${s.symbol}',
          money(s.totalValue, code),
          tap: () {
            Navigator.pop(context);
            widget.onViewTab?.call(1);
          },
        ),
      for (final a in group.assets)
        _amount(
          [widget.category(a), if (a.name.isNotEmpty) a.name].join(' · '),
          money(AssetCalculator.getAssetValue(a, code), code),
          tap: () {
            Navigator.pop(context);
            widget.onViewAsset?.call(a);
          },
        ),
      if (complete && impact != null) ...[
        const AppDivider(),
        Text(L10n.t('fxScenario'), style: TextStyles.body13Bold),
        const SizedBox(height: 6),
        for (final sign in [1, -1])
          _amount(
            '$code / ${widget.base}  ${sign > 0 ? '+' : '-'}1%',
            CurrencyUtil.formatMoney(
              impact * sign,
              widget.base,
              showPositiveSign: true,
            ),
            accent: true,
          ),
        Text(L10n.t('fxNote'), style: TextStyles.caption),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final group = selected;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (group == null) ...[
          _title(
            Text(
              StockConfig.assetPositionRatioLabel,
              style: TextStyles.subtitle,
              textAlign: TextAlign.center,
            ),
          ),
          gap,
          Wrap(
            spacing: 8,
            runSpacing: 4,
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
          gap,
          if (!byCurrency)
            widget.types
          else ...[
            _amount(
              widget.base,
              complete
                  ? money(widget.total)
                  : L10n.t('exchangeRateCannotValue'),
            ),
            const AppDivider(),
            for (final (i, g) in widget.groups.indexed) _row(i, g),
            if (widget.groups.isEmpty)
              Center(
                child: Text(
                  L10n.t('profitNoData'),
                  style: TextStyles.bodySmall,
                ),
              ),
            gap,
            Text(L10n.t('fxExposure'), style: TextStyles.bodySmall),
          ],
        ] else
          ..._detail(group),
        gap,
        confirmButton(
          onTap: () => Navigator.pop(context),
          text: AppConfig.btnClose,
          bgColor: AppColors.primaryButton,
        ),
      ],
    );
  }
}
