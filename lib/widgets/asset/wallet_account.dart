import '../../models/asset_account.dart';
import '../../models/asset_activity.dart';
import '../../utils/asset_calculator.dart';
import '../../utils/currency_util.dart';

/// Institution identity is independent of the first asset, its category and
/// its display currency. Unassigned assets do not form a fictitious bank.
class WalletAccount {
  WalletAccount._(this.id, this.assets);
  final String id;
  final List<AssetBase> assets;
  AssetBase get first => assets.first;
  String? get institutionId => first.institutionId;
  static String keyOf(AssetBase asset) =>
      keyFor(asset.institutionId, asset.id, asset.walletCardId);

  static String keyFor(String? institution, String id, [String? card]) =>
      institution == null || institution.isEmpty
      ? 'asset:$id'
      : card == null || card.isEmpty
      ? 'institution:$institution'
      : 'institution:$institution:card:$card';
  static List<WalletAccount> group(Iterable<AssetBase> assets) {
    final groups = <String, List<AssetBase>>{};
    for (final asset in assets) {
      (groups[keyOf(asset)] ??= []).add(asset);
    }
    return [
      for (final entry in groups.entries)
        WalletAccount._(entry.key, entry.value),
    ];
  }

  /// Compare currency subtotals in one unit, then price the entire account
  /// in the largest holding. Never require an unrelated wallet FX rate.
  ({String currency, double balance}) valuation(String base) {
    final totals = <String, double>{};
    for (final asset in assets) {
      final code = asset.currency;
      totals[code] =
          (totals[code] ?? 0) + AssetCalculator.getAssetValue(asset, code);
    }
    if (totals.length == 1) {
      return (currency: first.currency, balance: totals.values.single);
    }
    final codes = totals.keys.toList()..sort();
    final reference = codes.firstWhere(
      (code) => totals[code] != 0,
      orElse: () => codes.first,
    );
    var chosen = reference;
    var largest = double.negativeInfinity;
    for (final code in codes) {
      final value = CurrencyUtil.tryConvertCurrency(
        totals[code]!,
        code,
        reference,
      );
      if (value == null || !value.isFinite) {
        return (currency: base, balance: double.nan);
      }
      if (value > largest || (value == largest && code == base)) {
        chosen = code;
        largest = value;
      }
    }
    var balance = 0.0;
    for (final entry in totals.entries) {
      balance += CurrencyUtil.convertCurrency(entry.value, entry.key, chosen);
    }
    return (currency: chosen, balance: balance);
  }

  bool owns(Map<String, dynamic>? snapshot) {
    final assetId = snapshot?['id'] as String?;
    return snapshot != null &&
        assetId != null &&
        keyFor(
              snapshot['institutionId'] as String?,
              assetId,
              snapshot['walletCardId'] as String?,
            ) ==
            id;
  }

  // Use the original snapshots, including deleted assets and both transfer legs.
  bool includes(AssetActivity row) =>
      owns(row.before) ||
      owns(row.after) ||
      owns(row.destinationBefore) ||
      owns(row.destinationAfter);
}
