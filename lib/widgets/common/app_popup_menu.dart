import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:material_ui/material_ui.dart';

import 'app_glass.dart';
import 'app_button_style.dart';

const appMenuTransitionMs = 180;

/// 根据菜单实际高度决定展开方向，保留原有 PopupMenuItem 的选择和返回行为。
Future<T?> showAppMenu<T>({
  required BuildContext context,
  required List<PopupMenuEntry<T>> items,
  required BoxConstraints constraints,
  bool preferAbove = false,
  bool alignEnd = false,
  EdgeInsetsGeometry menuPadding = const EdgeInsets.symmetric(vertical: 8),
}) {
  return showAnchoredPanel<T>(
    context: context,
    constraints: constraints,
    preferAbove: preferAbove,
    alignEnd: alignEnd,
    withinPane: true,
    child: IntrinsicWidth(
      child: SingleChildScrollView(
        primary: false,
        padding: menuPadding,
        child: ListBody(children: items),
      ),
    ),
  );
}

/// 菜单内容按触发控件定位，短列表和标准选项共用安全区与键盘避让。
Future<T?> showAnchoredPanel<T>({
  required BuildContext context,
  required BoxConstraints constraints,
  required Widget child,
  bool withinPane = false,
  bool preferAbove = false,
  bool alignEnd = false,
}) {
  final button = context.findRenderObject()! as RenderBox;
  final pane = withinPane
      ? Scrollable.maybeOf(
              context,
              axis: Axis.vertical,
            )?.context.findRenderObject()
            as RenderBox?
      : null;
  final navigator = Navigator.of(context);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final rtl = Directionality.of(context) == TextDirection.rtl;
  Rect anchor() {
    final rect =
        button.localToGlobal(Offset.zero, ancestor: overlay) & button.size;
    // A full-width settings row opens from the value at its trailing edge.
    if (!alignEnd) return rect;
    return Rect.fromLTWH(
      rtl ? rect.left : rect.right,
      rect.top,
      0,
      rect.height,
    );
  }

  var lastAnchor = anchor();
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).menuDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: AppButtonStyle.duration(context, appMenuTransitionMs),
    transitionBuilder: (context, animation, secondary, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
      child: child,
    ),
    pageBuilder: (context, animation, secondaryAnimation) {
      final media = MediaQuery.of(context);
      final menu = themes.wrap(
        ConstrainedBox(
          constraints: constraints,
          child: AppGlass(
            panel: true,
            borderRadius: BorderRadius.circular(20),
            child: Material(
              type: MaterialType.card,
              color: Colors.transparent,
              elevation: 0,
              child: Semantics(
                role: SemanticsRole.menu,
                scopesRoute: true,
                namesRoute: true,
                explicitChildNodes: true,
                label: MaterialLocalizations.of(context).popupMenuLabel,
                child: child,
              ),
            ),
          ),
        ),
      );
      return LayoutBuilder(
        builder: (context, bounds) {
          // 旋转或键盘收起时重新取位置。列表刷新移除按钮后仍能安全关闭菜单。
          if (button.attached && overlay.attached) lastAnchor = anchor();
          var safe =
              (media.padding + media.viewInsets + const EdgeInsets.all(8))
                  .deflateRect(Offset.zero & bounds.biggest);
          // 平板左右栏独立滚动，菜单只借用所在栏的横向范围。
          if (pane != null &&
              pane.attached &&
              pane.hasSize &&
              overlay.attached) {
            final left = pane.localToGlobal(Offset.zero, ancestor: overlay).dx;
            final bounds = Rect.fromLTWH(
              left + 8,
              safe.top,
              pane.size.width - 16,
              safe.height,
            );
            if (bounds.overlaps(safe) && bounds.contains(lastAnchor.center)) {
              safe = safe.intersect(bounds);
            }
          }
          // 从按钮中心展开。菜单的实际高度由布局决定，不用屏幕中线猜方向。
          final center = lastAnchor.center;
          return ScaleTransition(
            scale: animation
                .drive(CurveTween(curve: Curves.easeOutCubic))
                .drive(Tween(begin: .94, end: 1.0)),
            alignment: Alignment(
              2 * center.dx / math.max(1, bounds.maxWidth) - 1,
              2 * center.dy / math.max(1, bounds.maxHeight) - 1,
            ),
            child: CustomSingleChildLayout(
              delegate: _MenuLayout(
                lastAnchor,
                safe,
                Directionality.of(context),
                preferAbove,
              ),
              child: menu,
            ),
          );
        },
      );
    },
  );
}

