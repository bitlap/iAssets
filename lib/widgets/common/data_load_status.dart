import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'app_colors.dart';

enum DataLoadPhase { reading, refreshing }

/// A single visual indicator. Keep the operation name for screen readers.
class DataLoadStatus extends StatelessWidget {
  const DataLoadStatus({super.key, this.phase = DataLoadPhase.reading});

  final DataLoadPhase phase;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: L10n.t(
      phase == DataLoadPhase.refreshing ? 'dataRefreshing' : 'dataReading',
    ),
    child: ExcludeSemantics(
      child: CircularProgressIndicator(
        color: AppColors.accent,
        backgroundColor: AppColors.accent.withValues(alpha: .18),
        strokeCap: StrokeCap.round,
      ),
    ),
  );
}

/// Keep the scroll view mounted and interactive while refreshing either pane.
class PageLoadOverlay extends StatelessWidget {
  const PageLoadOverlay({super.key, required this.child, this.phase});
  final Widget child;
  final DataLoadPhase? phase;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      if (phase case final value?)
        IgnorePointer(
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: .94),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: DataLoadStatus(phase: value),
              ),
            ),
          ),
        ),
    ],
  );
}
