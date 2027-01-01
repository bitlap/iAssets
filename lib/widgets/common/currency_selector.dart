import 'app_press_motion.dart';
import 'app_glass.dart';
import 'app_popup_menu.dart';
import 'app_borders.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_menu_selection.dart';
import '../../config/app_config.dart';
import '../../utils/currency_util.dart';
import '../../services/exchange_rate_service.dart';
import 'app_ui.dart';

/// 货币菜单共用资产表单的下拉样式，汇率显示在币种下方。
List<PopupMenuEntry<String>> _currencyItems(String selectedCurrency) => [
  for (final currency in ExchangeRateService.supportedCurrencies)
    PopupMenuItem<String>(
      value: currency,
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: AppMenuSelection(
        selected: currency == selectedCurrency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(currency, style: TextStyles.inputText),
            const SizedBox(height: 2),
            Text(
              ExchangeRateService().effectiveRates[currency] == null
                  ? '—'
                  : CurrencyUtil.formatMoney(
                      ExchangeRateService().effectiveRates[currency]!,
                      currency,
                      digits: 4,
                      symbolSeparator: ' ',
                      grouped: false,
                    ),
              style: TextStyles.caption,
            ),
          ],
        ),
      ),
    ),
];

BoxConstraints _currencyMenuConstraints(BuildContext context) => BoxConstraints(
  minWidth: 148,
  maxWidth: (MediaQuery.sizeOf(context).width - 32).clamp(148.0, 240.0),
  maxHeight: MediaQuery.sizeOf(context).height * .45,
);

/// 优先从触发按钮下方展开，返回和点击遮罩均只关闭菜单。
class CurrencySelector {
  static Future<void> show({
    required BuildContext context,
    required String selectedCurrency,
    required ValueChanged<String> onCurrencyChanged,
    VoidCallback? onOpen,
  }) async {
    onOpen?.call();
    final currency = await showAppMenu<String>(
      context: context,
      constraints: _currencyMenuConstraints(context),
      items: _currencyItems(selectedCurrency),
    );
    if (context.mounted && currency != null) onCurrencyChanged(currency);
  }
}

/// 独立的玻璃币种入口，保留至少 44 点的点击范围。
class CurrencySelectorButton extends StatelessWidget {
  final String currency;
  final ValueChanged<BuildContext> onTap;
  const CurrencySelectorButton({
    super.key,
    required this.currency,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => Builder(
    builder: (buttonContext) => AppPressMotion(
      effect: AppPress.choice,
      child: AppGlass(
        shadow: false,
        borderRadius: BorderRadius.circular(100),
        child: TextButton(
          onPressed: () => onTap(buttonContext),
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            padding: const EdgeInsetsDirectional.only(start: 10, end: 7),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: AppColors.headerAction,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    currency,
                    style: TextStyles.body13.copyWith(
                      fontSize: 12.5,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: AppColors.headerAction,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 15,
                color: AppColors.headerAction,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 表单共用的紧凑货币选择器，与资产添加弹窗保持一致。
class CompactCurrencySelector extends StatelessWidget {
  final String currency;
  final ValueChanged<String> onChanged;

  const CompactCurrencySelector({
    super.key,
    required this.currency,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => AppPopupMenuButton<String>(
    tooltip: StockConfig.assetSelectCurrency,
    constraints: _currencyMenuConstraints(context),
    onSelected: onChanged,
    itemBuilder: (_) => _currencyItems(currency),
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.controlBorder,
          width: AppBorders.width,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(currency, style: TextStyles.inputText)),
          const SizedBox(width: 4),
          Icon(Icons.expand_more, color: AppColors.textSecondary, size: 20),
        ],
      ),
    ),
  );
}
