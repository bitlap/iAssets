import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:url_launcher/url_launcher.dart';

import '../../ai/feeds/company_sources.dart';
import '../../ai/feeds/feed_catalog.dart';
import '../../ai/feeds/feed_discovery.dart';
import '../../ai/feeds/protocols/feed_protocols.dart';
import '../../ai/feeds/feed_source.dart';
import '../../ai/core/research_failure.dart';
import '../common/empty_state_widget.dart';
import '../../ai/feeds/feed_rights.dart';
import '../../ai/models/model_catalog.dart';
import '../../ai/models/model_calls.dart';
import '../../ai/core/research_agent.dart';
import '../../ai/core/research_limits.dart';
import '../../ai/storage/research_credential.dart';
import '../../ai/research/research_desk.dart';
import '../../services/deposit_reminders.dart';
import '../../services/demo/demo_research.dart';
import '../../ai/models/research_models.dart';
import '../../ai/core/research_plan.dart';
import '../../ai/core/research_presets.dart';
import '../../ai/core/research_runtime.dart';
import '../../ai/storage/research_store.dart';
import '../../l10n/l10n.dart';
import '../../services/stock_search_service.dart';
import '../../utils/center_toast.dart';
import '../../utils/market_util.dart';
import '../../utils/date_time_util.dart';
import '../common/app_action_button.dart';
import '../common/app_choice_chip.dart';
import '../common/app_colors.dart';
import '../common/app_button_style.dart';
import '../common/app_glass.dart';
import '../common/form_sheet.dart' show appInputDecoration;
import '../common/app_option_tile.dart';
import '../common/app_popup_menu.dart';
import '../common/app_ui.dart';
import '../common/app_tap_surface.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/detail_panel.dart';
import '../common/sensitive_text.dart';

part 'explore_feedback.dart';
part 'explore_style.dart';
part 'explore_editor.dart';
part 'explore_key.dart';
part 'explore_memory.dart';
part 'explore_history.dart';
part 'explore_news.dart';
part 'report_reader.dart';
part 'note_details.dart';
part 'model_picker.dart';
part 'feed_picker.dart';
part 'discover_feeds.dart';
part 'research_picker.dart';

String _service(ModelService service) =>
    service == ModelService.rules ? L10n.t('activityDisabled') : service.label;

const _pagePadding = EdgeInsets.fromLTRB(16, AppLayout.sectionGap, 16, 24);
const _gap = SizedBox(height: AppLayout.sectionGap);

Widget _sectionHeading(IconData icon, String title, {Widget? trailing}) => Row(
  spacing: AppLayout.sectionGap,
  children: [
    Icon(icon, size: 18, color: AppColors.accent),
    Expanded(
      child: Semantics(
        header: true,
        child: Text(title, style: TextStyles.sectionTitle),
      ),
    ),
    ?trailing,
  ],
);

Widget _sectionAction(
  IconData icon,
  String tooltip,
  VoidCallback? onPressed, {
  Key? key,
}) => IconButton(
  key: key,
  tooltip: tooltip,
  icon: Icon(icon, size: 20),
  color: AppColors.accent,
  padding: EdgeInsets.zero,
  alignment: AlignmentDirectional.centerEnd,
  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
  onPressed: onPressed,
);

Widget _frame(
  BuildContext context,
  String title,
  Widget child, {
  List<Widget>? actions,
}) => Scaffold(
  backgroundColor: AppColors.surfaceMuted,
  appBar: AppBar(
    toolbarHeight: 48,
    backgroundColor: AppColors.surfaceMuted,
    scrolledUnderElevation: 0,
    leadingWidth: 64,
    leading: Center(
      child: _navGlass(
        IconButton(
          key: const ValueKey('explore-back'),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          onPressed: () => Navigator.maybePop(context),
        ),
      ),
    ),
    title: Text(
      title,
      style: TextStyles.appBarTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    actions: actions == null || actions.isEmpty
        ? null
        : [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: _navGlass(
                Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
            ),
          ],
  ),
  body: SafeArea(
    top: false,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: child,
      ),
    ),
  ),
);

