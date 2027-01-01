import 'package:material_ui/material_ui.dart';

import 'app_action_button.dart';
import 'app_button_style.dart';
import 'app_colors.dart';
import 'app_sliding_tab_track.dart';
import 'app_tap_surface.dart';

enum AppFilterLevel { primary, secondary }

class AppFilterTabs<T extends Object> extends StatelessWidget {
  const AppFilterTabs({
    super.key,
    this.level = AppFilterLevel.primary,
    required this.prefix,
    required this.options,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final AppFilterLevel level;
  final String prefix;
  final List<T> options;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    const inset = AppSlidingTabTrack.inset;
    final style = AppSlidingTabTrack.labelStyle(context);
    final secondary = level == AppFilterLevel.secondary;
    final selected = options.indexOf(value);
    assert(options.length > 1 && selected >= 0);
    final labels = options.map(label).toList();
    // Keep every option the same size. Scroll only when the translated
    // labels or accessibility text would otherwise wrap or hide a count.
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    double width = 44;
    double height = AppSlidingTabTrack.minSelectionHeight;
    for (final text in labels) {
      painter.text = TextSpan(text: text, style: style);
      painter.layout();
      if (painter.width + 10 > width) width = painter.width.ceilToDouble() + 10;
      if (painter.height + 14 > height) {
        height = painter.height.ceilToDouble() + 14;
      }
    }
    painter.dispose();
    final track = AppSlidingTabTrack(
      child: Stack(
        children: [
          Positioned.fill(child: AppSlidingTabDividers(count: options.length)),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(inset),
              child: AnimatedAlign(
                alignment: AlignmentDirectional(
                  2 * selected / (options.length - 1) - 1,
                  0,
                ),
                duration: AppButtonStyle.duration(
                  context,
                  AppSlidingTabTrack.animationMilliseconds,
                ),
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: 1 / options.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: secondary
                        ? AppSlidingTabTrack.secondarySelectionDecoration
                        : AppSlidingTabTrack.selectionDecoration,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: inset),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, option) in options.indexed)
                  Expanded(
                    child: Semantics(
                      selected: i == selected,
                      child: AppTapSurface(
                        effect: AppPress.choice,
                        key: ValueKey(
                          '$prefix-${option is Enum ? option.name : option}',
                        ),
                        onTap: () {
                          if (i == selected) return;
                          appSelectionFeedback();
                          onChanged(option);
                        },
                        child: Center(
                          child: Text(
                            labels[i],
                            maxLines: 1,
                            softWrap: false,
                            style: style.copyWith(
                              color: secondary && selected == i
                                  ? AppColors.filterSelectedText
                                  : AppSlidingTabTrack.labelColor(
                                      selected.toDouble(),
                                      i,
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
        ],
      ),
    );
    return SizedBox(
      height: height + inset * 2,
      child: LayoutBuilder(
        builder: (_, box) {
          final minWidth = width * options.length + inset * 2;
          if (box.maxWidth >= minWidth) return track;
          return _ScrollableFilterTrack(
            selected: selected,
            count: options.length,
            width: minWidth,
            viewport: box.maxWidth,
            child: track,
          );
        },
      ),
    );
  }
}

/// A history shortcut can open directly on a tab outside the viewport.
class _ScrollableFilterTrack extends StatefulWidget {
  const _ScrollableFilterTrack({
    required this.selected,
    required this.count,
    required this.width,
    required this.viewport,
    required this.child,
  });
  final int selected, count;
  final double width, viewport;
  final Widget child;

  double revealOffset(double current) {
    const inset = AppSlidingTabTrack.inset;
    final itemWidth = (width - 2 * inset) / count;
    final start = selected * itemWidth;
    final end = start + itemWidth + 2 * inset;
    // 选项完整可见时保留滚动位置，超宽选项才需要居中。
    final offset = end - viewport > start
        ? (start + end - viewport) / 2
        : current.clamp(end - viewport, start);
    return offset.clamp(0.0, width - viewport).toDouble();
  }

  @override
  State<_ScrollableFilterTrack> createState() => _ScrollableFilterTrackState();
}

class _ScrollableFilterTrackState extends State<_ScrollableFilterTrack> {
  late final controller = ScrollController(
    initialScrollOffset: widget.revealOffset(0),
    keepScrollOffset: false,
  );

  @override
  void didUpdateWidget(_ScrollableFilterTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected == widget.selected &&
        oldWidget.count == widget.count &&
        oldWidget.width == widget.width &&
        oldWidget.viewport == widget.viewport) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.hasClients) return;
      final target = widget.revealOffset(controller.offset);
      if (target != controller.offset) controller.jumpTo(target);
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: controller,
    scrollDirection: Axis.horizontal,
    child: SizedBox(width: widget.width, child: widget.child),
  );
}
