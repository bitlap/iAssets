import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'app_ui.dart';

enum DataLoadPhase { reading, refreshing }

/// Shared data status for page placeholders and inline summary labels.
class DataLoadStatus extends StatelessWidget {
  const DataLoadStatus({
    super.key,
    this.phase = DataLoadPhase.reading,
    this.inline = false,
  });

  final DataLoadPhase phase;
  final bool inline;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      L10n.t(
        phase == DataLoadPhase.refreshing ? 'dataRefreshing' : 'dataReading',
      ),
      style: TextStyles.caption,
      textAlign: inline ? TextAlign.start : TextAlign.center,
      maxLines: inline ? 1 : null,
      overflow: inline ? TextOverflow.ellipsis : null,
    ),
  );
}
