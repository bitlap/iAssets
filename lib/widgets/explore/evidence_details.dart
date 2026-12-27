part of 'explore_page.dart';

Widget _publishedAt(PublicEvidence event) =>
    Text(AppDateTime.timestamp(event.publishedAt), style: _ExploreText.detail);

String? _relatedReports(int? count) => count != null && count > 0
    ? '${L10n.t("relatedReports")} · ${_count(count)}'
    : null;

mixin _EvidenceDetails<T extends StatefulWidget> on State<T>, _ReportReader<T> {
  Future<void> _showEvidence(PublicEvidence event) async {
    try {
      final versions = desk.transient
          ? const <MemoryEntry>[]
          : await desk.archive.versions(agent.id, event.id);
      // Demos have no SQLite archive. Keep the tapped headline available if
      // the archive was cleared while its list was still on screen.
      final rows = versions.isNotEmpty
          ? versions
          : <MemoryEntry>[
              (
                event: event,
                body: journal.excerpts[event.id] ?? '',
                sequence: 0,
                corrected: journal.changes.contains(event.id),
              ),
            ];
      if (!mounted) return;
      var filter = _ReportType.all;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (ctx) => _frame(
            ctx,
            L10n.t('exploreNews'),
            ListenableBuilder(
              listenable: desk,
              builder: (_, _) => StatefulBuilder(
                builder: (_, rebuild) => _evidenceDetails(
                  event.id,
                  rows,
                  filter,
                  (value) => rebuild(() => filter = value),
                ),
              ),
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    }
  }

  Widget _evidenceDetails(
    String id,
    List<MemoryEntry> versions,
    _ReportType filter,
    ValueChanged<_ReportType> onChanged,
  ) {
    final all = journal.citationsFor(id).toList();
    final links = filter == _ReportType.all
        ? all
        : all.where((link) => filter.matches(link.report)).toList();
    final revisions = {
      for (final (i, row) in versions.indexed) row.event: versions.length - i,
    };
    Widget article(MemoryEntry row) {
      final publisher = FeedRights.values
          .where((p) => p.includes(row.event.source))
          .firstOrNull;
      return DetailPanel(
        children: [
          Text(
            [
              if (versions.length > 1) 'v${revisions[row.event]}',
              L10n.t(row.event.branch.label),
            ].join(' · '),
            style: _ExploreText.detail,
          ),
          _sectionHeading(Icons.article_outlined, row.event.fact),
          if (row.body.isNotEmpty)
            SelectableText(row.body, style: _ExploreText.body),
          if (publisher != null)
            Text(
              publisher == FeedRights.ogl
                  ? '${publisher.credit} · ${FeedRights.notice}'
                  : publisher.credit,
              style: _ExploreText.detail,
            ),
          TextButton.icon(
            onPressed: () => _open(row.event),
            icon: Icon(
              preview ? Icons.article_outlined : Icons.open_in_new,
              size: 17,
            ),
            label: Text(
              preview ? L10n.t("demoResearch") : row.event.source.host,
            ),
          ),
          _publishedAt(row.event),
        ],
      );
    }

    final heading = [
      _sectionHeading(
        Icons.link,
        _relatedReports(links.length) ?? L10n.t('relatedReports'),
      ),
      if (all.isNotEmpty) ...[
        _gap,
        _reportTypeFilter(
          selected: filter,
          total: all.length,
          combined: all.where((link) => link.report.isCombined).length,
          onChanged: onChanged,
        ),
      ],
    ];
    if (links.isEmpty) {
      final keepRevisionsBelow = all.isNotEmpty && versions.length > 1;
      return _emptyResults(
        icon: Icons.description_outlined,
        title: L10n.t('profitNoData'),
        header: [
          for (final row
              in keepRevisionsBelow ? versions.take(1) : versions) ...[
            article(row),
            _gap,
          ],
          ...heading,
        ],
        footer: keepRevisionsBelow
            ? Padding(
                padding: _pagePadding.copyWith(top: 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppLayout.sectionGap,
                  children: [for (final row in versions.skip(1)) article(row)],
                ),
              )
            : null,
      );
    }
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: _pagePadding,
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverList.list(
                children: [article(versions.first), _gap, ...heading, _gap],
              ),
              SliverList.builder(
                itemCount: links.length,
                itemBuilder: (_, index) {
                  final link = links[index];
                  final report = link.report;
                  final revision = revisions[link.event];
                  return Padding(
                    padding: const EdgeInsets.only(
                      bottom: AppLayout.sectionGap,
                    ),
                    child: _options([
                      appOptionTile(
                        key: ValueKey('evidence-report-${report.key}'),
                        title: Text(
                          link.finding,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: _ExploreText.title,
                        ),
                        subtitle: _tileDetail(
                          Text(
                            [
                              if (!report.isCombined) L10n.t('reportNews'),
                              scopeName(report),
                              AppDateTime.timestamp(report.time),
                              if (revision == null)
                                L10n.t('exploreRevised')
                              else if (versions.length > 1)
                                'v$revision',
                            ].join(' · '),
                            style: _ExploreText.detail,
                          ),
                        ),
                        trailing: _disclosure,
                        onTap: () => _report(report),
                      ),
                    ]),
                  );
                },
              ),
              SliverList.builder(
                itemCount: versions.skip(1).length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(top: AppLayout.sectionGap),
                  child: article(versions[i + 1]),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
