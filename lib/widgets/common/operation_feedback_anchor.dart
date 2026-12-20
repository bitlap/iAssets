import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 提示避开当前路由的底部操作区；使用实际布局尺寸，兼容大字体与键盘。
class OperationFeedbackAnchor extends StatefulWidget {
  const OperationFeedbackAnchor({
    super.key,
    required this.child,
    this.onFailure,
  });
  final Widget child;
  final ValueChanged<String>? onFailure;
  static final changes = ValueNotifier<int>(0);
  static final _anchors = <_OperationFeedbackAnchorState>{};
  static bool _scheduled = false;

  static void _changed() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      changes.value++;
    });
  }

  static double bottomInset(BuildContext context) {
    final media = MediaQuery.of(context);
    final overlay = Overlay.of(
      context,
      rootOverlay: true,
    ).context.findRenderObject();
    final origin = overlay is RenderBox
        ? overlay.localToGlobal(Offset.zero).dy
        : 0.0;
    final height = overlay is RenderBox
        ? overlay.size.height
        : media.size.height;
    var inset = math.max(media.viewInsets.bottom, media.viewPadding.bottom);
    for (final anchor in _anchors) {
      if (!anchor.mounted || anchor.route?.isCurrent != true) continue;
      final box = anchor.region.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize || box.size.isEmpty) continue;
      final top = box.localToGlobal(Offset.zero).dy - origin;
      if (top >= 0 && top < height) inset = math.max(inset, height - top);
    }
    return inset + 12;
  }

  /// 保存中的表单可保留同一错误，短提示消失后仍能查看和重试。
  static void reportFailure(String text) {
    for (final anchor in _anchors.toList()) {
      if (anchor.mounted && anchor.route?.isCurrent == true) {
        anchor.widget.onFailure?.call(text);
      }
    }
  }

  @override
  State<OperationFeedbackAnchor> createState() =>
      _OperationFeedbackAnchorState();
}

class _OperationFeedbackAnchorState extends State<OperationFeedbackAnchor> {
  final region = GlobalKey();
  ModalRoute<dynamic>? route;
  @override
  void initState() {
    super.initState();
    OperationFeedbackAnchor._anchors.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    route = ModalRoute.of(context);
    OperationFeedbackAnchor._changed();
  }

  @override
  void dispose() {
    OperationFeedbackAnchor._anchors.remove(this);
    OperationFeedbackAnchor._changed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    OperationFeedbackAnchor._changed();
    return SizedBox(key: region, child: widget.child);
  }
}
