import 'package:flutter/gestures.dart' show Drag, DragStartBehavior;
import 'package:flutter/rendering.dart' show RenderFlex;
import 'package:material_ui/material_ui.dart';

import 'app_action_button.dart';
import 'app_sliding_tab_track.dart';
import 'app_tap_surface.dart';

/// 标签栏和正文使用相同的翻页方向。仅在分页停稳后切换业务状态。
mixin SheetModeSwipe<W extends StatefulWidget, M extends Enum> on State<W> {
  List<M> get modes;
  M get selectedMode;
  bool get modeLocked => false;
  bool get dragFollowsSelection => false;
  void changeMode(M mode);
  String modeLabel(M mode);
  String get modeKeyPrefix;

  late final _pages = PageController(
    initialPage: selectedMode.index,
    keepPage: false,
  );
  Drag? _drag;

  double get _page => _pages.hasClients && _pages.position.hasContentDimensions
      ? (_pages.page ?? selectedMode.index.toDouble()).clamp(
          0.0,
          modes.length - 1.0,
        )
      : selectedMode.index.toDouble();

  bool get modeInMotion =>
      _drag != null ||
      (_pages.hasClients && _pages.position.isScrollingNotifier.value) ||
      _page != selectedMode.index;

  @override
  void dispose() {
    _drag?.cancel();
    _pages.dispose();
    super.dispose();
  }

  Widget modeTabs() => ListenableBuilder(
    listenable: _pages,
    builder: (context, _) => _SheetModeTabs<M>(
      modes: modes,
      label: modeLabel,
      prefix: modeKeyPrefix,
      page: _page,
      selected: modes[_page.round()],
      onSelected: (mode) {
        if (modeLocked || _page == mode.index) return;
        appSelectionFeedback();
        AppSlidingTabTrack.animateTo(context, _pages, mode.index);
      },
    ),
  );

  // PageView 要求固定的视口高度。这里沿用同一套分页控制和吸附物理，
  // 但横向滚动的行按两页的实际高度插值，让弹窗能随内容收缩。
  Widget modePages(Widget Function(M) buildPage) => LayoutBuilder(
    builder: (context, box) {
      final children = [
        for (final mode in modes)
          Builder(
            key: ValueKey('$modeKeyPrefix-page-${mode.name}'),
            builder: (_) => buildPage(mode),
          ),
      ];
      return NotificationListener<ScrollEndNotification>(
        onNotification: (event) {
          if (event.depth != 0 || event.metrics.axis != Axis.horizontal) {
            return false;
          }
          final mode = modes[_page.round()];
          if (!modeLocked && mode != selectedMode) changeMode(mode);
          return false;
        },
        child: SingleChildScrollView(
          key: ValueKey('$modeKeyPrefix-pages'),
          controller: _pages,
          scrollDirection: Axis.horizontal,
          reverse: dragFollowsSelection,
          physics: const NeverScrollableScrollPhysics(
            parent: PageScrollPhysics(parent: ClampingScrollPhysics()),
          ),
          child: ListenableBuilder(
            listenable: _pages,
            builder: (context, _) {
              final page = _page;
              return _PageRow(
                page: page,
                textDirection: dragFollowsSelection
                    ? Directionality.of(context) == TextDirection.ltr
                          ? TextDirection.rtl
                          : TextDirection.ltr
                    : Directionality.of(context),
                children: [
                  for (final mode in modes)
                    SizedBox(
                      width: box.maxWidth,
                      child: (mode.index - page).abs() < 1
                          ? ExcludeSemantics(
                              excluding: mode.index != page.round(),
                              child: IgnorePointer(
                                ignoring: mode.index != page,
                                child: children[mode.index],
                              ),
                            )
                          : null,
                    ),
                ],
              );
            },
          ),
        ),
      );
    },
  );

  void _cancelModeSwipe() {
    if (_drag == null) return;
    _drag?.cancel();
    _drag = null;
    AppSlidingTabTrack.animateTo(context, _pages, selectedMode.index);
  }

  // Android 输入框的文字选择手势会抢先接受横拖。未聚焦时先识别横滑，
  // 轻点仍落到输入框，聚焦后保留原生光标移动与选区手势。
  Widget swipeField(Widget field) => Focus(
    canRequestFocus: false,
    child: Builder(
      builder: (context) => Stack(
        children: [
          field,
          if (!Focus.of(context).hasFocus)
            Positioned.fill(child: _swipeDetector(null)),
        ],
      ),
    ),
  );

  Widget withModeSwipe(Widget child) => Listener(
    onPointerCancel: (_) => _cancelModeSwipe(),
    child: _swipeDetector(child),
  );

  Widget _swipeDetector(Widget? child) => GestureDetector(
    behavior: child == null
        ? HitTestBehavior.translucent
        : HitTestBehavior.opaque,
    dragStartBehavior: DragStartBehavior.down,
    // 标签和正文只驱动本地分页。即使在首尾也不转交外层主导航。
    onHorizontalDragStart: (details) {
      if (!modeLocked && _pages.hasClients) {
        _drag = _pages.position.drag(details, () => _drag = null);
      }
    },
    onHorizontalDragUpdate: (details) => _drag?.update(details),
    onHorizontalDragEnd: (details) {
      _drag?.end(details);
      _drag = null;
    },
    onHorizontalDragCancel: _cancelModeSwipe,
    child: child,
  );
}

