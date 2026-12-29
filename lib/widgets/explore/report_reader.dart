part of 'explore_page.dart';

typedef _ReportNotebook = ({
  ResearchAgent Function() read,
  Future<void> Function() stopSharing,
  Future<void> Function(String, ResearchReport, ReportDraft) save,
  Future<void> Function(ResearchNote) edit,
  ValueChanged<ResearchReport> removed,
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
  void _history([_ReportType type = _ReportType.all]) {
    ResearchNavigation.of(context).push<void>(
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
              : f.purpose,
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
      title: _ReadingText(desk, e.fact, publicTitle: true, number: number),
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
    final title = _sectionHeading(Icons.tune_rounded, L10n.t('reportPrompts'));
    final saved = report.prompts;
    if (saved == null) {
      return DetailPanel(children: [title, _explanation('promptsNotRecorded')]);
    }
    final localized = (
      role: agent.prompts.localizedSnapshot(
        PromptKind.role,
        saved.role,
        companyTopics: CompanyAgent.presetTopics(agent.prompts.template),
      ),
      task: agent.prompts.localizedSnapshot(report.promptKind, saved.task),
    );
    return DetailPanel.list(
      child: ExpansionTile(
        key: const ValueKey('report-prompts'),
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        collapsedShape: const Border(),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        childrenPadding: const EdgeInsets.only(bottom: AppFormSpacing.action),
        title: title,
        children: [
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
              key: const ValueKey('original-report-prompts'),
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              title: Text(
                '${L10n.t("showOriginalText")} · ${report.locale}',
                style: _ExploreText.detail,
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
      ),
    );
  }

  Widget _audit(ResearchReport r, bool stale, ResearchReport? prior) {
    final audit = ReportAudit(r, stale: stale);
    final delta = prior == null ? null : r.changesFrom(prior);
    final domains = audit.hosts.toList()..sort();
    return ExpansionTile(
      key: ValueKey('audit-${r.key}'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      shape: const Border(),
      collapsedShape: const Border(),
      title: _sectionHeading(Icons.fact_check_outlined, L10n.t(audit.label)),
      subtitle: _tileDetail(
        Text(
          '${_countLabel("citedStories", r.citations.length)} · ${_countLabel("publisherDomains", domains.length)}',
          style: _ExploreText.detail,
        ),
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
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
    VoidCallback? onOpened,
    bool reused = false,
    bool fromNote = false,
    BuildContext? origin,
  }) async {
    final owner = agent.id;
    final source = origin ?? context;
    if (!source.mounted || ModalRoute.of(source)?.isCurrent != true) return;
    final destination = _reportDestination(desk, owner, r);
    final navigation = ResearchNavigation.of(source);
    if (navigation.returnTo(destination)) return;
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
    if (onOpened != null &&
        (ModalRoute.of(context)?.isCurrent != true ||
            !TickerMode.valuesOf(context).enabled)) {
      return;
    }
    final target = L10n.currentLocale.toLanguageTag();

    final closed = navigation.push<void>(
      destination,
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
                    _sectionHeading(Icons.article_outlined, scopeName(r)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppLayout.listItemGap,
                      children: [
                        Text(
                          [
                            _modelName(r, reused: reused),
                            if (r.claims.isNotEmpty && target != r.locale)
                              r.locale,
                          ].join(' · '),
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
                        if (r.selection case final stats?)
                          Wrap(
                            key: const ValueKey('report-selection'),
                            spacing: AppLayout.sectionGap,
                            runSpacing: AppLayout.listItemGap,
                            children: [
                              for (final (label, n) in [
                                ('reportCandidates', stats.candidates),
                                (
                                  r.review == null
                                      ? 'reportSelected'
                                      : 'reportSample',
                                  stats.selected,
                                ),
                                ('citedStories', r.citations.length),
                              ])
                                Text(
                                  _countLabel(label, n),
                                  style: _ExploreText.detail,
                                ),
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
                                Text(
                                  '${L10n.t(label)} · ${_count(n)}',
                                  style: _ExploreText.detail,
                                ),
                            ],
                          )
                        else if (r.originalCount case final n?)
                          Text(
                            '${L10n.t("originalsRead")} · ${_count(n)} / ${_count(r.events.length)}',
                            style: _ExploreText.detail,
                          ),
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
                    for (final (i, c) in insights.indexed) ...[
                      if (i > 0) const AppDivider(height: 1),
                      SelectionArea(
                        child: _ReadingText(
                          desk,
                          c.text,
                          style:
                              (i == 0 ? _ExploreText.title : _ExploreText.body)
                                  .copyWith(height: 1.48),
                        ),
                      ),
                      Wrap(
                        spacing: AppLayout.sectionGap,
                        children: [
                          for (final (index, event) in cited.indexed)
                            if (c.evidenceIds.contains(event.id))
                              ActionChip(
                                backgroundColor: AppColors.surfaceMuted,
                                surfaceTintColor: Colors.transparent,
                                side: BorderSide.none,
                                labelStyle: TextStyles.filterLabel.copyWith(
                                  color: AppColors.textPrimary,
                                ),
                                label: Text(
                                  '[${index + 1}]',
                                  overflow: TextOverflow.ellipsis,
                                ),
                                tooltip: event.fact,
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _open(event),
                              ),
                        ],
                      ),
                    ],
                  ],
                ),
                _gap,
                if (!preview && r.claims.isNotEmpty) ...[
                  _interactivePanel(_audit(r, stale, prior)),
                  _gap,
                ],
                if (cited.isNotEmpty) ...[
                  _ReportItems(
                    sectionKey: 'report-evidence',
                    title: L10n.t('analysisSource'),
                    icon: Icons.library_books_outlined,
                    subtitle: r.review == null ? _summary(r) : null,
                    count: cited.length,
                    item: (i) => _row(cited[i], number: i + 1),
                  ),
                  _gap,
                ],
                if (inputs.isNotEmpty) ...[
                  _ReportItems(
                    sectionKey: 'report-inputs',
                    title: L10n.t('relatedReports'),
                    icon: Icons.description_outlined,
                    count: inputs.length,
                    item: (i) {
                      final input = inputs[i];
                      return appOptionTile(
                        key: ValueKey('report-input-${input.key}'),
                        title: Text(
                          scopeName(input),
                          style: _ExploreText.title,
                        ),
                        subtitle: _tileDetail(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: AppLayout.listItemGap,
                            children: [
                              if (input.claims.isNotEmpty)
                                _ReadingText(
                                  desk,
                                  input.claims.first.text,
                                  style: _ExploreText.body,
                                  maxLines: 2,
                                ),
                              Text(
                                AppDateTime.timestamp(input.time),
                                style: _ExploreText.detail,
                              ),
                            ],
                          ),
                        ),
                        trailing: _disclosure,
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
                  notebook,
                  fromNote: fromNote,
                ),
                if (!preview) _gap,
                if (!preview && !fromNote)
                  AppActionButton(
                    buttonKey: const ValueKey('delete-report'),
                    text: L10n.t('btnDelete'),
                    background: AppColors.destructiveButton,
                    onTap: () async {
                      final attached = notebook!
                          .read()
                          .notes
                          .where((n) => n.origin == r.key)
                          .length;
                      if (!await ConfirmDeleteDialog.show(
                        ctx,
                        title: L10n.t('btnDelete'),
                        content: L10n.t('deleteConfirm').replaceAll(
                          '{name}',
                          [
                            L10n.t('exploreReport'),
                            if (attached > 0)
                              _countLabel('exploreNotes', attached),
                          ].join(' + '),
                        ),
                      )) {
                        return;
                      }
                      if (!ctx.mounted) return;
                      try {
                        await desk.report(agent.id, r, remove: true);
                        notebook!.removed(r);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (_) {
                        if (ctx.mounted) {
                          CenterToast.error(
                            ctx,
                            L10n.t('operationStorageError'),
                          );
                        }
                      }
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
    onOpened?.call();
    await closed;
  }
}

/// Only construct the first page when the reader expands a section.
class _ReportItems extends StatefulWidget {
  const _ReportItems({
    required this.sectionKey,
    required this.icon,
    required this.title,
    required this.count,
    required this.item,
    this.subtitle,
  });
  final String sectionKey, title;
  final String? subtitle;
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
  Widget build(BuildContext context) => DetailPanel.list(
    child: Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        key: ValueKey(widget.sectionKey),
        tilePadding: const EdgeInsets.symmetric(
          vertical: AppLayout.listItemGap,
        ),
        shape: const Border(),
        collapsedShape: const Border(),
        title: _sectionHeading(
          widget.icon,
          '${widget.title} · ${_count(widget.count)}',
        ),
        subtitle: widget.subtitle == null
            ? null
            : _tileDetail(Text(widget.subtitle!, style: _ExploreText.detail)),
        children: [
          Builder(
            builder: (_) => AppOptionList(
              children: [
                for (var i = 0; i < limit && i < widget.count; i++)
                  widget.item(i),
              ],
            ),
          ),
          if (widget.count > limit)
            TextButton(
              onPressed: () => setState(() => limit += page),
              child: Text(L10n.t('profitExpand')),
            ),
        ],
      ),
    ),
  );
}

class _ReportContributions extends StatefulWidget {
  const _ReportContributions(
    this.desk,
    this.agent,
    this.report,
    this.book, {
    required this.fromNote,
  });
  final ResearchDesk desk;
  final ResearchAgent agent;
  final ResearchReport report;
  final _ReportNotebook? book;
  final bool fromNote;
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
                    title: Text(
                      L10n.t('noteMemory'),
                      style: _ExploreText.title,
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
        ],
      ),
    );
  }

  Widget _reportInput(
    bool note,
    TextEditingController controller,
    int limit, {
    String? hint,
  }) => TextField(
    key: ValueKey(note ? 'report-note' : 'report-comment'),
    style: TextStyles.inputText,
    controller: controller,
    enabled: !busy,
    enableSuggestions: false,
    autocorrect: false,
    maxLength: limit,
    minLines: 2,
    maxLines: 5,
    decoration: appInputDecoration().copyWith(hintText: hint),
    onChanged: (_) => setState(() {}),
  );

  Widget _contributionField({
    required IconData icon,
    required String title,
    required Widget input,
    Widget? action,
    VoidCallback? openNote,
  }) {
    final header = OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      spacing: AppLayout.sectionGap,
      overflowSpacing: AppLayout.listItemGap,
      children: [_sectionHeading(icon, title, compact: true), ?action],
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
            child: InkWell(
              key: const ValueKey('note-details'),
              onTap: openNote,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SizedBox(width: double.infinity, child: header),
                ),
              ),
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
          input: _reportInput(
            false,
            comment,
            500,
            hint: L10n.t('reportComment'),
          ),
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
