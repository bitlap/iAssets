import 'package:material_ui/material_ui.dart';

import 'app_action_button.dart';
import 'app_button_style.dart';
import 'app_colors.dart';
import 'app_sliding_tab_track.dart';
import 'app_tap_surface.dart';

class AppFilterTabs<T extends Object> extends StatelessWidget {
  const AppFilterTabs({
    super.key,
    this.nested = false,
    required this.prefix,
    required this.options,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  /// Use a neutral selection when directly below a primary segment control.
  final bool nested;
  final String prefix;
  final List<T> options;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    const inset = AppSlidingTabTrack.inset;
    final style = AppSlidingTabTrack.labelStyle(context);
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
          if (!nested)
            Positioned.fill(
              child: AppSlidingTabDividers(count: options.length),
            ),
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
                    decoration: nested
                        ? AppSlidingTabTrack.nestedSelectionDecoration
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
                              color: nested && selected == i
                                  ? AppColors.textPrimary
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

  double get offset => (width * (selected + .5) / count - viewport / 2)
      .clamp(0.0, width - viewport)
      .toDouble();

  @override
  State<_ScrollableFilterTrack> createState() => _ScrollableFilterTrackState();
}

class _ScrollableFilterTrackState extends State<_ScrollableFilterTrack> {
  late final controller = ScrollController(
    initialScrollOffset: widget.offset,
    keepScrollOffset: false,
  );

  @override
  void didUpdateWidget(_ScrollableFilterTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.offset == widget.offset) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && controller.hasClients) controller.jumpTo(widget.offset);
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
