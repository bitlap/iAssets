import 'package:material_ui/material_ui.dart';

/// Each stock detail pane has its own Navigator. Only track pages that belong
/// to AI research, and never put article text or model credentials in URLs.
class ResearchNavigation {
  ResearchNavigation._(this._navigator);

  static final _instances = Expando<ResearchNavigation>();
  static ResearchNavigation of(BuildContext context) =>
      forNavigator(Navigator.of(context));
  static ResearchNavigation forNavigator(NavigatorState navigator) =>
      _instances[navigator] ??= ResearchNavigation._(navigator);

  final NavigatorState _navigator;
  final _pages = <Object, Route<dynamic>>{};

  bool contains(Object key) => _pages[key]?.isActive == true;

  bool returnTo(Object key) {
    final target = _pages[key];
    if (target == null || !target.isActive) return false;
    if (!target.isCurrent) {
      _navigator.popUntil((route) => identical(route, target));
    }
    return true;
  }

  // Only the original caller consumes a picker result.
  Future<T?> push<T>(
    Object key,
    WidgetBuilder builder, {
    bool allowCovered = false,
  }) async {
    final previous = _pages[key];
    if (!_navigator.mounted ||
        (contains(key) && (!allowCovered || previous!.isCurrent))) {
      return null;
    }
    final route = MaterialPageRoute<T>(builder: builder);
    _pages[key] = route;
    try {
      return await _navigator.push(route);
    } finally {
      if (identical(_pages[key], route)) {
        _pages.remove(key);
        if (previous != null && previous.isActive) _pages[key] = previous;
      }
    }
  }
}
