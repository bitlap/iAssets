import 'package:assets/l10n/l10n.dart';
import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/widgets/explore/model_usage_panel.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => L10n.applyLanguage('zh'));
  test('uses localized digits and consistent units for calls and tokens', () {
    for (final entry in const {
      856: '856',
      8560: '8,560',
      9999: '9,999',
      10000: '10K',
      28560: '28.56K',
      999995: '1M',
      1256000: '1.26M',
      128600000: '128.6M',
      1250000000: '1.25B',
      999999999999: '1T',
      1256790123456: '1.26T',
    }.entries) {
      expect(formatModelCount(entry.key), entry.value);
    }
    expect(formatModelCount(999995, lowerBound: true), '999.99K');
    expect(formatModelCount(1256790123456, exact: true), '1,256,790,123,456');
    L10n.applyLanguage('de');
    expect(formatModelCount(28560), '28,56K');
  });
  testWidgets(
    'tap counts to see exact totals and collapse, including partial usage',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: ModelUsagePanel((
                mode: CallLimit.daily,
                cap: 50000,
                today: 28560,
                total: 1256789,
                todayTokens: (input: 0, output: 0, reported: 0),
                totalTokens: (
                  input: 1256790123456,
                  output: 9678234999,
                  reported: 1200000,
                ),
              )),
            ),
          ),
        ),
      );
      expect(find.text('—'), findsNWidgets(2));
      expect(find.text('≥ 1.25T'), findsOneWidget);
      await t.tap(find.text('28.56K'));
      await t.pumpAndSettle();
      expect(find.text('≥ 1,256,790,123,456'), findsOneWidget);
      expect(find.text('1,256,789'), findsOneWidget);
      await t.tap(find.text('≥ 1,256,790,123,456'));
      await t.pumpAndSettle();
      expect(find.text('28.56K'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
