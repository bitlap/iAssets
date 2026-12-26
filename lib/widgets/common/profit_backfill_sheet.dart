import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import '../../config/asset_config.dart';
import '../../l10n/l10n.dart';
import '../../services/icloud_storage.dart';
import '../../services/stock_close_backfill.dart';
import '../../utils/center_toast.dart';
import '../../utils/date_time_util.dart';
import 'action_sheet.dart';
import 'app_action_button.dart';
import 'app_button_style.dart';
import 'app_colors.dart';
import 'app_sliding_tab_track.dart';
import 'app_tap_surface.dart';
import 'app_ui.dart';
import 'form_sheet.dart';

// The job belongs to the app, not the modal route. Reopening shows its progress.
final _job = _BackfillJob();

class _BackfillJob extends ChangeNotifier {
  bool running = false;
  BackfillRange range = BackfillRange.year;
  int done = 0, total = 0;
  DateTime? startedAt;
  BackfillResult? result;
  Object? error;

  String get message {
    if (error is BackfillThrottled) return L10n.t('searchRateLimitShort');
    if (error is StateError) return L10n.t('backfillUnavailable');
    if (error != null) return CenterToast.reason(error!);
    final value = result!;
    return L10n.t('backfillResult')
        .replaceAll('{added}', '${value.added}')
        .replaceAll('{skipped}', '${value.skipped}')
        .replaceAll('{failed}', '${value.failed}');
  }

  bool get visible => hasListeners;

  Future<void> start(
    BackfillRange selection,
    StockCloseBackfill service,
  ) async {
    if (running) return;
    range = selection;
    startedAt = DateTime.now().toUtc();
    running = true;
    done = total = 0;
    result = null;
    error = null;
    notifyListeners();
    try {
      result = await service.manual(range, (current, count) {
        done = current;
        total = count;
        notifyListeners();
      });
    } catch (e) {
      error = e;
    } finally {
      running = false;
      notifyListeners();
    }
  }
}

