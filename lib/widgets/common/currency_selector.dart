import 'action_sheet.dart';
import 'app_option_tile.dart';
import 'package:flutter/material.dart';
import 'app_colors.dart';
import '../../config/app_config.dart';
import '../../utils/currency_util.dart';
import '../../services/exchange_rate_service.dart';
import 'app_ui.dart';

/// 币种选择使用导航路由，返回键、遮罩和页面退出遵循同一关闭规则。
class CurrencySelector {
  static Future<void> show({
    required BuildContext context,
    required String selectedCurrency,
    required ValueChanged<String> onCurrencyChanged,
    VoidCallback? onOpen,
  }) async {
    onOpen?.call();
    final currency = await showAppBottomSheet<String>(
      context: context,
      builder: (sheetContext) => AppActionSheet(
        title: StockConfig.assetSelectCurrency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final currency in ExchangeRateService.supportedCurrencies)
              appOptionTile(
                title: Text(currency, style: TextStyles.listTileTitle),
                subtitle: Text(
                  '${CurrencyUtil.getSymbol(currency)} ${CurrencyUtil.formatRate(ExchangeRateService().effectiveRates[currency])}',
                  style: TextStyles.body13Grey,
                ),
                trailing: currency == selectedCurrency
                    ? Icon(Icons.check, color: AppColors.accent)
                    : null,
                onTap: () => Navigator.pop(sheetContext, currency),
              ),
          ],
        ),
      ),
    );
    if (context.mounted && currency != null) onCurrencyChanged(currency);
  }
}

/// 顶部汇总卡片共用的货币入口，与 CurrencySelector 浮层配合。
class CurrencySelectorButton extends StatelessWidget {
  final String currency;
  final VoidCallback onTap;
  const CurrencySelectorButton({
    super.key,
    required this.currency,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      backgroundColor: AppColors.tertiaryBg,
      foregroundColor: AppColors.textPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          currency,
          style: TextStyles.body13.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: 2),
        Icon(Icons.arrow_drop_down, size: 18, color: AppColors.textPrimary),
      ],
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
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: StockConfig.assetSelectCurrency,
    initialValue: currency,
    position: PopupMenuPosition.under,
    color: AppColors.surfaceMenu,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .45,
    ),
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final value in ExchangeRateService.supportedCurrencies)
        PopupMenuItem(
          value: value,
          height: 48,
          child: Row(
            children: [
              Expanded(child: Text(value, style: TextStyles.inputText)),
              if (value == currency)
                Icon(Icons.check, size: 18, color: AppColors.accent),
            ],
          ),
        ),
    ],
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.controlBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(currency, style: TextStyles.inputText),
          const SizedBox(width: 4),
          Icon(Icons.expand_more, color: AppColors.textSecondary, size: 20),
        ],
      ),
    ),
  );
}
