part of 'explore_page.dart';

class _AgentEntry {
  const _AgentEntry({
    this.agent,
    this.company,
    this.alias,
    required this.group,
  });
  final ResearchAgent? agent;
  final CompanyAgent? company;
  final String group;
  final String? alias;

  String get title =>
      agent?.name ?? company?.stock.name ?? L10n.t('marketCustom');
  String get detail {
    if (company case final c?) return '${c.stock.code} · ${c.focus}';
    if (agent case final a?) {
      return [
        if (a.id.startsWith('saved.')) L10n.t('marketCustom'),
        ...a.plan.stocks.map((s) => s.code),
        if (a.plan.description.isNotEmpty) a.plan.description,
      ].join(' · ');
    }
    return L10n.t('exploreNew');
  }

  bool matches(String query) =>
      query.isEmpty ||
      [
        title,
        detail,
        L10n.t(group),
        company?.alias ?? alias ?? '',
        if (agent case final a?)
          for (final s in a.plan.stocks) '${s.name} ${s.alias}',
      ].any((text) => text.toLowerCase().contains(query));
}

class _AgentDirectory extends StatefulWidget {
  const _AgentDirectory(this.agents, {required this.create});
  final List<ResearchAgent> agents;
  final bool create;
  @override
  State<_AgentDirectory> createState() => _AgentDirectoryState();
}

class _AgentDirectoryState extends State<_AgentDirectory> {
  String group = 'marketAll', query = '';
  late Future<List<CompanyAgent>> companies = loadDirectory();
  List<ResearchAgent> starters = const [];
  Future<List<CompanyAgent>> loadDirectory() async {
    final companies = await CompanyAgent.load();
    if (widget.create) starters = await starterAgents();
    return companies;
  }

  @override
  void initState() {
    super.initState();
    L10n.notifier.addListener(_languageChanged);
  }

  void _languageChanged() => setState(() => group = 'marketAll');
  @override
  void dispose() {
    L10n.notifier.removeListener(_languageChanged);
    super.dispose();
  }

  List<_AgentEntry> entries(List<CompanyAgent> companies) {
    final index = {for (final c in companies) 'US:${c.stock.code}': c};
    _AgentEntry personal(ResearchAgent a) {
      final company = a.plan.stocks.length == 1
          ? index[CompanySources.listing(a.plan.stocks.single)]
          : null;
      final group =
          AgentPreset.byId(a.prompts.template)?.category ??
          company?.sector.label ??
          'marketCustom';
      return _AgentEntry(agent: a, group: group, alias: company?.alias);
    }

    if (!widget.create) {
      return localizedAgents(widget.agents).map(personal).toList();
    }
    return [
      const _AgentEntry(group: 'marketCustom'),
      for (final a in localizedAgents(starters))
        _AgentEntry(agent: a, group: AgentPreset.byId(a.id)!.category),
      for (final a in researchTemplates(widget.agents, L10n.t))
        _AgentEntry(agent: a, group: 'marketCustom'),
      for (final c in companies) _AgentEntry(company: c, group: c.sector.label),
    ];
  }

  @override
  Widget build(BuildContext context) => _frame(
    context,
    L10n.t(widget.create ? 'exploreNew' : 'exploreAgents'),
    FutureBuilder<List<CompanyAgent>>(
      future: companies,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => companies = loadDirectory()),
              child: Text(L10n.t('activityRetry')),
            ),
          );
        }
        if (!snapshot.hasData) return const SearchLoadingIndicator();
        final all = entries(snapshot.requireData);
        final options = {
          'marketAll',
          if (widget.create) 'marketUS',
          ...all.map((e) => e.group),
        }.toList();
        final results = all
            .where(
              (e) =>
                  (group == 'marketAll' ||
                      group == e.group ||
                      group == 'marketUS' && e.company != null) &&
                  e.matches(query),
            )
            .toList();
        return Padding(
          padding: _pagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SearchInput(
                '${L10n.t("agentName")} / ${L10n.t("researchStocks")}',
                (s) => setState(() => query = s.trim().toLowerCase()),
                fieldKey: const ValueKey('agent-search'),
              ),
              _gap,
              _ExploreFilterTabs<String>(
                prefix: 'agent-group',
                options: options,
                value: group,
                label: (key) => key == 'marketUS'
                    ? '${L10n.t(key)} · ${_count(snapshot.requireData.length)}'
                    : L10n.t(key),
                onChanged: (key) => setState(() => group = key),
              ),
              _gap,
              if (widget.create &&
                  MediaQuery.viewInsetsOf(context).bottom == 0 &&
                  MediaQuery.sizeOf(context).height > 500) ...[
                _explanation('researchTemplateHint'),
                _gap,
              ],
              Expanded(
                child: results.isEmpty
                    ? _noMatches()
                    : ListView.separated(
                        key: ValueKey((group, query)),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: results.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final e = results[i];
                          return appOptionTile(
                            key: ValueKey(
                              'agent-entry-${e.company?.stock.code ?? e.agent?.id ?? "blank"}',
                            ),
                            title: Text(e.title, style: _ExploreText.title),
                            subtitle: e.detail.isEmpty
                                ? null
                                : Text(
                                    e.detail,
                                    style: _ExploreText.detail,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                            trailing: _disclosure,
                            onTap: () => Navigator.pop(context, e),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _AgentStrip extends StatefulWidget {
  const _AgentStrip({
    required this.agents,
    required this.selectedId,
    required this.onPick,
    this.templates = false,
  });
  final List<ResearchAgent> agents;
  final String? selectedId;
  final bool templates;
  final ValueChanged<int> onPick;
  @override
  State<_AgentStrip> createState() => _AgentStripState();
}

class _AgentStripState extends State<_AgentStrip> {
  final selected = GlobalKey();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final current = selected.currentContext;
      if (current != null) {
        Scrollable.of(
          current,
          axis: Axis.horizontal,
        ).position.ensureVisible(current.findRenderObject()!, alignment: .5);
      }
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: AppLayout.sectionGap,
      children: [
        for (final (i, a) in widget.agents.indexed)
          KeyedSubtree(
            key: a.id == widget.selectedId ? selected : null,
            child: appChoiceChip(
              embedded: true,
              key: ValueKey(
                '${widget.templates ? "agent-template" : "agent-choice"}-${a.id}',
              ),
              label: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              selected: a.id == widget.selectedId,
              onSelected: (_) => widget.onPick(i),
            ),
          ),
      ],
    ),
  );
}
