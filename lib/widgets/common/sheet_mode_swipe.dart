import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import 'app_action_button.dart';
import 'app_button_style.dart';
import 'app_sliding_tab_track.dart';
import 'app_tap_surface.dart';

/// 弹窗局部切换。拖动选中块跟手，正文按翻页方向滑动，只有点按触发触感。
mixin SheetModeSwipe<W extends StatefulWidget, M extends Enum>
    on State<W>, SingleTickerProviderStateMixin<W> {
  List<M> get modes;
  M get selectedMode;
  bool get modeLocked => false;
  void changeMode(M mode);
  String modeLabel(M mode);
  String get modeKeyPrefix;

  static const _minSwipeDistance = 36.0;

  final _modeTrackKey = GlobalKey();
  late final AnimationController _modePosition;
  ({double startX, double startPage, double tabWidth, double direction})?
  _modeDrag;

  @override
  void initState() {
    super.initState();
    _modePosition = AnimationController(
      vsync: this,
      upperBound: modes.length - 1.0,
      value: selectedMode.index.toDouble(),
    );
  }

  @override
  void dispose() {
    _modePosition.dispose();
    super.dispose();
  }

  Widget modeTabs() => _SheetModeTabs<M>(
    modes: modes,
    label: modeLabel,
    prefix: modeKeyPrefix,
    trackKey: _modeTrackKey,
    position: _modePosition,
    selected: selectedMode,
    onSelected: (mode) => _selectKind(mode, feedback: true),
  );
  void _selectKind(M kind, {bool feedback = false}) {
    if (!modeLocked && kind != selectedMode) {
      if (feedback) appSelectionFeedback();
      changeMode(kind);
    }
    _modePosition.animateTo(
      selectedMode.index.toDouble(),
      duration: AppButtonStyle.duration(
        context,
        AppSlidingTabTrack.animationMilliseconds,
      ),
      curve: Curves.easeOutCubic,
    );
  }

  void _startModeSwipe(DragStartDetails details) {
    final track = _modeTrackKey.currentContext?.findRenderObject();
    if (modeLocked || track is! RenderBox || !track.hasSize) return;
    final width = track.size.width - 2 * AppSlidingTabTrack.inset;
    if (width <= 0) return;
    final onTrack = track.size.contains(
      track.globalToLocal(details.globalPosition),
    );
    final ltr = Directionality.of(context) == TextDirection.ltr;
    _modePosition.stop();
    _modeDrag = (
      startX: details.globalPosition.dx,
      startPage: _modePosition.value,
      tabWidth: width / modes.length,
      // 拖动滑块时跟手，表单正文仍按翻页方向切换。
      direction: onTrack == ltr ? 1.0 : -1.0,
    );
  }

  void _updateModeSwipe(DragUpdateDetails details) {
    final drag = _modeDrag;
    if (drag == null || modeLocked) return;
    final delta = (details.globalPosition.dx - drag.startX) * drag.direction;
    _modePosition.value = drag.startPage + (delta / drag.tabWidth).clamp(-1, 1);
  }

  void _finishModeSwipe(DragEndDetails details) {
    final drag = _modeDrag;
    _modeDrag = null;
    if (drag == null) return;
    final distance = (details.globalPosition.dx - drag.startX) * drag.direction;

    final step = distance.abs() < _minSwipeDistance ? 0 : distance.sign.toInt();
    final index = (selectedMode.index + step).clamp(0, modes.length - 1);
    _selectKind(modes[index]);
  }

  void _cancelModeSwipe() {
    if (_modeDrag == null) return;
    _modeDrag = null;
    _selectKind(selectedMode);
  }

  Widget withModeSwipe(Widget child) => Listener(
    // Flutter 将已识别拖动的指针取消交给 onHorizontalDragEnd。
    onPointerCancel: (_) => _cancelModeSwipe(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      // 表单内的横划由这里处理，到第一项或最后一项也不翻动外层的应用分页。
      onHorizontalDragStart: _startModeSwipe,
      onHorizontalDragUpdate: _updateModeSwipe,
      onHorizontalDragEnd: _finishModeSwipe,
      onHorizontalDragCancel: _cancelModeSwipe,
      child: child,
    ),
  );
}

class _SheetModeTabs<M extends Enum> extends StatelessWidget {
  final List<M> modes;
  final String Function(M) label;
  final String prefix;
  const _SheetModeTabs({
    required this.modes,
    required this.label,
    required this.prefix,
    required this.trackKey,
    required this.position,
    required this.selected,
    required this.onSelected,
  });

  final Key trackKey;
  final Animation<double> position;
  final M selected;
  final ValueChanged<M> onSelected;

  @override
  Widget build(BuildContext context) {
    const inset = AppSlidingTabTrack.inset;
    const pill = AppSlidingTabTrack.selectionRadius;
    final labels = AppSlidingTabTrack.labelStyle(context);
    return AppSlidingTabTrack(
      key: trackKey,
      child: ValueListenableBuilder<double>(
        valueListenable: position,
        builder: (context, page, _) => Stack(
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
                    child: DecoratedBox(
                      key: ValueKey('$prefix-mode-indicator'),
                      decoration: AppSlidingTabTrack.selectionDecoration,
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
      ),
    );
  }
}