class _PageRow extends Row {
  const _PageRow({
    required this.page,
    required super.textDirection,
    required super.children,
  }) : super(
         mainAxisSize: MainAxisSize.min,
         crossAxisAlignment: CrossAxisAlignment.start,
       );
  final double page;

  @override
  RenderFlex createRenderObject(BuildContext context) =>
      _PageRowLayout(page, textDirection!);

  @override
  void updateRenderObject(BuildContext context, _PageRowLayout renderObject) {
    super.updateRenderObject(context, renderObject);
    renderObject.page = page;
  }
}

class _PageRowLayout extends RenderFlex {
  _PageRowLayout(this._page, TextDirection direction)
    : super(
        textDirection: direction,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
      );
  double _page;
  set page(double value) {
    if (_page == value) return;
    _page = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    final children = getChildrenAsList();
    final from = children[_page.floor()].size.height;
    final to = children[_page.ceil()].size.height;
    size = constraints.constrain(
      Size(size.width, from + (to - from) * (_page % 1)),
    );
  }
}

class _SheetModeTabs<M extends Enum> extends StatelessWidget {
  final List<M> modes;
  final String Function(M) label;
  final String prefix;
  const _SheetModeTabs({
    required this.modes,
    required this.label,
    required this.prefix,
    required this.page,
    required this.selected,
    required this.onSelected,
  });

  final double page;
  final M selected;
  final ValueChanged<M> onSelected;

  @override
  Widget build(BuildContext context) {
    const inset = AppSlidingTabTrack.inset;
    const pill = AppSlidingTabTrack.selectionRadius;
    final labels = AppSlidingTabTrack.labelStyle(context);
    return AppSlidingTabTrack(
      child: Stack(
        children: [
          Positioned.fill(
            child: AppSlidingTabDividers(
              count: modes.length,
              keyPrefix: '$prefix-mode-separator',
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(inset),
              child: Align(
                alignment: AlignmentDirectional(
                  2 * page / (modes.length - 1) - 1,
                  0,
                ),
                child: FractionallySizedBox(
                  widthFactor: 1 / modes.length,
                  heightFactor: 1,
                  child: AppSlidingTabTrack.slider(
                    context,
                    page,
                    ValueKey('$prefix-mode-indicator'),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: inset),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final mode in modes)
                    Expanded(
                      child: Semantics(
                        selected: mode == selected,
                        child: AppTapSurface(
                          key: ValueKey('$prefix-${mode.name}'),
                          scaleOnPress: false,
                          minimumSize: const Size(
                            0,
                            AppSlidingTabTrack.minSelectionHeight + 2 * inset,
                          ),
                          borderRadius: pill,
                          onTap: () => onSelected(mode),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4 + inset,
                            ),
                            child: Center(
                              child: Text(
                                label(mode),
                                textAlign: TextAlign.center,
                                style: labels.copyWith(
                                  color: AppSlidingTabTrack.labelColor(
                                    page,
                                    mode.index,
                                  ),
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
        ],
      ),
    );
  }
}
