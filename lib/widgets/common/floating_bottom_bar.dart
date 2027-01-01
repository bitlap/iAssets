import 'package:flutter/services.dart' show HapticFeedback;

import '../../l10n/l10n.dart';
import 'app_ui.dart';
import 'app_popup_menu.dart';
import 'app_borders.dart';
import 'app_glass.dart';

import 'app_button_style.dart';

import 'package:material_ui/material_ui.dart';

enum BottomAddAction {
  agent('exploreNew', Icons.auto_awesome, pro: true),
  stock('addStockMethodTitle', Icons.show_chart_rounded),
  dividend('dividendAddTitle', Icons.payments_outlined),
  asset('titleAddAsset', Icons.account_balance_wallet_outlined),
  exchange('cryptoConnectExchange', Icons.currency_bitcoin_rounded, pro: true);

  const BottomAddAction(this.key, this.icon, {this.pro = false});
  final IconData icon;
  final bool pro;
  final String key;
  String get label => L10n.t(key);
}

/// 悬浮胶囊栏包含页面标签与独立的添加按钮。
class FloatingBottomBar extends StatefulWidget {
  static const pressedItemScale = 1.4;
  static const pressedBarScale = 1.08;
  final int selectedIndex;
  final List<String> labels;
  final ValueChanged<int> onSelected;
  final Widget? researchBadge;
  final VoidCallback onAdd;
  final BottomAddAction? action;
  final bool hasHoldings;
  final bool pro;
  final ValueChanged<BottomAddAction>? onQuickAdd;

  const FloatingBottomBar({
    super.key,
    required this.selectedIndex,
    required this.labels,
    required this.onSelected,
    this.researchBadge,
    required this.onAdd,
    this.action,
    this.hasHoldings = false,
    this.pro = false,
    this.onQuickAdd,
  }) : assert(labels.length == 4 || labels.length == 5),
       assert(selectedIndex >= 0 && selectedIndex < labels.length - 1);

  static double addButtonDiameter(BuildContext context) =>
      (44 + (MediaQuery.textScalerOf(context).scale(10) * 1.2).ceilToDouble())
          .clamp(56.0, double.infinity);

