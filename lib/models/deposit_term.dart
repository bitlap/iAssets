import 'asset_activity.dart';
import 'asset_account.dart';

/// One period, identified by the account and its original local start day.
/// A receipt keeps the terms as confirmed even after the asset is removed.
class DepositTerm {
  final TimeDeposit deposit;
  final bool current;
  final bool renewed;
  final AssetActivity? receipt;
  const DepositTerm(
    this.deposit, {
    this.current = true,
    this.renewed = false,
    this.receipt,
  });
  static const action = 'interest';
  String get id =>
      'interest:${Uri.encodeComponent(deposit.id)}:${DateTime(deposit.startDate.year, deposit.startDate.month, deposit.startDate.day).toIso8601String().split('T').first}';
  bool get paid => receipt != null;
  DateTime get date =>
      paid ? DateTime.parse(receipt!.after!['paidOn']) : deposit.endDate;
  double get amount =>
      paid ? (receipt!.after!['interest'] as num).toDouble() : deposit.interest;
  bool get capitalized => receipt?.after?['capitalized'] ?? renewed;
  AssetActivity record(
    double value,
    DateTime day,
    bool reinvested,
    DateTime now,
  ) {
    final today = DateTime(now.year, now.month, now.day);
    final paidDay = DateTime(day.year, day.month, day.day);
    if (!value.isFinite ||
        value < 0 ||
        paidDay.isAfter(today) ||
        deposit.endDate.isAfter(today) ||
        paidDay.isBefore(
          DateTime(
            deposit.startDate.year,
            deposit.startDate.month,
            deposit.startDate.day,
          ),
        )) {
      throw ArgumentError('Invalid deposit receipt');
    }
    return AssetActivity(
      id: id,
      action: action,
      assetId: deposit.id,
      time: now,
      after: {
        ...deposit.toJson(),
        'paidOn': paidDay.toIso8601String(),
        'interest': value,
        'capitalized': reinvested,
      },
    );
  }

  static List<DepositTerm> collect(
    Iterable<AssetBase> assets,
    Iterable<AssetActivity> history,
  ) {
    final terms = <String, DepositTerm>{};
    // A single automatic rollover may cover several missed months. Reconstruct
    // only completed periods, never hypothetical future renewals.
    for (final row in history) {
      if (row.action != 'renew' ||
          row.before?['type'] != 'timeDeposit' ||
          row.after?['type'] != 'timeDeposit') {
        continue;
      }
      var previous = TimeDeposit.fromJson(row.before!);
      final next = TimeDeposit.fromJson(row.after!);
      if (previous.durationMonths <= 0) continue;
      while (!previous.endDate.isAfter(next.startDate)) {
        final term = DepositTerm(previous, current: false, renewed: true);
        terms[term.id] = term;
        if (!row.id.startsWith('renew:') ||
            !previous.autoRenew ||
            !previous.endDate.isBefore(next.startDate)) {
          break;
        }
        previous = previous.renewedThrough(previous.endDate);
      }
    }
    for (final d in assets.whereType<TimeDeposit>()) {
      final term = DepositTerm(d);
      terms[term.id] = term;
    }
    for (final row in history.where((r) => r.action == action)) {
      final data = row.after!;
      final d = TimeDeposit.fromJson(data);
      final term = DepositTerm(
        d,
        current: terms[row.id]?.current ?? false,
        renewed: terms[row.id]?.renewed ?? false,
        receipt: row,
      );
      if (data['type'] != 'timeDeposit' ||
          data['capitalized'] is! bool ||
          data['startDate'] is! String ||
          d.durationMonths <= 0 ||
          row.id != term.id ||
          row.assetId != d.id ||
          !term.amount.isFinite ||
          term.amount < 0 ||
          DateTime.tryParse(data['paidOn'] as String) == null) {
        throw const FormatException('Invalid interest receipt');
      }
      terms[term.id] = term;
    }
    return terms.values.toList()..sort((a, b) => a.date.compareTo(b.date));
  }
}
