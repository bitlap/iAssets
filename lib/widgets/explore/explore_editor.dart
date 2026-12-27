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
    required this.original,
    required this.templates,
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
    this.isHeld,
    this.note,
    this.report,
  });
  final bool demo;
  final FeedProtocols protocols;
  final bool Function(ModelProfile) ready;
  final ModelCalls? calls;
  final ModelProfile? initialModel, replacing;
  final ResearchAgent original;
  final List<ResearchAgent> templates;
  final Future<ModelProfile?> Function(ModelProfile) chooseModel;
  final _Section section;
  final ResearchNote? note;
  final ResearchReport? report;
  final Set<String> names;
  final FeedLibrary library;
  final bool Function(ResearchStock)? isHeld;
  final Future<void> Function(ResearchAgent?, FeedLibrary?) save;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final agent = widget.original;
  late final section = widget.section;
  late final seed = widget.initialModel ?? agent.profile;
  late ModelProfile selectedModel = section == _Section.create
      ? const ModelProfile()
      : agent.profile;

  late ReadingLimits reading = section == _Section.agent
      ? agent.reading
      : ResearchLimits.reading;
  late bool webResearch = section == _Section.agent && agent.webResearch;
  late ModelProtocol protocol = seed.protocol;
  ResearchAgent? template;
  ModelProfile? manualModel;

  void _pickTemplate(int index) => setState(() {
    final source = widget.templates[index];
    template = source.id == template?.id
        ? null
        : resolveTemplate(source, widget.library);
    final next = template?.plan ?? const ResearchPlan();
    final profile = template?.profile;
    selectedModel =
        manualModel ??
        (profile != null && widget.ready(profile)
            ? profile
            : const ModelProfile());
    webResearch = template?.webResearch ?? false;
    reading = template?.reading ?? ResearchLimits.reading;
    prompts = template?.prompts ?? const AgentPrompts();
    description = next.description;
    hours = next.hours;
    minute = next.dailyMinute;
    alerts = next.alerts;
    paused = next.paused;
    discovered.clear();
    replaceStocks(next.stocks);
    selectedFeeds
      ..clear()
      ..addAll(next.sources);
    final base = template?.name ?? '';
    name = base;
    for (var i = 2; widget.names.contains(name.toLowerCase()); i++) {
      final suffix = ' $i';
      name = base.characters.take(48 - suffix.length).toString() + suffix;
    }
  });

  late ModelService service = seed.service;
  late String name = section == _Section.create ? '' : agent.name;
  late String model = seed.model, endpoint = seed.endpoint;
  late bool remember = widget.note?.remember ?? (widget.report != null);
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
  late final initial = section == _Section.create
      ? const ResearchPlan()
      : agent.plan;
  late AgentPrompts prompts = section == _Section.create
      ? const AgentPrompts()
      : agent.prompts;
  late String description = initial.description;
  late final stocks = [...initial.stocks];
  late final selectedFeeds = {...initial.sources};
  late final sourceIndex = CompanySources.load().then(
    (value) => loadedIndex = value,
  );
  CompanySources? loadedIndex;
  bool showAllSuggestions = false;
  final discovered = <FeedSpec>{};

  Future<void> discover() async {
    final result = await Navigator.push<Set<FeedSpec>>(
      context,
      MaterialPageRoute(
        builder: (_) => _DiscoverFeeds(stocks, {
          for (final f in [
            ...widget.library.values,
            ...selectedFeeds,
            ...discovered,
          ])
            f.address,
        }, widget.protocols),
      ),
    );
    if (!mounted || result == null || result.isEmpty) return;
    setState(() {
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

  Widget suggestions() => FutureBuilder<CompanySources>(
    future: sourceIndex,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Text(L10n.t('exploreFailure'), style: _ExploreText.detail);
      }
      final index = snapshot.data;
      if (index == null) return const SizedBox.shrink();
      final matches = index.suggest(stocks, widget.library);
      matches.removeWhere((m) => discovered.contains(m.feed));
      if (matches.isEmpty) return const SizedBox.shrink();
      final visible = matches.take(showAllSuggestions ? matches.length : 3);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeading(Icons.rss_feed_rounded, L10n.t('suggestedSources')),
          _gap,
          for (final match in visible)
            Semantics(
              checked: selectedFeeds.contains(match.feed),
              child: appOptionTile(
                key: ValueKey('suggest-${match.feed.address}'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  match.feed.purpose.isEmpty
                      ? Uri.parse(match.feed.address).host
                      : match.feed.purpose,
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
                trailing: _sourceSelection(selectedFeeds.contains(match.feed)),
                onTap: () => setState(() {
                  if (!selectedFeeds.add(match.feed)) {
                    selectedFeeds.remove(match.feed);
                  }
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
    },
  );
  late int hours = initial.hours;
  late int? minute = initial.dailyMinute;
  late bool alerts = initial.alerts, paused = initial.paused;
  ResearchPlan get plan => ResearchPlan(
    subscriptions: List.unmodifiable(selectedFeeds),
    description: description,
    stocks: List.unmodifiable(stocks),
    hours: hours,
    dailyMinute: minute,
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
        '${L10n.t(branch.label)} · ${_count(count)}',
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
    return next.values.map((f) => f.address).toSet().length == next.length &&
        ResearchPlan(subscriptions: next.values.toList()).valid &&
        !mapEquals(next, widget.library);
  }

  bool get valid => switch (section) {
    _Section.feed => _validLibrary,
    _Section.agent || _Section.create =>
      widget.ready(selectedModel) &&
          plan.valid &&
          prompts.valid &&
          name.isNotEmpty &&
          !widget.names.contains(name.toLowerCase()) &&
          (section == _Section.create ||
              webResearch != agent.webResearch ||
              reading != agent.reading ||
              !selectedModel.matches(agent.profile) ||
              name != agent.name ||
              !mapEquals(prompts.overrides, agent.prompts.overrides) ||
              jsonEncode(plan.toJson()) != jsonEncode(agent.plan.toJson())),
    _Section.note =>
      note.trim().isNotEmpty &&
          (note != widget.note?.text || remember != widget.note?.remember),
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
          prompts: prompts,
          plan: plan,
          id: DateTime.now().microsecondsSinceEpoch.toString(),
        );
      case _Section.agent:
        return remove
            ? null
            : agent.copyWith(
                name: name,
                profile: selectedModel,
                webResearch: webResearch,
                reading: reading,
                plan: plan,
                prompts: prompts,
              );
      case _Section.model:
        return agent.copyWith(profile: profile);
      case _Section.note:
        return agent.copyWith(
          notes: [
            if (!remove)
              widget.note?.edited(note, remember: remember) ??
                  ResearchNote(
                    note,
                    DateTime.now(),
                    origin: widget.report!.key,
                    remember: remember,
                  ),
            ...agent.notes.where((n) => n != widget.note),
          ],
        );
    }
  }

  Future<void> submit({bool remove = false}) async {
    if (saving) return;
    if (!remove && section == _Section.agent) {
      final kept = plan.sources.toSet();
      final removed = initial.sources.where((f) => !kept.contains(f));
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
          !paused &&
          (alerts || minute != null) &&
          (alerts != initial.alerts ||
              minute != initial.dailyMinute ||
              initial.paused)) {
        final allowed = Platform.isAndroid
            ? await DepositReminders.instance.allowed(request: true)
            : await exploreChannel.invokeMethod<bool>('permission');
        if (!mounted) return;
        if (allowed != true) {
          setState(() => saving = false);
          CenterToast.warning(context, L10n.t('reminderAllow'));
          return;
        }
      }
      await widget.save(
        result(remove),
        section == _Section.feed ? drafts : null,
      );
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

  Widget toggle(String key, bool value, ValueChanged<bool> update) =>
      appOptionTile(
        title: Text(L10n.t(key), style: _ExploreText.title),
        contentPadding: EdgeInsets.zero,
        trailing: Switch.adaptive(
          value: value,
          onChanged: (v) => setState(() => update(v)),
        ),
      );

  Widget _readingLimit(
    String label,
    int current,
    List<int> options,
    ValueChanged<int> change,
  ) {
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
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          spacing: AppLayout.sectionGap,
          children: [
            Expanded(child: Text(L10n.t(label), style: _ExploreText.title)),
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

  Future<void> addFromCatalog([ResearchBranch? branch]) async {
    final global = section == _Section.feed;
    final existing = global
        ? drafts.values
        : [...widget.library.values, ...discovered, ...selectedFeeds];
    final result = await Navigator.push<Set<FeedSpec>>(
      context,
      MaterialPageRoute(
        builder: (_) => _FeedPicker(
          {for (final f in existing) f.address: f},
          inLibrary: widget.library.values.map((f) => f.address).toSet(),
          initialGroup: branch,
          linked: global ? null : selectedFeeds.map((f) => f.address).toSet(),
        ),
      ),
    );
    if (!mounted || result == null || result.isEmpty) return;
    setState(() {
      if (!global) {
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

  Widget _catalogEntry() => TextButton.icon(
    key: const ValueKey('feed-catalog'),
    icon: const Icon(Icons.search_rounded, size: 19),
    label: Text(L10n.t('sourceCatalog')),
    onPressed: addFromCatalog,
  );

  late final directory = CatalogFeed.load();

  Widget _sourceChip(FeedSpec feed, {bool preset = false}) => Tooltip(
    message: feed.address,
    child: appChoiceChip(
      embedded: true,
      key: ValueKey(feed.address + feed.branch.name),
      avatar: preset ? const Icon(Icons.add, size: 16) : null,
      label: Text(
        feed.purpose.isEmpty ? feed.address : feed.purpose,
        overflow: TextOverflow.ellipsis,
      ),
      selected: selectedFeeds.contains(feed),
      onSelected: (on) => setState(() {
        if (on) {
          if (preset) discovered.add(feed);
          selectedFeeds.add(feed);
        } else {
          selectedFeeds.remove(feed);
        }
      }),
    ),
  );

  List<Widget> _linkedSources(List<CatalogFeed> catalog) {
    final available = {
      ...widget.library.values,
      ...discovered,
      ...selectedFeeds,
    };
    final addresses = available.map((f) => f.address).toSet();
    final groups = <(bool, ResearchBranch), List<FeedSpec>>{};
    for (final feed in available) {
      (groups[(selectedFeeds.contains(feed), feed.branch)] ??= []).add(feed);
    }
    final choices = <ResearchBranch, List<FeedSpec>>{};
    final totals = <ResearchBranch, int>{};
    final branches = available.map((f) => f.branch).toSet();
    for (final item in catalog) {
      final f = item.source;
      if (!branches.contains(f.branch)) continue;
      totals[f.branch] = (totals[f.branch] ?? 0) + 1;
      if (!addresses.contains(f.address)) {
        (choices[f.branch] ??= []).add(f);
      }
    }
    return [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(L10n.t('reportsLinked'), style: _ExploreText.title),
          _catalogEntry(),
        ],
      ),
      for (final linked in [true, false]) ...[
        if (!linked && selectedFeeds.length < available.length) ...[
          const AppDivider(height: 1),
          Text(L10n.t('reportsUnlinked'), style: _ExploreText.title),
        ],
        for (final branch in ResearchBranch.values)
          if (groups[(linked, branch)] case final items?) ...[
            if (!linked && _compactLibrary)
              _libraryHeading(branch, items.length),
            if (linked ||
                !_compactLibrary ||
                _expandedGroups.contains(branch)) ...[
              if (linked ||
                  !_compactLibrary ||
                  !groups.containsKey((true, branch)))
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        !linked && _compactLibrary
                            ? L10n.t('sourceCatalog')
                            : L10n.t(branch.label),
                        style: _ExploreText.detail,
                      ),
                    ),
                    if (choices.containsKey(branch) &&
                        (linked || !groups.containsKey((true, branch))))
                      TextButton(
                        key: ValueKey('more-feeds-${branch.name}'),
                        onPressed: () => addFromCatalog(branch),
                        child: Text(
                          '${L10n.t("activityAll")} · ${totals[branch]}',
                        ),
                      ),
                  ],
                ),
              Wrap(
                spacing: AppLayout.sectionGap,
                runSpacing: AppLayout.listItemGap,
                children: [for (final f in items) _sourceChip(f)],
              ),
              // Show each category's remaining presets once, after saved sources.
              if (!linked || !groups.containsKey((false, branch)))
                if (choices[branch] case final remaining?)
                  SizedBox(
                    height: 32 + MediaQuery.textScalerOf(context).scale(16),
                    child: ListView.builder(
                      key: PageStorageKey('available-${branch.name}'),
                      scrollDirection: Axis.horizontal,
                      itemCount: remaining.length,
                      itemBuilder: (_, i) =>
                          _sourceChip(remaining[i], preset: true),
                    ),
                  ),
            ],
          ],
      ],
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
              AppPopupMenuButton<ResearchBranch>(
                key: const ValueKey('feed-manual'),
                tooltip: L10n.t('addNewsSource'),
                constraints: const BoxConstraints(
                  minWidth: 164,
                  maxWidth: 280,
                  maxHeight: 360,
                ),
                onOpened: () => FocusScope.of(context).unfocus(),
                onSelected: (category) => setState(() {
                  _expandedGroups.add(category);
                  final items = feeds[category]!;
                  if (items.every((f) => f.address.trim().isNotEmpty)) {
                    items.insert(0, _FeedDraft('', ''));
                  }
                  final draft = items.firstWhere(
                    (f) => f.address.trim().isEmpty,
                  );
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    final target = draft.anchor.currentContext;
                    if (target != null) {
                      Scrollable.ensureVisible(target, alignment: 0.3);
                    }
                  });
                }),
                itemBuilder: (_) => [
                  for (final category in ResearchBranch.values)
                    PopupMenuItem(
                      value: category,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Text(
                        L10n.t(category.label),
                        style: TextStyles.body13,
                      ),
                    ),
                ],
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppLayout.listItemGap,
                    children: [
                      Icon(Icons.add, size: 18, color: AppColors.accent),
                      Flexible(
                        child: Text(
                          L10n.t('addNewsSource'),
                          style: TextStyles.body13Bold.copyWith(
                            color: AppColors.accent,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.arrow_drop_down,
                        size: 18,
                        color: AppColors.accent,
                      ),
                    ],
                  ),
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
                _sectionHeading(Icons.rss_feed_rounded, L10n.t(b.label)),
              if (!_compactLibrary || _expandedGroups.contains(b)) ...[
                for (final f in feeds[b]!.take(groupLimits[b] ?? 12))
                  KeyedSubtree(
                    key: f.anchor,
                    child: ExpansionTile(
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
                    manualModel = next;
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
            if (section == _Section.create)
              _sectionHeading(
                Icons.dashboard_outlined,
                L10n.t('researchTemplate'),
              ),
            if (section == _Section.create)
              _AgentStrip(
                agents: widget.templates,
                selectedId: template?.id,
                onPick: _pickTemplate,
                templates: true,
              ),
            KeyedSubtree(
              key: ValueKey(template?.id),
              child: field(L10n.t('agentName'), name, (s) => name = s),
            ),
            KeyedSubtree(
              key: ValueKey('desc-${template?.id}'),
              child: field(
                L10n.t('researchDescription'),
                description,
                (v) => description = v,
                limit: 512,
                multi: true,
              ),
            ),
          ]),
          _formCard([
            _sectionHeading(Icons.show_chart_rounded, L10n.t('researchStocks')),
            _explanation('researchStockHint'),
            for (final stock in stocks)
              _StockLine(
                stock,
                widget.isHeld,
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
                final result = await Navigator.push<List<ResearchStock>>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => _ResearchPicker(stocks, widget.isHeld),
                  ),
                );
                if (mounted && result != null) {
                  setState(() {
                    replaceStocks(result);
                  });
                }
              },
            ),
            if (stocks.isNotEmpty) suggestions(),
            if (stocks.isNotEmpty)
              TextButton.icon(
                key: const ValueKey('discover-feeds'),
                icon: const Icon(Icons.travel_explore),
                label: Text(L10n.t('discoverFeeds')),
                onPressed: discover,
              ),
          ]),
          _formCard([
            ExpansionTile(
              key: const ValueKey('agent-sources'),
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: _sectionHeading(
                Icons.rss_feed_rounded,
                L10n.t('researchSources'),
              ),
              children: [
                FutureBuilder<List<CatalogFeed>>(
                  future: directory,
                  builder: (_, snapshot) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppLayout.sectionGap,
                    children: _linkedSources(snapshot.data ?? const []),
                  ),
                ),
              ],
            ),
          ]),
          _formCard([
            ExpansionTile(
              key: const ValueKey('refresh-reminders'),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              title: _sectionHeading(
                Icons.notifications_none_rounded,
                L10n.t('researchOptions'),
              ),
              shape: const Border(),
              collapsedShape: const Border(),
              tilePadding: EdgeInsets.zero,
              children: [
                Text(L10n.t('cryptoRefresh'), style: _ExploreText.title),
                _gap,
                Wrap(
                  spacing: AppLayout.sectionGap,
                  children: [
                    for (final h in ResearchPlan.intervals)
                      appChoiceChip(
                        embedded: true,
                        label: Text(h == 0 ? L10n.t('refreshOnOpen') : '$h h'),
                        selected: h == hours,
                        onSelected: (_) => setState(() => hours = h),
                      ),
                  ],
                ),
                toggle('explorePause', paused, (v) => paused = v),
                toggle('exploreUpdate', alerts, (v) => alerts = v),
                toggle(
                  'exploreDaily',
                  minute != null,
                  (v) => minute = v ? 480 : null,
                ),
                if (minute != null)
                  appOptionTile(
                    title: Text(
                      L10n.t('reminderTime'),
                      style: _ExploreText.title,
                    ),
                    contentPadding: EdgeInsets.zero,
                    trailing: Text(
                      AppDateTime.timeOfDay(minute!),
                      style: _ExploreText.title.copyWith(
                        color: AppColors.accent,
                      ),
                    ),
                    onTap: () async {
                      final time = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(
                          hour: minute! ~/ 60,
                          minute: minute! % 60,
                        ),
                      );
                      if (mounted && time != null) {
                        setState(() => minute = time.hour * 60 + time.minute);
                      }
                    },
                  ),
              ],
            ),
            Text(
              widget.demo
                  ? L10n.t('demoHint')
                  : L10n.t(
                      'exploreAuto',
                    ).replaceAll('iOS', Platform.isAndroid ? 'Android' : 'iOS'),
              style: _ExploreText.detail,
            ),
          ]),
          if (widget.ready(selectedModel) && !widget.demo)
            DetailPanel.list(
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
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
                          style: _ExploreText.detail.copyWith(height: 1.4),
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
                        'webArticleLimit',
                        reading.articles,
                        List.generate(ResearchLimits.maxArticles, (i) => i + 1),
                        (value) => reading = (
                          articles: value,
                          characters: reading.characters,
                        ),
                      ),
                      const AppDivider(height: 1),
                      _readingLimit(
                        'webExcerptLimit',
                        reading.characters,
                        ResearchLimits.excerptSizes,
                        (value) => reading = (
                          articles: reading.articles,
                          characters: value,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          _formCard([
            _PromptFields(
              key: ValueKey('prompts-${template?.id}'),
              prompts: prompts,
              onChanged: (value) => setState(() => prompts = value),
            ),
          ]),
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
          SwitchListTile.adaptive(
            key: const ValueKey('remember-note'),
            contentPadding: EdgeInsets.zero,
            title: Text(L10n.t('noteMemory'), style: _ExploreText.title),
            subtitle: _tileDetail(
              Text(L10n.t('shareReportNotes'), style: _ExploreText.detail),
            ),
            value: remember,
            onChanged: saving
                ? null
                : (value) => setState(() => remember = value),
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
            else
              _formCard(fields()),
            _gap,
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
                  onCommit: () => submit(),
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
  const _PromptFields({
    super.key,
    required this.prompts,
    required this.onChanged,
  });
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
    key: const ValueKey('agent-prompts'),
    tilePadding: EdgeInsets.zero,
    shape: const Border(),
    collapsedShape: const Border(),
    title: _sectionHeading(Icons.tune_rounded, L10n.t('agentPrompts')),
    children: [
      _explanation('promptNotice'),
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
