import 'dart:ui';

import 'package:flutter/services.dart';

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

  static const _channel = MethodChannel('org.bitlap.assets/material');
  static final reduceTransparency = ValueNotifier(false);

  static Future<void> bindTransparency() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') {
        reduceTransparency.value = call.arguments == true;
      }
    });
    try {
      reduceTransparency.value =
          await _channel.invokeMethod<bool>('read') ?? false;
    } on MissingPluginException {
      // 独立 Flutter 测试引擎不安装宿主通道。
    } on PlatformException {
      reduceTransparency.value = true;
    }
  }

  static bool opaque(BuildContext context) =>
      MediaQuery.highContrastOf(context) ||
      MediaQuery.accessibleNavigationOf(context) ||
      MediaQuery.invertColorsOf(context);

  // 只在面板进出时改变轮廓。模糊核固定，不随动画反复创建。
  static final _panelBlur = ImageFilter.blur(sigmaX: 24, sigmaY: 24);
  static final _controlBlur = ImageFilter.blur(sigmaX: 16, sigmaY: 16);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: reduceTransparency,
    child: child,
    builder: (context, reduced, _) {
      final animation = panel && !MediaQuery.disableAnimationsOf(context)
          ? ModalRoute.of(context)?.animation
          : null;
      if (animation == null) return _surface(context, reduced, borderRadius);
      return AnimatedBuilder(
        animation: animation,
        builder: (context, _) => _surface(
          context,
          reduced,
          borderRadius *
              (1 + .55 * (1 - Curves.easeOut.transform(animation.value))),
        ),
      );
    },
  );

  Widget _surface(BuildContext context, bool reduced, BorderRadius radius) {
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    final solid = reduced || opaque(context);
    final base =
        tint ?? (dark ? const Color(0xFF20232C) : const Color(0xFFF8FAFF));
    final border =
        borderColor ??
        (solid
            ? (dark ? const Color(0xFF969AA5) : const Color(0xFF737986))
            : !shadow && !dark
            ? const Color(0x1F38495F)
            : Colors.white.withValues(alpha: dark ? .19 : .78));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .24 : .09),
                  blurRadius: panel ? 24 : 16,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter.grouped(
          enabled: !solid,
          filter: panel ? _panelBlur : _controlBlur,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: solid
                    ? [base, base]
                    : [
                        Color.alphaBlend(
                          Colors.white.withValues(alpha: dark ? .07 : .16),
                          base,
                        ).withValues(alpha: panel ? .93 : .83),
                        base.withValues(alpha: panel ? .90 : .69),
                      ],
              ),
              border: Border.all(color: border, width: .5),
            ),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: solid
                    ? null
                    : LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, .055, 1],
                        colors: [
                          Colors.white.withValues(alpha: dark ? .09 : .18),
                          // 只降低白色高光的透明度，避免向透明黑插值产生灰带。
                          const Color(0x00FFFFFF),
                          const Color(0x00FFFFFF),
                        ],
                      ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
