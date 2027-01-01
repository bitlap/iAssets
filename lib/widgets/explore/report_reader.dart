part of 'explore_page.dart';

Widget _reportCitation(
  int index,
  PublicEvidence event,
  ValueChanged<PublicEvidence> open,
) => ActionChip(
  backgroundColor: AppColors.surfaceMuted,
  surfaceTintColor: Colors.transparent,
  side: BorderSide.none,
  labelStyle: TextStyles.filterLabel.copyWith(color: AppColors.textPrimary),
  label: Text('[${_count(index + 1)}]', overflow: TextOverflow.ellipsis),
  tooltip: event.fact,
  visualDensity: VisualDensity.compact,
  onPressed: () => open(event),
);

typedef _ReportNotebook = ({
  ValueNotifier<Map<String, CompanyAgent>> companies,
  String? Function(ResearchStock)? holdingName,
  ResearchAgent Function() read,
  ValueChanged<String> openTask,
  Future<void> Function() stopSharing,
  Future<void> Function(String, ResearchReport, ReportDraft) save,
  Future<void> Function(ResearchNote) edit,
  void Function(String owner, ResearchReport report) removed,
});

Object _reportDestination(
  ResearchDesk desk,
  String owner,
  ResearchReport report,
) => ('report', desk, owner, report.key);

