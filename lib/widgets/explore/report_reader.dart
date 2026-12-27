part of 'explore_page.dart';

typedef _ReportNotebook = ({
  ResearchAgent Function() read,
  Future<void> Function(ResearchReport, ResearchNote?) edit,
  ValueChanged<ResearchReport> removed,
});

mixin _ReportReader<T extends StatefulWidget> on State<T> {
  ResearchAgent get agent;
  _ReportNotebook? get notebook => null;
  ResearchDesk get desk;
  Journal get journal => desk.journal(agent.id);
  void _history([_ReportType type = _ReportType.all]) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _History(
          desk,
          journal,
          scopeName,
          _openHistorical,
          notebook!,
          initialFilter: type,
        ),
      ),
    );
  }

  Future<void> _openHistorical(ResearchReport report) =>
      _report(report, fromHistory: true);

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
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(L10n.t('demoResearch')),
          content: Text(e.fact),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(MaterialLocalizations.of(ctx).closeButtonLabel),
            ),
          ],
        ),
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
    String? translation,
    VoidCallback? onTap,
  }) {
    final metadata = [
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
      title: Text(
        '${number == null ? '' : '[$number] '}${translation ?? e.fact}',
        style: _ExploreText.title,
      ),
      subtitle: _tileDetail(
        Column(
          spacing: AppLayout.listItemGap,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (translation != null) Text(e.fact, style: _ExploreText.detail),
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
            (PromptKind.role, saved.role),
            (report.promptKind, saved.task),
          ]) ...[
            _gap,
            Text(L10n.t(kind.label), style: _ExploreText.title),
            _tileDetail(SelectableText(text, style: _ExploreText.body)),
          ],
        ],
      ),
    );
  }

  Future<void> _report(
    ResearchReport r, {
    bool automatic = false,
    bool fromNote = false,
    bool fromHistory = false,
  }) async {
    final owner = agent.id;
    final stale = !desk.transient
        ? !await desk.archive.current(owner, r.events)
        : r.events.any((e) {
            final latest = journal.events[e.id];
            return latest != null &&
                (latest.version != e.version || latest.fact != e.fact);
          });
    if (!mounted || agent.id != owner) return;
    if (automatic &&
        (ModalRoute.of(context)?.isCurrent != true ||
            !TickerMode.valuesOf(context).enabled)) {
      return;
    }
    final target = L10n.currentLocale.toLanguageTag();
    final translations = !preview && Platform.isIOS
        ? reportTranslations(r, target)
        : null;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => _frame(
          ctx,
          L10n.t('exploreReport'),
          FutureBuilder<Map<String, String>>(
            future: translations,
            builder: (_, snapshot) {
              final translated = snapshot.data ?? const <String, String>{};
              final insights = r.claims;
              return ListView(
                padding: _pagePadding,
                children: [
                  DetailPanel(
                    children: [
                      _sectionHeading(Icons.article_outlined, scopeName(r)),
                      Text(
                        [
                          _modelName(r),
                          if (r.claims.isNotEmpty && target != r.locale)
                            r.locale,
                          AppDateTime.timestamp(r.time),
                          if (r.generationTime case final duration?)
                            '${L10n.t("reportElapsed")} ${reportDuration(duration)}',
                        ].join(' · '),
                        style: _ExploreText.detail,
                      ),
                      if (r.originalCount case final n?)
                        Text(
                          '${L10n.t("originalsRead")} · ${_count(n)} / ${_count(r.events.length)}',
                          style: _ExploreText.detail,
                        ),
                      if (stale)
                        Text(
                          L10n.t('exploreRevised'),
                          style: _ExploreText.title.copyWith(
                            color: AppColors.warningText,
                          ),
                        ),
                      if (insights.isNotEmpty) _explanation('exploreNotice'),
                      for (final (i, c) in insights.indexed) ...[
                        if (i > 0) const AppDivider(),
                        Text(
                          translated[c.text] ?? c.text,
                          style: i == 0
                              ? _ExploreText.title
                              : _ExploreText.body,
                        ),
                        Wrap(
                          spacing: AppLayout.sectionGap,
                          children: [
                            for (final (index, event) in r.events.indexed)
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
                  DetailPanel(
                    children: [
                      if (r.review != null)
                        Text(_summary(r), style: _ExploreText.body),
                      Material(
                        type: MaterialType.transparency,
                        child: ExpansionTile(
                          key: const ValueKey('report-evidence'),
                          tilePadding: EdgeInsets.zero,
                          title: _sectionHeading(
                            Icons.library_books_outlined,
                            _countLabel('analysisSource', r.events.length),
                          ),
                          shape: const Border(),
                          collapsedShape: const Border(),
                          subtitle: r.review != null
                              ? null
                              : _tileDetail(
                                  Text(_summary(r), style: _ExploreText.detail),
                                ),
                          children: [
                            for (final (i, e) in r.events.indexed)
                              _row(
                                e,
                                number: i + 1,
                                translation: translated[e.fact],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  _gap,
                  _reportPrompts(r),
                  _gap,
                  if (!fromNote && notebook != null)
                    StatefulBuilder(
                      builder: (context, rebuild) {
                        final book = notebook!;
                        final current = book.read();
                        final notes = r.linkedNotes(current);
                        Future<void> edit(ResearchNote? note) async {
                          await book.edit(r, note);
                          if (context.mounted) rebuild(() {});
                        }

                        return Column(
                          children: [
                            _sectionHeading(
                              Icons.edit_note_rounded,
                              L10n.t('exploreNotes'),
                              trailing: _sectionAction(
                                Icons.add_circle_outline,
                                L10n.t('btnAdd'),
                                () => edit(null),
                                key: const ValueKey('add-note'),
                              ),
                            ),
                            _gap,
                            if (notes.isEmpty)
                              EmptyStateWidget(
                                icon: Icons.edit_note_rounded,
                                title: L10n.t('exploreEmpty'),
                              )
                            else
                              _options([
                                for (final n in notes)
                                  _noteTile(
                                    n,
                                    () async {
                                      final change = await _openNote(
                                        ctx,
                                        current,
                                        desk,
                                        n,
                                        editable: true,
                                      );
                                      if (change && context.mounted) {
                                        await edit(n);
                                      }
                                    },
                                    origin: n.origin == r.key,
                                    version: r.noteVersions[n.id],
                                  ),
                              ]),
                            _gap,
                          ],
                        );
                      },
                    ),
                  _FeedbackPanel(desk, agent, r),
                  if (!preview) _gap,
                  if (!preview && !fromNote)
                    AppActionButton(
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
          actions: !fromHistory && !r.isCombined && notebook != null
              ? [_historyAction(_ReportType.of(r))]
              : null,
        ),
      ),
    );
  }
}
