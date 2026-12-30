part of 'explore_page.dart';

String _revision(int version) => '${L10n.t("versionLabel")} ${_count(version)}';

String _noteStatus(ResearchNote note) =>
    "${L10n.t('noteMemory')} · ${L10n.t(note.remember ? 'activityEnabled' : 'activityDisabled')}";

Widget _noteTile(
  ResearchNote note,
  VoidCallback open, {
  required bool origin,
  int? version,
}) => appOptionTile(
  key: ValueKey('note-${note.id}'),
  title: SensitiveText(
    note.text,
    style: _ExploreText.title,
    maxLines: 3,
    overflow: TextOverflow.ellipsis,
  ),
  subtitle: _tileDetail(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppLayout.listItemGap,
      children: [
        Text(
          [
            if (origin) L10n.t("noteOrigin"),
            _noteStatus(note),
            if (version != null && version != note.revision)
              '${_revision(version)} → ${_revision(note.revision)}',
          ].join(' · '),
          style: _ExploreText.detail,
        ),
        Text(AppDateTime.timestamp(note.created), style: _ExploreText.detail),
      ],
    ),
  ),
  trailing: _disclosure,
  onTap: open,
);

Future<bool> _openNote(
  BuildContext context,
  ResearchDesk desk,
  ResearchNote note, {
  required _ReportNotebook book,
  bool editable = false,
}) async =>
    await ResearchNavigation.of(context).push<bool>((
      'note',
      desk,
      book.read().id,
      note.id,
    ), (_) => _NoteDetails(desk, note, editable, book)) ??
    false;

class _NoteDetails extends StatefulWidget {
  const _NoteDetails(this.desk, this.note, this.editable, this.book);
  final _ReportNotebook book;
  final ResearchDesk desk;
  final ResearchNote note;
  final bool editable;
  @override
  State<_NoteDetails> createState() => _NoteDetailsState();
}

class _NoteDetailsState extends State<_NoteDetails>
    with _ReportReader<_NoteDetails> {
  @override
  ResearchAgent get agent => widget.book.read();
  @override
  _ReportNotebook get notebook => widget.book;
  @override
  ResearchDesk get desk => widget.desk;

  @override
  Widget build(BuildContext context) => _HeadlinePage(
    desk,
    L10n.t('exploreNotes'),
    ListenableBuilder(
      listenable: desk,
      builder: (_, _) {
        final note =
            agent.notes.where((n) => n.id == widget.note.id).firstOrNull ??
            widget.note;
        final reports = journal.reportsFor(note);
        final sources = <(Uri, String), PublicEvidence>{};
        for (final report in reports) {
          for (final item in report.citations) {
            sources.putIfAbsent((item.source, item.fact), () => item);
          }
        }
        final items = sources.values.toList();
        final panel = DetailPanel(
          children: [
            SensitiveText(note.text, style: _ExploreText.body),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppLayout.listItemGap,
              children: [
                Text(
                  '${_revision(note.revision)} · ${_noteStatus(note)}',
                  style: _ExploreText.detail,
                ),
                Text(
                  AppDateTime.timestamp(note.created),
                  style: _ExploreText.detail,
                ),
              ],
            ),
          ],
        );
        final heading = _sectionHeading(
          Icons.auto_awesome,
          L10n.t('exploreReport'),
          subtitle: reports.isEmpty ? null : _sectionTotal(reports.length),
        );
        if (reports.isEmpty) {
          return _emptyResults(
            icon: Icons.description_outlined,
            title: L10n.t('profitNoData'),
            header: [panel, _gap, heading],
          );
        }
        final sourceStart = reports.length + 2;
        return ListView.separated(
          padding: _pagePadding,
          itemCount: sourceStart + (items.isEmpty ? 0 : items.length + 1),
          separatorBuilder: (_, _) => _gap,
          itemBuilder: (_, index) {
            if (index == 0) return panel;
            if (index == 1) return heading;
            if (index == sourceStart) {
              return _sectionHeading(
                Icons.rss_feed,
                L10n.t('exploreFeed'),
                subtitle: _sectionTotal(items.length),
              );
            }
            if (index > sourceStart) {
              return _options([_row(items[index - sourceStart - 1])]);
            }
            final report = reports[index - 2];
            return _options([
              _reportTile(
                desk,
                report,
                key: ValueKey('note-report-${report.key}'),
                scope: scopeName(report),
                current: ResearchNavigation.of(context)
                    .contains(_reportDestination(desk, agent.id, report)),
                details: [
                  if (report.key == note.origin) L10n.t('noteOrigin'),
                  if (report.noteVersions[note.id] case final int version)
                    _revision(version),
                ],
                onTap: () => _report(report, fromNote: true),
              ),
            ]);
          },
        );
      },
    ),
    actions: widget.editable
        ? [
            IconButton(
              key: const ValueKey('edit-note'),
              tooltip: L10n.t('activityEdit'),
              color: AppColors.accent,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.pop(context, true),
            ),
          ]
        : null,
  );
}