mixin _ReportReader<T extends StatefulWidget> on State<T> {
  ResearchAgent get agent;
  _ReportNotebook? get notebook => null;
  ResearchDesk get desk;
  Journal get journal => desk.journal(agent.id);
  ResearchNavigation get _navigation => ResearchNavigation.of(context);

  void _history([_ReportType type = _ReportType.all]) {
    _navigation.push<void>(
      ('history', desk, agent.id),
      (_) => _History(
        desk,
        journal,
        scopeName,
        _report,
        notebook!,
        initialFilter: type,
      ),
    );
  }

  Widget _historyAction(_ReportType type) => IconButton(
    key: ValueKey('history-${type.name}'),
    icon: const Icon(Icons.history_rounded, size: 20),
    color: AppColors.accent,
    tooltip: '${L10n.t("reportHistory")} · ${L10n.t(type.label)}',
    onPressed: () => _history(type),
  );

  ResearchPlan? indexedPlan;
  Map<String, String> sourceNames = {};
  String scopeName(ResearchReport report) {
    if (report.review != null) return L10n.t('researchReview');
    if (report.sourceId == null) {
      return [
        L10n.t('combinedReport'),
        if (report.feedbackCount > 0)
          _countLabel('reportFeedback', report.feedbackCount),
      ].join(' · ');
    }
    if (indexedPlan != agent.plan) {
      indexedPlan = agent.plan;
      sourceNames = {
        for (final f in agent.plan.sources)
          FeedSource(f.address, f.branch).id: f.purpose.isEmpty
              ? Uri.parse(f.address).host
              : StatisticLabels.source(f.purpose, L10n.currentLang),
      };
    }
    return sourceNames[report.sourceId] ??
        report.events.firstOrNull?.source.host ??
        L10n.t('exploreFeed');
  }

  bool get preview => desk is DemoResearchDesk;

  Future<void> _open(PublicEvidence e) async {
    if (preview) {
      await InfoDialog.show(
        context,
        title: Text(L10n.t('demoResearch'), style: TextStyles.dialogTitle),
        content: Text(e.fact, style: TextStyles.bodyRegular),
        closeText: MaterialLocalizations.of(context).closeButtonLabel,
      );
      return;
    }
    try {
      if (await launchUrl(e.source, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) CenterToast.error(context, L10n.t('proLinkError'));
  }

  Widget _row(
    PublicEvidence e, {
    int? number,
    int? reportCount,
    ({String host, ResearchBranch branch})? group,
    VoidCallback? onTap,
  }) {
    final metadata = [
      if (!preview &&
          e.source.host != group?.host &&
          CompanySources.publisher(e.source) != null)
        L10n.t(CompanySources.publisher(e.source)!),

      if (e.branch != group?.branch) L10n.t(e.branch.label),
      ?_relatedReports(reportCount),
      if (journal.changes.contains(e.id)) L10n.t('exploreRevised'),
    ];
    // Publisher credits remain visible even when the feed host matches.
    final credit = preview
        ? L10n.t('demoResearch')
        : switch (e.source.host) {
            'www.rba.gov.au' => 'Source: RBA ${e.publishedAt.toUtc().year}',
            'www.eia.gov' => 'U.S. Energy Information Administration',
            'www.bis.org' => 'Bank for International Settlements (BIS)',
            _ => e.source.host == group?.host ? null : e.source.host,
          };
    return appOptionTile(
      title: _ReadingText(
        desk,
        _displayHeadline(e),
        publicTitle: true,
        number: number,
      ),
      subtitle: _tileDetail(
        Column(
          spacing: AppLayout.listItemGap,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (metadata.isNotEmpty)
              Text(metadata.join(' · '), style: _ExploreText.detail),
            if (credit != null)
              Text(
                credit,
                style: _ExploreText.detail.copyWith(color: AppColors.accent),
              ),
            _publishedAt(e),
          ],
        ),
      ),
      trailing: onTap != null
          ? _disclosure
          : Icon(
              preview ? Icons.article_outlined : Icons.open_in_new,
              size: 18,
              color: AppColors.accent,
            ),
      onTap: onTap ?? () => _open(e),
    );
  }

  Widget _reportPrompts(ResearchReport report) {
    final saved = report.prompts;
    Widget panel(String subtitle, List<Widget> children) => _reportSection(
      sectionKey: 'report-prompts',
      icon: Icons.tune_rounded,
      title: L10n.t('reportPrompts'),
      subtitle: subtitle,
      children: children,
    );
    if (saved == null) return panel(L10n.t('promptsNotRecorded'), const []);
    final localized = (
      role: agent.prompts.localizedSnapshot(
        PromptKind.role,
        saved.role,
        companyTopics: CompanyAgent.presetTopics(agent.prompts.template),
      ),
      task: agent.prompts.localizedSnapshot(report.promptKind, saved.task),
    );
    return panel(
      [
        PromptKind.role,
        report.promptKind,
      ].map((kind) => L10n.t(kind.label)).join(' · '),
      [
        for (final (kind, text) in [
          (PromptKind.role, localized.role),
          (report.promptKind, localized.task),
        ]) ...[
          _gap,
          Text(L10n.t(kind.label), style: _ExploreText.title),
          _tileDetail(SelectableText(text, style: _ExploreText.body)),
        ],
        if (localized != saved)
          ExpansionTile(
            minTileHeight: AppOptionSpacing.height,
            key: const ValueKey('original-report-prompts'),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: Text(L10n.t('showOriginalText'), style: _ExploreText.title),
            subtitle: _tileDetail(
              Text(report.locale, style: _ExploreText.detail),
            ),
            children: [
              if (localized.role != saved.role)
                SelectableText(saved.role, style: _ExploreText.body),
              if (localized.task != saved.task)
                _tileDetail(
                  SelectableText(saved.task, style: _ExploreText.body),
                ),
            ],
          ),
      ],
    );
  }

  Widget _audit(ResearchReport r, bool stale, ResearchReport? prior) {
    final audit = ReportAudit(r, stale: stale);
    final delta = prior == null ? null : r.changesFrom(prior);
    final domains = audit.hosts.toList()..sort();
    return _reportSection(
      sectionKey: 'audit-${r.key}',
      icon: Icons.fact_check_outlined,
      title: L10n.t(audit.label),
      subtitle:
          '${_countLabel("citedStories", r.citations.length)} · ${_countLabel("publisherDomains", domains.length)}',
      children: [
        Text(L10n.t('evidenceHint'), style: _ExploreText.detail),
        if (!audit.comparable) ...[
          const SizedBox(height: AppLayout.listItemGap),
          Text(
            L10n.t('noComparison'),
            style: _ExploreText.detail.copyWith(color: AppColors.warningText),
          ),
        ],
        if (domains.isNotEmpty) ...[
          const SizedBox(height: AppLayout.listItemGap),
          Text(domains.join(' · '), style: _ExploreText.detail),
        ],
        if (delta != null && prior != null) ...[
          const AppDivider(),
          Text(L10n.t('citationChanges'), style: _ExploreText.title),
          const SizedBox(height: AppLayout.listItemGap),
          Text(
            '+${_count(delta.added)}   −${_count(delta.removed)}   ${_countLabel("memoryCorrections", delta.revised)}',
            style: _ExploreText.body,
          ),
          const SizedBox(height: AppLayout.sectionGap),
          Text(
            '${L10n.t("memoryLast")} · ${AppDateTime.timestamp(prior.time)}',
            style: _ExploreText.detail,
          ),
          const SizedBox(height: AppLayout.listItemGap),
          _ReadingText(
            desk,
            prior.claims.first.text,
            style: _ExploreText.body,
            maxLines: 4,
          ),
        ],
      ],
    );
  }

  Future<void> _report(
    ResearchReport r, {
    bool autoOpen = false,
    bool reused = false,
    bool fromNote = false,
    BuildContext? origin,
    ValueChanged<WidgetBuilder>? showInline,
  }) async {
    final owner = agent.id;
    final source = origin ?? context;
    if (!source.mounted || ModalRoute.of(source)?.isCurrent != true) return;
    final destination = _reportDestination(desk, owner, r);
    final navigation = origin == null
        ? _navigation
        : ResearchNavigation.of(source);
    if (showInline == null && navigation.returnTo(destination)) return;
    final cited = r.citations;
    final prior = r.previousIn(journal.reports);
    final sourceCounts = r.review?.sources.entries.toList(growable: false);
    final related = <int, ResearchReport>{};
    if (r.sourceReportKeys.isNotEmpty) {
      final keys = r.sourceReportKeys.toSet();
      for (final item in journal.reports) {
        if (item.sourceId != null && keys.remove(item.key)) {
          related[item.key] = item;
        }
        if (keys.isEmpty) break;
      }
    }
    final inputs = [for (final key in r.sourceReportKeys) ?related[key]];
    final stale = !desk.transient
        ? !await desk.archive.current(owner, cited, ignoreMissing: true)
        : cited.any((e) {
            final latest = journal.events[e.id];
            return latest != null &&
                (latest.version != e.version || latest.fact != e.fact);
          });
    if (!mounted ||
        !source.mounted ||
        agent.id != owner ||
        ModalRoute.of(source)?.isCurrent != true ||
        !journal.reports.contains(r)) {
      return;
    }
    if (autoOpen &&
        (ModalRoute.of(context)?.isCurrent != true ||
            !TickerMode.valuesOf(context).enabled)) {
      return;
    }
    final book = notebook;
    Future<void> deleteReport(BuildContext ctx, _ReportNotebook book) async {
      final attached = book.read().notes.where((n) => n.origin == r.key).length;
      final confirmed = await ConfirmDeleteDialog.show(
        ctx,
        title: L10n.t('deleteReport'),
        content: [
          L10n.t('deleteConfirm').replaceAll('{name}', L10n.t('exploreReport')),
          if (attached > 0) ...[
            L10n.t('deleteReportNotes'),
            _countLabel('exploreNotes', attached),
          ],
        ].join('\n'),
      );
      if (!confirmed || !ctx.mounted) return;
      try {
        await desk.report(owner, r, remove: true);
        book.removed(owner, r);
        if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true) {
          Navigator.pop(ctx);
        }
      } catch (_) {
        if (ctx.mounted) {
          CenterToast.error(ctx, L10n.t('operationStorageError'));
        }
      }
    }

    Future<void> present(WidgetBuilder builder) async {
      if (showInline != null) {
        showInline(builder);
      } else {
        await navigation.push<void>(destination, builder);
      }
    }

    await present(
      (ctx) => _HeadlinePage(
        desk,
        L10n.t('exploreReport'),
        Builder(
          builder: (_) {
            final insights = r.claims;
            return ListView(
              padding: _pagePadding,
              children: [
                DetailPanel(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppLayout.listItemGap,
                      children: [
                        _sectionHeading(
                          Icons.article_outlined,
                          r.isCombined
                              ? L10n.t('combinedReport')
                              : scopeName(r),
                        ),
                        if (autoOpen)
                          Text(
                            L10n.t(reused ? 'reportReused' : 'reportCreated'),
                            key: const ValueKey('report-result'),
                            style: _ExploreText.detail.copyWith(
                              color: AppColors.accent,
                            ),
                          ),
                        Text(
                          _reportModelLabel(r, reused: reused && !autoOpen),
                          style: _ExploreText.detail,
                        ),
                        Text(
                          [
                            AppDateTime.timestamp(r.time),
                            if (r.generationTime case final duration?)
                              '${L10n.t("reportElapsed")} ${reportDuration(duration)}',
                          ].join(' · '),
                          style: _ExploreText.detail,
                        ),
                        if (r.isCombined && r.feedbackCount > 0)
                          Text(
                            _countLabel('reportFeedback', r.feedbackCount),
                            style: _ExploreText.detail,
                          ),
                        if (r.insufficientSources.isNotEmpty)
                          Text(
                            '${L10n.t("weakEvidence")} · ${r.insufficientSources.join(" · ")}',
                            style: _ExploreText.detail,
                          ),
                        if (r.omittedSources.isNotEmpty)
                          Text(
                            '${L10n.t("reportOmitted")} · ${r.omittedSources.join(" · ")}',
                            style: _ExploreText.detail.copyWith(
                              color: AppColors.warningText,
                            ),
                          ),
                        if (r.review != null)
                          Text(_summary(r), style: _ExploreText.detail),
                        if (cited.isEmpty) ..._inputDetails(r),
                      ],
                    ),
                    if (insights.isNotEmpty) const AppDivider(height: 1),
                    if (stale)
                      Text(
                        L10n.t('exploreRevised'),
                        style: _ExploreText.title.copyWith(
                          color: AppColors.warningText,
                        ),
                      ),

                    if (insights.isNotEmpty) _explanation('exploreNotice'),
                    if (insights.isNotEmpty) _AnalysisBody(desk, r, _open),
                  ],
                ),
                _gap,
                if (r.impacts.isNotEmpty) ...[
                  _ReportImpacts(desk, r, _open, book),
                  _gap,
                ],
                if (!preview && r.claims.isNotEmpty) ...[
                  _audit(r, stale, prior),
                  _gap,
                ],
                if (cited.isNotEmpty) ...[
                  _ReportItems(
                    sectionKey: 'report-evidence',
                    title: L10n.t('analysisSource'),
                    icon: Icons.library_books_outlined,
                    subtitle: _citationSummary(r),
                    count: cited.length,
                    header: _inputDetails(r),
                    item: (i) => _row(cited[i], number: i + 1),
                  ),
                  _gap,
                ],
                if (inputs.isNotEmpty) ...[
                  _ReportItems(
                    sectionKey: 'report-inputs',
                    title: L10n.t('relatedReports'),
                    icon: Icons.description_outlined,
                    subtitle: _countLabel('newsReportLabel', inputs.length),
                    count: inputs.length,
                    item: (i) {
                      final input = inputs[i];
                      return _reportTile(
                        desk,
                        input,
                        key: ValueKey('report-input-${input.key}'),
                        scope: scopeName(input),
                        onTap: () =>
                            _report(input, origin: ctx, fromNote: fromNote),
                      );
                    },
                  ),
                  _gap,
                ],
                if (sourceCounts != null && sourceCounts.isNotEmpty) ...[
                  _ReportItems(
                    sectionKey: 'report-review-sources',
                    title: L10n.t('exploreFeed'),
                    icon: Icons.rss_feed_rounded,
                    subtitle:
                        '${_countLabel("publisherDomains", sourceCounts.length)} · ${_countLabel("memoryCurrent", sourceCounts.fold<int>(0, (total, entry) => total + entry.value))}',
                    count: sourceCounts.length,
                    item: (i) {
                      final e = sourceCounts[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppLayout.sectionGap,
                        ),
                        child: Text(
                          '${e.key} · ${_count(e.value)}',
                          style: _ExploreText.body,
                        ),
                      );
                    },
                  ),
                  _gap,
                ],
                _reportPrompts(r),
                _gap,
                _ReportContributions(
                  desk,
                  agent,
                  r,
                  book,
                  fromNote: fromNote,
                  onDelete: !preview && !fromNote && book != null
                      ? () => deleteReport(ctx, book)
                      : null,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

List<Widget> _inputDetails(ResearchReport r) => [
  if (r.selection case final stats?)
    Wrap(
      key: const ValueKey('report-selection'),
      spacing: AppLayout.sectionGap,
      runSpacing: AppLayout.listItemGap,
      children: [
        for (final (label, n) in [
          ('reportCandidates', stats.candidates),
          (
            r.review == null ? 'reportSelected' : 'reportSample',
            stats.selected,
          ),
          ('citedStories', r.citations.length),
        ])
          Text(_countLabel(label, n), style: _ExploreText.detail),
      ],
    ),
  if (r.selectionCounts case final counts?)
    Wrap(
      key: const ValueKey('report-input-counts'),
      spacing: AppLayout.sectionGap,
      runSpacing: AppLayout.listItemGap,
      children: [
        for (final (label, n) in [
          ('inputOriginal', counts.originals),
          ('inputSummary', counts.summaries),
          ('inputHeadline', counts.titles),
        ])
          Text('${L10n.t(label)} · ${_count(n)}', style: _ExploreText.detail),
      ],
    )
  else if (r.originalCount case final n?)
    Text(
      '${L10n.t("originalsRead")} · ${_count(n)} / ${_count(r.events.length)}',
      style: _ExploreText.detail,
    ),
];

class _AnalysisBody extends StatefulWidget {
  const _AnalysisBody(this.desk, this.report, this.open);
  final ResearchDesk desk;
  final ResearchReport report;
  final ValueChanged<PublicEvidence> open;

  @override
  State<_AnalysisBody> createState() => _AnalysisBodyState();
}

class _AnalysisBodyState extends State<_AnalysisBody>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => expanded;
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final claims = widget.report.claims;
    final cited = widget.report.citations;
    final longLead = claims.first.text.length > 260;
    final collapsible =
        longLead ||
        claims.length > 2 ||
        claims.fold<int>(0, (total, c) => total + c.text.length) > 420;
    final compact = collapsible && !expanded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.sectionGap,
      children: [
        for (final (i, c)
            in claims.take(compact ? 1 : claims.length).indexed) ...[
          if (i > 0) const AppDivider(height: 1),
          SelectionArea(
            child: _ReadingText(
              widget.desk,
              c.text,
              maxLines: compact && longLead ? 6 : null,
              style: i == 0 ? _ExploreText.lead : _ExploreText.body,
            ),
          ),
          if (c.evidenceIds.isNotEmpty)
            Wrap(
              spacing: AppLayout.sectionGap,
              children: [
                for (final (index, event) in cited.indexed)
                  if (c.evidenceIds.contains(event.id))
                    _reportCitation(index, event, widget.open),
              ],
            ),
        ],
        if (collapsible)
          TextButton.icon(
            key: const ValueKey('toggle-analysis'),
            onPressed: () {
              setState(() => expanded = !expanded);
              updateKeepAlive();
              if (!expanded) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  Scrollable.ensureVisible(
                    context,
                    alignmentPolicy:
                        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
                  );
                });
              }
            },
            icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
            label: Text(
              L10n.t(expanded ? 'collapseAnalysis' : 'readFullAnalysis'),
            ),
          ),
      ],
    );
  }
}

