import '../models/asset_account.dart';
import '../models/stock_model.dart';
import 'asset_calculator.dart';
import 'currency_util.dart';

/// Quotation currency only. Crypto valuations never become USD positions.
class CurrencyExposure {
  final String? code;
  final double original;
  final double converted;
  final List<AssetBase> assets;
  final List<StockModel> stocks;
  const CurrencyExposure(
    this.code,
    this.original,
    this.converted,
    this.assets,
    this.stocks,
  );

  double? sensitivity(String base) =>
      code == null || code == base || !converted.isFinite
      ? null
      : converted * .01;
  static List<CurrencyExposure> group(
    List<AssetBase> assets,
    List<StockModel> stocks,
    String base,
    double crypto,
  ) {
    final byCode = <String, List<AssetBase>>{};
    final equities = <String, List<StockModel>>{};
    for (final asset in assets) {
      (byCode[asset.currency] ??= []).add(asset);
    }
    for (final s in stocks.where((s) => s.shares > 0)) {
      (equities[s.currency] ??= []).add(s);
    }
    final result = <CurrencyExposure>[];
    for (final code in {...byCode.keys, ...equities.keys}) {
      final accounts = byCode[code] ?? [];
      final holdings = equities[code] ?? [];
      final native =
          accounts.fold<double>(
            0,
            (v, a) => v + AssetCalculator.getAssetValue(a, code),
          ) +
          holdings.fold<double>(0, (v, s) => v + s.totalValue);
      if (native != 0) {
        result.add(
          CurrencyExposure(
            code,
            native,
            CurrencyUtil.convertCurrency(native, code, base),
            accounts,
            holdings,
          ),
        );
      }
    }
    if (crypto != 0) result.add(CurrencyExposure(null, crypto, crypto, [], []));
    return result..sort(
      (a, b) => !a.converted.isFinite
          ? (!b.converted.isFinite ? 0 : 1)
          : !b.converted.isFinite
          ? -1
          : b.converted.compareTo(a.converted),
    );
  }
}
