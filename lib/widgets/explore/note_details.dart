part of 'explore_page.dart';

String _revision(int version) => '${L10n.t("versionLabel")} ${_count(version)}';

Widget _noteTile(
  ResearchNote note,
  VoidCallback open, {
  int? count,
  int? version,
}) => appOptionTile(
  key: ValueKey('note-${note.id}'),
  title: SensitiveText(
    note.text,
    style: TextStyles.bodyMedium,
    maxLines: 3,
    overflow: TextOverflow.ellipsis,
  ),
  subtitle: Text(
    [
      AppDateTime.timestamp(note.created),
      if (count != null) '${L10n.t("exploreReport")} · ${_count(count)}',
      if (version != null && version != note.revision)
        '${_revision(version)} → ${_revision(note.revision)}',
    ].join('  ·  '),
    style: TextStyles.body13Grey,
  ),
  trailing: const Icon(Icons.chevron_right),
  onTap: open,
);

Future<bool> _openNote(
  BuildContext context,
  ResearchAgent agent,
  ResearchDesk desk,
  ResearchNote note, {
  bool editable = false,
}) async =>
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _NoteDetails(agent, desk, note, editable),
      ),
    ) ??
    false;

class _NoteDetails extends StatefulWidget {
  const _NoteDetails(this.agent, this.desk, this.note, this.editable);
  final ResearchAgent agent;
  final ResearchDesk desk;
  final ResearchNote note;
  final bool editable;
  @override
  State<_NoteDetails> createState() => _NoteDetailsState();
}

class _NoteDetailsState extends State<_NoteDetails>
    with _ReportReader<_NoteDetails> {
  @override
  ResearchAgent get agent => widget.agent;
  @override
  ResearchDesk get desk => widget.desk;

  @override
  Widget build(BuildContext context) => _frame(
    context,
    L10n.t('exploreNotes'),
    ListenableBuilder(
      listenable: desk,
      builder: (_, _) {
        final note = widget.note;
        final reports = journal.reportsFor(note);
        final sources = <(Uri, String), PublicEvidence>{};
        for (final report in reports) {
          for (final item in report.citations) {
            sources.putIfAbsent((item.source, item.fact), () => item);
          }
        }
        final items = sources.values.toList();
        return ListView.builder(
          padding: _pagePadding,
          itemCount:
              2 + reports.length + (items.isEmpty ? 1 : items.length + 1),
          itemBuilder: (_, index) {
            if (index == 0) {
              return DetailPanel(
                children: [
                  Text(
                    '${AppDateTime.timestamp(note.created)} · ${_revision(note.revision)}',
                    style: TextStyles.body13Grey,
                  ),
                  SensitiveText(note.text, style: TextStyles.bodyRegular),
                ],
              );
            }
            if (index == 1) {
              return _heading(
                Icons.auto_awesome,
                'exploreReport',
                reports.length,
              );
            }
            if (items.isEmpty && reports.isEmpty) {
              return Text(L10n.t('profitNoData'), style: TextStyles.body13Grey);
            }
            if (index < reports.length + 2) {
              final report = reports[index - 2];
              return Padding(
                padding: const EdgeInsets.only(bottom: AppLayout.listItemGap),
                child: _options([
                  appOptionTile(
                    key: ValueKey(
                      'note-report-${report.time.microsecondsSinceEpoch}',
                    ),
                    title: Text(
                      report.claims.firstOrNull?.text ?? scopeName(report),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyles.bodyMedium,
                    ),
                    subtitle: Text(
                      [
                        AppDateTime.timestamp(report.time),
                        _modelName(report),
                        _revision(report.noteVersions[note.id]!),
                      ].join(' · '),
                      style: TextStyles.body13Grey,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _report(report, fromNote: true),
                  ),
                ]),
              );
            }
            final offset = index - reports.length - 2;
            if (offset == 0) {
              return _heading(Icons.rss_feed, 'exploreFeed', items.length);
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: AppLayout.listItemGap),
              child: _options([_row(items[offset - 1])]),
            );
          },
        );
      },
    ),
    actions: widget.editable
        ? [
            IconButton(
              key: const ValueKey('edit-note'),
              tooltip: L10n.t('activityEdit'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.pop(context, true),
            ),
          ]
        : null,
  );

  Widget _heading(IconData icon, String key, int count) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppLayout.sectionGap),
    child: _sectionHeading(icon, '${L10n.t(key)} · ${_count(count)}'),
  );
}
