part of 'explore_page.dart';

class _AutomationSettings extends StatefulWidget {
  const _AutomationSettings({
    required this.plan,
    required this.onFeed,
    required this.onReport,
    required this.demo,
    required this.modelReady,
  });
  final ResearchPlan plan;
  final bool demo, modelReady;
  final void Function(bool refresh, int hours, bool alert) onFeed;
  final void Function(ReportKind kind, ReportSchedule value) onReport;
  @override
  State<_AutomationSettings> createState() => _AutomationSettingsState();
}

class _AutomationSettingsState extends State<_AutomationSettings> {
  ReportKind selected = ReportKind.news;
  ResearchPlan get plan => widget.plan;
  bool checking = false;
  Future<void> _alert(bool enabled, String label, VoidCallback update) async {
    if (checking) return;
    if (!enabled || widget.demo) {
      update();
      return;
    }
    checking = true;
    try {
      final allowed = await ensureNotificationAccess(context, L10n.t(label));
      if (mounted && allowed) update();
    } finally {
      checking = false;
    }
  }

  Widget _toggle(
    String label,
    String hint,
    bool value,
    ValueChanged<bool> update, {
    String? id,
  }) => appOptionTile(
    key: ValueKey(id ?? label),
    contentPadding: EdgeInsets.zero,
    onTap: () => update(!value),
    // Keep both anchors fixed when an explanation wraps after a tab change.
    title: ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppOptionSpacing.height - 2 * AppOptionSpacing.vertical,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: AppLayout.listItemGap),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(L10n.t(label), style: _ExploreText.title),
                  _tileDetail(_explanation(hint)),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppOptionSpacing.gap),
          appSwitch(value: value, onChanged: update),
        ],
      ),
    ),
  );

  Widget _schedule(ReportSchedule schedule) {
    final kind = selected;
    void update(ReportSchedule v) => widget.onReport(kind, v);
    final days = DateFormat.E(L10n.intlLocale);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppLayout.listItemGap,
          runSpacing: AppLayout.listItemGap,
          children: [
            for (final weekly in [false, true])
              appChoiceChip(
                embedded: true,
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                key: ValueKey('repeat-$weekly'),
                label: Text(L10n.t(weekly ? 'reportWeekly' : 'callsdaily')),
                selected: weekly == (schedule.weekday != 0),
                onSelected: (on) {
                  if (on) {
                    update(
                      schedule.change(
                        weekday: weekly ? DateTime.now().weekday : 0,
                      ),
                    );
                  }
                },
              ),
          ],
        ),
        if (schedule.weekday != 0)
          Wrap(
            spacing: AppLayout.listItemGap,
            runSpacing: AppLayout.listItemGap,
            children: [
              for (int i = 1; i <= 7; i++)
                appChoiceChip(
                  embedded: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 6,
                  ),
                  key: ValueKey('report-day-$i'),
                  label: Text(days.format(DateTime(2024, 1, i))),
                  selected: schedule.weekday == i,
                  onSelected: (on) {
                    if (on) update(schedule.change(weekday: i));
                  },
                ),
            ],
          ),
        appOptionTile(
          key: ValueKey('report-time-${kind.name}'),
          title: SettingsLabel(
            L10n.t('reportTime'),
            detail: AppDateTime.timeOfDay(schedule.minute),
          ),
          contentPadding: EdgeInsets.zero,
          trailing: Icon(
            Icons.chevron_right,
            size: 18,
            color: AppColors.textSecondary,
          ),
          onTap: () async {
            final time = await showAppTimePicker(context, schedule.minute);
            if (mounted && time != null) {
              update(schedule.change(minute: time.hour * 60 + time.minute));
            }
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final kind = selected;
    final schedule = plan.schedule(kind);
    return ExpansionTile(
      minTileHeight: AppOptionSpacing.height,
      key: const ValueKey('refresh-reminders'),
      childrenPadding: const EdgeInsets.only(bottom: AppFormSpacing.action),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: _sectionHeading(
        Icons.notifications_none_rounded,
        L10n.t('researchOptions'),
      ),
      subtitle: _tileDetail(
        _explanation(widget.demo ? 'demoHint' : 'exploreAuto'),
      ),
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: EdgeInsets.zero,
      children: [
        _toggle(
          'autoFeeds',
          'feedFrequencyHint',
          !plan.paused,
          (v) => widget.onFeed(v, plan.hours, plan.alerts),
        ),
        if (!plan.paused) ...[
          Wrap(
            spacing: AppLayout.listItemGap,
            runSpacing: AppLayout.listItemGap,
            children: [
              for (final h in ResearchPlan.intervals)
                appChoiceChip(
                  key: ValueKey('feed-hours-$h'),
                  embedded: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 6,
                  ),
                  label: Text(h == 0 ? L10n.t('refreshOnOpen') : '$h h'),
                  selected: h == plan.hours,
                  onSelected: (_) => widget.onFeed(true, h, plan.alerts),
                ),
            ],
          ),
        ],
        _toggle(
          'feedAlerts',
          'feedAlertsHint',
          plan.alerts,
          (v) => _alert(
            v,
            'feedAlerts',
            () => widget.onFeed(!plan.paused, plan.hours, v),
          ),
        ),
        const AppDivider(height: 1),
        _gap,
        _sectionHeading(Icons.description_outlined, L10n.t('exploreReport')),
        _tileDetail(_explanation('reportScheduleFee')),
        _gap,
        _ExploreFilterTabs<ReportKind>(
          prefix: 'automation',
          options: ReportKind.values,
          value: kind,
          label: (v) => L10n.t(v.label),
          onChanged: (v) => setState(() => selected = v),
        ),
        _toggle('autoReport', kind.hint, schedule.enabled, (v) {
          if (v && !widget.demo && !widget.modelReady) {
            CenterToast.warning(context, L10n.t('selectTestedModel'));
            return;
          }
          widget.onReport(kind, schedule.change(enabled: v));
        }, id: 'auto-${kind.name}'),
        if (schedule.enabled) _schedule(schedule),
        _toggle(
          'reportAlert',
          'reportAlertHint',
          schedule.notify,
          (v) => _alert(
            v,
            'reportAlert',
            () => widget.onReport(kind, plan.schedule(kind).change(notify: v)),
          ),
          id: 'notify-${kind.name}',
        ),
      ],
    );
  }
}
