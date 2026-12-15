import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../services/deposit_reminders.dart';
import '../../utils/center_toast.dart';
import '../../utils/currency_util.dart';
import '../common/action_sheet.dart';
import '../common/app_colors.dart';
import '../common/app_menu_selection.dart';
import '../common/app_option_tile.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';
import 'asset_style.dart';

String _day(DateTime d) => DateFormat.yMd(L10n.intlLocale).format(d);
String _name(TimeDeposit d) => d.name.isEmpty ? L10n.t('timeDeposit') : d.name;
String _lead(int days) => days == 0
    ? L10n.t('activityDisabled')
    : CurrencyUtil.formatDecimal(days.toDouble(), digits: 0);
String _time(BuildContext context, int minutes) =>
    TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context);
const _gap = SizedBox(height: AppLayout.sectionGap);
Widget _card(List<Widget> children) => Container(
  decoration: BoxDecoration(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(AppLayout.cardRadius),
    border: Border.fromBorderSide(AppDivider.side),
  ),
  padding: const EdgeInsets.symmetric(horizontal: 12),
  child: AppOptionList(children: children),
);
Widget _toggle(bool value, ValueChanged<bool>? change) => Switch.adaptive(
  value: value,
  activeTrackColor: AppColors.primaryButton,
  onChanged: change,
);
Widget _item(
  IconData icon,
  String title, {
  String? value,
  String? subtitle,
  Color? color,
  Widget? control,
  VoidCallback? tap,
  Key? key,
}) {
  final c = color ?? AppColors.accent;
  return InkWell(
    key: key,
    onTap: tap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: c.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 18, color: c),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyles.bodyMedium),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle, style: TextStyles.bodySmall),
                ],
              ],
            ),
          ),
          if (control != null)
            control
          else ...[
            if (value != null)
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: Text(
                    value,
                    style: TextStyles.body13Grey,
                    textAlign: TextAlign.end,
                  ),
                ),
              ),
            if (tap != null)
              Icon(
                Icons.chevron_right,
                color: AppColors.textSecondary,
                size: 18,
              ),
          ],
        ],
      ),
    ),
  );
}

Future<int?> _chooseLead(BuildContext context, int selected) =>
    showAppBottomSheet<int>(
      context: context,
      builder: (ctx) => AppActionSheet(
        title: L10n.t('reminderLead'),
        child: AppOptionList(
          children: [
            for (final d in [0, 1, 3, 7, 14, 30])
              InkWell(
                onTap: () => Navigator.pop(ctx, d),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: AppMenuSelection(
                    selected: d == selected,
                    child: Text(_lead(d), style: TextStyles.bodyMedium),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
List<Widget> _rules(
  BuildContext context,
  ReminderRule rule,
  ValueChanged<ReminderRule> change,
) => [
  _item(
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
  _item(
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
            title: L10n.t('reminderTitle'),
            subtitle: '${_name(deposit)} · ${_day(deposit.endDate)}',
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
              children: [
                AppOptionList(
                  children: [
                    for (final (i, label) in labels.indexed)
                      InkWell(
                        key: ValueKey('reminder-option-$i'),
                        onTap: () => update(() => selected = i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: AppMenuSelection(
                            selected: selected == i,
                            child: Text(
                              L10n.t(label),
                              style: TextStyles.bodyMedium.copyWith(
                                color: selected == i ? AppColors.accent : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (selected == 1) ...[
                  _gap,
                  _card(_rules(ctx, rule, (r) => update(() => rule = r))),
                ],
                _gap,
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
                      return Text(
                        times.isEmpty
                            ? L10n.t('reminderEmpty')
                            : times
                                  .map(
                                    (a) =>
                                        '${_day(a.time)} ${_time(context, preview.minutes)}',
                                  )
                                  .join(' · '),
                        style: TextStyles.bodySmall,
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
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const ReminderPage()));
    }
  } catch (error) {
    if (context.mounted) CenterToast.failure(context, error);
  }
}

class ReminderPage extends StatefulWidget {
  const ReminderPage({super.key});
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
      final assets = await DepositReminders.pendingDeposits();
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
        child: failed
            ? Center(
                child: TextButton(
                  onPressed: _load,
                  child: Text(L10n.t('activityRetry')),
                ),
              )
            : s == null
            ? const Center(child: CircularProgressIndicator())
            : AbsorbPointer(
                absorbing: busy,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                  children: [
                    _card([
                      _item(
                        Icons.notifications_none,
                        L10n.t('reminderTitle'),
                        control: _toggle(
                          s.enabled,
                          (v) => _save((s) => s.enabled = v),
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
                        onPressed: () async {
                          try {
                            await DepositReminders.channel.invokeMethod<bool>(
                              'settings',
                            );
                          } catch (error) {
                            if (context.mounted) {
                              CenterToast.failure(context, error);
                            }
                          }
                        },
                        child: Text(L10n.t('reminderAllow')),
                      ),
                    if (active) ...[
                      _heading(Icons.schedule, L10n.t('reminderTime')),
                      _card([
                        ..._rules(
                          context,
                          s.rule,
                          (r) => _save((v) => v.rule = r),
                        ),
                        _item(
                          Icons.schedule,
                          L10n.t('reminderTime'),
                          value: _time(context, s.minutes),
                          color: Colors.deepPurpleAccent,
                          tap: () async {
                            final time = await showTimePicker(
                              context: context,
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
                        _item(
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
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            L10n.t('reminderEmpty'),
                            style: TextStyles.body13Grey,
                            textAlign: TextAlign.center,
                          ),
                        )
                      else
                        _card([
                          for (final a in first.values)
                            _item(
                              Icons.savings_outlined,
                              _name(a.deposit),
                              color: AssetStyle.deposit,
                              subtitle: L10n.t(
                                'depositMaturityDate',
                              ).replaceAll('{date}', _day(a.deposit.endDate)),
                              value:
                                  '${_day(a.time)} ${_time(context, s.minutes)}',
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
                        child: _item(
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
                            _time(context, s.minutes),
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
