import '../common/data_load_status.dart';

import 'package:material_ui/material_ui.dart';

import '../../utils/date_time_util.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../services/deposit_reminders.dart';
import '../../utils/center_toast.dart';
import '../../utils/currency_util.dart';
import '../common/empty_state_widget.dart';
import '../common/action_sheet.dart';
import '../common/app_colors.dart';
import '../common/app_menu_selection.dart';
import '../common/detail_panel.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';
import 'asset_style.dart';

String _name(TimeDeposit d) => d.name.isEmpty ? L10n.t('timeDeposit') : d.name;
String _lead(int days) => days == 0
    ? L10n.t('activityDisabled')
    : CurrencyUtil.formatDecimal(days.toDouble(), digits: 0);
const _gap = SizedBox(height: AppLayout.sectionGap);
Widget _toggle(bool value, ValueChanged<bool>? change) => Switch.adaptive(
  value: value,
  activeTrackColor: AppColors.primaryButton,
  onChanged: change,
);
Widget _choice(String label, bool selected, VoidCallback select, {Key? key}) =>
    InkWell(
      key: key,
      onTap: select,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppLayout.sectionGap),
          child: AppMenuSelection(
            selected: selected,
            child: Text(
              label,
              style: TextStyles.bodyMedium.copyWith(
                color: selected ? AppColors.accent : null,
              ),
            ),
          ),
        ),
      ),
    );

Future<int?> _chooseLead(BuildContext context, int selected) =>
    showAppBottomSheet<int>(
      context: context,
      builder: (ctx) => AppActionSheet(
        detail: true,
        title: L10n.t('reminderLead'),
        child: DetailPanel.options([
          for (final d in [0, 1, 3, 7, 14, 30])
            _choice(_lead(d), d == selected, () => Navigator.pop(ctx, d)),
        ]),
      ),
    );
List<Widget> _rules(
  BuildContext context,
  ReminderRule rule,
  ValueChanged<ReminderRule> change,
) => [
  detailOption(
    Icons.event_outlined,
    L10n.t('reminderLead'),
    value: _lead(rule.days),
    tap: () async {
      final d = await _chooseLead(context, rule.days);
      if (d != null && context.mounted) {
        change((days: d, sameDay: d == 0 || rule.sameDay));
      }
    },
  ),
  detailOption(
    Icons.today_outlined,
    L10n.t('reminderDay'),
    color: Colors.teal,
    control: _toggle(
      rule.sameDay,
      rule.days == 0 ? null : (v) => change((days: rule.days, sameDay: v)),
    ),
  ),
];

