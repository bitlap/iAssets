part of 'explore_page.dart';

enum _Section {
  feed('exploreFeed'),
  create('exploreNew'),
  agent('exploreAgent'),
  note('exploreNotes'),
  model('exploreModel');

  const _Section(this.label);
  final String label;
}

class _Editor extends StatefulWidget {
  const _Editor({
    required this.desk,
    required this.original,
    required this.initialPlan,
    this.template,
    required this.chooseModel,
    required this.ready,
    required this.demo,
    required this.protocols,
    this.calls,
    this.initialModel,
    this.replacing,
    required this.section,
    required this.save,
    required this.names,
    required this.library,
    this.holdingName,
    required this.companies,
    this.note,
  });
  final bool demo;
  final FeedProtocols protocols;
  final bool Function(ModelProfile) ready;
  final ResearchDesk desk;
  final ModelCalls? calls;
  final ModelProfile? initialModel, replacing;
  final ResearchAgent original;
  final ResearchPlan initialPlan;
  final ResearchAgent? template;
  final Future<ModelProfile?> Function(ModelProfile) chooseModel;
  final _Section section;
  final ResearchNote? note;
  final Set<String> names;
  final FeedLibrary library;
  final String? Function(ResearchStock)? holdingName;
  final Map<String, CompanyAgent> companies;
  final Future<void> Function(ResearchAgent?, FeedLibrary?) save;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  ResearchAgent get agent => widget.original;

  @override
  void didUpdateWidget(_Editor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.template;
    final next = widget.template;
    if (previous != null && next != null) {
      if (name == _availableName(previous.name, oldWidget.names)) {
        name = _availableName(next.name, widget.names);
      }
      if (description == previous.plan.description) {
        description = next.plan.description;
      }
    }
    if (section == _Section.agent) {
      if (name == oldWidget.original.name) name = agent.name;
      if (description == oldWidget.original.plan.description) {
        description = agent.plan.description;
      }
    }
  }

  late final section = widget.section;
  late final seed = widget.initialModel ?? agent.profile;
  late ModelProfile selectedModel = section == _Section.create
      ? const ModelProfile()
      : agent.profile;

  late bool reuseReports = section != _Section.agent || agent.reuseReports;
  late int combinedSourceLimit = section == _Section.agent
      ? agent.combinedSourceLimit
      : ResearchLimits.defaultCombinedSourceLimit;
  late int trendCount = section == _Section.agent
      ? agent.trendCount
      : ResearchLimits.defaultTrendCount;
  late ReadingLimits reading = section == _Section.agent
      ? agent.reading
      : ResearchLimits.reading;
  late bool webResearch = section == _Section.agent && agent.webResearch;
  late ModelProtocol protocol = seed.protocol;
  @override
  void initState() {
    super.initState();
    final source = widget.template;
    if (source == null) return;
    if (widget.ready(source.profile)) selectedModel = source.profile;
    webResearch = source.webResearch;
    reading = source.reading;
    combinedSourceLimit = source.combinedSourceLimit;
    trendCount = source.trendCount;
    reuseReports = source.reuseReports;
    prompts = source.prompts;
    final next = source.plan;
    description = next.description;
    hours = next.hours;
    // Keep the new agent's alert defaults and never inherit paid schedules.
    paused = next.paused;
    stocks.addAll(next.stocks);
    selectedFeeds.addAll(next.sources);
    name = _availableName(source.name, widget.names);
  }

  String _availableName(String base, Set<String> names) {
    var candidate = base;
    for (var i = 2; names.contains(candidate.toLowerCase()); i++) {
      final suffix = ' $i';
      candidate = base.characters.take(48 - suffix.length).toString() + suffix;
    }
    return candidate;
  }

  late ModelService service = seed.service;
  bool get _showModelFields =>
      widget.calls == null ||
      !profile.remote ||
      !profile.valid ||
      (service == ModelService.custom && widget.replacing == null);
  late String name = section == _Section.create ? '' : agent.name;
  late String model = seed.model, endpoint = seed.endpoint;
  late String note = widget.note?.text ?? '';
  bool saving = false;
  late final feeds = {
    for (final b in ResearchBranch.values)
      b: [
        for (final e in widget.library.entries.where(
          (e) => e.value.branch == b,
        ))
          _FeedDraft(e.value.address, e.value.purpose, e.key),
      ],
  };
  FeedLibrary get drafts => {
    for (final entry in feeds.entries)
      for (final f in entry.value)
        if (f.address.trim().isNotEmpty)
          f.id: (
            branch: entry.key,
            address: f.address.trim(),
            purpose: f.purpose,
          ),
  };
  late final initial = widget.initialPlan;
  late AgentPrompts prompts = section == _Section.create
      ? const AgentPrompts()
      : agent.prompts;
  late String description = initial.description;
  late final stocks = [...initial.savedStocks];
  late final selectedFeeds = {...initial.savedSources};
  bool get full => selectedFeeds.length >= ResearchLimits.maxSources;
  Widget _limitCount(int count, int limit) => Text(
    _selectionCount(count, limit),
    style: _ExploreText.detail.copyWith(
      color: count > limit ? _deleteColor : null,
    ),
  );
  late final sourceIndex = CompanySources.load().then(
    (value) => loadedIndex = value,
  );
  CompanySources? loadedIndex;
  bool showAllSuggestions = false;
  final discovered = <FeedSpec>{};

