import 'app_borders.dart';
import 'app_button_style.dart';
import 'dart:ui';

import 'package:flutter/material.dart';

/// 悬浮胶囊栏包含页面标签，并提供独立的圆形添加按钮。
class FloatingBottomBar extends StatefulWidget {
  final int selectedIndex;
  final List<String> labels;
  final ValueChanged<int> onSelected;
  final VoidCallback onAdd;

  const FloatingBottomBar({
    super.key,
    required this.selectedIndex,
    required this.labels,
    required this.onSelected,
    required this.onAdd,
  }) : assert(labels.length == 4 || labels.length == 5),
       assert(selectedIndex >= 0 && selectedIndex < labels.length - 1);

  static double addButtonDiameter(BuildContext context) =>
      (44 + (MediaQuery.textScalerOf(context).scale(10) * 1.2).ceilToDouble())
          .clamp(56.0, double.infinity);

  /// 悬浮导航靠近底边，仍与 Home 指示条保持距离；无手势区时保留 8 点。
  static double bottomSpacing(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    return inset > 0 ? (inset - 12).clamp(12.0, double.infinity) : 8;
  }

  /// 列表尾部与导航保持原有间距，随系统字号和底部手势区调整。
  static double contentInset(BuildContext context) =>
      addButtonDiameter(context) + bottomSpacing(context) + 16;

  @override
  State<FloatingBottomBar> createState() => _FloatingBottomBarState();
}

class _FloatingBottomBarState extends State<FloatingBottomBar> {
  int? _pressedIndex;
  List<String> get labels => widget.labels;
  int get selectedIndex => widget.selectedIndex;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final accent = dark ? const Color(0xFF5B9CF6) : const Color(0xFF007AFF);
    final foreground = dark ? const Color(0xFFF5F5F7) : const Color(0xFF19191B);
    // 标签字号放大时，添加按钮同步增高，避免与导航胶囊比例失衡。
    final addDiameter = FloatingBottomBar.addButtonDiameter(context);
    final duration = Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 240,
    );
    final icons = [
      if (labels.length == 5) Icons.insights_rounded,
      Icons.show_chart_rounded,
      Icons.currency_bitcoin_rounded,
      Icons.account_balance_wallet_rounded,
    ];

    Widget glass(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(100),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .32 : .09),
            blurRadius: 20,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(100),
        child: BackdropFilter(
          enabled: !highContrast,
          filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: (dark ? const Color(0xFF232326) : Colors.white).withValues(
                // 仅背景透出下方内容，文字及图标保持原有对比度。
                alpha: highContrast ? 1 : (dark ? .72 : .68),
              ),
              borderRadius: BorderRadius.circular(100),
              border: Border.all(
                color: AppBorders.colorFor(Theme.brightnessOf(context)),
                width: AppBorders.width,
              ),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: addDiameter),
              child: child,
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        FloatingBottomBar.bottomSpacing(context),
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                // 只裁切玻璃底板，按压浮层可越过胶囊边缘。
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(child: glass(const SizedBox.shrink())),
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: addDiameter),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: AnimatedAlign(
                                duration: _pressedIndex == null
                                    ? duration
                                    : AppButtonStyle.duration(context, 90),
                                curve: Curves.easeOutCubic,
                                alignment: AlignmentDirectional(
                                  -1 +
                                      (_pressedIndex ?? selectedIndex) *
                                          2 /
                                          (labels.length - 2),
                                  0,
                                ),
                                child: FractionallySizedBox(
                                  widthFactor: 1 / (labels.length - 1),
                                  heightFactor: 1,
                                  child: AnimatedScale(
                                    key: const ValueKey(
                                      'bottom-tab-background-scale',
                                    ),
                                    scale:
                                        _pressedIndex != null &&
                                            !MediaQuery.disableAnimationsOf(
                                              context,
                                            )
                                        ? 1.28
                                        : 1,
                                    duration: AppButtonStyle.duration(
                                      context,
                                      _pressedIndex != null ? 90 : 180,
                                    ),
                                    curve: Curves.easeOutCubic,
                                    child: DecoratedBox(
                                      key: const ValueKey(
                                        'bottom-tab-background',
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            (dark
                                                    ? const Color(0xFF3B3B40)
                                                    : const Color(0xFFEDEDEE))
                                                .withValues(
                                                  alpha: highContrast ? 1 : .82,
                                                ),
                                        borderRadius: BorderRadius.circular(
                                          100,
                                        ),
                                        boxShadow: _pressedIndex == null
                                            ? null
                                            : [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(
                                                        alpha: dark ? .18 : .08,
                                                      ),
                                                  blurRadius: 8,
                                                  offset: const Offset(0, 2),
                                                ),
                                              ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Row(
                              children: List.generate(labels.length - 1, (
                                index,
                              ) {
                                final selected =
                                    index == (_pressedIndex ?? selectedIndex);
                                final color = selected ? accent : foreground;
                                return Expanded(
                                  child: Semantics(
                                    button: true,
                                    selected: index == selectedIndex,
                                    child: _NavigationTab(
                                      onTap: () => widget.onSelected(index),
                                      onPressedChanged: (pressed) => setState(
                                        () => _pressedIndex = pressed
                                            ? index
                                            : null,
                                      ),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minHeight: 48,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 5,
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                icons[index],
                                                size: 24,
                                                color: color,
                                              ),
                                              const SizedBox(height: 2),
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  labels[index],
                                                  maxLines: 1,
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    height: 1.2,
                                                    letterSpacing: 0,
                                                    fontWeight: FontWeight.w600,
                                                    color: color,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: labels.last,
                child: Semantics(
                  button: true,
                  label: labels.last,
                  child: _NavigationTab(
                    onTap: widget.onAdd,
                    child: glass(
                      SizedBox.square(
                        dimension: addDiameter,
                        child: Center(
                          child: Icon(
                            Icons.add_rounded,
                            size: addDiameter / 2,
                            color: foreground,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 点击区域保持稳定；视觉内容与背景同步缩放，添加按钮包含完整玻璃背景和阴影。
class _NavigationTab extends StatefulWidget {
  final VoidCallback onTap;
  final Widget child;

  final ValueChanged<bool>? onPressedChanged;
  const _NavigationTab({
    required this.onTap,
    required this.child,
    this.onPressedChanged,
  });

  @override
  State<_NavigationTab> createState() => _NavigationTabState();
}

class _NavigationTabState extends State<_NavigationTab> {
  bool _pressed = false;

  void _setPressed(bool pressed) {
    if (_pressed != pressed) {
      setState(() => _pressed = pressed);
      widget.onPressedChanged?.call(pressed);
    }
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: Listener(
      // 触摸落下立即开始放大，不等待点击手势判定；键盘反馈沿用高亮状态。
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: InkWell(
        borderRadius: BorderRadius.circular(100),
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return Theme.of(context).focusColor;
          }
          if (states.contains(WidgetState.hovered)) {
            return Theme.of(context).hoverColor;
          }
          return Colors.transparent;
        }),
        onTap: widget.onTap,
        onHighlightChanged: _setPressed,
        child: AnimatedScale(
          scale: _pressed && !MediaQuery.disableAnimationsOf(context)
              ? 1.28
              : 1,
          duration: AppButtonStyle.duration(context, _pressed ? 90 : 180),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    ),
  );
}
