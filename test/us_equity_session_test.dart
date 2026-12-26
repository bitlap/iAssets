import 'package:assets/utils/us_equity_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('美东冬令时和夏令时采用同一当地交易时段', () {
    final standard = UsEquitySession.forDate(DateTime.utc(2026, 3, 6))!;
    final daylight = UsEquitySession.forDate(DateTime.utc(2026, 3, 9))!;
    expect(standard.open, DateTime.utc(2026, 3, 6, 14, 30));
    expect(standard.close, DateTime.utc(2026, 3, 6, 21));
    expect(daylight.open, DateTime.utc(2026, 3, 9, 13, 30));
    expect(daylight.close, DateTime.utc(2026, 3, 9, 20));
    expect(daylight.previous.day, standard.day);
  });

  test('节假日、周末以及提前收盘后的上个交易日', () {
    expect(UsEquitySession.forDate(DateTime.utc(2026, 4, 3)), isNull);
    expect(UsEquitySession.forDate(DateTime.utc(2026, 7, 3)), isNull);
    expect(UsEquitySession.forDate(DateTime.utc(2026, 12, 25)), isNull);
    expect(UsEquitySession.forDate(DateTime.utc(2026, 12, 26)), isNull);
    final monday = UsEquitySession.forDate(DateTime.utc(2026, 12, 28))!;
    expect(monday.previous.close, DateTime.utc(2026, 12, 24, 18));
    expect(
      monday.previous.contains(DateTime.utc(2026, 12, 24, 18, 1)),
      isFalse,
    );
    expect(
      UsEquitySession.forDate(DateTime.utc(2026, 11, 27))!.close,
      DateTime.utc(2026, 11, 27, 18),
    );
  });
}