class _MenuLayout extends SingleChildLayoutDelegate {
  final Rect anchor;
  final Rect safe;
  final TextDirection direction;
  final bool preferAbove;
  static const gap = 4.0;

  const _MenuLayout(this.anchor, this.safe, this.direction, this.preferAbove);

  double get above => math.max(0, anchor.top - gap - safe.top);
  double get below => math.max(0, safe.bottom - anchor.bottom - gap);

  // 触发按钮下有固定操作栏时，长菜单在上方滚动。上方连一项都放不下时才回退。
  bool get useAbove => preferAbove && above >= kMinInteractiveDimension;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(0, safe.width),
        maxHeight: math.max(
          0,
          math.min(safe.height, useAbove ? above : math.max(above, below)),
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final alignRight = anchor.center.dx == safe.center.dx
        ? direction == TextDirection.rtl
        : anchor.center.dx > safe.center.dx;
    final x = alignRight ? anchor.right - childSize.width : anchor.left;
    final y = !useAbove && childSize.height <= below
        ? anchor.bottom + gap
        : anchor.top - gap - childSize.height;
    return Offset(
      x.clamp(safe.left, math.max(safe.left, safe.right - childSize.width)),
      y.clamp(safe.top, math.max(safe.top, safe.bottom - childSize.height)),
    );
  }

  @override
  bool shouldRelayout(_MenuLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      safe != oldDelegate.safe ||
      direction != oldDelegate.direction ||
      preferAbove != oldDelegate.preferAbove;
}

class AppPopupMenuButton<T> extends StatefulWidget {
  final String? tooltip;
  final Widget? icon;
  final Widget? child;
  final BoxConstraints constraints;
  final EdgeInsetsGeometry menuPadding;
  final PopupMenuItemBuilder<T> itemBuilder;
  final ValueChanged<T> onSelected;
  final VoidCallback? onOpened;
  final bool alignEnd;

  const AppPopupMenuButton({
    super.key,
    this.tooltip,
    this.icon,
    this.child,
    required this.constraints,
    this.menuPadding = const EdgeInsets.symmetric(vertical: 8),
    required this.itemBuilder,
    required this.onSelected,
    this.onOpened,
    this.alignEnd = false,
  }) : assert((icon == null) != (child == null));

  @override
  State<AppPopupMenuButton<T>> createState() => _AppPopupMenuButtonState<T>();
}

class _AppPopupMenuButtonState<T> extends State<AppPopupMenuButton<T>> {
  bool _open = false;

  Future<void> open() async {
    if (_open) return;
    _open = true;
    try {
      final items = widget.itemBuilder(context);
      if (items.isEmpty) return;
      widget.onOpened?.call();
      if (!mounted) return;
      final selected = await showAppMenu<T>(
        context: context,
        items: items,
        constraints: widget.constraints,
        menuPadding: widget.menuPadding,
        alignEnd: widget.alignEnd,
      );
      if (mounted && selected != null) widget.onSelected(selected);
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final label =
        widget.tooltip ?? MaterialLocalizations.of(context).showMenuTooltip;
    if (widget.icon != null) {
      return IconButton(
        tooltip: label,
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 44),
          padding: EdgeInsets.zero,
          backgroundColor: Colors.transparent,
        ),
        onPressed: open,
        icon: widget.icon!,
      );
    }
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        child: InkWell(onTap: open, child: widget.child),
      ),
    );
  }
}