/// Counts and context belong below the heading in every report section.
Widget _reportSection({
  required String sectionKey,
  required IconData icon,
  required String title,
  required String subtitle,
  required List<Widget> children,
}) {
  final heading = _sectionHeading(icon, title);
  final detail = _tileDetail(Text(subtitle, style: _ExploreText.detail));
  return _interactivePanel(
    children.isEmpty
        ? ListTile(
            minTileHeight: AppOptionSpacing.height,
            contentPadding: EdgeInsets.zero,
            title: heading,
            subtitle: detail,
          )
        : ExpansionTile(
            key: ValueKey(sectionKey),
            minTileHeight: AppOptionSpacing.height,
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(
              bottom: AppFormSpacing.action,
            ),
            shape: const Border(),
            collapsedShape: const Border(),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: heading,
            subtitle: detail,
            children: children,
          ),
  );
}

/// Only construct the first page when the reader expands a section.
class _ReportItems extends StatefulWidget {
  const _ReportItems({
    required this.sectionKey,
    required this.icon,
    required this.title,
    required this.count,
    required this.item,
    required this.subtitle,
    this.header = const [],
  });
  final List<Widget> header;
  final String sectionKey, title, subtitle;
  final IconData icon;
  final int count;
  final Widget Function(int) item;

  @override
  State<_ReportItems> createState() => _ReportItemsState();
}

