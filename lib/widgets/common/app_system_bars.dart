import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 自绘首页没有 AppBar，系统栏需独立跟随应用主题，而非设备主题。
class AppSystemBars extends StatelessWidget {
  const AppSystemBars({super.key, required this.child});
  final Widget child;

  static SystemUiOverlayStyle style(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: brightness,
      // 保留系统导航栏底色；旧版 Android 不支持深色导航图标时仍沿用原底色。
      systemNavigationBarIconBrightness: dark
          ? Brightness.light
          : Brightness.dark,
    );
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: style(Theme.brightnessOf(context)),
    child: child,
  );
}