Widget _options(List<Widget> items) => DetailPanel.list(
  child: Material(
    type: MaterialType.transparency,
    child: AppOptionList(children: items),
  ),
);

Future<bool> showResearchPreview(BuildContext context) async {
  final preview = ExplorePage.preview(canStart: true);
  return await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => preview),
      ) ??
      false;
}

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key, required this.store, this.desk, this.isHeld})
    : canStart = false;

  ExplorePage.preview({super.key, this.isHeld, this.canStart = false})
    : store = MemoryResearchStore(),
      desk = DemoResearchDesk();

  bool get preview => desk is DemoResearchDesk;
  final bool canStart;
  final ResearchDesk? desk;
  final bool Function(ResearchStock)? isHeld;
  final ResearchStore store;
  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  late final desk =
      widget.desk ??
      (widget.store is SqliteResearchStore
          ? ResearchDesk.shared
          : ResearchDesk(transient: true));
  List<ResearchAgent>? _agents;
  FeedLibrary library = {};
  List<ModelProfile> models = const [];
  List<ModelProfile> readyModels = const [];
  bool _ready(ModelProfile p) => p.remote && readyModels.any(p.matches);

  Future<void> _refreshReady() async {
    final available = <ModelProfile>[];
    for (final m in models.where((m) => m.remote)) {
      if (await widget.store.isModelReady(m)) {
        available.add(m);
      }
    }
    readyModels = available;
  }

  bool _error = false;
  int _index = 0;
  ResearchAgent get _defaultAgent =>
      ResearchAgent(id: 'default', name: 'iAssets');
  ResearchAgent get _agent => _agents![_index];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_error) setState(() => _error = false);
    try {
      await desk.load();
      models = await widget.store.loadModels();
      await _refreshReady();
      final presets = researchPresets(L10n.t);
      final loaded = switch (desk) {
        DemoResearchDesk demo => await demo.samples(presets),
        _ => await widget.store.load(presets: presets),
      };
      library = await widget.store.loadLibrary(loaded);
      if (mounted) {
        setState(() => _agents = loaded.isEmpty ? [_defaultAgent] : loaded);
        unawaited(desk.refresh(_agent));
      }
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  Future<void> _shareNotes(ResearchAgent agent, bool enabled) async {
    final previous = _agents!;
    final index = previous.indexOf(agent);
    if (index < 0) return;
    final next = [...previous]
      ..[index] = agent.copyWith(shareReportNotes: enabled);
    setState(() => _agents = next);
    try {
      await widget.store.save(next, library: library);
    } catch (_) {
      if (!mounted) return;
      if (identical(_agents, next)) setState(() => _agents = previous);
      CenterToast.warning(context, L10n.t('operationStorageError'));
    }
  }

  Future<void> _models() async {
    await _openModels(null);
    if (mounted) setState(() {});
  }

  Future<ModelProfile?> _openModels(ModelProfile? selection) =>
      Navigator.push<ModelProfile>(
        context,
        MaterialPageRoute<ModelProfile>(
          builder: (_) => _ModelList(
            selection: selection,
            ready: _ready,
            models: () => models,
            users: (m) => _agents!
                .where((a) => m.matches(a.profile))
                .map((a) => a.name)
                .toList(),
            edit: (initial, replacing) async {
              await _edit(
                _Section.model,
                initial: initial,
                replacing: replacing,
              );
              await _refreshReady();
            },
            remove: (old) => _changeLibrary(old, null),
          ),
        ),
      );

  Future<void> _changeLibrary(
    ModelProfile? old,
    ModelProfile? replacement,
  ) async {
    final before = _agents!;
    final nextModels = [
      for (final m in models)
        if (old == null || !m.matches(old)) m,
      ?replacement,
    ];
    final next = [
      for (final a in before)
        if (old != null && old.matches(a.profile))
          a.copyWith(profile: replacement ?? const ModelProfile())
        else
          a,
    ];
    await widget.store.save(next, library: library, models: nextModels);
    if (mounted) {
      setState(() {
        models = nextModels;
        readyModels = readyModels
            .where((m) => nextModels.any(m.matches))
            .toList();
        _agents = next;
      });
    }
    if (old == null) return;
    try {
      if (!desk.transient &&
          old.remote &&
          (replacement == null || !old.matches(replacement))) {
        final credential = ResearchCredential.forModel(old);
        await credential.clearVerification(desk.archive.db);
        await credential.delete();
      }
      for (final (i, a) in before.indexed) {
        if (identical(a, next[i])) continue;
        if (!desk.transient) {
          await ModelCalls(desk.archive.db, a.id).clearCache();
        }
        await desk.edited(a, next[i]);
      }
    } catch (_) {
      if (mounted) {
        CenterToast.warning(context, L10n.t('operationStorageError'));
      }
    }
  }

  Future<void> _edit(
    _Section section, {
    ResearchNote? note,
    ModelProfile? initial,
    ModelProfile? replacing,
  }) async {
    final agent = _agent;
    final original = _agents!;
    final position = original.indexOf(agent);
    if (position < 0) return;
    Future<void> save(ResearchAgent? updated, FeedLibrary? sources) async {
      if (section == _Section.model) {
        await _changeLibrary(replacing, updated!.profile);
        return;
      }
      if (updated != null &&
          (section == _Section.agent || section == _Section.create)) {
        if (!_ready(updated.profile) ||
            !await widget.store.isModelReady(updated.profile)) {
          throw StateError('Verified model required');
        }
      }
      if (sources != null) {
        final rebound = rebindSources(original, library, sources);
        await widget.store.save(rebound, library: sources);
        if (mounted) {
          setState(() {
            library = sources;
            _agents = rebound;
          });
        }
        try {
          for (final (i, a) in original.indexed) {
            if (!listEquals(a.plan.sources, rebound[i].plan.sources)) {
              await desk.edited(a, rebound[i]);
            }
          }
          await desk.schedule(rebound);
        } catch (_) {
          if (mounted) {
            CenterToast.warning(context, L10n.t('exploreFailure'));
          }
        }
        return;
      }
      final next = [...original];
      if (updated == null) {
        next.removeAt(position);
      } else if (section == _Section.create) {
        next.add(updated);
      } else {
        next[position] = updated;
      }
      final updatedLibrary =
          updated != null &&
              (section == _Section.agent || section == _Section.create)
          ? CompanySources.extend(library, updated.plan.sources)
          : library;
      await widget.store.save(next, library: updatedLibrary);
      library = updatedLibrary;
      try {
        if (section != _Section.create) await desk.edited(agent, updated);
        await desk.schedule(next);
      } catch (_) {
        if (mounted) {
          CenterToast.warning(context, L10n.t('exploreFailure'));
        }
      }
      if (updated != null &&
          (section == _Section.create ||
              (section == _Section.agent &&
                  jsonEncode(agent.plan.toJson()) !=
                      jsonEncode(updated.plan.toJson()))) &&
          updated.plan.sources.isNotEmpty &&
          !updated.plan.paused) {
        unawaited(desk.refresh(updated, manual: true));
      }
      if (mounted) {
        setState(() {
          _agents = next.isEmpty ? [_defaultAgent] : next;
          if (section != _Section.model) {
            _index = updated == null ? 0 : next.indexOf(updated);
          }
        });
      }
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _Editor(
          section: section,
          demo: desk.transient,
          protocols: desk.protocols,
          calls: section == _Section.model && !desk.transient
              ? ModelCalls(desk.archive.db, agent.id)
              : null,
          original: agent,
          chooseModel: _openModels,
          ready: _ready,
          initialModel: initial,
          replacing: replacing,
          library: library,
          isHeld: widget.isHeld,
          note: note,
          names: original
              .where((a) => section == _Section.create || a.id != agent.id)
              .map((a) => a.name.toLowerCase())
              .toSet(),
          save: save,
        ),
      ),
    );
  }

  Widget _settingsMenu() {
    PopupMenuItem<VoidCallback> entry(
      IconData icon,
      String label,
      VoidCallback open,
    ) => PopupMenuItem<VoidCallback>(
      value: open,
      child: Row(
        spacing: 12,
        children: [
          Icon(icon, size: 20, color: AppColors.accent),
          Expanded(child: Text(L10n.t(label), style: TextStyles.bodyMedium)),
        ],
      ),
    );
    return AppPopupMenuButton<VoidCallback>(
      key: const ValueKey('explore-settings'),
      tooltip: L10n.t('settingsTitle'),
      icon: Icon(Icons.settings_outlined, color: AppColors.accent),
      constraints: const BoxConstraints(minWidth: 172, maxWidth: 260),
      onSelected: (open) => open(),
      itemBuilder: (_) => [
        entry(Icons.rss_feed, 'exploreFeed', () => _edit(_Section.feed)),
        entry(Icons.hub_outlined, 'exploreModel', _models),
      ],
    );
  }

  Widget _link(IconData icon, _Section section, String detail) => appOptionTile(
    leading: Icon(icon, size: 20, color: AppColors.accent),
    title: Text(L10n.t(section.label), style: TextStyles.bodyMedium),
    subtitle: Text(detail, style: TextStyles.body13Grey),
    trailing: Icon(Icons.chevron_right, color: AppColors.textSecondary),
    onTap: () => _edit(section),
  );

  @override
  Widget build(BuildContext context) {
    if (_agents == null) {
      return _frame(
        context,
        L10n.t('exploreTitle'),
        _error
            ? Center(
                child: AppActionButton(
                  onTap: _load,
                  text: L10n.t('activityRetry'),
                ),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final agent = _agent;
    final notes = const ResearchRuntime().notes(agent);
    final setup = !desk.transient && !_ready(agent.profile);
    final overview = <Widget>[
      Wrap(
        spacing: 8,
        children: [
          for (final (i, a) in _agents!.indexed)
            appChoiceChip(
              label: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              selected: i == _index,
              onSelected: (_) {
                if (i == _index) return;
                setState(() => _index = i);
                unawaited(desk.refresh(_agent));
              },
            ),
        ],
      ),
      _gap,
      if (setup) ...[
        _options([
          appOptionTile(
            key: const ValueKey('setup-model'),
            leading: Icon(
              readyModels.isEmpty ? Icons.hub_outlined : Icons.check_circle,
              color: AppColors.accent,
            ),
            title: Text(
              '1 · ${L10n.t("exploreModel")}',
              style: TextStyles.bodyMedium,
            ),
            subtitle: Text(
              readyModels.isEmpty
                  ? '${L10n.t("addModelSearch")} → API Key → ${L10n.t("cryptoTest")} → ${L10n.t("btnSave")}'
                  : readyModels.first.model,
              style: TextStyles.body13Grey,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _models,
          ),
          appOptionTile(
            key: const ValueKey('setup-agent'),
            leading: const Icon(Icons.tune),
            title: Text('2 · ${L10n.t("exploreAgent")}'),
            subtitle: Text(
              '${L10n.t("useModel")} · ${L10n.t("researchSources")} · ${L10n.t("btnSave")}',
            ),
            enabled: readyModels.isNotEmpty,
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _edit(_Section.agent),
          ),
        ]),
        _gap,
      ],
      _News(
        key: ValueKey(agent.id),
        agent: agent,
        desk: desk,
        setShareNotes: (value) => _shareNotes(agent, value),
        configure: () =>
            readyModels.isEmpty ? _models() : _edit(_Section.agent),
        edit: () => _edit(_Section.agent),
      ),
      if (!widget.preview) ...[
        _gap,
        _options([
          if (!desk.transient)
            appOptionTile(
              key: const ValueKey('research-memory'),
              leading: Icon(
                Icons.history_rounded,
                size: 20,
                color: AppColors.accent,
              ),
              title: Text(L10n.t('memoryTitle'), style: TextStyles.bodyMedium),
              subtitle: Text(
                L10n.t('memoryHint'),
                style: TextStyles.body13Grey,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => _MemoryPage(agent, desk)),
              ),
            ),
          if (!setup)
            _link(
              Icons.tune,
              _Section.agent,
              [
                agent.name,
                if (agent.plan.stocks.isNotEmpty)
                  agent.plan.stocks.map((s) => s.code).join(' · '),
                '${L10n.t("exploreFeed")} × ${agent.plan.sources.length}',
              ].join(' · '),
            ),
        ]),
      ],
    ];
    final notebook = <Widget>[
      _sectionHeading(
        Icons.edit_note_rounded,
        L10n.t('exploreNotes'),
        trailing: _sectionAction(
          Icons.add_circle_outline,
          L10n.t('btnAdd'),
          () => _edit(_Section.note),
          key: const ValueKey('add-note'),
        ),
      ),
      if (notes.isEmpty)
        DetailPanel(
          children: [
            Text(L10n.t('exploreEmpty'), style: TextStyles.bodyRegular),
          ],
        )
      else
        ListenableBuilder(
          listenable: desk,
          builder: (_, _) {
            final reports = desk.journal(agent.id).reports;
            final counts = <String, int>{};
            for (final r in reports) {
              for (final id in r.noteVersions.keys) {
                counts[id] = (counts[id] ?? 0) + 1;
              }
            }
            return _options([
              for (final n in notes)
                _noteTile(n, () async {
                  final edit = await _openNote(
                    context,
                    agent,
                    desk,
                    n,
                    editable: true,
                  );
                  if (edit && mounted && agent == _agent) {
                    await _edit(_Section.note, note: n);
                  }
                }, count: counts[n.id] ?? 0),
            ]);
          },
        ),
    ];
    final privacy = DetailPanel(
      children: [
        _sectionHeading(Icons.shield_outlined, L10n.t('researchPrivacy')),
        Text(L10n.t('researchDisclaimer'), style: TextStyles.body13Grey),
        Text(L10n.t('exploreOffline'), style: TextStyles.body13Grey),
        Text(FeedRights.notice, style: TextStyles.body13Grey),
        Wrap(
          spacing: 12,
          children: [
            for (final publisher in FeedRights.values)
              TextButton(
                onPressed: () async {
                  try {
                    if (await launchUrl(
                      Uri.parse(publisher.terms),
                      mode: LaunchMode.externalApplication,
                    )) {
                      return;
                    }
                  } catch (_) {}
                  if (context.mounted) {
                    CenterToast.error(context, L10n.t('proLinkError'));
                  }
                },
                child: Text(publisher.credit),
              ),
          ],
        ),
      ],
    );
    return _frame(
      context,
      L10n.t(widget.preview ? 'demoResearch' : 'exploreTitle'),
      ListView(
        key: ValueKey('researcher-${agent.id}'),
        padding: _pagePadding,
        children: [
          if (widget.preview) ...[
            Text(L10n.t('guideDemo'), style: TextStyles.body13Grey),
            _gap,
          ],
          _sectionHeading(Icons.smart_toy_outlined, L10n.t('exploreAgents')),
          _gap,
          ...overview,
          _gap,
          ...notebook,
          _gap,
          if (!widget.preview)
            privacy
          else if (widget.canStart)
            AppActionButton(
              key: const ValueKey('start-explore'),
              text: '${L10n.t("exploreTitle")} · Pro',
              onTap: () => Navigator.pop(context, true),
            ),
        ],
      ),
      actions: widget.preview
          ? null
          : [
              _settingsMenu(),
              IconButton(
                key: const ValueKey('new-researcher'),
                tooltip: L10n.t('exploreNew'),
                onPressed: () => _edit(_Section.create),
                icon: Icon(Icons.add, color: AppColors.accent),
              ),
            ],
    );
  }
}