Future<void> showDepositReminder(
  BuildContext context,
  TimeDeposit deposit,
) async {
  try {
    final service = DepositReminders.instance;
    final settings = await service.read();
    final enabled = settings.enabled && await service.allowed();
    if (!context.mounted) return;
    final original = settings.overrides.containsKey(deposit.id)
        ? (settings.overrides[deposit.id] == null ? 2 : 1)
        : 0;
    var selected = original;
    var rule = settings.overrides[deposit.id] ?? settings.rule;
    final initial = rule;
    final saved = await showAppBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final labels = ['reminderFollow', 'marketCustom', 'reminderOff'];
          final changed =
              selected != original || (selected == 1 && rule != initial);
          return AppActionSheet(
            detail: true,
            title: L10n.t('reminderTitle'),
            subtitle:
                '${_name(deposit)} · ${AppDateTime.date(deposit.endDate)}',
            footer: confirmButton(
              text: L10n.t('btnSave'),
              bgColor: AppColors.primaryButton,
              onTap: !changed
                  ? null
                  : () async {
                      try {
                        final fresh = await service.read();
                        if (selected == 0) {
                          fresh.overrides.remove(deposit.id);
                        } else {
                          fresh.overrides[deposit.id] = selected == 1
                              ? rule
                              : null;
                        }
                        await service.save(fresh);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (error) {
                        if (ctx.mounted) CenterToast.failure(ctx, error);
                      }
                    },
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: AppLayout.sectionGap,
              children: [
                DetailPanel.options([
                  for (final (i, label) in labels.indexed)
                    _choice(
                      L10n.t(label),
                      selected == i,
                      () => update(() => selected = i),
                      key: ValueKey('reminder-option-$i'),
                    ),
                ]),
                if (selected == 1)
                  DetailPanel.options(
                    _rules(ctx, rule, (r) => update(() => rule = r)),
                  ),
                if (!enabled)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(
                      '${L10n.t('reminderTitle')} · ${L10n.t('activityDisabled')} ›',
                    ),
                  )
                else if (selected != 2)
                  Builder(
                    builder: (context) {
                      final preview = settings.copy();
                      if (selected == 0) {
                        preview.overrides.remove(deposit.id);
                      } else {
                        preview.overrides[deposit.id] = rule;
                      }
                      final times = preview.alerts([deposit], DateTime.now());
                      return DetailNote(
                        times.isEmpty
                            ? L10n.t('reminderEmpty')
                            : times
                                  .map(
                                    (a) =>
                                        '${AppDateTime.date(a.time)} ${AppDateTime.timeOfDay(preview.minutes)}',
                                  )
                                  .join(' · '),
                      );
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
    if (!context.mounted) return;
    if (saved == true) CenterToast.saved(context);
    if (saved == false) {
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const ReminderPage()));
    }
  } catch (error) {
    if (context.mounted) CenterToast.failure(context, error);
  }
}

class ReminderPage extends StatefulWidget {
  const ReminderPage({
    super.key,
    this.loadDeposits = DepositReminders.pendingDeposits,
  });
  final Future<List<TimeDeposit>> Function() loadDeposits;
  @override
  State<ReminderPage> createState() => _ReminderPageState();
}

class _ReminderPageState extends State<ReminderPage>
    with WidgetsBindingObserver {
  final service = DepositReminders.instance;
  ReminderSettings? settings;
  bool authorized = false, busy = false, failed = false;
  List<TimeDeposit> deposits = [];
  int generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) _load();
  }

  Future<void> _load() async {
    final token = ++generation;
    try {
      final value = await service.read();
      final allowed = await service.allowed();
      final assets = await widget.loadDeposits();
      if (mounted && token == generation) {
        setState(() {
          settings = value;
          authorized = allowed;
          deposits = assets;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted && token == generation) setState(() => failed = true);
    }
  }

  Future<void> _save(void Function(ReminderSettings) change) async {
    if (busy) return;
    final updated = settings!.copy();
    change(updated);
    if (updated.encode() == settings!.encode()) return;
    setState(() => busy = true);
    try {
      if (updated.enabled &&
          !await service.allowed() &&
          !await service.allowed(request: true)) {
        if (mounted) {
          setState(() {
            authorized = false;
            denied = true;
          });
        }
        return;
      }
      await service.save(updated);
      if (mounted) {
        setState(() {
          settings = updated;
          authorized = updated.enabled;
          denied = false;
        });
        CenterToast.saved(context);
      }
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openNotificationSettings() async {
    try {
      await DepositReminders.channel.invokeMethod<bool>('settings');
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    }
  }

  bool denied = false;
  Widget _heading(IconData icon, String title) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Row(
      children: [
        Icon(icon, color: AppColors.accent, size: 16),
        const SizedBox(width: 6),
        Expanded(child: Text(title, style: TextStyles.body13Bold)),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final s = settings;
    final alerts = s?.alerts(deposits, DateTime.now()) ?? [];
    final first = <String, MaturityAlert>{};
    for (final a in alerts) {
      first.putIfAbsent(a.deposit.id, () => a);
    }
    final active = s != null && s.enabled && authorized;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(color: AppColors.textPrimary),
        centerTitle: true,
        title: Text(L10n.t('reminderTitle'), style: TextStyles.appBarTitle),
      ),
      body: SafeArea(
        child: failed && s == null
            ? Center(
                child: TextButton(
                  onPressed: _load,
                  child: Text(L10n.t('activityRetry')),
                ),
              )
            : s == null
            ? const Center(child: DataLoadStatus())
            : AbsorbPointer(
                absorbing: busy,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                  children: [
                    if (failed)
                      Center(
                        child: TextButton(
                          onPressed: _load,
                          child: Text(L10n.t('activityRetry')),
                        ),
                      ),
                    DetailPanel.options([
                      detailOption(
                        Icons.notifications_none,
                        L10n.t('reminderTitle'),
                        control: _toggle(
                          active,
                          (v) => s.enabled && !authorized
                              ? _openNotificationSettings()
                              : _save((s) => s.enabled = v),
                        ),
                      ),
                    ]),
                    _gap,
                    Text(
                      L10n.t('reminderPrivacy'),
                      style: TextStyles.bodySmall,
                    ),
                    if (!authorized && (denied || s.enabled))
                      TextButton(
                        onPressed: _openNotificationSettings,
                        child: Text(L10n.t('reminderAllow')),
                      ),
                    if (active) ...[
                      _heading(Icons.schedule, L10n.t('reminderTime')),
                      DetailPanel.options([
                        ..._rules(
                          context,
                          s.rule,
                          (r) => _save((v) => v.rule = r),
                        ),
                        detailOption(
                          Icons.schedule,
                          L10n.t('reminderTime'),
                          value: AppDateTime.timeOfDay(s.minutes),
                          color: Colors.deepPurpleAccent,
                          tap: () async {
                            final time = await showTimePicker(
                              context: context,
                              builder: (context, child) => MediaQuery(
                                data: MediaQuery.of(context).copyWith(
                                  alwaysUse24HourFormat:
                                      AppDateTime.uses24HourFormat,
                                ),
                                child: child!,
                              ),
                              initialTime: TimeOfDay(
                                hour: s.minutes ~/ 60,
                                minute: s.minutes % 60,
                              ),
                            );
                            if (time != null && mounted) {
                              _save(
                                (v) => v.minutes = time.hour * 60 + time.minute,
                              );
                            }
                          },
                        ),
                        detailOption(
                          Icons.autorenew,
                          L10n.t('reminderRenew'),
                          color: AssetStyle.deposit,
                          control: _toggle(
                            s.includeRenewals,
                            (v) => _save((s) => s.includeRenewals = v),
                          ),
                        ),
                      ]),
                      _heading(
                        Icons.notifications_active_outlined,
                        L10n.t('reminderUpcoming'),
                      ),
                      if (first.isEmpty)
                        EmptyStateWidget(
                          icon: Icons.notifications_none_outlined,
                          title: L10n.t('reminderEmpty'),
                        )
                      else
                        DetailPanel.options([
                          for (final a in first.values)
                            detailOption(
                              Icons.savings_outlined,
                              _name(a.deposit),
                              color: AssetStyle.deposit,
                              subtitle: L10n.t('depositMaturityDate')
                                  .replaceAll(
                                    '{date}',
                                    AppDateTime.date(a.deposit.endDate),
                                  ),
                              value:
                                  '${AppDateTime.date(a.time)} ${AppDateTime.timeOfDay(s.minutes)}',
                              tap: () async {
                                await showDepositReminder(context, a.deposit);
                                if (mounted) _load();
                              },
                            ),
                        ]),
                      _heading(Icons.lock_outline, L10n.t('reminderPreview')),
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: detailOption(
                          Icons.notifications_outlined,
                          'iAssets',
                          subtitle: DepositReminders.message(
                            alerts.isEmpty
                                ? [DateTime.now()]
                                : alerts
                                      .takeWhile(
                                        (a) => a.time == alerts.first.time,
                                      )
                                      .map((a) => a.deposit.endDate),
                          ),
                          control: Text(
                            AppDateTime.timeOfDay(s.minutes),
                            style: TextStyles.caption,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
