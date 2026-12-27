import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../common/app_ui.dart';

String reportDuration(Duration duration) {
  String two(int n) => n.toString().padLeft(2, '0');
  return [
    if (duration.inHours > 0) two(duration.inHours),
    two(duration.inMinutes.remainder(60)),
    two(duration.inSeconds.remainder(60)),
  ].join(':');
}

/// Only the elapsed label ticks. A feed list or memory search must never
/// rebuild once per second just because a model request is outstanding.
class ReportProgress extends StatelessWidget {
  const ReportProgress({
    super.key,
    required this.stage,
    required this.detail,
    required this.elapsed,
    required this.onCancel,
  });

  final String stage, detail;
  final Duration Function() elapsed;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppLayout.listItemGap,
    children: [
      Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppLayout.listItemGap,
          children: [
            Text(stage, style: TextStyles.bodyMedium),
            if (detail.isNotEmpty)
              Text(detail, style: TextStyles.body13Grey.copyWith(height: 1.35)),
          ],
        ),
      ),
      const LinearProgressIndicator(),
      Row(
        children: [
          Expanded(child: _Elapsed(elapsed)),
          TextButton(onPressed: onCancel, child: Text(L10n.t('btnCancel'))),
        ],
      ),
    ],
  );
}

class _Elapsed extends StatefulWidget {
  const _Elapsed(this.read);
  final Duration Function() read;
  @override
  State<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<_Elapsed> {
  late final Timer _ticker;
  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    '${L10n.t("reportElapsed")} · ${reportDuration(widget.read())}',
    style: TextStyles.body13Grey,
  );
}
