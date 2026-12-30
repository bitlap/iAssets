import '../../utils/date_time_util.dart';
import '../common/dialog_utils.dart';
import '../common/app_option_tile.dart';
import '../common/scroll_edges.dart';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../services/settings_service.dart';
import '../../utils/center_toast.dart';
import '../../utils/market_hours.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/market_time_display.dart';
import '../common/settings_expansion_card.dart';

class MarketHoursPage extends StatelessWidget {
  const MarketHoursPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      centerTitle: true,
      title: Text(L10n.t('marketHours'), style: TextStyles.appBarTitle),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "${L10n.t('marketHoursHint')}\n${L10n.t('marketCalendarHint')}",
              style: TextStyles.body13Grey,
            ),
            for (final zone in MarketHours.presets.keys) ...[
              const SizedBox(height: 12),
              ValueListenableBuilder<int>(
                valueListenable: MarketHours.revision,
                builder: (_, _, _) =>
                    _MarketEditor(zone, key: ValueKey(MarketHours.get(zone))),
              ),
            ],
          ],
        ),
      ).withScrollEdges(),
    ),
  );
}

class _MarketEditor extends StatefulWidget {
  const _MarketEditor(this.zone, {super.key});
  final String zone;
  @override
  State<_MarketEditor> createState() => _MarketEditorState();
}

class _MarketEditorState extends State<_MarketEditor> {
  late Hours draft = MarketHours.get(widget.zone);
  bool saving = false;
  Future<void> _save() async {
    setState(() => saving = true);
    final page = Scaffold.of(context);
    try {
      await SettingsService.setMarketHours(widget.zone, draft);
      if (page.mounted) CenterToast.saved(page.context);
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _time(bool opening) {
    final value = opening ? draft.open : draft.close;
    return appOptionTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      enabled: !saving,
      title: SettingsLabel(
        L10n.t(opening ? 'marketOpenTime' : 'marketCloseTime'),
        detail: AppDateTime.timeOfDay(value),
      ),
      trailing: Icon(
        Icons.chevron_right,
        size: 18,
        color: AppColors.textSecondary,
      ),
      onTap: saving
          ? null
          : () async {
              final time = await showAppTimePicker(context, value);
              if (!mounted || time == null) return;
              final minutes = time.hour * 60 + time.minute;
              setState(
                () => draft = opening
                    ? (open: minutes, close: draft.close)
                    : (open: draft.open, close: minutes),
              );
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final preset = MarketHours.presets[widget.zone]!;
    final valid = MarketHours.valid(draft);
    final instant = DateTime.now();
    return SettingsExpansionCard(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsLabel(
            L10n.t(preset.label),
            detail: MarketTimeDisplay.range(draft),
            detailDirection: TextDirection.ltr,
          ),
          const SizedBox(height: 4),
          Text(
            MarketTimeDisplay.exchange(widget.zone, instant),
            style: TextStyles.body13Grey,
          ),
        ],
      ),
      children: [
        Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.border),
        _time(true),
        Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.border),
        _time(false),
        if (valid)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 12),
                MarketTimeRow(
                  L10n.t('marketDeviceTime'),
                  MarketTimeDisplay.offset(instant.timeZoneOffset),
                ),
                const SizedBox(height: 4),
                Text(
                  MarketTimeDisplay.preview(widget.zone, draft, instant),
                  style: TextStyles.body13Bold,
                  textDirection: TextDirection.ltr,
                ),
              ],
            ),
          ),
        if (!valid)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              L10n.t('marketHoursInvalid'),
              style: TextStyles.body13.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: actionButtonRow(
            cancelText: L10n.t('marketHoursReset'),
            onCancel: saving || draft == preset.hours
                ? null
                : () => setState(() => draft = preset.hours),
            confirmText: L10n.t('btnSave'),
            onConfirm: saving || !valid || draft == MarketHours.get(widget.zone)
                ? null
                : _save,
          ),
        ),
      ],
    );
  }
}
