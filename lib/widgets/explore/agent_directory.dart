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
  final AgentCategory group;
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
        L10n.t(group.label),
        if (company case final c?) c.stock.name,
        company?.alias ?? alias ?? '',
        if (agent case final a?) a.plan.description,
        if (agent case final a?)
          for (final s in a.plan.stocks) '${s.name} ${s.alias}',
      ].any((text) => text.toLowerCase().contains(query));
}

class _AgentDirectory extends StatefulWidget {
  const _AgentDirectory(this.agents, this.mode, {this.onDelete});
  final Future<void> Function(Set<String>)? onDelete;
  final List<ResearchAgent> agents;
  final _AgentList mode;
  bool get presets => mode == _AgentList.presets;
  @override
  State<_AgentDirectory> createState() => _AgentDirectoryState();
}

class _AgentDirectoryState extends State<_AgentDirectory> {
  String group = 'marketAll', query = '';
  bool selecting = false, saving = false;
  final selected = <String>{};
  Future<void> deleteSelected() async {
    if (saving || selected.isEmpty) return;
    FocusScope.of(context).unfocus();
    final ids = Set<String>.unmodifiable(selected);
    final names = localizedAgents(widget.agents)
        .where((a) => ids.contains(a.id))
        .map((a) => a.name);
    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: '${L10n.t("btnDelete")} · ${_count(ids.length)}',
      content: L10n.t('deleteAgentsWarning'),
      details: Text(
        names.join(L10n.listSeparator),
        textAlign: TextAlign.center,
        style: _ExploreText.title,
      ),
    );
    if (!mounted || !confirmed) return;
    setState(() => saving = true);
    try {
      await widget.onDelete!(ids);
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        CenterToast.warning(context, L10n.t('operationStorageError'));
      }
      return;
    }
    if (mounted && ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context);
    }
  }

  late Future<List<CompanyAgent>> companies = loadDirectory();
  List<ResearchAgent> starters = const [];
  Future<List<CompanyAgent>> loadDirectory() async {
    final companies = await CompanyAgent.load();
    if (widget.presets) starters = await agentTemplates();
    return companies;
  }

  @override
  void initState() {
    super.initState();
    L10n.notifier.addListener(_languageChanged);
  }

  void _languageChanged() => setState(() {
    group = 'marketAll';
    selected.clear();
  });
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
          company?.sector ??
          AgentCategory.custom;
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
      for (final c in companies) _AgentEntry(company: c, group: c.sector),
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
        final counts = <String, int>{'marketAll': all.length};
        for (final entry in all) {
          counts.update(entry.group.label, (n) => n + 1, ifAbsent: () => 1);
        }
        if (widget.presets) counts['marketUS'] = snapshot.requireData.length;
        final options = [
          'marketAll',
          if (counts.containsKey('agentMacro')) 'agentMacro',
          if (widget.presets) 'marketUS',
          for (final key in counts.keys)
            if (key != 'marketAll' && key != 'agentMacro' && key != 'marketUS')
              key,
        ];
        final results = all
            .where(
              (e) =>
                  (group == 'marketAll' ||
                      group == e.group.label ||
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
                (s) => setState(() {
                  final next = s.trim().toLowerCase();
                  if (next != query) selected.clear();
                  query = next;
                }),
                fieldKey: const ValueKey('agent-search'),
              ),
              _gap,
              if (options.length > 1)
                _ExploreFilterTabs<String>(
                  prefix: 'agent-group',
                  options: options,
                  value: group,
                  label: (key) => widget.presets
                      ? '${L10n.t(key)} · ${_count(counts[key]!)}'
                      : L10n.t(key),
                  onChanged: (key) => setState(() {
                    if (key != group) selected.clear();
                    group = key;
                  }),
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
                        separatorBuilder: (_, _) => const AppDivider(height: 1),
                        itemBuilder: (context, i) {
                          final e = results[i];
                          return Semantics(
                            checked: selecting
                                ? selected.contains(e.agent!.id)
                                : null,
                            child: appOptionTile(
                              key: ValueKey(
                                'agent-entry-${e.company?.stock.code ?? e.agent!.id}',
                              ),
                              title: Text(e.title, style: _ExploreText.title),
                              subtitle: e.detail.isEmpty
                                  ? null
                                  : _tileDetail(
                                      Text(
                                        e.detail,
                                        style: _ExploreText.detail,
                                        maxLines:
                                            widget.presets && e.agent != null
                                            ? 4
                                            : 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                              trailing: selecting
                                  ? _sourceSelection(
                                      selected.contains(e.agent!.id),
                                    )
                                  : _disclosure,
                              onTap: () {
                                if (saving) return;
                                if (!selecting) {
                                  Navigator.pop(context, e);
                                  return;
                                }
                                final id = e.agent!.id;
                                setState(() {
                                  if (!selected.add(id)) selected.remove(id);
                                });
                              },
                            ),
                          );
                        },
                      ),
              ),
              if (selecting)
                _deleteAction(
                  '${L10n.t("btnDelete")} · ${_count(selected.length)}',
                  selected.isEmpty || saving ? null : deleteSelected,
                  key: const ValueKey('delete-agents'),
                ),
            ],
          ),
        );
      },
    ),
    actions: widget.onDelete == null
        ? null
        : [
            IconButton(
              key: const ValueKey('select-agents'),
              tooltip: L10n.t(selecting ? 'btnCancel' : 'selectAgents'),
              icon: Icon(selecting ? Icons.close : Icons.checklist_rounded),
              onPressed: saving
                  ? null
                  : () => setState(() {
                      selecting = !selecting;
                      selected.clear();
                    }),
            ),
          ],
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
  final _anchors = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _revealSelection();
  }

  @override
  void didUpdateWidget(_AgentStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ids = widget.agents.map((agent) => agent.id).toSet();
    _anchors.removeWhere((id, _) => !ids.contains(id));
    if (oldWidget.selectedId != widget.selectedId) _revealSelection();
  }

  void _revealSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = _anchors[widget.selectedId]?.currentContext;
      if (current == null) return;
      final position = Scrollable.of(current, axis: Axis.horizontal).position;
      final target = current.findRenderObject()!;
      // 只补齐越过左右边缘的部分，不把可见按钮重新居中。
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ]) {
        position.ensureVisible(target, alignmentPolicy: policy);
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
        children: [for (final (i, a) in widget.agents.indexed) _choice(i, a)],
      ),
    ),
  );

  Widget _choice(int index, ResearchAgent agent) {
    final count = widget.desk.agentUnreadSourceCount(agent.id);
    return Stack(
      key: _anchors.putIfAbsent(agent.id, GlobalKey.new),
      alignment: AlignmentDirectional.centerStart,
      children: [
        appChoiceChip(
          embedded: true,
          key: ValueKey('agent-choice-${agent.id}'),
          label: Padding(
            // 角标数量变化或清零时，标题和相邻按钮的位置保持不变。
            padding: const EdgeInsets.symmetric(horizontal: 8),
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