  /// iOS 靠近 Home 指示条；Android 完整避开系统手势及三键导航区域。
  static double bottomSpacing(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    if (Theme.of(context).platform == TargetPlatform.android) return inset + 8;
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
  final _tabsKey = GlobalKey();
  final _barBoundsKey = GlobalKey();
  final _selectionKey = GlobalKey();
  double? _dragPosition;
  bool _dragInside = true;
  List<String> get labels => widget.labels;
  int get selectedIndex => widget.selectedIndex;

  void _updateDrag(Offset globalPosition) {
    final box = _tabsKey.currentContext!.findRenderObject()! as RenderBox;
    final local = box.globalToLocal(globalPosition);
    final count = labels.length - 1;
    var position = (local.dx / (box.size.width / count) - .5).clamp(
      0.0,
      count - 1.0,
    );
    if (Directionality.of(context) == TextDirection.rtl) {
      position = count - 1 - position;
    }
    setState(() {
      _dragPosition = position;
      _pressedIndex = position.round();
      _dragInside = local.dy >= -24 && local.dy <= box.size.height + 24;
    });
  }

  void _finishDrag({bool cancelled = false}) {
    final index = _pressedIndex;
    final commit =
        !cancelled && _dragPosition != null && _dragInside && index != null;
    setState(() {
      _dragPosition = null;
      _pressedIndex = null;
    });
    if (commit) widget.onSelected(index);
  }

  final _addKey = GlobalKey();
  bool _menuOpen = false;
  int _addGestureEpoch = 0;

  Future<void> _quickMenu() async {
    final anchor = _addKey.currentContext;
    if (anchor == null || _menuOpen) return;
    _menuOpen = true;
    HapticFeedback.lightImpact();
    try {
      final actions = <BottomAddAction>{
        ?widget.action,
        BottomAddAction.stock,
        if (widget.hasHoldings) BottomAddAction.dividend,
        BottomAddAction.asset,
        BottomAddAction.exchange,
        BottomAddAction.agent,
      };
      final selected = await showAppMenu<BottomAddAction>(
        context: anchor,
        preferAbove: true,
        alignEnd: true,
        constraints: const BoxConstraints(minWidth: 208, maxWidth: 320),
        items: [
          for (final action in actions)
            PopupMenuItem(
              value: action,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  Icon(
                    action.icon,
                    size: 21,
                    color: TextStyles.bodyRegular.color,
                  ),
                  Flexible(
                    child: Text(action.label, style: TextStyles.bodyRegular),
                  ),
                  if (action.pro && !widget.pro)
                    Text('Pro', style: TextStyles.body13Grey),
                ],
              ),
            ),
        ],
      );
      if (mounted && selected != null) widget.onQuickAdd?.call(selected);
    } finally {
      _menuOpen = false;
      // 弹出菜单会取消仍按住的指针。关闭时仅重置添加按钮的手势，
      // 避免未收到抬起事件的长按识别器吞掉下一次短按。
      if (mounted) setState(() => _addGestureEpoch++);
    }
  }

  // 给最宽的操作留出同一块空间，切换标签、连接交易所或新增持仓时导航不移动。
  double? _actionWidth(
    BuildContext context,
    double width,
    double height,
    TextStyle style,
  ) {
    if (widget.action == null ||
        Theme.of(context).platform != TargetPlatform.iOS ||
        MediaQuery.sizeOf(context).shortestSide < 600 ||
        width < 600) {
      return null;
    }
    final measure = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    );
    var longest = 0.0;
    try {
      for (final action in BottomAddAction.values) {
        measure.text = TextSpan(text: action.label, style: style);
        measure.layout();
        if (measure.height > height - 12) return null;
        if (measure.width > longest) longest = measure.width;
      }
    } finally {
      measure.dispose();
    }
    final button = longest.ceilToDouble() + 24 + 6 + 36;
    // 两侧各 20，间隔 8，导航每项至少 100。
    return width >= 48 + 100 * (labels.length - 1) + button ? button : null;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _buildBar);

  Widget _buildBar(BuildContext context, BoxConstraints bounds) {
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final accent = dark ? const Color(0xFF5B9CF6) : const Color(0xFF008AFF);
    final foreground = dark ? const Color(0xFFF5F5F7) : const Color(0xFF19181E);
    // 标签字号放大时，添加按钮同步增高，避免与导航胶囊比例失衡。
    final addDiameter = FloatingBottomBar.addButtonDiameter(context);
    final actionStyle = DefaultTextStyle.of(context).style
        .merge(TextStyles.appBarTitle)
        .copyWith(
          color: foreground,
          fontWeight: MediaQuery.boldTextOf(context)
              ? FontWeight.bold
              : FontWeight.w600,
        );
    final actionWidth = _actionWidth(
      context,
      bounds.maxWidth,
      addDiameter,
      actionStyle,
    );
    final actionLabel = actionWidth == null
        ? labels.last
        : widget.action!.label;
    final duration = Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 240,
    );
    final icons = [
      if (labels.length == 5) Icons.auto_awesome,
      if (labels.length == 5) Icons.insights_rounded,
      Icons.show_chart_rounded,
      if (labels.length == 4) Icons.currency_bitcoin_rounded,
      Icons.account_balance_wallet_rounded,
    ];

    final darkSelection = highContrast
        ? const Color(0xFF3B3B40)
        : Colors.white.withValues(alpha: .18);
    final selectionGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? [darkSelection, darkSelection]
          : [Colors.white.withValues(alpha: .92), const Color(0xFFDCEBFA)],
    );

    Widget glass(Widget child) => AppGlass(
      shadow: false,
      borderRadius: BorderRadius.circular(100),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: addDiameter),
        child: child,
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
          constraints: BoxConstraints(
            maxWidth: 560 + (actionWidth ?? addDiameter) - addDiameter,
          ),
          child: BackdropGroup(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  // 只限制横栏底板；选中胶囊和内容仍可自由放大。
                  child: Listener(
                    onPointerCancel: (_) => _finishDrag(cancelled: true),
                    child: GestureDetector(
                      onHorizontalDragStart: (event) =>
                          _updateDrag(event.globalPosition),
                      onHorizontalDragUpdate: (event) =>
                          _updateDrag(event.globalPosition),
                      onHorizontalDragEnd: (_) => _finishDrag(),
                      onHorizontalDragCancel: () =>
                          _finishDrag(cancelled: true),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: ClipRect(
                              key: const ValueKey('bottom-bar-paint-bounds'),
                              clipper: _NavigationPaintClipper(
                                Directionality.of(context),
                              ),
                              child: SizedBox.expand(
                                key: _barBoundsKey,
                                child: LayoutBuilder(
                                  builder: (context, constraints) => ClipPath(
                                    clipper: _PressedBarClipper(
                                      position:
                                          _dragPosition ??
                                          (_pressedIndex ?? selectedIndex)
                                              .toDouble(),
                                      count: labels.length - 1,
                                      direction: Directionality.of(context),
                                      pressed: _pressedIndex != null,
                                      scale:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? 1
                                          : FloatingBottomBar.pressedItemScale,
                                    ),
                                    child: AnimatedScale(
                                      key: const ValueKey(
                                        'bottom-bar-glass-scale',
                                      ),
                                      scale:
                                          _pressedIndex != null &&
                                              !MediaQuery.disableAnimationsOf(
                                                context,
                                              )
                                          ? (1 + 16 / constraints.maxWidth)
                                                .clamp(
                                                  1.0,
                                                  FloatingBottomBar
                                                      .pressedBarScale,
                                                )
                                          : 1,
                                      duration: AppButtonStyle.duration(
                                        context,
                                        _pressedIndex != null ? 90 : 180,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      child: glass(const SizedBox.shrink()),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          ConstrainedBox(
                            constraints: BoxConstraints(minHeight: addDiameter),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Stack(
                                key: _tabsKey,
                                alignment: Alignment.center,
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned.fill(
                                    child: AnimatedAlign(
                                      duration: _dragPosition != null
                                          ? Duration.zero
                                          : _pressedIndex == null
                                          ? duration
                                          : AppButtonStyle.duration(
                                              context,
                                              90,
                                            ),
                                      curve: Curves.easeOutCubic,
                                      alignment: AlignmentDirectional(
                                        -1 +
                                            (_dragPosition ??
                                                    (_pressedIndex ??
                                                            selectedIndex)
                                                        .toDouble()) *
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
                                              ? FloatingBottomBar
                                                    .pressedItemScale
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
                                            position:
                                                DecorationPosition.foreground,
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: highContrast
                                                    ? AppBorders.colorFor(
                                                        Theme.brightnessOf(
                                                          context,
                                                        ),
                                                      )
                                                    : Colors.white.withValues(
                                                        alpha: dark ? .22 : .9,
                                                      ),
                                                width: AppBorders.width,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(100),
                                            ),
                                            child: CustomPaint(
                                              key: _selectionKey,
                                              painter: _SelectionFillPainter(
                                                barBoundsKey: _barBoundsKey,
                                                selectionKey: _selectionKey,
                                                gradient: selectionGradient,
                                                pressed: _pressedIndex != null,
                                              ),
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
                                          index ==
                                          (_pressedIndex ?? selectedIndex);
                                      final color = selected
                                          ? accent
                                          : foreground;
                                      return Expanded(
                                        child: Semantics(
                                          button: true,
                                          selected: index == selectedIndex,
                                          child: _NavigationTab(
                                            onTap: () =>
                                                widget.onSelected(index),
                                            onPressedChanged: (pressed) {
                                              if (_dragPosition != null) return;
                                              setState(
                                                () => _pressedIndex = pressed
                                                    ? index
                                                    : null,
                                              );
                                            },
                                            pressed: _dragPosition == null
                                                ? null
                                                : _pressedIndex == index,
                                            child: ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                minHeight: 48,
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 4,
                                                      vertical: 5,
                                                    ),
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Stack(
                                                      clipBehavior: Clip.none,
                                                      children: [
                                                        Icon(
                                                          icons[index],
                                                          size: 24,
                                                          color: color,
                                                        ),
                                                        if (index == 0 &&
                                                            labels.length ==
                                                                5 &&
                                                            widget.researchBadge !=
                                                                null)
                                                          PositionedDirectional(
                                                            top: -4,
                                                            start: 16,
                                                            child: widget
                                                                .researchBadge!,
                                                          ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 2),
                                                    FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: Text(
                                                        labels[index],
                                                        maxLines: 1,
                                                        textAlign:
                                                            TextAlign.center,
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          height: 1.2,
                                                          letterSpacing: 0,
                                                          fontWeight:
                                                              FontWeight.w600,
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
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  key: _addKey,
                  message: actionLabel,
                  excludeFromSemantics: true,
                  // 按住是缩放反馈，不用长按提示与按钮争夺手势；鼠标悬停仍可提示。
                  triggerMode: TooltipTriggerMode.manual,
                  child: Semantics(
                    button: true,
                    label: widget.action?.label ?? labels.last,
                    child: _NavigationTab(
                      key: ValueKey(_addGestureEpoch),
                      onTap: widget.onAdd,
                      onLongPress: widget.onQuickAdd == null
                          ? null
                          : _quickMenu,
                      pressedScale: actionWidth == null
                          ? FloatingBottomBar.pressedItemScale
                          : 1.06,
                      child: glass(
                        SizedBox(
                          width: actionWidth ?? addDiameter,
                          height: addDiameter,
                          child: ExcludeSemantics(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.add_rounded,
                                  size: actionWidth == null
                                      ? addDiameter / 2
                                      : 24,
                                  color: foreground,
                                ),
                                if (actionWidth != null) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    actionLabel,
                                    style: actionStyle,
                                    maxLines: 1,
                                  ),
                                ],
                              ],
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
      ),
    );
  }
}

/// 点击区域保持稳定；视觉内容与背景同步缩放，添加按钮包含完整玻璃背景和阴影。
class _NavigationTab extends StatefulWidget {
  final VoidCallback onTap;
  final Widget child;
  final bool? pressed;
  final double pressedScale;
  final VoidCallback? onLongPress;

  final ValueChanged<bool>? onPressedChanged;
  const _NavigationTab({
    super.key,
    required this.onTap,
    required this.child,
    this.pressed,
    this.onLongPress,
    this.pressedScale = FloatingBottomBar.pressedItemScale,
    this.onPressedChanged,
  });

  @override
  State<_NavigationTab> createState() => _NavigationTabState();
}

class _NavigationTabState extends State<_NavigationTab> {
  bool _pressed = false;
  bool _pointerDown = false;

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
      onPointerDown: (_) {
        _pointerDown = true;
        _setPressed(true);
      },
      onPointerUp: (_) {
        _pointerDown = false;
        _setPressed(false);
      },
      onPointerCancel: (_) {
        _pointerDown = false;
        _setPressed(false);
      },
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
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                _setPressed(false);
                widget.onLongPress!();
              },
        enableFeedback: widget.onLongPress == null,
        onHighlightChanged: (value) {
          if (!_pointerDown) _setPressed(value);
        },
        child: AnimatedScale(
          scale:
              (widget.pressed ?? _pressed) &&
                  !MediaQuery.disableAnimationsOf(context)
              ? widget.pressedScale
              : 1,
          duration: AppButtonStyle.duration(
            context,
            (widget.pressed ?? _pressed) ? 90 : 180,
          ),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    ),
  );
}

/// 未按住时绘制原横栏范围内的选中填色；按住时整个胶囊无填色。
/// 使用两个渲染对象的实时变换，让缩放、滑选和RTL都采用同一裁切轮廓。
class _SelectionFillPainter extends CustomPainter {
  final GlobalKey barBoundsKey;
  final GlobalKey selectionKey;
  final Gradient gradient;
  final bool pressed;

  _SelectionFillPainter({
    required this.barBoundsKey,
    required this.selectionKey,
    required this.gradient,
    required this.pressed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 按住时整个胶囊无填色，只留下前景轮廓和图标文字。
    if (pressed) return;
    final glass = barBoundsKey.currentContext?.findRenderObject();
    final selection = selectionKey.currentContext?.findRenderObject();
    if (glass is! RenderBox ||
        selection is! RenderBox ||
        !glass.hasSize ||
        !selection.hasSize) {
      return;
    }
    final barRect = MatrixUtils.transformRect(
      glass.getTransformTo(selection),
      Offset.zero & glass.size,
    );
    final barPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(barRect, Radius.circular(barRect.height / 2)),
      );
    final selectionPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(size.height / 2),
        ),
      );
    final fill = Path.combine(PathOperation.intersect, barPath, selectionPath);
    canvas.drawPath(
      fill,
      Paint()..shader = gradient.createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_SelectionFillPainter oldDelegate) =>
      oldDelegate.pressed != pressed ||
      oldDelegate.gradient != gradient ||
      oldDelegate.barBoundsKey != barBoundsKey ||
      oldDelegate.selectionKey != selectionKey;
}

/// 保留上下及外侧的放大空间，朝添加按钮的一侧最多使用原有8点间隔。
class _NavigationPaintClipper extends CustomClipper<Rect> {
  final TextDirection direction;

  const _NavigationPaintClipper(this.direction);

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    direction == TextDirection.ltr ? -size.width : -8,
    -size.height * 2,
    direction == TextDirection.ltr ? size.width + 8 : size.width * 2,
    size.height * 3,
  );

  @override
  bool shouldReclip(_NavigationPaintClipper oldClipper) =>
      oldClipper.direction != direction;
}

/// 按住胶囊覆盖的区域只显示原横栏，不能被放大的底板补上颜色。
class _PressedBarClipper extends CustomClipper<Path> {
  final double position;
  final int count;
  final TextDirection direction;
  final bool pressed;
  final double scale;

  const _PressedBarClipper({
    required this.position,
    required this.count,
    required this.direction,
    required this.pressed,
    required this.scale,
  });

  @override
  Path getClip(Size size) {
    final all = Path()
      ..addRect(
        Rect.fromLTRB(
          -size.width,
          -size.height * 2,
          size.width * 2,
          size.height * 3,
        ),
      );
    if (!pressed) return all;
    final slot = (size.width - 8) / count;
    final index = direction == TextDirection.rtl
        ? count - 1 - position
        : position;
    final pill = Rect.fromCenter(
      center: Offset(4 + slot * (index + .5), size.height / 2),
      width: slot * scale,
      height: (size.height - 8) * scale,
    );
    final selection = Path()
      ..addRRect(
        RRect.fromRectAndRadius(pill, Radius.circular(pill.height / 2)),
      );
    final original = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(size.height / 2),
        ),
      );
    return Path.combine(
      PathOperation.difference,
      all,
      Path.combine(PathOperation.difference, selection, original),
    );
  }

  @override
  bool shouldReclip(_PressedBarClipper old) =>
      old.position != position ||
      old.count != count ||
      old.direction != direction ||
      old.pressed != pressed ||
      old.scale != scale;
}
