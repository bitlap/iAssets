part of 'explore_page.dart';

enum _AgentList {
  mine('exploreAgents'),
  presets('researchTemplate'),
  copies('copyAgent');

  const _AgentList(this.title);
  final String title;
}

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

  String get title => agent?.name ?? company!.displayName;
  String get detail {
    if (company case final c?) return '${c.stock.code} · ${c.focus}';
    if (agent case final a?) {
      final description = a.plan.description;
      final stocks = a.plan.stocks;
      if (stocks.length == 1 &&
          a.prompts.focus.isNotEmpty &&
          description.startsWith('${a.prompts.focus}\n')) {
        final stock = stocks.single;
        final marker = ' (${stock.code}) · ';
        final split = a.prompts.focus.indexOf(marker);
        if (split >= 0) {
          return '${stock.code} · ${a.prompts.focus.substring(split + marker.length)}';
        }
      }
      return [
        ...stocks.map((s) => s.code),
        if (description.isNotEmpty) description,
      ].join(' · ');
    }
    return '';
  }

  bool matches(String query) =>
      query.isEmpty ||
      [
        title,
        detail,
        L10n.t(group),
        if (company case final c?) c.stock.name,
        company?.alias ?? alias ?? '',
        if (agent case final a?) a.plan.description,
        if (agent case final a?)
          for (final s in a.plan.stocks) '${s.name} ${s.alias}',
      ].any((text) => text.toLowerCase().contains(query));
}

class _AgentDirectory extends StatefulWidget {
  const _AgentDirectory(this.agents, this.mode);
  final List<ResearchAgent> agents;
  final _AgentList mode;
  bool get presets => mode == _AgentList.presets;
  @override
  State<_AgentDirectory> createState() => _AgentDirectoryState();
}

class _AgentDirectoryState extends State<_AgentDirectory> {
  String group = 'marketAll', query = '';
  late Future<List<CompanyAgent>> companies = loadDirectory();
  List<ResearchAgent> starters = const [];
  Future<List<CompanyAgent>> loadDirectory() async {
    final companies = await CompanyAgent.load();
    if (widget.presets) starters = await starterAgents();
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
      return _AgentEntry(
        agent: index.localizeAgent(a),
        group: group,
        alias: company?.alias,
      );
    }

    if (!widget.presets) {
      final agents = widget.mode == _AgentList.copies
          ? researchTemplates(widget.agents, L10n.t)
          : localizedAgents(widget.agents);
      return agents.map(personal).toList();
    }
    return [
      for (final a in localizedAgents(starters))
        _AgentEntry(agent: a, group: AgentPreset.byId(a.id)!.category),
      for (final c in companies) _AgentEntry(company: c, group: c.sector.label),
    ];
  }

  @override
  Widget build(BuildContext context) => _frame(
    context,
    L10n.t(widget.mode.title),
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
          if (widget.presets) 'marketUS',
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
              if (options.length > 1)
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
              if (widget.mode == _AgentList.copies &&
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
                              'agent-entry-${e.company?.stock.code ?? e.agent!.id}',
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
  final ResearchDesk desk;
  const _AgentStrip({
    required this.desk,
    required this.agents,
    required this.selectedId,
    required this.onPick,
  });
  final List<ResearchAgent> agents;
  final String selectedId;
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
    child: ListenableBuilder(
      listenable: widget.desk,
      builder: (context, _) => Row(
        spacing: AppLayout.sectionGap,
        children: [
          for (final (i, a) in widget.agents.indexed)
            KeyedSubtree(
              key: a.id == widget.selectedId ? selected : null,
              child: _choice(i, a),
            ),
        ],
      ),
    ),
  );

  Widget _choice(int index, ResearchAgent agent) {
    final count = widget.desk.agentUnreadSourceCount(agent.id);
    return Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        appChoiceChip(
          embedded: true,
          key: ValueKey('agent-choice-${agent.id}'),
          label: Padding(
            padding: EdgeInsetsDirectional.only(
              end: count > 99
                  ? 20
                  : count > 9
                  ? 13
                  : count > 0
                  ? 8
                  : 0,
            ),
            child: Text(
              agent.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          selected: agent.id == widget.selectedId,
          onSelected: (_) => widget.onPick(index),
        ),
        if (count > 0)
          PositionedDirectional(
            top: 0,
            end: 0,
            child: IgnorePointer(
              child: ExploreUnreadBadge(
                count,
                key: ValueKey('agent-unread-${agent.id}'),
              ),
            ),
          ),
      ],
    );
  }
}
