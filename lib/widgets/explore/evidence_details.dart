part of 'explore_page.dart';

Widget _publishedAt(PublicEvidence event) =>
    Text(AppDateTime.timestamp(event.publishedAt), style: _ExploreText.detail);

String? _relatedReports(int? count) =>
    count != null && count > 0 ? _countLabel('relatedReports', count) : null;

mixin _EvidenceDetails<T extends StatefulWidget> on State<T>, _ReportReader<T> {
  Future<void> _showEvidence(PublicEvidence event) async {
    final owner = agent.id;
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
      if (!mounted ||
          agent.id != owner ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      var filter = _ReportType.all;
      await ResearchNavigation.of(context).push<void>(
        ('article', desk, agent.id, event.id),
        (ctx) => _HeadlinePage(
          desk,
          L10n.t('exploreNews'),
          ListenableBuilder(
            listenable: desk,
            builder: (_, _) => StatefulBuilder(
              builder: (source, rebuild) => _evidenceDetails(
                source,
                event.id,
                rows,
                filter,
                (value) => rebuild(() => filter = value),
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
    BuildContext source,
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
          _ArticleText(
            key: ValueKey((agent.id, row.event.id, row.sequence)),
            desk: desk,
            agent: agent.id,
            row: row,
            canUseCache: !preview && !desk.transient && row == versions.first,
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
          if (publisher != null) ...[
            const AppDivider(height: 1),
            Text(
              publisher == FeedRights.ogl
                  ? '${publisher.credit} · ${FeedRights.notice}'
                  : publisher.credit,
              style: TextStyles.caption.copyWith(height: 1.4),
            ),
          ],
        ],
      );
    }

    final heading = [
      _sectionHeading(
        Icons.link,
        _relatedReports(links.length) ?? L10n.t('relatedReports'),
      ),
      _gap,
      _reportTypeFilter(
        selected: filter,
        reports: all.map((link) => link.report),
        onChanged: onChanged,
      ),
    ];
    // A filter change must not remount the translation or cached article preview.
    final older = versions.skip(1);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: _pagePadding.copyWith(bottom: 0),
          sliver: SliverList.list(
            children: [
              article(versions.first),
              _gap,
              if (all.isEmpty)
                for (final row in older) ...[article(row), _gap],
              ...heading,
            ],
          ),
        ),
        if (links.isEmpty)
          SliverEmptyState(
            footer: all.isNotEmpty && older.isNotEmpty
                ? Padding(
                    padding: _pagePadding.copyWith(top: 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppLayout.sectionGap,
                      children: [for (final row in older) article(row)],
                    ),
                  )
                : null,
            child: EmptyStateWidget(
              icon: Icons.description_outlined,
              title: L10n.t('profitNoData'),
            ),
          )
        else
          SliverPadding(
            padding: _pagePadding.copyWith(top: AppLayout.sectionGap),
            sliver: SliverMainAxisGroup(
              slivers: [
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
                          title: _ReadingText(
                            desk,
                            link.finding,
                            maxLines: 3,

                            style: _ExploreText.title,
                          ),
                          subtitle: _tileDetail(
                            Text(
                              [
                                if (_ReportType.of(report) == _ReportType.news)
                                  L10n.t('reportNews'),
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
                          onTap: () => _report(report, origin: source),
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

class _ArticleText extends StatefulWidget {
  const _ArticleText({
    super.key,
    required this.desk,
    required this.agent,
    required this.row,
    required this.canUseCache,
  });
  final ResearchDesk desk;
  final String agent;
  final MemoryEntry row;
  final bool canUseCache;
  @override
  State<_ArticleText> createState() => _ArticleTextState();
}

class _ArticleTextState extends State<_ArticleText> {
  ArticleContext? material;
  @override
  void initState() {
    super.initState();
    final body = widget.row.body.trim();
    if (body.isNotEmpty && body != widget.row.event.fact.trim()) {
      material = (kind: ArticleKind.summary, text: body);
    } else if (widget.canUseCache &&
        widget.row.sequence > 0 &&
        ArticleReader.eligible(widget.row.event)) {
      unawaited(_loadCached());
    }
  }

  Future<void> _loadCached() async {
    ArticleContext? result;
    try {
      final archive = widget.desk.archive;
      final metadata = await archive.articleIndex(widget.agent, [
        widget.row.event,
      ]);
      if (!mounted) return;
      result = await ArticleCache(archive.db)
          .cachedPreview(metadata, widget.row.event, widget.row.sequence);
    } catch (_) {
      // A missing or unreadable cache must not hide the publisher link.
    }
    if (!mounted) return;
    final text = result?.text.trim();
    if (text == null || text.isEmpty || text == widget.row.event.fact.trim()) {
      return;
    }
    setState(() => material = result);
  }

  @override
  Widget build(BuildContext context) {
    final value = material;
    final text = value?.text;
    final display = text != null && text.runes.length > 600
        ? '${String.fromCharCodes(text.runes.take(600)).trimRight()}…'
        : text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.sectionGap,
      children: [
        _ReadingText(
          widget.desk,
          widget.row.event.fact,
          publicTitle: true,
          detail: true,
        ),
        if (display != null) ...[
          _ReadingText(
            widget.desk,
            display,
            selectable: true,
            style: _ExploreText.body,
          ),
          if (value!.kind.modelGenerated) _explanation('articleAiNotice'),
        ],
      ],
    );
  }
}
