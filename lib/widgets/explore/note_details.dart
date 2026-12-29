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
    Text(
      [
        AppDateTime.timestamp(note.created),
        if (origin) L10n.t("noteOrigin"),
        _noteStatus(note),
        if (version != null && version != note.revision)
          '${_revision(version)} → ${_revision(note.revision)}',
      ].join('  ·  '),
      style: _ExploreText.detail,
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
            Text(
              '${AppDateTime.timestamp(note.created)} · ${_revision(note.revision)}',
              style: _ExploreText.detail,
            ),
            Text(_noteStatus(note), style: _ExploreText.detail),
            SensitiveText(note.text, style: _ExploreText.body),
          ],
        );
        final heading = _heading(
          Icons.auto_awesome,
          'exploreReport',
          reports.length,
        );
        if (reports.isEmpty) {
          return _emptyResults(
            icon: Icons.description_outlined,
            title: L10n.t('profitNoData'),
            header: [panel, heading],
          );
        }
        return ListView.builder(
          padding: _pagePadding,
          itemCount: 3 + reports.length + items.length,
          itemBuilder: (_, index) {
            if (index == 0) return panel;
            if (index == 1) return heading;
            if (index < reports.length + 2) {
              final report = reports[index - 2];
              final current = ResearchNavigation.of(context)
                  .contains(_reportDestination(desk, agent.id, report));
              return Padding(
                padding: const EdgeInsets.only(bottom: AppLayout.sectionGap),
                child: _options([
                  appOptionTile(
                    key: ValueKey(
                      'note-report-${report.time.microsecondsSinceEpoch}',
                    ),
                    title: report.claims.isEmpty
                        ? Text(scopeName(report), style: _ExploreText.title)
                        : _ReadingText(
                            desk,
                            report.claims.first.text,
                            maxLines: 3,
                            style: _ExploreText.title,
                          ),
                    subtitle: _tileDetail(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppLayout.listItemGap,
                        children: [
                          Text(
                            [
                              if (current) L10n.t('currentReport'),
                              if (report.key == note.origin)
                                L10n.t('noteOrigin'),
                              if (report.noteVersions[note.id]
                                  case final int version)
                                _revision(version),
                            ].join(' · '),
                            style: current
                                ? _ExploreText.detail.copyWith(
                                    color: AppColors.accent,
                                  )
                                : _ExploreText.detail,
                          ),
                          Text(
                            '${AppDateTime.timestamp(report.time)} · ${_modelName(report)}',
                            style: _ExploreText.detail,
                          ),
                        ],
                      ),
                    ),
                    trailing: current
                        ? Icon(
                            Icons.arrow_back_rounded,
                            size: 18,
                            color: AppColors.accent,
                          )
                        : _disclosure,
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
              padding: const EdgeInsets.only(bottom: AppLayout.sectionGap),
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
              color: AppColors.accent,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.pop(context, true),
            ),
          ]
        : null,
  );

  Widget _heading(IconData icon, String key, int count) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppLayout.sectionGap),
    child: _sectionHeading(icon, _countLabel(key, count)),
  );
}
