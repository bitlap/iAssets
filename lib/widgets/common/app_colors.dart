import 'package:material_ui/material_ui.dart';

/// 应用统一语义颜色系统。
///
/// 页面继续通过语义名称取色，主题切换时由 [applyBrightness] 一次性更新，
/// 避免在业务组件中散落明暗主题判断。
class AppColors {
  AppColors._();

  static Brightness _brightness = Brightness.dark;
  static bool _redUpGreenDown = true;
  static final ValueNotifier<bool> marketColorNotifier = ValueNotifier(true);

  static bool get isDark => _brightness == Brightness.dark;

  static void applyBrightness(Brightness brightness) {
    _brightness = brightness;
  }

  static bool get redUpGreenDown => _redUpGreenDown;

  static void applyMarketColorPreference(bool value) {
    _redUpGreenDown = value;
    marketColorNotifier.value = value;
  }

  // 基础表面
  static Color get surface =>
      isDark ? const Color(0xFF101217) : const Color(0xFFF8FAFD);
  static Color get surfaceElevated =>
      isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7);
  static Color get surfaceMuted =>
      isDark ? const Color(0xFF191C24) : const Color(0xFFEEF2F8);

  // 实色浮层沿用灰蓝色，与深色内容底板分层。
  static const darkPanel = Color(0xFF15171F);
  static const darkPanelBorder = Color(0xFF2A2D39);
  static const darkMenu = Color(0xFF252833);
  static Color get surfaceOverlay => isDark ? darkPanel : surface;
  static Color get surfaceMenu => isDark ? darkMenu : surface;
  static Color get menuActionMuted =>
      isDark ? const Color(0xFF9B9EA8) : const Color(0xFF858991);
  static Color get hintSurface =>
      isDark ? const Color(0xFFF4F5F7) : const Color(0xFF292D36);
  static Color get hintForeground => isDark ? darkMenu : Colors.white;
  static Color get overlayBorder => isDark ? darkPanelBorder : border;
  static Color get controlBorder => border;

  // 边框
  static const lightBorder = Color(0xFFD1D1D6);
  static Color get border => isDark ? const Color(0xFF1C1C1E) : lightBorder;

  // 文字
  static Color get textPrimary =>
      isDark ? const Color(0xFFFFFFFF) : const Color(0xFF111111);
  static Color get textSecondary =>
      isDark ? const Color(0xFF8E8E93) : const Color(0xFF636366);
  static Color get textTertiary =>
      isDark ? const Color(0xFF636366) : const Color(0xFF8E8E93);

  // 曲线文字单独调节对比度，涨跌线沿用市场配色。
  static Color get chartAxisLabel =>
      textPrimary.withValues(alpha: isDark ? 0.66 : 0.4);
  static Color get chartPeriodLabel => isDark ? headerAction : textSecondary;
  static Color get chartPeriodSelected =>
      isDark ? const Color(0xFF89BFFF) : accent;

  // Secondary filters and chart periods share the same readable blue label.
  static Color get filterSelectedText =>
      isDark ? chartPeriodSelected : const Color(0xFF0050AD);
  static Color get filterSelectedTint =>
      accent.withValues(alpha: isDark ? .24 : .16);
  static Color get periodSelectedTint =>
      accent.withValues(alpha: isDark ? .12 : .08);

  // 图标
  // 首页菜单和币种使用相同的中性前景色，与玻璃操作底板协调。
  static Color get headerAction => headerActionFor(_brightness);
  static Color headerActionFor(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFFC3C5CB)
      : const Color(0xFF54575F);
  static Color get iconMuted =>
      isDark ? const Color(0xFF48484A) : const Color(0xFFAEAEB2);
  static Color get switchInactiveTrack =>
      isDark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA);
  static Color get switchInactiveThumb => textSecondary;

  // 功能色
  static Color get accent =>
      isDark ? const Color(0xFF5B9CF6) : const Color(0xFF007AFF);
  // 实心按钮独立使用深蓝底色，保证深浅主题下白字均有足够对比度。
  static const Color primaryButton = Color(0xFF0066DD);
  // 破坏性操作使用深红实心底，保证白字在黑白主题下清晰。
  static const Color destructiveButton = Color(0xFFC62828);
  static const Color onAccent = Colors.white;
  static Color get warningText => isDark ? warning : const Color(0xFF995500);
  static const Color warning = Color(0xFFFF9F0A);
  static const Color success = Color(0xFF34C759);
  static const Color danger = Color(0xFFFF3B30);
  static Color get rise => redUpGreenDown ? danger : success;
  static Color get fall => redUpGreenDown ? success : danger;

  // 跨页面强调色
  static const Color purple = Color(0xFFAF52DE);

  // 业务专用色
  static const Color blueDark = Color(0xFF1A56DB);
  static const Color blueAccent = Color(0xFF2962FF);
  static const Color greenAccent = Color(0xFF4CAF50);
  static const Color redAccent = Color(0xFFFF5252);
  static const Color lightBlue = Color(0xFF64B5F6);
  static const Color amber = Color(0xFFFFC107);
  static Color get grey =>
      isDark ? const Color(0xFF9E9E9E) : const Color(0xFF636366);
  static Color get grey600 =>
      isDark ? const Color(0xFF757575) : const Color(0xFF8E8E93);
  static Color get grey500 =>
      isDark ? const Color(0xFF9E9E9E) : const Color(0xFF636366);
  static Color get grey400 =>
      isDark ? const Color(0xFFBDBDBD) : const Color(0xFF48484A);

  // 分割线/背景
  static Color get separator =>
      isDark ? const Color(0xFF38383A) : const Color(0xFFC6C6C8);
  static Color get tertiaryBg =>
      isDark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA);
  static Color get toastBg =>
      isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
  static Color get toastBorder =>
      isDark ? const Color(0xFF38383A) : const Color(0xFFD1D1D6);
  static List<BoxShadow> get toastShadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
  ];

  /// 顶部资产卡片阴影。浅色模式使用轻量阴影，避免白色卡片出现大面积灰边。
  static List<BoxShadow> get summaryCardShadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? 0.6 : 0.08),
      blurRadius: isDark ? 20 : 12,
      offset: Offset(0, isDark ? 8 : 3),
    ),
  ];
}
