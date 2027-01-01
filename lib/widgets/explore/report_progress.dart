import '../common/app_press_motion.dart';

import 'dart:async';

import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../common/app_ui.dart';
import 'explore_typography.dart';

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
    required this.units,
    required this.detail,
    required this.elapsed,
    required this.onCancel,
    this.onOpen,
  });

  final String stage, detail;
  final int units;
  final Duration Function() elapsed;
  final VoidCallback? onCancel, onOpen;

  @override
  Widget build(BuildContext context) {
    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.listItemGap,
      children: [
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppLayout.listItemGap,
            children: [
              Row(
                children: [
                  Expanded(child: Text(stage, style: ExploreText.title)),
                  const SizedBox(width: AppLayout.listItemGap),
                  Text(
                    NumberFormat.percentPattern(L10n.intlLocale)
                        .format((units ~/ 10) / 100),
                    style: ExploreText.title,
                  ),
                ],
              ),
              if (detail.isNotEmpty) Text(detail, style: ExploreText.detail),
            ],
          ),
        ),
        // Start at the current value when reopening a task. Animate only new work.
        TweenAnimationBuilder<double>(
          tween: Tween<double>(end: units / 1000),
          curve: Curves.easeOut,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
          builder: (_, value, _) => LinearProgressIndicator(value: value),
        ),
        Row(
          children: [
            Expanded(child: _Elapsed(elapsed)),
            TextButton(onPressed: onCancel, child: Text(L10n.t('btnCancel'))),
          ],
        ),
      ],
    );
    if (onOpen == null) return panel;
    return appPressTile(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(12),
      child: panel,
    );
  }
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
    style: ExploreText.detail,
  );
}