Future<void> showProfitBackfillSheet(
  BuildContext context, {
  StockCloseBackfill? service,
}) {
  var selection = _job.running ? _job.range : BackfillRange.year;
  var started = _job.running;
  final openedAt = DateTime.now().toUtc();
  return showAppBottomSheet<void>(
    context: context,
    builder: (sheet) => StatefulBuilder(
      builder: (_, update) => ListenableBuilder(
        listenable: _job,
        builder: (_, _) {
          final running = _job.running;
          final finished = started && !running;
          final failed = _job.error != null;
          return AppSheetForm(
            title: L10n.t('backfillTitle'),
            confirmText: running
                ? MaterialLocalizations.of(sheet).closeButtonLabel
                : L10n.t(finished && !failed ? 'btnClose' : 'backfillStart'),
            onConfirm: () {
              if (running || (finished && !failed)) {
                Navigator.pop(sheet);
                return;
              }
              started = true;
              unawaited(
                _job.start(selection, service ?? StockCloseBackfill()).then((
                  _,
                ) {
                  if (_job.visible || !context.mounted) return;
                  if (_job.error != null || (_job.result?.failed ?? 0) > 0) {
                    CenterToast.warning(context, _job.message);
                  } else {
                    CenterToast.saved(context, message: _job.message);
                  }
                }),
              );
            },
            fields: [
              _RangeTabs(
                range: selection,
                onSelect: running
                    ? null
                    : (range) => update(() {
                        selection = range;
                        started = false;
                      }),
              ),
              const SizedBox(height: AppFormSpacing.inputField),
              _WindowDates(selection, started ? _job.startedAt! : openedAt),
              const SizedBox(height: AppFormSpacing.inputField),
              if (running) ...[
                Semantics(
                  liveRegion: true,
                  child: Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: Text(
                          L10n.t('btnProcessing'),
                          style: TextStyles.body13Bold,
                        ),
                      ),
                      if (_job.total > 0)
                        Text(
                          '${_job.done} / ${_job.total}',
                          style: TextStyles.body13Grey,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppLayout.sectionGap),
                LinearProgressIndicator(
                  borderRadius: BorderRadius.circular(3),
                  color: AppColors.accent,
                  backgroundColor: AppColors.surfaceMuted,
                  value: _job.total == 0 || _job.done >= _job.total
                      ? null
                      : _job.done / _job.total,
                ),
                const SizedBox(height: AppFormSpacing.inputField),
              ],
              if (!finished)
                Text(
                  L10n.t('backfillHint'),
                  style: TextStyles.body13Grey.copyWith(height: 1.38),
                )
              else if (failed)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _job.message,
                    style: TextStyles.body13.copyWith(color: AppColors.danger),
                  ),
                )
              else ...[
                BackfillSummary(_job.result!),
                if (IcloudStorage.pendingCloudError != null) ...[
                  const SizedBox(height: AppLayout.sectionGap),
                  Text(
                    L10n.t('operationCloudPending'),
                    style: TextStyles.caption,
                  ),
                ],
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _WindowDates extends StatefulWidget {
  const _WindowDates(this.range, this.now);
  final BackfillRange range;
  final DateTime now;
  @override
  State<_WindowDates> createState() => _WindowDatesState();
}

class _WindowDatesState extends State<_WindowDates> {
  late (DateTime, DateTime) window = _dates();
  (DateTime, DateTime) _dates() {
    final days = StockCloseBackfill.missingDates(
      widget.now,
      {},
      range: widget.range,
    );
    return (days.first, days.last);
  }

  @override
  void didUpdateWidget(_WindowDates oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.range != widget.range || oldWidget.now != widget.now) {
      window = _dates();
    }
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat.yMMMd(L10n.intlLocale);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 6,
      children: [
        Icon(
          Icons.calendar_today_outlined,
          size: 15,
          color: AppColors.textSecondary,
        ),
        Flexible(
          child: Text(
            '${format.format(window.$1)} – ${format.format(window.$2)}',
            key: const ValueKey('backfill-window'),
            textAlign: TextAlign.center,
            style: TextStyles.body13Grey,
          ),
        ),
      ],
    );
  }
}

class BackfillSummary extends StatelessWidget {
  const BackfillSummary(this.result, {super.key});
  final BackfillResult result;
  @override
  Widget build(BuildContext context) {
    final details = result.details;
    final format = NumberFormat.decimalPattern(L10n.intlLocale);
    final stats = [
      ('backfillAddedDays', result.added, AppColors.accent),
      ('backfillSkippedDays', result.skipped, AppColors.textPrimary),
      (
        'backfillFailedDays',
        result.failed,
        result.failed > 0 ? AppColors.danger : AppColors.textSecondary,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppLayout.sectionGap,
      children: [
        if (result.added + result.skipped + result.failed > 0 ||
            (details?.existing ?? 0) == 0)
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppLayout.cardRadius),
              ),
              child: LayoutBuilder(
                builder: (context, box) {
                  final stacked =
                      box.maxWidth <
                      MediaQuery.textScalerOf(context).scale(260);
                  Widget stat(String key, int count, Color color) {
                    final label = Text(
                      L10n.t(key),
                      textAlign: stacked ? TextAlign.start : TextAlign.center,
                      style: TextStyles.body13Grey,
                    );
                    final value = Text(
                      format.format(count),
                      style: TextStyles.sectionTitle.copyWith(color: color),
                    );
                    return MergeSemantics(
                      child: stacked
                          ? Row(
                              spacing: 8,
                              children: [
                                Expanded(child: label),
                                value,
                              ],
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [value, label],
                            ),
                    );
                  }

                  return stacked
                      ? Column(
                          spacing: 8,
                          children: [
                            for (final (k, n, c) in stats) stat(k, n, c),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            for (final (k, n, c) in stats)
                              Expanded(child: stat(k, n, c)),
                          ],
                        );
                },
              ),
            ),
          ),
        if (details != null) BackfillBreakdown(details),
      ],
    );
  }
}

class _RangeTabs extends StatelessWidget {
  const _RangeTabs({required this.range, required this.onSelect});
  final BackfillRange range;
  final ValueChanged<BackfillRange>? onSelect;

  @override
  Widget build(BuildContext context) {
    const options = BackfillRange.values;
    final style = AppSlidingTabTrack.labelStyle(context);
    return AppSlidingTabTrack(
      child: Stack(
        children: [
          const Positioned.fill(child: AppSlidingTabDividers(count: 3)),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(AppSlidingTabTrack.inset),
              child: AnimatedAlign(
                alignment: AlignmentDirectional(range.index - 1.0, 0),
                duration: AppButtonStyle.duration(
                  context,
                  AppSlidingTabTrack.animationMilliseconds,
                ),
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: 1 / options.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: AppSlidingTabTrack.selectionDecoration,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSlidingTabTrack.inset,
            ),
            child: Row(
              children: [
                for (final option in options)
                  Expanded(
                    child: Semantics(
                      selected: range == option,
                      child: AppTapSurface(
                        key: ValueKey('backfill-${option.name}'),
                        onTap: onSelect == null
                            ? null
                            : () {
                                if (range == option) return;
                                appSelectionFeedback();
                                onSelect!(option);
                              },
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 8,
                              horizontal: 2,
                            ),
                            child: Text(
                              option == BackfillRange.year
                                  ? L10n.t('backfillYear')
                                  : AssetConfig.monthDuration(option.months),
                              textAlign: TextAlign.center,
                              style: style.copyWith(
                                color: AppSlidingTabTrack.labelColor(
                                  range.index.toDouble(),
                                  option.index,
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
        ],
      ),
    );
  }
}

class BackfillBreakdown extends StatefulWidget {
  const BackfillBreakdown(this.details, {super.key});
  final BackfillDetails details;

  @override
  State<BackfillBreakdown> createState() => _BackfillBreakdownState();
}

class _BackfillBreakdownState extends State<BackfillBreakdown> {
  final expanded = <BackfillIssue>{};

  @override
  Widget build(BuildContext context) {
    final details = widget.details;
    Widget summary(String label, int count, [BackfillIssue? issue]) {
      final row = ConstrainedBox(
        constraints: BoxConstraints(minHeight: issue == null ? 32 : 44),
        child: Row(
          spacing: 6,
          children: [
            Expanded(child: Text(L10n.t(label), style: TextStyles.body13)),
            Text(
              NumberFormat.decimalPattern(L10n.intlLocale).format(count),
              style: TextStyles.body13Bold,
            ),
            if (issue != null)
              Icon(
                expanded.contains(issue)
                    ? Icons.expand_less
                    : Icons.expand_more,
                color: AppColors.textSecondary,
                size: 18,
              )
            else
              const SizedBox(width: 18),
          ],
        ),
      );
      if (issue == null) return row;
      return Semantics(
        expanded: expanded.contains(issue),
        child: AppTapSurface(
          onTap: () => setState(() {
            if (!expanded.add(issue)) expanded.remove(issue);
          }),
          child: row,
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (details.existing > 0) summary('backfillExisting', details.existing),
        if (details.noPosition > 0)
          summary('backfillNoPosition', details.noPosition),
        for (final issue in details.issues.entries) ...[
          summary(
            switch (issue.key) {
              BackfillIssue.closed => 'backfillClosed',
              BackfillIssue.missingPrice => 'backfillMissingPrice',
              BackfillIssue.ledger => 'recordsOpTab',
              BackfillIssue.valuation => 'exchangeRateCannotValue',
            },
            issue.value.length,
            issue.key,
          ),
          if (expanded.contains(issue.key))
            for (final day
                in (issue.value.keys.toList()..sort((a, b) => b.compareTo(a))))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  [
                    AppDateTime.date(day),
                    ...(issue.value[day]!.toList()..sort()),
                  ].join(' · '),
                  style: TextStyles.body13Grey,
                ),
              ),
        ],
      ],
    );
  }
}