class _ReportItemsState extends State<_ReportItems> {
  static const page = 12;
  int limit = page;
  @override
  Widget build(BuildContext context) => _reportSection(
    sectionKey: widget.sectionKey,
    icon: widget.icon,
    title: widget.title,
    subtitle: widget.subtitle,
    children: [
      if (widget.header.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppLayout.listItemGap,
          children: widget.header,
        ),
      Builder(
        builder: (_) => AppOptionList(
          children: [
            for (var i = 0; i < limit && i < widget.count; i++) widget.item(i),
          ],
        ),
      ),
      if (widget.count > limit)
        TextButton(
          onPressed: () => setState(() => limit += page),
          child: Text(L10n.t('profitExpand')),
        ),
    ],
  );
}

class _ReportContributions extends StatefulWidget {
  const _ReportContributions(
    this.desk,
    this.agent,
    this.report,
    this.book, {
    required this.fromNote,
    required this.onDelete,
  });
  final ResearchDesk desk;
  final ResearchAgent agent;
  final ResearchReport report;
  final _ReportNotebook? book;
  final bool fromNote;
  final VoidCallback? onDelete;
  @override
  State<_ReportContributions> createState() => _ReportContributionsState();
}

class _ReportContributionsState extends State<_ReportContributions>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  ResearchAgent get agent => widget.book?.read() ?? widget.agent;
  ResearchNote? get saved =>
      agent.notes.where((n) => n.origin == widget.report.key).firstOrNull;
  bool get editNote => !widget.fromNote && widget.book != null;
  late final comment = TextEditingController(
    text: widget.report.feedback?.comment,
  );
  late final noteText = TextEditingController(text: saved?.text);
  late int rating = widget.report.feedback?.rating ?? 0;
  late bool remember = widget.report.remembers(agent);
  bool busy = false;
  bool didSave = false;

  @override
  void dispose() {
    comment.dispose();
    noteText.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    final book = widget.book;
    final report = widget.report;
    final text = comment.text.trim();
    try {
      if (book != null) {
        await book.save(widget.agent.id, report, (
          remember: remember,
          rating: rating,
          comment: text,
          note: editNote ? noteText.text.trim() : null,
        ));
      } else {
        await widget.desk.setFeedback(
          agent.id,
          report,
          rating == 0 && text.isEmpty
              ? null
              : ReportFeedback(
                  rating: rating,
                  comment: text,
                  updated: DateTime.now(),
                  rememberFor: remember ? agent.profile : null,
                ),
        );
      }
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      comment.text = text;
      if (editNote) noteText.text = noteText.text.trim();
      didSave = true;
      CenterToast.success(context, L10n.t('operationCompleted'));
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final book = widget.book;
    final report = widget.report;
    final dirty =
        rating != (report.feedback?.rating ?? 0) ||
        comment.text.trim() != (report.feedback?.comment ?? '') ||
        (editNote && noteText.text.trim() != (saved?.text ?? '')) ||
        (book != null && remember != report.remembers(agent));
    final hasSaved =
        didSave || report.feedback != null || (editNote && saved != null);
    return AbsorbPointer(
      absorbing: busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.sectionGap,
        children: [
          if (book != null)
            DetailPanel(
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: appSwitchTile(
                    key: const ValueKey('report-memory'),
                    contentPadding: EdgeInsets.zero,
                    title: _sectionHeading(
                      Icons.psychology_outlined,
                      L10n.t('noteMemory'),
                    ),
                    subtitle: _tileDetail(
                      Text(
                        L10n.t('reportMemoryScope'),
                        style: _ExploreText.detail,
                      ),
                    ),
                    value: remember,
                    onChanged: busy
                        ? null
                        : (enabled) => setState(() => remember = enabled),
                  ),
                ),
              ],
            ),
          _feedbackPanel(),
          if (editNote && book != null) _notePanel(book),
          AppActionButton(
            buttonKey: const ValueKey('save-contributions'),
            text: L10n.t(hasSaved && !dirty ? 'toastSaved' : 'btnSave'),
            loading: busy,
            autoLoading: false,
            onTap: busy || !dirty ? null : save,
          ),
          if (widget.onDelete != null)
            _deleteAction(
              L10n.t('btnDelete'),
              busy ? null : widget.onDelete,
              key: const ValueKey('delete-report'),
            ),
        ],
      ),
    );
  }

  Widget _reportInput(bool note, TextEditingController controller, int limit) =>
      TextField(
        key: ValueKey(note ? 'report-note' : 'report-comment'),
        style: TextStyles.inputText,
        controller: controller,
        enabled: !busy,
        enableSuggestions: false,
        autocorrect: false,
        maxLength: limit,
        minLines: 2,
        maxLines: 5,
        decoration: appInputDecoration(
          hintText: L10n.t(note ? 'researchNoteHint' : 'reportComment'),
        ).copyWith(hintMaxLines: 5),
        onChanged: (_) => setState(() {}),
      );

  Widget _contributionField({
    required IconData icon,
    required String title,
    required Widget input,
    Widget? action,
    VoidCallback? openNote,
  }) {
    // Reserve the same title row before and after a note gains a timestamp.
    final header = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: SizedBox(
          width: double.infinity,
          child: OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            spacing: AppLayout.sectionGap,
            overflowSpacing: AppLayout.listItemGap,
            children: [_sectionHeading(icon, title, compact: true), ?action],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppFormSpacing.label,
      children: [
        if (openNote == null)
          header
        else
          Material(
            type: MaterialType.transparency,
            child: appPressTile(
              key: const ValueKey('note-details'),
              onTap: openNote,
              child: header,
            ),
          ),
        input,
      ],
    );
  }

  Widget _feedbackPanel() {
    return DetailPanel(
      children: [
        _contributionField(
          icon: Icons.rate_review_outlined,
          title: L10n.t('reportFeedback'),
          action: Wrap(
            children: [
              for (int i = 1; i <= 5; i++)
                IconButton(
                  key: ValueKey('rating-$i'),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  tooltip: '$i / 5',
                  onPressed: busy
                      ? null
                      : () => setState(() => rating = rating == i ? 0 : i),
                  color: i <= rating ? AppColors.warningText : AppColors.accent,
                  icon: Icon(
                    i <= rating
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    size: 26,
                  ),
                ),
            ],
          ),
          input: _reportInput(false, comment, 500),
        ),
      ],
    );
  }

  Widget _notePanel(_ReportNotebook book) {
    final others = widget.report
        .linkedNotes(agent)
        .where((n) => n.id != saved?.id);
    final note = saved;
    return DetailPanel(
      children: [
        _contributionField(
          icon: Icons.edit_note_rounded,
          title: L10n.t('exploreNotes'),
          action: note == null
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppLayout.listItemGap,
                  children: [
                    Flexible(
                      child: Text(
                        AppDateTime.timestamp(note.created),
                        style: _ExploreText.detail,
                      ),
                    ),
                    _disclosure,
                  ],
                ),
          openNote: note == null
              ? null
              : () => _openNote(context, widget.desk, note, book: book),
          input: _reportInput(true, noteText, 1200),
        ),
        if (others.isNotEmpty)
          Material(
            type: MaterialType.transparency,
            child: AppOptionList(
              children: [
                for (final n in others)
                  _noteTile(
                    n,
                    () async {
                      final change = await _openNote(
                        context,
                        widget.desk,
                        n,
                        book: book,
                        editable: true,
                      );
                      if (change && mounted) {
                        final latest = book
                            .read()
                            .notes
                            .where((item) => item.id == n.id)
                            .firstOrNull;
                        if (latest != null) await book.edit(latest);
                        if (mounted) setState(() {});
                      }
                    },
                    origin: n.origin == widget.report.key,
                    version: widget.report.noteVersions[n.id],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
