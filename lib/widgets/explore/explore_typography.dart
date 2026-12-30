import 'package:material_ui/material_ui.dart';

import '../common/app_ui.dart';

// Share the app's type scale. Multiline analysis and captions need more
// leading than the one-line prices and labels on portfolio cards.
abstract final class ExploreText {
  static TextStyle get title => TextStyles.bodyMedium.copyWith(height: 1.3);
  static const readingHeight = 1.48;
  static TextStyle get body =>
      TextStyles.bodyRegular.copyWith(height: readingHeight);
  static TextStyle get lead => title.copyWith(height: readingHeight);
  static TextStyle get detail => TextStyles.body13Grey.copyWith(height: 1.4);
}