  Future<void> discover() async {
    if (full) return;
    final result = await ResearchNavigation.of(context).push<Set<FeedSpec>>(
      'discover',
      (_) => _DiscoverFeeds(
        stocks,
        {
          for (final f in [
            ...widget.library.values,
            ...selectedFeeds,
            ...discovered,
          ])
            f.address,
        },
        widget.protocols,
        selectedFeeds.length,
      ),
    );
    if (!mounted || result == null || result.isEmpty) return;
    setState(() {
      if (result.length + selectedFeeds.length > ResearchLimits.maxSources) {
        return;
      }
      discovered.addAll(result);
      selectedFeeds.addAll(result);
    });
  }

  void replaceStocks(List<ResearchStock> next) {
    stocks
      ..clear()
      ..addAll(next);
    showAllSuggestions = false;
    final index = loadedIndex;
    if (index == null) return;
    final keep = index
        .suggest(stocks, widget.library)
        .map((m) => m.feed)
        .toSet();
    // A saved subscription has its own lifecycle. Drop only uncommitted
    // additions whose last linked ticker was just removed.
    selectedFeeds.removeWhere(
      (f) =>
          !discovered.contains(f) &&
          !widget.library.containsValue(f) &&
          !keep.contains(f),
    );
  }

  Widget suggestions(List<SourceMatch> matches) {
    final visible = matches.take(showAllSuggestions ? matches.length : 3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(L10n.t('suggestedSources'), style: _ExploreText.title),
        _gap,
        for (final match in visible)
          Semantics(
            checked: false,
            child: appOptionTile(
              key: ValueKey('suggest-${match.feed.address}'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                match.feed.purpose.isEmpty
                    ? Uri.parse(match.feed.address).host
                    : StatisticLabels.source(
                        match.feed.purpose,
                        L10n.currentLang,
                      ),
                style: _ExploreText.title,
              ),
              subtitle: _tileDetail(
                Text(
                  [
                    L10n.t(
                      match.inLibrary
                          ? 'sourceInLibrary'
                          : 'sourceNotInLibrary',
                    ),
                    L10n.t(match.publisherLabel),
                    match.codes.join(' / '),
                  ].join(' · '),
                  style: _ExploreText.detail,
                ),
              ),
              trailing: _sourceSelection(false),
              onTap: full
                  ? null
                  : () => setState(() {
                      if (!full) selectedFeeds.add(match.feed);
                    }),
            ),
          ),
        if (visible.any((m) => m.kind == MatchKind.search))
          _explanation('gdeltHint'),
        if (matches.length > 3)
          TextButton(
            key: const ValueKey('more-suggestions'),
            onPressed: () =>
                setState(() => showAllSuggestions = !showAllSuggestions),
            child: Text(
              showAllSuggestions
                  ? L10n.t('profitCollapse')
                  : "${L10n.t('profitExpand')} (+${matches.length - 3})",
            ),
          ),
      ],
    );
  }

  late int hours = initial.hours;
  late final schedules = {...initial.reports};
  late bool alerts = initial.alerts, paused = initial.paused;
  ResearchPlan get plan => ResearchPlan(
    subscriptions: List.unmodifiable(selectedFeeds),
    description: description,
    stocks: List.unmodifiable(stocks),
    hours: hours,
    reports: Map.unmodifiable(schedules),
    alerts: alerts,
    paused: paused,
  );
  ModelProfile get profile => ModelProfile(
    service: service,
    model: model,
    endpoint: endpoint,
    protocol: protocol,
  );

  final _expandedGroups = <ResearchBranch>{};
  bool get _compactLibrary => widget.library.length > 24;

  Widget _libraryHeading(ResearchBranch branch, int count) {
    final open = _expandedGroups.contains(branch);
    return AppTapSurface(
      key: ValueKey('library-category-${branch.name}'),
      onTap: () => setState(() {
        if (open) {
          _expandedGroups.remove(branch);
        } else {
          _expandedGroups.add(branch);
        }
      }),
      child: _sectionHeading(
        Icons.rss_feed_rounded,
        L10n.t(branch.label),
        subtitle: _countLabel('exploreFeed', count),
        trailing: Icon(
          open ? Icons.expand_less : Icons.expand_more,
          size: 20,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  final groupLimits = <ResearchBranch, int>{};
  bool get _validLibrary {
    final next = drafts;
    return ResearchPlan(subscriptions: next.values.toList()).validData &&
        next.values
                .map((f) => ResearchPlan.canonicalFeedUrl(f.address))
                .toSet()
                .length ==
            next.length &&
        !mapEquals(next, widget.library);
  }

  bool get valid => switch (section) {
    _Section.feed => _validLibrary,
    _Section.agent || _Section.create =>
      plan.valid &&
          prompts.valid &&
          name.isNotEmpty &&
          !widget.names.contains(name.toLowerCase()) &&
          (!plan.startsReportComparedTo(initial) ||
              widget.ready(selectedModel)) &&
          (section == _Section.create ||
              webResearch != agent.webResearch ||
              reading != agent.reading ||
              combinedSourceLimit != agent.combinedSourceLimit ||
              trendCount != agent.trendCount ||
              reuseReports != agent.reuseReports ||
              !selectedModel.matches(agent.profile) ||
              name != agent.name ||
              !mapEquals(prompts.overrides, agent.prompts.overrides) ||
              jsonEncode(plan.toJson()) != jsonEncode(agent.plan.toJson())),
    _Section.note => note.trim().isNotEmpty && note != widget.note?.text,
    _Section.model =>
      profile.valid && !(widget.replacing?.matches(profile) ?? false),
  };

  ResearchAgent? result(bool remove) {
    switch (section) {
      case _Section.feed:
        return agent;
      case _Section.create:
        return ResearchAgent(
          name: name,
          profile: selectedModel,
          webResearch: webResearch,
          reading: reading,
          combinedSourceLimit: combinedSourceLimit,
          trendCount: trendCount,
          reuseReports: reuseReports,
          prompts: prompts,
          plan: plan,
          id: DateTime.now().microsecondsSinceEpoch.toString(),
        );
      case _Section.agent:
        return remove
            ? null
            : agent.copyWith(
                name: name,
                language:
                    name != agent.name || description != agent.plan.description
                    ? L10n.currentLang
                    : agent.language,
                profile: selectedModel,
                webResearch: webResearch,
                reading: reading,
                combinedSourceLimit: combinedSourceLimit,
                trendCount: trendCount,
                reuseReports: reuseReports,
                plan: plan,
                prompts: prompts,
              );
      case _Section.model:
        return agent.copyWith(profile: profile);
      case _Section.note:
        return agent.copyWith(
          notes: [
            if (!remove) widget.note!.edited(note),
            ...agent.notes.where((n) => n.id != widget.note!.id),
          ],
        );
    }
  }

  Future<void> submit({
    bool remove = false,
    ResearchCredential? shareAfterSave,
  }) async {
    if (saving) return;
    if (!remove && section == _Section.agent) {
      final kept = plan.sources.toSet();
      final removed = initial.savedSources.where((f) => !kept.contains(f));
      if (removed.isNotEmpty) {
        final yes = await ConfirmDeleteDialog.show(
          context,
          title: L10n.t('researchSources'),
          content: L10n.t('unlinkAgentSources'),
          details: Text(
            removed
                .map((f) => f.purpose.isEmpty ? f.address : f.purpose)
                .join(' · '),
          ),
          confirmText: L10n.t('btnSave'),
        );
        if (!mounted || !yes) return;
      }
    }
    if (section == _Section.feed) {
      final next = drafts;
      final removed = widget.library.entries
          .where((e) => next[e.key]?.address != e.value.address)
          .map(
            (e) => e.value.purpose.isEmpty ? e.value.address : e.value.purpose,
          );
      if (removed.isNotEmpty) {
        final yes = await ConfirmDeleteDialog.show(
          context,
          title: L10n.t('exploreFeed'),
          content: L10n.t('researchGlobal'),
          details: Text(removed.join(' · ')),
          confirmText: L10n.t('btnSave'),
        );
        if (!mounted || !yes) return;
      }
    }
    if (remove) {
      final confirmed = await ConfirmDeleteDialog.show(
        context,
        title: L10n.t('btnDelete'),
        content: L10n.t('deleteConfirm').replaceAll(
          '{name}',
          section == _Section.note ? L10n.t('exploreNotes') : agent.name,
        ),
      );
      if (!mounted || !confirmed) return;
    }
    setState(() => saving = true);
    try {
      if (!remove &&
          (section == _Section.agent || section == _Section.create) &&
          !widget.demo &&
          ((alerts && !initial.alerts) ||
              ReportKind.values.any(
                (k) => plan.schedule(k).notify && !initial.schedule(k).notify,
              ))) {
        final allowed = await ensureNotificationAccess(
          context,
          L10n.t('researchOptions'),
        );
        if (!mounted) return;
        if (!allowed) {
          setState(() => saving = false);
          return;
        }
      }
      final updated = result(remove);
      if (updated != null &&
          !widget.demo &&
          (section == _Section.agent || section == _Section.create) &&
          updated.plan.hasReports &&
          (updated.plan.startsReportComparedTo(initial) ||
              !updated.profile.matches(agent.profile))) {
        final accepted =
            !updated.profile.remote ||
            widget.desk.transient ||
            await ResearchCredential.forModel(updated.profile)
                .allowsReports(widget.desk.archive.db);
        if (!mounted) return;
        if (!accepted) {
          CenterToast.error(context, L10n.t('modelSharing'));
          setState(() => saving = false);
          return;
        }
      }
      await widget.save(updated, section == _Section.feed ? drafts : null);
      await shareAfterSave?.setReportSharing(widget.desk.archive.db, true);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      CenterToast.error(context, L10n.t('assetSaveFailed'));
    }
  }

  Widget field(
    String label,
    String value,
    ValueChanged<String> change, {
    int limit = 48,
    bool multi = false,
  }) => AppFormFieldGroup(
    label: label,
    child: TextFormField(
      style: TextStyles.inputText,
      key: ValueKey(label),
      initialValue: value,
      maxLength: limit,
      maxLines: multi ? 6 : 1,
      minLines: multi ? 3 : 1,
      autocorrect: false,
      enableSuggestions: false,
      decoration: appInputDecoration().copyWith(
        counterText: multi ? null : '',
        errorText:
            label == L10n.t('agentName') &&
                widget.names.contains(value.toLowerCase())
            ? L10n.t('btnAdded')
            : null,
      ),
      onChanged: (s) => setState(() => change(s.trim())),
    ),
  );

  Widget _readingLimit(
    IconData icon,
    String label,
    int current,
    List<int> options,
    ValueChanged<int> change, {
    required String hint,
  }) {
    final currentItem = GlobalKey();
    return AppPopupMenuButton<int>(
      alignEnd: true,
      onOpened: () {
        FocusScope.of(context).unfocus();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final item = currentItem.currentContext;
          if (item != null) {
            Scrollable.ensureVisible(item, alignment: .5);
          }
        });
      },
      key: ValueKey(label),
      tooltip: L10n.t(label),
      constraints: const BoxConstraints(
        minWidth: 136,
        maxWidth: 210,
        maxHeight: 360,
      ),
      onSelected: (value) => setState(() => change(value)),
      itemBuilder: (_) => [
        for (final n in options)
          PopupMenuItem<int>(
            key: n == current ? currentItem : null,
            value: n,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: AppMenuSelection(
              selected: n == current,
              child: Text(_count(n), style: TextStyles.body13),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppOptionSpacing.vertical,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              spacing: AppLayout.sectionGap,
              children: [
                Expanded(child: _sectionHeading(icon, L10n.t(label))),
                Text(
                  _count(current),
                  style: _ExploreText.title.copyWith(color: AppColors.accent),
                ),
                Icon(
                  Icons.arrow_drop_down,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
            _tileDetail(
              Text(
                L10n.t(hint).replaceAll('{count}', _count(current)),
                style: _ExploreText.detail,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _formCard(List<Widget> fields) => DetailPanel(
    children: [
      Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppFormSpacing.inputField,
          children: fields,
        ),
      ),
    ],
  );

  Future<void> addFromCatalog() async {
    final global = section == _Section.feed;
    final existing = global
        ? drafts.values
        : [...widget.library.values, ...discovered, ...selectedFeeds];
    final result = await ResearchNavigation.of(context).push<Set<FeedSpec>>(
      'feeds',
      (_) => _FeedPicker(
        {for (final f in existing) ResearchPlan.canonicalFeedUrl(f.address): f},
        inLibrary: widget.library.values
            .map((f) => ResearchPlan.canonicalFeedUrl(f.address))
            .toSet(),
        linked: global
            ? null
            : selectedFeeds
                  .map((f) => ResearchPlan.canonicalFeedUrl(f.address))
                  .toList(),
      ),
    );
    if (!mounted || result == null || result.isEmpty) return;
    setState(() {
      if (!global) {
        if (result.length + selectedFeeds.length > ResearchLimits.maxSources) {
          return;
        }
        discovered.addAll(
          result.where((f) => !widget.library.containsValue(f)),
        );
        selectedFeeds.addAll(result);
        return;
      }
      for (final source in result) {
        _expandedGroups.add(source.branch);
        final group = feeds[source.branch]!;
        final index = group.indexWhere(
          (f) => f.address.isEmpty && f.purpose.isEmpty,
        );
        final draft = _FeedDraft(source.address, source.purpose);
        if (index < 0) {
          group.insert(0, draft);
        } else {
          group[index] = draft;
        }
      }
    });
  }

  Future<void> _addNewsSource(BuildContext anchor) async {
    FocusScope.of(anchor).unfocus();
    final category = await showAppMenu<ResearchBranch>(
      context: anchor,
      alignEnd: true,
      constraints: const BoxConstraints(
        minWidth: 164,
        maxWidth: 280,
        maxHeight: 360,
      ),
      items: [
        for (final category in ResearchBranch.values)
          PopupMenuItem(
            value: category,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Text(L10n.t(category.label), style: TextStyles.body13),
          ),
      ],
    );
    if (!mounted || category == null) return;
    setState(() {
      _expandedGroups.add(category);
      final items = feeds[category]!;
      if (items.every((f) => f.address.trim().isNotEmpty)) {
        items.insert(0, _FeedDraft('', ''));
      }
      final draft = items.firstWhere((f) => f.address.trim().isEmpty);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = draft.anchor.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(target, alignment: 0.3);
        }
      });
    });
  }

  Widget _catalogEntry() => TextButton.icon(
    key: const ValueKey('feed-catalog'),
    icon: const Icon(Icons.search_rounded, size: 19),
    label: Text(L10n.t('sourceCatalog')),
    onPressed: section != _Section.feed && full ? null : addFromCatalog,
  );

  Widget _sourceChip(FeedSpec feed) => Tooltip(
    message: feed.address,
    child: appChoiceChip(
      embedded: true,
      key: ValueKey(feed.address + feed.branch.name),
      label: Text(
        feed.purpose.isEmpty
            ? feed.address
            : StatisticLabels.source(feed.purpose, L10n.currentLang),
        overflow: TextOverflow.ellipsis,
      ),
      selected: selectedFeeds.contains(feed),
      onSelected: full && !selectedFeeds.contains(feed)
          ? null
          : (on) => setState(() {
              if (on) {
                if (full) return;
                selectedFeeds.add(feed);
              } else {
                selectedFeeds.remove(feed);
                discovered.remove(feed);
              }
            }),
    ),
  );

  List<Widget> _linkedSources(AsyncSnapshot<CompanySources> snapshot) {
    final used = {
      for (final f in selectedFeeds) ResearchPlan.canonicalFeedUrl(f.address),
    };
    final matches =
        snapshot.data?.suggest(stocks, widget.library, exclude: used) ?? [];
    used.addAll(
      matches.map((m) => ResearchPlan.canonicalFeedUrl(m.feed.address)),
    );
    final others = <ResearchBranch, List<FeedSpec>>{};
    for (final feed in widget.library.values) {
      if (used.add(ResearchPlan.canonicalFeedUrl(feed.address))) {
        (others[feed.branch] ??= []).add(feed);
      }
    }

    Widget chips(Iterable<FeedSpec> items) => Wrap(
      spacing: AppLayout.sectionGap,
      runSpacing: AppLayout.listItemGap,
      children: items.map(_sourceChip).toList(),
    );

    return [
      if (selectedFeeds.isNotEmpty) ...[
        Text(L10n.t('reportsLinked'), style: _ExploreText.title),
        chips(selectedFeeds),
      ],
      if (stocks.isNotEmpty) ...[
        if (selectedFeeds.isNotEmpty) const AppDivider(height: 1),
        if (snapshot.hasError)
          Text(L10n.t('exploreFailure'), style: _ExploreText.detail),
        if (matches.isNotEmpty) suggestions(matches),
        TextButton.icon(
          key: const ValueKey('discover-feeds'),
          icon: const Icon(Icons.travel_explore),
          label: Text(L10n.t('discoverFeeds')),
          onPressed: full ? null : discover,
        ),
      ],
      if (others.isNotEmpty) ...[
        if (selectedFeeds.isNotEmpty || stocks.isNotEmpty)
          const AppDivider(height: 1),
        Text(L10n.t('otherLibrarySources'), style: _ExploreText.title),
        for (final branch in ResearchBranch.values)
          if (others[branch] case final items?) ...[
            _libraryHeading(branch, items.length),
            if (_expandedGroups.contains(branch)) chips(items),
          ],
      ],
      _catalogEntry(),
    ];
  }

  List<Widget> fields() {
    switch (section) {
      case _Section.feed:
        final urlCounts = <String, int>{};
        for (final feed in feeds.values.expand((group) => group)) {
          urlCounts.update(
            feed.address.trim(),
            (n) => n + 1,
            ifAbsent: () => 1,
          );
        }
        return [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(L10n.t('sourceInLibrary'), style: _ExploreText.title),
              _catalogEntry(),
              Builder(
                builder: (anchor) => TextButton.icon(
                  key: const ValueKey('feed-manual'),
                  icon: const Icon(Icons.add, size: 19),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(L10n.t('addNewsSource'))),
                      const Icon(Icons.arrow_drop_down, size: 18),
                    ],
                  ),
                  onPressed: () => _addNewsSource(anchor),
                ),
              ),
            ],
          ),
          _explanation('researchGlobal'),
          for (final b in ResearchBranch.values)
            if (feeds[b]!.isNotEmpty) ...[
              if (_compactLibrary)
                _libraryHeading(b, feeds[b]!.length)
              else
                _sectionHeading(
                  Icons.rss_feed_rounded,
                  L10n.t(b.label),
                  subtitle: _countLabel('exploreFeed', feeds[b]!.length),
                ),
              if (!_compactLibrary || _expandedGroups.contains(b)) ...[
                for (final f in feeds[b]!.take(groupLimits[b] ?? 12))
                  KeyedSubtree(
                    key: f.anchor,
                    child: ExpansionTile(
                      minTileHeight: AppOptionSpacing.height,
                      shape: const Border(),
                      collapsedShape: const Border(),
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.symmetric(
                        vertical: AppLayout.sectionGap,
                      ),
                      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                      initiallyExpanded: f.address.isEmpty,
                      title: Text(
                        f.address.isEmpty
                            ? L10n.t('addNewsSource')
                            : f.host ?? widget.protocols.label,
                        style: _ExploreText.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: f.address.isEmpty
                          ? null
                          : _tileDetail(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: AppLayout.listItemGap,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.edit_note_rounded,
                                        size: 18,
                                        color: f.purpose.isEmpty
                                            ? _ExploreText.detail.color
                                            : AppColors.accent,
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          "${L10n.t('activityNote')} · ${f.purpose.isEmpty ? '—' : f.purpose}",
                                          style: f.purpose.isEmpty
                                              ? _ExploreText.detail
                                              : _ExploreText.body,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (Uri.tryParse(f.address) case final uri?)
                                    if (CompanySources.publisher(uri)
                                        case final type?)
                                      Text(
                                        L10n.t(type),
                                        style: _ExploreText.detail,
                                      ),
                                  Text(
                                    f.address,
                                    style: _ExploreText.detail,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                      children: [
                        TextFormField(
                          key: ValueKey('feed-${b.name}'),
                          initialValue: f.address,
                          style: TextStyles.inputText,
                          maxLines: 3,
                          minLines: 1,
                          textInputAction: TextInputAction.done,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: appInputDecoration(hintText: 'https://…')
                              .copyWith(
                                errorMaxLines: 3,
                                errorText: f.address.trim().isEmpty
                                    ? null
                                    : !ResearchPlan.accepts(f.address.trim())
                                    ? L10n.t('operationInvalidData')
                                    : (urlCounts[f.address.trim()] ?? 0) > 1
                                    ? L10n.t('sourceDuplicateUrl')
                                    : null,
                                suffixIcon: IconButton(
                                  tooltip: L10n.t('btnDelete'),
                                  color: _deleteColor,
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () => setState(() {
                                    feeds[b]!.remove(f);
                                  }),
                                ),
                              ),
                          onChanged: (url) => setState(() => f.address = url),
                        ),
                        if (f.address.isNotEmpty) ...[
                          _gap,
                          Text(
                            L10n.t('activityNote'),
                            style: _ExploreText.detail,
                          ),
                          _gap,
                          TextFormField(
                            key: ValueKey('feed-note-${f.id}'),
                            initialValue: f.purpose,
                            maxLength: 48,
                            style: TextStyles.inputText,
                            decoration: appInputDecoration(),
                            onChanged: (s) =>
                                setState(() => f.purpose = s.trim()),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (feeds[b]!.length > (groupLimits[b] ?? 12))
                  TextButton(
                    onPressed: () => setState(
                      () => groupLimits[b] = (groupLimits[b] ?? 12) + 24,
                    ),
                    child: Text(
                      '${L10n.t("profitExpand")} (+${feeds[b]!.length - (groupLimits[b] ?? 12)})',
                    ),
                  ),
              ],
            ],
        ];
      case _Section.create:
      case _Section.agent:
        return [
          DetailPanel.list(
            child: AppTapSurface(
              key: const ValueKey('choose-model'),
              minimumSize: const Size(44, AppOptionSpacing.height),
              onTap: () async {
                final next = await widget.chooseModel(selectedModel);
                if (mounted && next != null) {
                  setState(() {
                    selectedModel = next;
                  });
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppOptionSpacing.vertical,
                ),
                child: Row(
                  spacing: AppLayout.sectionGap,
                  children: [
                    Icon(Icons.hub_outlined, size: 18, color: AppColors.accent),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: AppLayout.listItemGap,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            L10n.t('useModel'),
                            style: TextStyles.sectionTitle,
                          ),
                          Text(
                            widget.ready(selectedModel)
                                ? '${selectedModel.vendorLabel} · ${selectedModel.model}'
                                : L10n.t('selectTestedModel'),
                            style: _ExploreText.detail,
                          ),
                        ],
                      ),
                    ),
                    _disclosure,
                  ],
                ),
              ),
            ),
          ),
          _formCard([
            field(L10n.t('agentName'), name, (s) => name = s),
            field(
              L10n.t('researchDescription'),
              description,
              (v) => description = v,
              limit: 512,
              multi: true,
            ),
            _explanation('goalPrivacy'),
          ]),
          _formCard([
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionHeading(
                  Icons.show_chart_rounded,
                  L10n.t('researchStocks'),
                  trailing: _limitCount(
                    stocks.length,
                    ResearchLimits.maxStocks,
                  ),
                ),
                _tileDetail(
                  _explanation(
                    stocks.length > ResearchLimits.maxStocks
                        ? 'agentOverLimit'
                        : 'researchStockHint',
                  ),
                ),
              ],
            ),
            for (final stock in stocks)
              _StockLine(
                stock,
                widget.holdingName,
                widget.companies,
                IconButton(
                  tooltip: L10n.t('btnDelete'),
                  onPressed: () =>
                      setState(() => replaceStocks([...stocks]..remove(stock))),
                  color: _deleteColor,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
              ),
            TextButton.icon(
              icon: const Icon(Icons.search),
              label: Text(L10n.t('addStockBySearch')),
              onPressed: () async {
                final result = await ResearchNavigation.of(context)
                    .push<List<ResearchStock>>(
                      'stocks',
                      (_) => _ResearchPicker(
                        stocks,
                        widget.holdingName,
                        widget.companies,
                      ),
                    );
                if (mounted && result != null) {
                  setState(() {
                    replaceStocks(result);
                  });
                }
              },
            ),
          ]),
          _interactivePanel(
            ExpansionTile(
              minTileHeight: AppOptionSpacing.height,
              key: const ValueKey('agent-sources'),
              childrenPadding: const EdgeInsets.only(
                bottom: AppFormSpacing.action,
              ),
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: _sectionHeading(
                Icons.rss_feed_rounded,
                L10n.t('researchSources'),
                trailing: _limitCount(
                  selectedFeeds.length,
                  ResearchLimits.maxSources,
                ),
              ),
              subtitle: _tileDetail(
                _explanation(
                  selectedFeeds.length > ResearchLimits.maxSources
                      ? 'agentOverLimit'
                      : 'researchSourcesHint',
                ),
              ),
              children: [
                FutureBuilder<CompanySources>(
                  future: stocks.isEmpty ? null : sourceIndex,
                  builder: (_, snapshot) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppLayout.sectionGap,
                    children: _linkedSources(snapshot),
                  ),
                ),
              ],
            ),
          ),
          if (widget.ready(selectedModel) && !widget.demo)
            DetailPanel.list(
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    appSwitchTile(
                      key: const ValueKey('web-research'),
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: AppLayout.listItemGap,
                      ),
                      title: _sectionHeading(
                        Icons.language,
                        L10n.t('webResearch'),
                      ),
                      subtitle: _tileDetail(
                        Text(
                          !webResearch
                              ? L10n.t('webResearchOff')
                              : [
                                  if (selectedModel.nativeSearch)
                                    L10n.t('webToolsHint')
                                  else if (selectedModel.nativeRead)
                                    L10n.t('webReadHint'),
                                  L10n.t('webArticleHint'),
                                ].join(' '),
                          style: _ExploreText.detail,
                        ),
                      ),
                      value: webResearch,
                      onChanged: saving
                          ? null
                          : (v) => setState(() => webResearch = v),
                    ),
                    if (webResearch) ...[
                      const AppDivider(height: 1),
                      _readingLimit(
                        Icons.article_outlined,
                        'webArticleLimit',
                        reading.articles,
                        List.generate(ResearchLimits.maxArticles, (i) => i + 1),
                        (value) => reading = (
                          articles: value,
                          characters: reading.characters,
                        ),
                        hint: 'webArticleLimitHint',
                      ),
                      const AppDivider(height: 1),
                      _readingLimit(
                        Icons.short_text_rounded,
                        'webExcerptLimit',
                        reading.characters,
                        ResearchLimits.excerptSizes,
                        (value) => reading = (
                          articles: reading.articles,
                          characters: value,
                        ),
                        hint: 'webExcerptLimitHint',
                      ),
                    ],
                  ],
                ),
              ),
            ),
          _interactivePanel(
            Column(
              children: [
                appSwitchTile(
                  key: const ValueKey('reuse-reports'),
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: AppLayout.listItemGap,
                  ),
                  title: _sectionHeading(
                    Icons.cached_rounded,
                    L10n.t('reuseReports'),
                  ),
                  subtitle: _tileDetail(
                    Text(
                      L10n.t('reuseReportsHint'),
                      style: _ExploreText.detail,
                    ),
                  ),
                  value: reuseReports,
                  onChanged: saving
                      ? null
                      : (value) => setState(() => reuseReports = value),
                ),
                const AppDivider(height: 1),
                _readingLimit(
                  Icons.rss_feed_rounded,
                  'combinedSourceLimit',
                  combinedSourceLimit,
                  ResearchLimits.combinedSourceLimits,
                  (value) => combinedSourceLimit = value,
                  hint: 'combinedSourceHint',
                ),
                const AppDivider(height: 1),
                _readingLimit(
                  Icons.trending_up,
                  'trendCount',
                  trendCount,
                  ResearchLimits.trendCounts,
                  (value) => trendCount = value,
                  hint: 'trendCountHint',
                ),
              ],
            ),
          ),
          _interactivePanel(
            _AutomationSettings(
              plan: plan,
              demo: widget.demo,
              modelReady: widget.ready(selectedModel),
              onFeed: (refresh, h, notify) => setState(() {
                paused = !refresh;
                hours = h;
                alerts = notify;
              }),
              onReport: (kind, value) =>
                  setState(() => schedules[kind] = value),
            ),
          ),
          _interactivePanel(
            _PromptFields(
              prompts: prompts,
              onChanged: (value) => setState(() => prompts = value),
            ),
          ),
        ];
      case _Section.note:
        return [
          field(
            L10n.t('exploreNotes'),
            note,
            (s) => note = s,
            limit: 1200,
            multi: true,
          ),
        ];
      case _Section.model:
        return [
          _sectionHeading(Icons.hub_outlined, _service(service)),
          if (service != ModelService.custom || widget.replacing != null)
            Text(model, style: _ExploreText.title),
          if (widget.replacing == null && service == ModelService.custom) ...[
            field('Model ID', model, (s) => model = s, limit: 160),
            Wrap(
              spacing: AppLayout.sectionGap,
              children: [
                for (final value in ModelProtocol.values)
                  appChoiceChip(
                    embedded: true,
                    label: Text(value.label),
                    selected: protocol == value,
                    onSelected: (_) => setState(() => protocol = value),
                  ),
              ],
            ),
            field('HTTPS', endpoint, (s) => endpoint = s, limit: 320),
          ],
          if (!profile.valid && model.isNotEmpty && endpoint.isNotEmpty)
            Text(L10n.t('operationInvalidData'), style: _ExploreText.detail),
        ];
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: _frame(
      context,
      L10n.t(section.label),
      AbsorbPointer(
        absorbing: saving,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: _pagePadding,
          children: [
            if (section == _Section.create || section == _Section.agent)
              Column(spacing: AppLayout.sectionGap, children: fields())
            else if (section != _Section.model || _showModelFields)
              _formCard(fields()),
            if (section != _Section.model || _showModelFields) _gap,
            if (section == _Section.model && profile.remote) ...[
              if (widget.calls == null)
                _explanation('demoHint')
              else if (profile.valid)
                _ModelKey(
                  profile,
                  ModelCalls(
                    widget.calls!.db,
                    ResearchCredential.forModel(profile).budget,
                  ),
                  key: ValueKey(jsonEncode(profile.toJson())),
                  onCommit: (credential) => submit(shareAfterSave: credential),
                ),
            ] else
              AppActionButton(
                text: L10n.t('btnSave'),
                loading: saving,
                autoLoading: false,
                onTap: valid ? () => submit() : null,
              ),
            if (section == _Section.agent ||
                (section == _Section.note && widget.note != null)) ...[
              _gap,
              _deleteAction(
                L10n.t('btnDelete'),
                saving ? null : () => submit(remove: true),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _FeedDraft {
  final anchor = GlobalKey();
  static int _counter = 0;
  final String id;
  _FeedDraft(this.address, this.purpose, [String? key])
    : id =
          key ??
          'custom-${DateTime.now().microsecondsSinceEpoch}-${_counter++}';
  String? get host {
    final host = Uri.tryParse(address.trim())?.host;
    return host == null || host.isEmpty ? null : host;
  }

  String address;
  String purpose;
}

class _PromptFields extends StatefulWidget {
  const _PromptFields({required this.prompts, required this.onChanged});
  final AgentPrompts prompts;
  final ValueChanged<AgentPrompts> onChanged;
  @override
  State<_PromptFields> createState() => _PromptFieldsState();
}

class _PromptFieldsState extends State<_PromptFields> {
  late final fields = {
    for (final kind in PromptKind.values)
      kind: TextEditingController(text: widget.prompts[kind]),
  };

  String _language = L10n.currentLang;

  @override
  void didUpdateWidget(_PromptFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_language == L10n.currentLang) return;
    _language = L10n.currentLang;
    for (final kind in PromptKind.values) {
      if (widget.prompts.overrides.containsKey(kind)) continue;
      final controller = fields[kind]!;
      final text = widget.prompts.preset(kind);
      if (controller.text != text) controller.text = text;
    }
  }

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void restore([PromptKind? only]) {
    FocusScope.of(context).unfocus();
    var next = widget.prompts;
    for (final kind in PromptKind.values) {
      if (only != null && kind != only) continue;
      final text = next.preset(kind);
      fields[kind]!.text = text;
      next = next.change(kind, text);
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    minTileHeight: AppOptionSpacing.height,
    key: const ValueKey('agent-prompts'),
    childrenPadding: const EdgeInsets.only(bottom: AppFormSpacing.action),
    tilePadding: EdgeInsets.zero,
    shape: const Border(),
    collapsedShape: const Border(),
    title: _sectionHeading(Icons.tune_rounded, L10n.t('agentPrompts')),
    subtitle: _tileDetail(_explanation('promptNotice')),
    children: [
      for (final kind in PromptKind.values) ...[
        Row(
          children: [
            Expanded(
              child: Text(L10n.t(kind.label), style: _ExploreText.title),
            ),
            IconButton(
              key: ValueKey('reset-${kind.name}'),
              tooltip: L10n.t('promptReset'),
              onPressed: widget.prompts.overrides.containsKey(kind)
                  ? () => restore(kind)
                  : null,
              color: AppColors.accent,
              icon: const Icon(Icons.restore_rounded, size: 20),
            ),
          ],
        ),
        TextField(
          key: ValueKey('prompt-${kind.name}'),
          controller: fields[kind],
          autocorrect: false,
          enableSuggestions: false,
          minLines: 2,
          maxLines: 6,
          maxLength: 1200,
          style: TextStyles.inputText,
          decoration: appInputDecoration().copyWith(
            hintText: widget.prompts.preset(kind),
            errorText: fields[kind]!.text.trim().isEmpty
                ? L10n.t('promptReset')
                : null,
          ),
          onChanged: (value) =>
              widget.onChanged(widget.prompts.change(kind, value)),
        ),
      ],
      TextButton.icon(
        key: const ValueKey('reset-prompts'),
        icon: const Icon(Icons.restore_rounded),
        onPressed: widget.prompts.overrides.isEmpty ? null : () => restore(),
        label: Text(L10n.t('promptReset')),
      ),
    ],
  );
}
