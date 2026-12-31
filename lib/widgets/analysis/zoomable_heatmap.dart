import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../common/app_tap_surface.dart';

/// At fit scale, leave vertical scrolling to the surrounding page.
class _MapScale extends ScaleGestureRecognizer {
  bool zoomed = false;

  @override
  void handleEvent(PointerEvent event) {
    if (!zoomed && pointerCount < 2 && event is PointerMoveEvent) return;
    super.handleEvent(event);
  }
}

class ZoomableHeatmap extends StatefulWidget {
  const ZoomableHeatmap({
    super.key,
    required this.height,
    required this.child,
    required this.footer,
  });
  final double height;
  final Widget child;
  final Widget footer;

  @override
  State<ZoomableHeatmap> createState() => _ZoomableHeatmapState();
}

class _ZoomableHeatmapState extends State<ZoomableHeatmap> {
  double scale = 1, initial = 1;
  Offset offset = Offset.zero, anchor = Offset.zero;
  static const maxScale = 32.0;

  Offset bounded(Offset position, Size size) => Offset(
    position.dx.clamp(size.width * (1 - scale), 0.0),
    position.dy.clamp(size.height * (1 - scale), 0.0),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = Size(box.maxWidth, widget.height);
      final origin = bounded(offset, size);
      void zoom(double next, Offset focus, Offset point) {
        setState(() {
          scale = next.clamp(1.0, maxScale);
          offset = bounded(focus - point * scale, size);
        });
      }

      String target(double next) =>
          '${(next.clamp(1.0, maxScale) * 100).round()}%';

      void step(double next) {
        final center = size.center(Offset.zero);
        zoom(next, center, (center - origin) / scale);
      }

      return Column(
        children: [
          SizedBox.fromSize(
            size: size,
            child: RawGestureDetector(
              key: const ValueKey('heat-viewport'),
              behavior: HitTestBehavior.opaque,
              gestures: {
                // A horizontal swipe inside the map stays there even when
                // the fitted map has no room to pan.
                if (scale == 1)
                  HorizontalDragGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        HorizontalDragGestureRecognizer
                      >(
                        HorizontalDragGestureRecognizer.new,
                        (g) => g
                          ..gestureSettings = MediaQuery.gestureSettingsOf(
                            context,
                          )
                          ..onUpdate = (_) {},
                      ),
                _MapScale: GestureRecognizerFactoryWithHandlers<_MapScale>(
                  _MapScale.new,
                  (g) => g
                    ..zoomed = scale > 1
                    // Pan slop defaults to twice the page drag threshold.
                    ..gestureSettings = scale > 1
                        ? const DeviceGestureSettings(touchSlop: 6)
                        : MediaQuery.gestureSettingsOf(context)
                    ..onStart = (details) {
                      initial = scale;
                      anchor = (details.localFocalPoint - origin) / scale;
                    }
                    ..onUpdate = (details) => zoom(
                      initial * details.scale,
                      details.localFocalPoint,
                      anchor,
                    ),
                ),
              },
              child: ClipRect(
                child: Transform.translate(
                  offset: origin,
                  child: Transform.scale(
                    key: const ValueKey('heat-transform'),
                    alignment: Alignment.topLeft,
                    scale: scale,
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              IconButton(
                key: const ValueKey('heat-minus'),
                tooltip: '−  ${target(scale / 2)}',
                icon: const Icon(Icons.remove, size: 18),
                onPressed: scale > 1 ? () => step(scale / 2) : null,
              ),
              Tooltip(
                message: target(1),
                child: AppTapSurface(
                  key: const ValueKey('heat-fit'),
                  onTap: scale > 1 ? () => step(1) : null,
                  child: SizedBox(
                    width: 54,
                    height: 44,
                    child: Center(child: FittedBox(child: Text(target(scale)))),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('heat-plus'),
                tooltip: '+  ${target(scale * 2)}',
                icon: const Icon(Icons.add, size: 18),
                onPressed: scale < maxScale ? () => step(scale * 2) : null,
              ),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: widget.footer,
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}
