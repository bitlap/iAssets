import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/pro_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('quota and localized explanations follow the same build', () {
    const limit = bool.fromEnvironment('CONTROL_FREE_LIMIT') ? 3 : 5;
    const access = ProAccess();
    expect(access.canAddStock(limit - 1), isTrue);
    expect(access.canAddStock(limit), isFalse);
    for (final locale in L10n.languages.keys) {
      L10n.applyLanguage(locale);
      for (final key in [
        'proFreeLimits',
        'proReasonStocks',
        'proReasonAssetRecords',
      ]) {
        expect(L10n.t(key), contains('$limit'), reason: '$locale $key');
      }
    }
  });
}
