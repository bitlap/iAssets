import '../models/asset_account.dart';
import 'currency_util.dart';

/// 资产计算工具类
class AssetCalculator {
  /// 获取单个资产在目标货币下的价值
  static double getAssetValue(AssetBase asset, String targetCurrency) {
    switch (asset) {
      case CashAccount c:
        return CurrencyUtil.convertCurrency(
          c.balance,
          c.currency,
          targetCurrency,
        );
      case CurrentAccount c:
        return CurrencyUtil.convertCurrency(
          c.balance,
          c.currency,
          targetCurrency,
        );
      case ProvidentFundAccount c:
        return CurrencyUtil.convertCurrency(
          c.balance,
          c.currency,
          targetCurrency,
        );
      case TimeDeposit t:
        return CurrencyUtil.convertCurrency(
          t.totalValue,
          t.currency,
          targetCurrency,
        );
      case WealthProduct w:
        return CurrencyUtil.convertCurrency(
          w.totalValue,
          w.currency,
          targetCurrency,
        );
    }
  }

  /// 计算总资产（含股票市值）
  static double calculateTotalAssets(
    List<AssetBase> assets,
    double stockTotalValue,
    String targetCurrency, {
    double cryptoTotalValue = 0,
  }) {
    double sum = stockTotalValue + cryptoTotalValue;
    for (final a in assets) {
      sum += getAssetValue(a, targetCurrency);
    }
    return sum;
  }
}
