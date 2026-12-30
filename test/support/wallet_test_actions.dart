import 'package:assets/widgets/asset/assets_page.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> openWalletAsset(WidgetTester tester, String id) async {
  final reveal = tester
      .state<AssetsPageState>(find.byType(AssetsPage))
      .revealAsset(id);
  await tester.pumpAndSettle();
  await reveal;
}

Future<void> tapWalletAction(WidgetTester tester, String label) async {
  final action = find.text(label).last;
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pumpAndSettle();
}
