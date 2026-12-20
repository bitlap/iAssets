import 'package:flutter/widgets.dart';

import '../../services/demo/demo_portfolio.dart';

/// The whole demo navigation stack (including sheets) owns a separate data
/// source. The real portfolio stays mounted with its own listeners and timers.
class DemoScope extends InheritedWidget {
  final DemoPortfolio portfolio;
  const DemoScope({super.key, required this.portfolio, required super.child});
  static DemoPortfolio? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DemoScope>()?.portfolio;
  @override
  bool updateShouldNotify(DemoScope oldWidget) =>
      oldWidget.portfolio != portfolio;
}
