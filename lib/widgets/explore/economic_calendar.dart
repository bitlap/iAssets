part of 'explore_page.dart';

void _openCalendar(BuildContext context, ResearchDesk desk) {
  ResearchNavigation.of(context).push<void>(
    'bls-calendar',
    (_) => EconomicCalendarPage(EconomicCalendar(desk.archive.db)),
  );
}

class EconomicCalendarPage extends StatefulWidget {
  const EconomicCalendarPage(this.calendar, {super.key});
  final EconomicCalendar calendar;
  @override
  State<EconomicCalendarPage> createState() => _EconomicCalendarPageState();
}

class _EconomicCalendarPageState extends State<EconomicCalendarPage> {
  late Future<Schedule> schedule = widget.calendar.load();

  String _when(DateTime date) {
    final local = date.toLocal();
    final offset = local.timeZoneOffset.inMinutes;
    final h = offset.abs() ~/ 60;
    final m = offset.abs() % 60;
    final zone = offset == 0
        ? 'UTC'
        : 'UTC${offset < 0 ? '−' : '+'}$h${m == 0 ? '' : ':${m.toString().padLeft(2, '0')}'}';
    return '${DateFormat.MMMEd(L10n.intlLocale).add_jm().format(local)} · $zone';
  }

  Future<void> _subscribe() async {
    try {
      if (Platform.isIOS &&
          await launchUrl(
            EconomicCalendar.uri.replace(scheme: 'webcal'),
            mode: LaunchMode.externalApplication,
          )) {
        return;
      }
      if (await launchUrl(
        Uri.parse('https://www.bls.gov/help/hlpiCAL.htm'),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (mounted) CenterToast.error(context, L10n.t('operationUnknownError'));
  }

  @override
  Widget build(BuildContext context) => _frame(
    context,
    L10n.t('blsCalendar'),
    FutureBuilder<Schedule>(
      future: schedule,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: SearchLoadingIndicator());
        }
        final data = snapshot.data;
        final error = snapshot.error ?? data?.error;
        final now = widget.calendar.clock();
        final groups = <String, List<ReleaseDate>>{};
        for (final date in data?.dates ?? const <ReleaseDate>[]) {
          if (!date.time.isAfter(now)) continue;
          final month = DateFormat.yMMMM(L10n.intlLocale)
              .format(date.time.toLocal());
          (groups[month] ??= []).add(date);
        }
        final header = [
          _options([
            appOptionTile(
              leading: Icon(
                Icons.event_available_outlined,
                color: AppColors.accent,
                size: 20,
              ),
              title: Text(L10n.t('blsSubscribe'), style: _ExploreText.title),
              subtitle: _tileDetail(
                Text(L10n.t('blsLocal'), style: _ExploreText.detail),
              ),
              trailing: Icon(
                Icons.open_in_new,
                size: 18,
                color: AppColors.textSecondary,
              ),
              onTap: _subscribe,
            ),
          ]),
          if (error != null) ...[
            _gap,
            _options([
              appOptionTile(
                title: Text(
                  _problem(error, persistent: true),
                  style: _ExploreText.title,
                ),
                subtitle: data == null
                    ? null
                    : Text(
                        L10n.t('updatedLabel').replaceAll(
                          '{date}',
                          AppDateTime.timestamp(data.checked),
                        ),
                        style: _ExploreText.detail,
                      ),
                trailing: Icon(Icons.refresh, color: AppColors.accent),
                onTap: () => setState(() => schedule = widget.calendar.load()),
              ),
            ]),
          ],
        ];
        if (groups.isEmpty) {
          return _emptyResults(
            icon: Icons.event_outlined,
            title: L10n.t('profitNoData'),
            header: header,
          );
        }
        return ListView.builder(
          padding: _pagePadding,
          itemCount: groups.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) return Column(children: header);
            final month = groups.keys.elementAt(index - 1);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _gap,
                _sectionHeading(Icons.calendar_month_outlined, month),
                _gap,
                _options([
                  for (final date in groups[month]!)
                    appOptionTile(
                      title: Text(
                        L10n.t('bls${date.code}'),
                        style: _ExploreText.title,
                      ),
                      subtitle: _tileDetail(
                        Text(_when(date.time), style: _ExploreText.detail),
                      ),
                      trailing: Text(
                        date.code,
                        style: _ExploreText.title.copyWith(
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                ]),
              ],
            );
          },
        );
      },
    ),
  );
}
