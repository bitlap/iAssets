import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Flutter 玻璃材质只用于导航、操作和浮层；财务正文保持不透明。
/// 局部裁切限制滤镜绘制范围，避免给长列表逐行增加滤镜。
class AppGlass extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final bool panel;
  final Color? tint;
  final bool shadow;
  final Color? borderColor;

  const AppGlass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.panel = false,
    this.tint,
    this.shadow = true,
    this.borderColor,
  });

  // Flutter 当前没有独立的系统“减少透明度”字段。高对比度、读屏导航
  // 和反色模式保守回退为实色，不把“减少动态效果”误当透明度偏好。
  static bool opaque(BuildContext context) =>
      MediaQuery.highContrastOf(context) ||
      MediaQuery.accessibleNavigationOf(context) ||
      MediaQuery.invertColorsOf(context);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    final solid = opaque(context);
    final base =
        tint ?? (dark ? const Color(0xFF20232C) : const Color(0xFFF8FAFF));
    final border =
        borderColor ??
        (solid
            ? (dark ? const Color(0xFF969AA5) : const Color(0xFF737986))
            : Colors.white.withValues(alpha: dark ? .22 : .85));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .24 : .09),
                  blurRadius: 16,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter.grouped(
          enabled: !solid,
          filter: ImageFilter.blur(
            sigmaX: panel ? 24 : 16,
            sigmaY: panel ? 24 : 16,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: solid
                    ? [base, base]
                    : [
                        Color.alphaBlend(
                          Colors.white.withValues(alpha: dark ? .07 : .16),
                          base,
                        ).withValues(alpha: panel ? .94 : .86),
                        base.withValues(alpha: panel ? .90 : .72),
                      ],
              ),
              border: Border.all(color: border, width: .5),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
