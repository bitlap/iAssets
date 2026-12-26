import 'dart:async';

import 'package:material_ui/material_ui.dart';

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

  Future<void> start(BackfillRange selection) async {
    if (running) return;
    range = selection;
    running = true;
    done = total = 0;
    result = null;
    error = null;
    notifyListeners();
    try {
      result = await StockCloseBackfill().manual(range, (current, count) {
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

Future<void> showProfitBackfillSheet(BuildContext context) {
  var selection = _job.running ? _job.range : BackfillRange.year;
  var started = _job.running;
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
            confirmEnabled: !running,
            confirmText: L10n.t(
              running
                  ? 'btnProcessing'
                  : finished && !failed
                  ? 'btnClose'
                  : 'backfillStart',
            ),
            onConfirm: () {
              if (finished && !failed) {
                Navigator.pop(sheet);
                return;
              }
              started = true;
              unawaited(
                _job.start(selection).then((_) {
                  if (sheet.mounted || !context.mounted) return;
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
              Text(
                L10n.t('backfillHint'),
                style: TextStyles.body13.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              if (running) ...[
                const SizedBox(height: AppFormSpacing.inputField),
                Row(
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        color: AppColors.accent,
                        backgroundColor: AppColors.surfaceMuted,
                        value: _job.total == 0 || _job.done == _job.total
                            ? null
                            : _job.done / _job.total,
                      ),
                    ),
                    if (_job.total > 0) ...[
                      const SizedBox(width: 12),
                      Text(
                        '${_job.done} / ${_job.total}',
                        style: TextStyles.caption,
                      ),
                    ],
                  ],
                ),
              ],
              if (finished) ...[
                const SizedBox(height: AppFormSpacing.inputField),
                Text(
                  _job.message,
                  style: TextStyles.body13.copyWith(
                    color: failed || (_job.result?.failed ?? 0) > 0
                        ? AppColors.danger
                        : AppColors.accent,
                  ),
                ),
                if (_job.result?.details case final details?)
                  BackfillBreakdown(details),
                if (!failed && IcloudStorage.pendingCloudError != null)
                  Text(
                    L10n.t('operationCloudPending'),
                    style: TextStyles.caption,
                  ),
              ],
            ],
          );
        },
      ),
    ),
  );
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
      final row = Row(
        children: [
          Expanded(child: Text(L10n.t(label), style: TextStyles.body13)),
          Text('$count', style: TextStyles.body13Bold),
          if (issue != null)
            Icon(
              expanded.contains(issue) ? Icons.expand_less : Icons.expand_more,
              color: AppColors.textSecondary,
              size: 18,
            ),
        ],
      );
      if (issue == null) return row;
      return AppTapSurface(
        onTap: () => setState(() {
          if (!expanded.add(issue)) expanded.remove(issue);
        }),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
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
          summary('homeEmptyTitle', details.noPosition),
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
            for (final entry in issue.value.entries.toList().reversed)
              Text(
                [AppDateTime.date(entry.key), ...entry.value].join(' · '),
                style: TextStyles.caption,
              ),
        ],
      ],
    );
  }
}
