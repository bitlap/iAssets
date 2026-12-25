import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_glass.dart';

/// 仅在正文被裁切的边缘绘制过渡，不遮挡触摸，也不改变滚动范围。
class ScrollEdges extends StatefulWidget {
  final Widget child;
  final bool footer;
  const ScrollEdges({super.key, required this.child, this.footer = false});
  @override
  State<ScrollEdges> createState() => _ScrollEdgesState();
}

class _ScrollEdgesState extends State<ScrollEdges> {
  bool top = false, bottom = false;
  bool _update(ScrollMetrics m, int depth) {
    if (depth != 0 || m.axis != Axis.vertical) return false;
    final before = m.extentBefore > 1,
        after = widget.footer && m.extentAfter > 1;
    if (top != before || bottom != after) {
      setState(() {
        top = before;
        bottom = after;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _update(n.metrics, n.depth),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) => _update(n.metrics, n.depth),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              widget.child,
              if (top) _edge(true),
              if (bottom) _edge(false),
            ],
          ),
        ),
      );

  Widget _edge(bool start) => Positioned(
    left: 0,
    right: 0,
    top: start ? 0 : null,
    bottom: start ? null : 0,
    height: 10,
    child: IgnorePointer(
      child: ValueListenableBuilder<bool>(
        valueListenable: AppGlass.reduceTransparency,
        builder: (context, reduced, _) {
          final solid = reduced || AppGlass.opaque(context);
          if (solid) {
            return Align(
              alignment: start ? Alignment.topCenter : Alignment.bottomCenter,
              child: Container(height: 1, color: AppColors.border),
            );
          }
          return ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 1.2, sigmaY: 1.2),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: start ? Alignment.topCenter : Alignment.bottomCenter,
                    end: start ? Alignment.bottomCenter : Alignment.topCenter,
                    colors: [
                      AppColors.surface.withValues(alpha: .82),
                      AppColors.surface.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// 直接包裹纵向视口，让搜索栏、固定操作栏和横向分页保持原位。
extension ScrollEdgeDecoration on Widget {
  Widget withScrollEdges({bool footer = false}) =>
      ScrollEdges(footer: footer, child: this);
}
