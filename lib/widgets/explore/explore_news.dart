part of 'explore_page.dart';

class _ReportButton extends StatelessWidget {
  const _ReportButton({
    required this.onPressed,
    this.refresh = false,
    this.loading = false,
    this.review = false,
  });
  final VoidCallback? onPressed;
  final bool refresh, loading, review;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppLayout.listItemGap,
    children: [
      FilledButton(
        key: const ValueKey('get-report'),
        style: AppButtonStyle.filled(),
        onPressed: loading ? null : onPressed,
        child: loading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: AppLayout.sectionGap,
                children: [
                  Icon(refresh ? Icons.refresh : Icons.auto_awesome, size: 18),
                  Flexible(
                    child: Text(
                      L10n.t(review ? 'memoryCompare' : 'getReport'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
      ),
      Text(
        L10n.t(review ? 'reportFee' : 'combinedFee'),
        textAlign: TextAlign.center,
        style: TextStyles.body13Grey,
      ),
    ],
  );
}

class _News extends StatefulWidget {
  const _News({
    super.key,
    required this.agent,
    required this.desk,
    required this.configure,
    required this.edit,
    this.setShareNotes,
    this.detail = false,
  });
  final VoidCallback configure, edit;
  final ValueChanged<bool>? setShareNotes;
  final bool detail;
  final ResearchAgent agent;
  final ResearchDesk desk;
  @override
  State<_News> createState() => _NewsState();
}

String _count(int count) =>
    NumberFormat.decimalPattern(L10n.intlLocale).format(count);

String _summary(ResearchReport r) {
  final v = r.review;
  if (v == null) {
    if (r.events.isEmpty) return L10n.t('exploreEmptyFeed');
    final times = r.events.map((event) => event.publishedAt.toLocal()).toList()
      ..sort();
    final dates = {AppDateTime.date(times.first), AppDateTime.date(times.last)};
    return L10n.t('reportCoverage')
        .replaceAll('{count}', _count(times.length))
        .replaceAll('{dates}', dates.join(' – '));
  }
  return [
    [
      if (r.topic?.isNotEmpty == true) r.topic!,
      v.days == 0
          ? L10n.t('activityAllTime')
          : L10n.t('incomeReviewDays').replaceAll('{days}', _count(v.days)),
      AppDateTime.date(v.end),
    ].join(' · '),
    if (v.days > 0)
      L10n.t('reportPeriods')
          .replaceAll('{current}', _count(v.current))
          .replaceAll('{previous}', _count(v.previous))
    else
      '${L10n.t("memoryCurrent")} ${_count(v.current)}',
    if (v.revisions > 0)
      '${L10n.t("memoryCorrections")} ${_count(v.revisions)}',
    if (v.sinceReport != null)
      '${L10n.t("memorySince")} +${_count(v.sinceReport!)}',
    for (final source in v.sources.entries)
      '${source.key}  ·  ${_count(source.value)}',
  ].join('\n');
}

String _modelName(ResearchReport report) =>
    [report.model, if (report.cached) L10n.t('exchangeRateCached')].join(' · ');

mixin _Reporting<T extends StatefulWidget> on State<T> {
  ResearchAgent get agent;
  ResearchDesk get desk;
  Journal get journal => desk.journal(agent.id);
  bool generating = false;
  bool cancelled = false;
  String? progress;
  Widget _progress() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const LinearProgressIndicator(),
      Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                [L10n.t('aiGenerating'), ?progress].join(' · '),
                style: TextStyles.body13Grey,
              ),
            ),
          ),
          TextButton(
            onPressed: cancelled
                ? null
                : () => setState(() => cancelled = true),
            child: Text(L10n.t('btnCancel')),
          ),
        ],
      ),
    ],
  );

  void _history() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _History(desk, journal, scopeName, _report),
      ),
    );
  }

  ResearchPlan? indexedPlan;
  Map<String, String> sourceNames = {};
  String scopeName(ResearchReport report) {
    if (report.review != null) return L10n.t('memoryTitle');
    if (report.sourceId == null) {
      return [
        L10n.t('combinedReport'),
        if (report.feedbackCount > 0)
          "${L10n.t('reportFeedback')} × ${report.feedbackCount}",
        if (report.noteCount > 0)
          "${L10n.t('exploreNotes')} × ${report.noteCount}",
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

  Widget _row(PublicEvidence e, {int? number, String? translation}) {
    final changed = journal.changes.contains(e.id);
    return appOptionTile(
      title: Text(
        '${number == null ? '' : '[$number] '}${translation ?? e.fact}',
        style: TextStyles.bodyMedium,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (translation != null) Text(e.fact, style: TextStyles.body13Grey),
          Text(
            [
              L10n.t(e.branch.label),
              AppDateTime.timestamp(e.publishedAt),
              if (changed) L10n.t('exploreRevised'),
            ].join(' · '),
            style: TextStyles.body13Grey,
          ),
          Text(
            preview
                ? L10n.t('demoResearch')
                : switch (e.source.host) {
                    'www.rba.gov.au' =>
                      'Source: RBA ${e.publishedAt.toUtc().year}',
                    'www.eia.gov' => 'U.S. Energy Information Administration',
                    'www.bis.org' => 'Bank for International Settlements (BIS)',
                    _ => e.source.host,
                  },
            style: TextStyles.accentLink,
          ),
        ],
      ),
      trailing: Icon(
        preview ? Icons.article_outlined : Icons.open_in_new,
        size: 18,
        color: AppColors.accent,
      ),
      onTap: () => _open(e),
    );
  }

  Future<void> _report(ResearchReport r) async {
    final stale = !desk.transient
        ? !await desk.archive.current(agent.id, r.events)
        : r.events.any((e) {
            final latest = journal.events[e.id];
            return latest != null &&
                (latest.version != e.version || latest.fact != e.fact);
          });
    if (!mounted) return;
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
                        ].join(' · '),
                        style: TextStyles.body13Grey,
                      ),
                      if (stale)
                        Text(
                          L10n.t('exploreRevised'),
                          style: TextStyles.bodyMedium.copyWith(
                            color: AppColors.warningText,
                          ),
                        ),
                      for (final (i, c) in insights.indexed) ...[
                        if (i > 0) const AppDivider(),
                        Text(
                          translated[c.text] ?? c.text,
                          style: i == 0
                              ? TextStyles.bodyMedium
                              : TextStyles.bodyRegular,
                        ),
                        Wrap(
                          spacing: AppLayout.sectionGap,
                          children: [
                            for (final (index, event) in r.events.indexed)
                              if (c.evidenceIds.contains(event.id))
                                ActionChip(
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
                      if (r.claims.isNotEmpty)
                        Text(
                          L10n.t('exploreNotice'),
                          style: TextStyles.body13Grey,
                        ),
                    ],
                  ),
                  _gap,
                  DetailPanel(
                    children: [
                      if (r.review != null)
                        Text(_summary(r), style: TextStyles.bodyRegular),
                      Material(
                        type: MaterialType.transparency,
                        child: ExpansionTile(
                          key: const ValueKey('report-evidence'),
                          tilePadding: EdgeInsets.zero,
                          title: _sectionHeading(
                            Icons.library_books_outlined,
                            '${L10n.t("analysisSource")} · ${_count(r.events.length)}',
                          ),
                          shape: const Border(),
                          collapsedShape: const Border(),
                          subtitle: r.review != null
                              ? null
                              : Text(_summary(r), style: TextStyles.body13Grey),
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
                  _FeedbackPanel(desk, agent, r),
                  if (!preview) _gap,
                  if (!preview)
                    AppActionButton(
                      text: L10n.t('btnDelete'),
                      background: AppColors.destructiveButton,
                      onTap: () async {
                        if (!await ConfirmDeleteDialog.show(
                          ctx,
                          title: L10n.t('btnDelete'),
                          content: L10n.t('deleteConfirm')
                              .replaceAll('{name}', L10n.t('exploreReport')),
                        )) {
                          return;
                        }
                        if (!ctx.mounted) return;
                        try {
                          await desk.report(agent.id, r, remove: true);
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
      ),
    );
  }

  Future<void> _generate(
    List<PublicEvidence> events, {
    ReportReview? review,
    String? topic,
    DateTime? boundary,
    Map<String, List<PublicEvidence>>? sources,
    bool combine = false,
    List<ResearchNote> notes = const [],
    List<Json> feedback = const [],
  }) async {
    if (generating || events.isEmpty) return;
    final snapshot = agent;
    final config = snapshot.profile;
    final service = config.service;
    if (service == ModelService.rules) return;
    final language = L10n.currentLocale.toLanguageTag();
    final title = [
      config.provider.isEmpty ? _service(service) : config.provider,
      config.model,
    ].where((s) => s.isNotEmpty).join(' · ');
    final remote = config.remote && !desk.transient;
    final calls = ModelCalls(
      desk.archive.db,
      snapshot.id,
      budget: ResearchCredential(snapshot).budget,
    );
    String? token;
    bool active() =>
        mounted &&
        !cancelled &&
        agent == snapshot &&
        language == L10n.currentLocale.toLanguageTag() &&
        ModalRoute.of(context)?.isCurrent == true;
    Future<bool> valid(List<PublicEvidence> packet) async {
      if (!active()) return false;
      final current = desk.transient
          ? packet.every((e) => journal.events[e.id] == e)
          : await desk.archive.current(snapshot.id, packet);
      return current && active();
    }

    Future<bool> prepare(List<PublicEvidence> packet) async {
      if (!await valid(packet)) return false;
      if (service != ModelService.apple && token == null) {
        final usage = remote ? await calls.usage() : null;
        if (usage?.exhausted == true) throw const LimitReached();
        if (!remote || !active()) return false;
        token = await ResearchCredential(snapshot).forReport(calls.db);
        if (token == null && active() && mounted) {
          CenterToast.warning(context, L10n.t('selectTestedModel'));
        }
        if (token == null || !active()) return false;
      }
      return active();
    }

    Future<List<int>> screen(List<PublicEvidence> batch) async {
      Future<List<int>> send() => BriefProvider(
        service,
        token: token ?? '',
        stocks: snapshot.plan.stocks,
        prompts: snapshot.prompts,
      ).screen(config, batch);
      if (desk.transient) {
        if (!await prepare(batch)) throw StateError('Screening cancelled');
        return send();
      }
      return calls.screen(
        config,
        batch,
        snapshot.plan.stocks,
        send,
        authorize: () => prepare(batch),
        prompts: snapshot.prompts,
      );
    }

    Future<ResearchReport?> analyze(
      List<PublicEvidence> packet, {
      String? origin,
      ReportSynthesis? synthesis,
    }) async {
      if (!await valid(packet)) return null;
      final request = ModelRequest(
        config,
        packet,
        language,
        boundary,
        stocks: snapshot.plan.stocks,
        prompts: snapshot.prompts,
        synthesis: synthesis,
      );
      final previous = journal.reports
          .where(
            (r) =>
                r.requestKey == request.fingerprint &&
                r.sourceId == origin &&
                r.topic == topic &&
                r.locale == language &&
                r.claims.isNotEmpty &&
                jsonEncode(r.review?.toJson()) == jsonEncode(review?.toJson()),
          )
          .firstOrNull;
      final age = previous == null
          ? null
          : DateTime.now().difference(previous.time);
      if (!remote &&
          previous != null &&
          age != null &&
          !age.isNegative &&
          age < const Duration(days: 1)) {
        return previous;
      }
      final cached = remote ? await calls.cached(request) : null;
      if (!active()) return null;
      List<ResearchClaim> claims;
      if (cached != null) {
        claims = cached;
      } else {
        if (!await prepare(packet)) return null;
        final runtime = PublicResearch(
          providers: [
            BriefProvider(
              service,
              token: token ?? '',
              stocks: snapshot.plan.stocks,
              prompts: snapshot.prompts,
              language: language,
              boundary: boundary,
              synthesis: synthesis,
            ),
          ],
        );
        Future<List<ResearchClaim>> send() => runtime.summarize(
          profile: config,
          events: packet,
          authorize: (_, items) => valid(items),
        );
        claims = remote
            ? await calls.run(request, send, authorize: () => valid(packet))
            : await send();
      }
      if (!await valid(packet)) return null;
      if (claims.isEmpty || synthesis?.coversAll(claims) == false) {
        throw const FormatException('Incomplete report');
      }
      if (cached != null &&
          previous != null &&
          listEquals(previous.events, packet) &&
          jsonEncode(previous.toJson()['claims']) ==
              jsonEncode([
                for (final c in claims)
                  {'text': c.text, 'ids': c.evidenceIds.toList()},
              ])) {
        return previous;
      }
      final result = ResearchReport(
        DateTime.now(),
        title,
        packet,
        claims,
        feedbackCount: synthesis?.feedback.length ?? 0,
        noteCount: synthesis?.notes.length ?? 0,
        sourceId: origin,
        requestKey: request.fingerprint,
        locale: language,
        cached: cached != null,
        review: review,
        topic: topic,
      );
      await desk.report(snapshot.id, result);
      return result;
    }

    setState(() {
      generating = true;
      cancelled = false;
      progress = null;
    });
    try {
      ResearchReport? result;
      if (sources == null) {
        result = await analyze(events.take(8).toList());
      } else {
        final reports = <ResearchReport>[];
        for (final (i, entry) in sources.entries.indexed) {
          if (!active()) return;
          setState(() => progress = '${i + 1} / ${sources.length}');
          if (!await valid(entry.value)) return;
          final selected = await screenHeadlines(entry.value, screen);
          if (!await valid(entry.value)) return;
          if (selected.isEmpty) continue;
          final report = await analyze(selected, origin: entry.key);
          if (report == null || !active()) return;
          reports.add(report);
        }
        if (reports.isEmpty) {
          if (mounted && active()) {
            CenterToast.warning(context, L10n.t('exploreEmptyFeed'));
          }
          return;
        }
        if (!combine && reports.length == 1) {
          result = reports.single;
        } else {
          if (!await valid(reports.expand((r) => r.events).toList())) return;
          if (!active()) return;
          setState(() => progress = L10n.t('combinedReport'));
          final synthesis = ReportSynthesis(
            reports,
            notes: notes,
            feedback: feedback,
          );
          result = await analyze(synthesis.events, synthesis: synthesis);
        }
      }
      if (result != null && active()) await _report(result);
    } catch (error) {
      if (!mounted || !active()) return;
      CenterToast.warning(context, _problem(error, model: true));
    } finally {
      if (mounted) setState(() => generating = false);
    }
  }
}

class _NewsState extends State<_News> with _Reporting<_News> {
  @override
  ResearchAgent get agent => widget.agent;
  @override
  ResearchDesk get desk => widget.desk;

  void _list() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _frame(
          context,
          L10n.t('exploreNews'),
          _News(
            agent: agent,
            desk: desk,
            detail: true,
            configure: widget.configure,
            edit: widget.edit,
          ),
        ),
      ),
    );
  }

  String _failures() {
    final count = desk.failures(agent.id).length;
    return '${L10n.t("aiRefreshFailed")} · $count / ${agent.plan.sources.length}';
  }

  Future<void> _refresh([String? id]) async {
    if (generating || desk.busy(agent.id)) return;
    final current = agent;
    try {
      await desk.refresh(current, manual: true, sourceId: id);
      if (!mounted ||
          agent != current ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final errors = desk.failures(agent.id);
      if (id != null && errors.containsKey(id)) {
        CenterToast.warning(context, _problem(errors[id]!));
      } else if (id == null && errors.isNotEmpty) {
        CenterToast.warning(
          context,
          errors.length == 1 ? _problem(errors.values.first) : _failures(),
        );
      } else {
        CenterToast.success(context, L10n.t('aiUpdated'));
      }
    } catch (error) {
      if (mounted) CenterToast.error(context, _problem(error));
    }
  }

  Future<void> _request(List<PublicEvidence> visible) async {
    if (generating || desk.busy(agent.id)) return;
    if (agent.profile.service == ModelService.rules ||
        agent.plan.sources.isEmpty) {
      if (widget.detail) Navigator.pop(context);
      if (agent.profile.service == ModelService.rules) {
        widget.configure();
      } else {
        widget.edit();
      }
      return;
    }
    var items = visible;
    if (items.isEmpty &&
        !widget.detail &&
        !agent.plan.paused &&
        !desk.transient) {
      final current = agent;
      try {
        await desk.refresh(current, manual: true);
      } catch (error) {
        if (mounted) CenterToast.error(context, _problem(error));
        return;
      }
      if (!mounted ||
          current != agent ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      items = journal.visible(current, bySource: true);
    }
    if (items.isEmpty) {
      CenterToast.warning(
        context,
        desk.failed.contains(agent.id)
            ? _failures()
            : L10n.t('exploreEmptyFeed'),
      );
      return;
    }
    final packets = sourcePackets(agent, items, journal.origins);
    if (packets.isEmpty) {
      CenterToast.warning(context, L10n.t('exploreEmptyFeed'));
      return;
    }
    await _generate(
      items,
      sources: packets,
      combine: !widget.detail,
      feedback: widget.detail ? const [] : journal.feedbackFor(agent.profile),
      notes: widget.detail
          ? const []
          : const ResearchRuntime().reportNotes(agent),
    );
  }

  Widget _top(List<PublicEvidence> events, bool busy) {
    final reports = journal.reports.where((r) => r.claims.isNotEmpty).toList();
    final visibleNotes = const ResearchRuntime().notes(agent);
    final feedback = journal.feedbackFor(agent.profile);
    final hasNotes = const ResearchRuntime().reportNotes(agent).isNotEmpty;
    final latest = reports
        .where(
          (r) =>
              r.review == null &&
              (r.noteCount > 0) == hasNotes &&
              r.sourceId == null &&
              r.locale == L10n.currentLocale.toLanguageTag(),
        )
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DetailPanel(
          children: [
            _sectionHeading(
              Icons.auto_awesome,
              L10n.t('combinedReport'),
              trailing: reports.isEmpty
                  ? null
                  : _sectionAction(
                      Icons.history,
                      L10n.t('reportHistory'),
                      _history,
                      key: const ValueKey('report-history'),
                    ),
            ),
            if (generating)
              _progress()
            else if (latest == null)
              Text(
                agent.plan.description.isEmpty
                    ? agent.name
                    : agent.plan.description,
                style: TextStyles.body13Grey,
              )
            else
              GestureDetector(
                key: const ValueKey('latest-report'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _report(latest),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppLayout.sectionGap,
                  children: [
                    Text(
                      latest.claims.first.text,
                      style: TextStyles.bodyRegular,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${AppDateTime.timestamp(latest.time)} · ${latest.model}',
                            style: TextStyles.body13Grey,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            if (feedback.isNotEmpty ||
                (visibleNotes.isNotEmpty &&
                    agent.profile.service != ModelService.rules))
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        if (feedback.isNotEmpty)
                          "${L10n.t('reportFeedback')} × ${feedback.length}",
                        if (visibleNotes.isNotEmpty &&
                            agent.profile.service != ModelService.rules)
                          "${L10n.t(agent.profile.remote ? 'shareReportNotes' : 'exploreNotes')} × ${visibleNotes.length}",
                      ].join(' · '),
                      style: TextStyles.body13Grey,
                    ),
                  ),
                  if (visibleNotes.isNotEmpty && agent.profile.remote)
                    Switch.adaptive(
                      key: const ValueKey('share-report-notes'),
                      value: agent.shareReportNotes,
                      onChanged: busy || generating
                          ? null
                          : widget.setShareNotes,
                    ),
                ],
              ),
            if (!generating && !preview)
              _ReportButton(
                onPressed: busy ? null : () => _request(events),
                refresh: latest != null,
              ),
          ],
        ),
        _gap,
        _options([
          appOptionTile(
            key: const ValueKey('open-news'),
            leading: Icon(
              Icons.dynamic_feed_outlined,
              size: 20,
              color: AppColors.accent,
            ),
            title: Text(
              '${L10n.t("exploreNews")} · ${_count(events.length)}',
              style: TextStyles.bodyMedium,
            ),
            subtitle: Text(
              desk.failed.contains(agent.id)
                  ? _failures()
                  : '${L10n.t("exploreFeed")} · ${agent.plan.sources.length}',
              style: TextStyles.body13Grey,
            ),
            onTap: generating ? null : _list,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else if (!preview)
                  IconButton(
                    icon: Icon(Icons.refresh, color: AppColors.accent),
                    tooltip: L10n.t('cryptoRefresh'),
                    onPressed:
                        agent.plan.paused ||
                            desk.transient ||
                            generating ||
                            agent.plan.sources.isEmpty
                        ? null
                        : () => _refresh(),
                  ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ]),
      ],
    );
  }

  String? requestingSource;
  final limits = <String, int>{};
  int days = 0;

  Widget _sourceGroup(
    String id,
    FeedSpec feed,
    List<PublicEvidence> items,
    bool busy,
    ResearchFailure? issue,
  ) {
    final uri = Uri.parse(feed.address);
    final stamp = journal.checked[id];
    final limit = limits[id] ?? 6;
    final title = feed.purpose.isEmpty ? uri.host : feed.purpose;
    return DetailPanel.list(
      key: ValueKey('source-$id'),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          key: PageStorageKey(id),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          shape: const Border(),
          collapsedShape: const Border(),
          title: _sectionHeading(
            Icons.rss_feed_rounded,
            title,
            trailing: Text(
              _count(items.length),
              style: TextStyles.body13Bold.copyWith(color: AppColors.accent),
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  L10n.t(feed.branch.label),
                  if (!preview) feed.purpose.isEmpty ? uri.path : uri.host,
                ].join(' · '),
                style: TextStyles.body13Grey,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (stamp != null)
                Text(
                  L10n.t('homeSubtitleRefresh').replaceAll(
                    '{time}',
                    AppDateTime.timestamp(
                      DateTime.fromMillisecondsSinceEpoch(stamp),
                    ),
                  ),
                  style: TextStyles.body13Grey,
                ),
              if (issue != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _problem(issue, persistent: true),
                    style: TextStyles.body13.copyWith(
                      color: AppColors.warningText,
                    ),
                  ),
                ),
            ],
          ),
          children: [
            if (issue != null && !agent.plan.paused && !desk.transient)
              TextButton.icon(
                key: ValueKey('retry-$id'),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(L10n.t('analysisRetry')),
                onPressed: busy || generating ? null : () => _refresh(id),
              ),
            if (items.isEmpty && issue == null)
              Text(L10n.t('exploreEmptyFeed'), style: TextStyles.body13Grey),
            if (items.isNotEmpty) ...[
              if (preview)
                TextButton.icon(
                  icon: const Icon(Icons.article_outlined),
                  label: Text(L10n.t('exploreReport')),
                  onPressed: () {
                    final report = journal.reports
                        .where((r) => r.sourceId == id)
                        .firstOrNull;
                    if (report != null) _report(report);
                  },
                )
              else
                _ReportButton(
                  loading: generating && requestingSource == id,
                  onPressed: busy || generating
                      ? null
                      : () {
                          requestingSource = id;
                          _request(items);
                        },
                ),
              _gap,
              AppOptionList(
                children: [for (final item in items.take(limit)) _row(item)],
              ),
              if (items.length > limit)
                TextButton(
                  onPressed: () => setState(() => limits[id] = limit + 12),
                  child: Text(L10n.t('profitExpand')),
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: desk,
    builder: (context, _) {
      final now = DateTime.now();

      final events = journal
          .visible(agent, bySource: true)
          .where(
            (e) =>
                days == 0 ||
                now.difference(e.publishedAt) < Duration(days: days),
          )
          .toList();
      final busy = desk.busy(agent.id);
      if (!widget.detail) return _top(events, busy);
      final issues = desk.failures(agent.id);
      final feeds = [
        for (final f in agent.plan.sources)
          (FeedSource(f.address, f.branch).id, f),
      ];
      final grouped = <String, List<PublicEvidence>>{};
      for (final event in events) {
        final id = journal.origins[event.id];
        if (id != null) (grouped[id] ??= []).add(event);
      }
      final header = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeading(
            Icons.dynamic_feed_outlined,
            '${L10n.t("exploreFeed")} · ${_count(feeds.length)}',
            trailing: preview
                ? null
                : busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _sectionAction(
                    Icons.refresh,
                    L10n.t('cryptoRefresh'),
                    agent.plan.paused ||
                            desk.transient ||
                            generating ||
                            feeds.isEmpty
                        ? null
                        : () => _refresh(),
                  ),
          ),
          if (desk.alertFailures.contains(agent.id) && agent.plan.alerts)
            Text(
              '${L10n.t("exploreUpdate")} · ${L10n.t("reminderAllow")}',
              style: TextStyles.body13.copyWith(color: AppColors.warningText),
            ),
          if (desk.scheduleError != null &&
              agent.plan.hours > 0 &&
              !agent.plan.paused)
            Text(
              '${Platform.isAndroid ? 'Android' : 'iOS'} · ${L10n.t("cryptoRefresh")} · ${L10n.t("activityDisabled")} (${desk.scheduleError})',
              style: TextStyles.body13.copyWith(color: AppColors.warningText),
            ),
          if (generating) _progress(),
          if (issues.isNotEmpty)
            Text(
              _failures(),
              style: TextStyles.body13.copyWith(color: AppColors.warningText),
            ),
          Wrap(
            spacing: AppLayout.sectionGap,
            children: [
              for (final d in [0, 1, 7])
                appChoiceChip(
                  label: Text(
                    d == 1
                        ? '24 h'
                        : L10n.t(d == 0 ? 'activityAll' : 'profitRange7d'),
                  ),
                  selected: d == days,
                  onSelected: (_) => setState(() {
                    days = d;
                    limits.clear();
                  }),
                ),
            ],
          ),
          if (feeds.isEmpty)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                widget.edit();
              },
              icon: const Icon(Icons.add),
              label: Text(L10n.t('researchSources')),
            ),
        ],
      );
      return RefreshIndicator.adaptive(
        onRefresh: () async {
          if (!desk.busy(agent.id) &&
              !generating &&
              !agent.plan.paused &&
              !desk.transient &&
              feeds.isNotEmpty) {
            await _refresh();
          }
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: _pagePadding,
          itemCount: feeds.length + 1,
          itemBuilder: (_, index) {
            if (index == 0) return header;
            final (id, feed) = feeds[index - 1];
            return Padding(
              padding: const EdgeInsets.only(top: AppLayout.sectionGap),
              child: _sourceGroup(
                id,
                feed,
                grouped[id] ?? const [],
                busy,
                issues[id],
              ),
            );
          },
        ),
      );
    },
  );
}
