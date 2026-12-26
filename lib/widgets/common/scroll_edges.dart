import 'package:flutter/rendering.dart';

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
          child: ValueListenableBuilder<bool>(
            valueListenable: AppGlass.reduceTransparency,
            child: widget.child,
            builder: (context, reduced, child) {
              final solid = reduced || AppGlass.opaque(context);
              return Stack(
                fit: StackFit.passthrough,
                children: [
                  _EdgeFade(
                    edges: (top: top && !solid, bottom: bottom && !solid),
                    child: child!,
                  ),
                  if (solid && top) _line(true),
                  if (solid && bottom) _line(false),
                ],
              );
            },
          ),
        ),
      );

  Widget _line(bool start) => Positioned(
    left: 0,
    right: 0,
    top: start ? 0 : null,
    bottom: start ? null : 0,
    height: 1,
    child: IgnorePointer(child: ColoredBox(color: AppColors.border)),
  );
}

typedef _Edges = ({bool top, bool bottom});

/// 滚动与辅助功能切换时保持同一子树，避免重建输入框或丢失选区。
class _EdgeFade extends SingleChildRenderObjectWidget {
  const _EdgeFade({required this.edges, required super.child});
  final _Edges edges;

  @override
  _RenderEdgeFade createRenderObject(BuildContext context) =>
      _RenderEdgeFade(edges);

  @override
  void updateRenderObject(BuildContext context, _RenderEdgeFade renderObject) {
    renderObject.edges = edges;
  }
}

class _RenderEdgeFade extends RenderProxyBox {
  _RenderEdgeFade(this._edges);
  _Edges _edges;
  set edges(_Edges value) {
    if (_edges == value) return;
    _edges = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _edges.top || _edges.bottom;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!alwaysNeedsCompositing || size.isEmpty) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    // 仅淡出正文，露出真实底板。没有裁切时不分配遮罩图层。
    final extent = (10 / size.height).clamp(0.0, .5);
    final mask = (layer as ShaderMaskLayer?) ?? ShaderMaskLayer();
    layer = mask;
    mask
      ..maskRect = offset & size
      ..blendMode = BlendMode.dstIn
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          if (_edges.top) const Color(0x00FFFFFF),
          Colors.white,
          Colors.white,
          if (_edges.bottom) const Color(0x00FFFFFF),
        ],
        stops: [
          if (_edges.top) 0,
          _edges.top ? extent : 0,
          _edges.bottom ? 1 - extent : 1,
          if (_edges.bottom) 1,
        ],
      ).createShader(Offset.zero & size);
    context.pushLayer(mask, super.paint, offset);
  }
}

/// 直接包裹纵向视口，让搜索栏、固定操作栏和横向分页保持原位。
extension ScrollEdgeDecoration on Widget {
  Widget withScrollEdges({bool footer = false}) =>
      ScrollEdges(footer: footer, child: this);
}
