import 'dart:math';

import 'package:decimal/decimal.dart';

import '../services/serde/replicated_document.dart' show storageFingerprint;
import 'asset_account.dart';
import 'asset_activity.dart';

enum AssetMovementKind { increase, decrease, transfer }

enum AssetMovementProblem implements Exception {
  invalidAmount,
  unavailable,
  insufficient,
}

/// 金额以账户原币填写。定期改本金，理财按现有净值折算份额。
class AssetMovement {
  const AssetMovement({
    required this.kind,
    required this.source,
    required this.amount,
    this.destination,
    this.note = '',
  });

  final AssetMovementKind kind;
  final AssetBase source;
  final AssetBase? destination;
  final Decimal amount;
  final String note;

  static double recordedValue(AssetBase asset) => switch (asset) {
    CashAccount a => a.balance,
    CurrentAccount a => a.balance,
    ProvidentFundAccount a => a.balance,
    TimeDeposit a => a.principal,
    WealthProduct a => a.totalValue,
  };

  static bool supports(AssetBase asset) {
    final value = recordedValue(asset);
    return asset.currency.trim().isNotEmpty &&
        value.isFinite &&
        value >= 0 &&
        switch (asset) {
          WealthProduct a => a.nav.isFinite && a.nav > 0,
          TimeDeposit a =>
            a.totalValue.isFinite &&
                a.durationMonths > 0 &&
                a.annualRate.isFinite &&
                a.annualRate >= 0,
          _ => true,
        };
  }

  static bool sameCurrency(AssetBase first, AssetBase second) =>
      first.currency.toUpperCase() == second.currency.toUpperCase();

  static Decimal? parseAmount(String value) {
    final amount = Decimal.tryParse(value.trim());
    return amount != null && amount > Decimal.zero && amount.scale <= 2
        ? amount
        : null;
  }

  static String _fingerprint(AssetBase asset) =>
      storageFingerprint(asset.toJson()..remove('sortOrder'));

  AssetMovementResult apply(List<AssetBase> current, {required DateTime time}) {
    if (amount <= Decimal.zero || amount.scale > 2 || note.length > 500) {
      throw AssetMovementProblem.invalidAmount;
    }
    AssetBase find(AssetBase expected) {
      final asset = current.where((a) => a.id == expected.id).firstOrNull;
      if (asset == null ||
          !supports(asset) ||
          _fingerprint(asset) != _fingerprint(expected)) {
        throw AssetMovementProblem.unavailable;
      }
      return asset;
    }

    final before = find(source);
    final other = destination;
    AssetBase? targetBefore;
    if (kind == AssetMovementKind.transfer) {
      if (other == null ||
          other.id == before.id ||
          !sameCurrency(before, other)) {
        throw AssetMovementProblem.unavailable;
      }
      targetBefore = find(other);
    } else if (other != null) {
      throw AssetMovementProblem.unavailable;
    }
    final after = _adjust(
      before,
      kind == AssetMovementKind.increase ? amount : -amount,
      time,
    );
    final targetAfter = targetBefore == null
        ? null
        : _adjust(targetBefore, amount, time);
    return AssetMovementResult(
      before: before,
      after: after,
      destinationBefore: targetBefore,
      destinationAfter: targetAfter,
    );
  }

  static AssetBase _adjust(AssetBase asset, Decimal change, DateTime time) {
    final old = Decimal.parse(recordedValue(asset).toString());
    final value = old + change;
    if (value < Decimal.zero) throw AssetMovementProblem.insufficient;
    final json = asset.toJson()..['updatedAt'] = time.toIso8601String();
    switch (asset) {
      case TimeDeposit():
        json['principal'] = value.toDouble();
        // 已转出全部本金的定期不再自动续存。
        if (value == Decimal.zero) json['autoRenew'] = false;
      case WealthProduct(:final nav):
        json['shares'] = (value / Decimal.parse(nav.toString()))
            .toDecimal(scaleOnInfinitePrecision: 18)
            .toDouble();
      default:
        json['balance'] = value.toDouble();
    }
    final updated = AssetBase.fromJson(json);
    if (!supports(updated) ||
        (Decimal.parse(recordedValue(updated).toString()) - old).round(
              scale: 2,
            ) !=
            change) {
      throw AssetMovementProblem.invalidAmount;
    }
    return updated;
  }
}

class AssetMovementResult {
  const AssetMovementResult({
    required this.before,
    required this.after,
    required this.destinationBefore,
    required this.destinationAfter,
  });

  final AssetBase before, after;
  final AssetBase? destinationBefore, destinationAfter;

  List<AssetBase> replaceIn(List<AssetBase> assets) => [
    for (final asset in assets)
      if (asset.id == after.id)
        after
      else if (asset.id == destinationAfter?.id)
        destinationAfter!
      else
        asset,
  ];

  AssetActivity activity(
    AssetMovement movement,
    DateTime time,
    Map<String, String> names,
  ) {
    Map<String, dynamic>? snapshot(AssetBase? asset) => asset == null
        ? null
        : {...asset.toJson(), '_categoryName': ?names[asset.categoryKey]};
    final random = Random.secure();
    final suffix = List.generate(
      4,
      (_) => random.nextInt(1 << 16).toRadixString(16).padLeft(4, '0'),
    ).join();
    return AssetActivity(
      id: 'movement:${time.microsecondsSinceEpoch}:$suffix',
      assetId: before.id,
      action: movement.kind.name,
      time: time,
      note: movement.note.trim(),
      before: snapshot(before),
      after: snapshot(after),
      destinationBefore: snapshot(destinationBefore),
      destinationAfter: snapshot(destinationAfter),
      movementAmount: movement.amount.toString(),
    );
  }
}
