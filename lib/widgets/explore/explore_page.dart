import '../common/app_press_motion.dart';
import '../common/backup_dialog.dart';
import '../../services/backup_service.dart';
import '../common/dialog_utils.dart' show InfoDialog, showAppTimePicker;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:url_launcher/url_launcher.dart';

import 'model_usage_panel.dart';
import 'explore_unread_badge.dart';
import 'research_navigation.dart';
import 'report_progress.dart';
import '../../ai/platform/manual_report_session.dart';
import '../../ai/feeds/company_sources.dart';
import '../../ai/feeds/article_reader.dart';
import '../../ai/storage/article_cache.dart';
import '../../ai/storage/headline_translations.dart';
import '../../ai/models/web_research.dart' show ArticleContext, ArticleKind;
import '../../ai/feeds/feed_catalog.dart';
import '../../ai/feeds/feed_discovery.dart';
import '../../ai/feeds/protocols/feed_protocols.dart';
import '../../ai/feeds/feed_source.dart';
import '../../ai/feeds/economic_calendar.dart';
import '../../ai/feeds/economic_reminders.dart';
import '../../ai/feeds/official_data.dart';
import '../../ai/feeds/market_data.dart';
import '../../ai/feeds/statistic_labels.dart';
import '../../ai/core/research_failure.dart';
import '../common/empty_state_widget.dart';
import '../common/search_loading_indicator.dart';
import '../common/sliver_empty_state.dart';
import '../../ai/feeds/feed_rights.dart';
import '../../ai/models/model_calls.dart';
import '../../ai/models/model_capabilities.dart';
import '../../ai/core/research_agent.dart';
import '../../ai/feeds/company_agents.dart';
import '../../ai/feeds/starter_agents.dart';
import '../../ai/core/research_limits.dart';
import '../../ai/storage/research_credential.dart';
import '../../ai/research/research_desk.dart';
import '../common/notification_prompt.dart';
import '../../services/notification_access.dart';
import '../../services/demo/demo_research.dart';
import '../../ai/models/research_models.dart';
import '../../ai/core/research_plan.dart';
import '../../ai/core/research_presets.dart';
import '../../ai/core/research_runtime.dart';
import '../../ai/storage/research_store.dart';
import '../../l10n/l10n.dart';
import '../../services/stock_search_service.dart';
import '../../services/stock_name_service.dart';
import '../../models/stock_search_models.dart';
import '../../utils/stock_name.dart';
import '../../utils/center_toast.dart';
import '../../utils/market_util.dart';
import '../../utils/date_time_util.dart';
import '../common/action_sheet.dart';
import '../common/app_action_button.dart';
import '../common/app_choice_chip.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_filter_tabs.dart';
import '../common/app_colors.dart';
import '../common/data_load_status.dart';
import '../common/app_button_style.dart';
import '../common/app_glass.dart';
import '../common/form_sheet.dart'
    show AppFormFieldGroup, AppFormSpacing, appInputDecoration;
import '../common/app_option_tile.dart';
import '../common/app_switch.dart';
import '../common/settings_expansion_card.dart';
import '../common/app_popup_menu.dart';
import '../common/app_settings_menu.dart';
import '../common/app_menu_selection.dart';
import '../common/app_ui.dart';
import 'explore_typography.dart';
import '../common/app_tap_surface.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/detail_panel.dart';
import '../common/sensitive_text.dart';

part 'agent_directory.dart';
part 'explore_feedback.dart';
part 'explore_style.dart';
part 'explore_editor.dart';
part 'automation_settings.dart';
part 'explore_key.dart';
part 'explore_memory.dart';
part 'explore_history.dart';
part 'explore_news.dart';
part 'economic_calendar.dart';
part 'report_reader.dart';
part 'report_task_destination.dart';
part 'report_impacts.dart';
part 'report_tile.dart';
part 'headlines.dart';
part 'translation_settings.dart';
part 'evidence_details.dart';
part 'explore_filter_tabs.dart';
part 'note_details.dart';
part 'model_picker.dart';
part 'model_sharing.dart';
part 'model_badges.dart';
part 'feed_picker.dart';
part 'discover_feeds.dart';
part 'research_picker.dart';

String _service(ModelService service) =>
    service == ModelService.rules ? L10n.t('activityDisabled') : service.label;

Widget _emptyResults({
  required IconData icon,
  required String title,
  List<Widget> header = const [],
  Widget? footer,
  ScrollPhysics? physics,
}) => CustomScrollView(
  physics: physics,
  slivers: [
    if (header.isNotEmpty)
      SliverPadding(
        padding: _pagePadding.copyWith(bottom: 0),
        sliver: SliverList.list(children: header),
      ),
    SliverEmptyState(
      footer: footer,
      child: EmptyStateWidget(icon: icon, title: title),
    ),
  ],
);

Widget _noMatches() =>
    _emptyResults(icon: Icons.search_off_outlined, title: L10n.t('aiNoMatch'));

const _sectionIconSize = 18.0;

Widget _sectionHeading(
  IconData icon,
  String title, {
  Widget? trailing,
  String? subtitle,
  bool compact = false,
}) {
  final heading = Row(
    mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
    spacing: AppLayout.sectionGap,
    children: [
      Icon(icon, size: _sectionIconSize, color: AppColors.accent),
      Flexible(
        fit: compact ? FlexFit.loose : FlexFit.tight,
        child: Semantics(
          header: true,
          child: Text(title, style: TextStyles.sectionTitle),
        ),
      ),
      if (subtitle == null) ?trailing,
    ],
  );
  if (subtitle == null) return heading;
  return Row(
    spacing: AppLayout.sectionGap,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppLayout.listItemGap,
          children: [
            heading,
            Text(subtitle, style: _ExploreText.detail),
          ],
        ),
      ),
      ?trailing,
    ],
  );
}

Widget _sectionAction(
  IconData icon,
  String tooltip,
  VoidCallback? onPressed, {
  Key? key,
  Color? color,
  double size = 20,
}) => IconButton(
  key: key,
  tooltip: tooltip,
  icon: Icon(icon, size: size),
  color: color ?? AppColors.accent,
  style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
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
  Widget? floatingActionButton,
  bool home = false,
  double maxWidth = 720,
}) {
  final content = SafeArea(
    top: false,
    child: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    ),
  );
  if (home) return content;
  return Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(
      toolbarHeight: 48,
      centerTitle: true,
      titleSpacing: AppLayout.sectionGap,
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
    floatingActionButton: floatingActionButton,
    body: content,
  );
}

Widget _options(List<Widget> items) => DetailPanel.list(
  child: Material(
    type: MaterialType.transparency,
    child: AppOptionList(children: items),
  ),
);

Future<bool> showResearchPreview(BuildContext context) async {
  final preview = ExplorePage.preview(canStart: true);
  return await ResearchNavigation.of(context)
          .push<bool>('preview', (_) => preview) ??
      false;
}

class ExplorePage extends StatefulWidget {
  const ExplorePage({
    super.key,
    required this.store,
    this.desk,
    this.initialNews,
    this.alert,
    this.home = false,
    this.onReady,
    this.creatingStock = false,
    this.active = true,
    this.destinationOnly = false,
    this.holdingName,
  }) : canStart = false;

  ExplorePage.preview({
    super.key,
    this.home = false,
    this.onReady,
    this.creatingStock = false,
    this.active = true,
    this.holdingName,
    this.canStart = false,
  }) : destinationOnly = false,
       initialNews = null,
       alert = null,
       store = MemoryResearchStore(),
       desk = DemoResearchDesk();

  bool get preview => desk is DemoResearchDesk;
  final bool home, creatingStock, active;
  final VoidCallback? onReady;
  final bool canStart;
  final bool destinationOnly;
  final ResearchAlert? alert;
  final ({String agentId, String sourceId})? initialNews;
  final ResearchDesk? desk;
  final String? Function(ResearchStock)? holdingName;
  final ResearchStore store;
  @override
  ExplorePageState createState() => _ExplorePageState();
}

abstract class ExplorePageState extends State<ExplorePage> {
  Widget? get homeActions;
  Listenable get updates;
  DateTime? get lastUpdatedAt;
  Future<void> addAgent();
  Future<bool> openStock(
    ResearchStock stock,
    String name,
    bool Function() active,
  );
}

class _ExplorePageState extends ExplorePageState
    with AutomaticKeepAliveClientMixin, _ReportReader<ExplorePage> {
  @override
  bool get wantKeepAlive => widget.home;

  final _detail = GlobalKey<NavigatorState>();
  @override
  ResearchNavigation get _navigation {
    final pane = _detail.currentState;
    return pane == null
        ? super._navigation
        : ResearchNavigation.forNavigator(pane);
  }

  late final Future<void> _initialLoad;
  bool _creating = false;
  @override
  Listenable get updates => desk;
  @override
  DateTime? get lastUpdatedAt => _agents?.isNotEmpty == true && _index >= 0
      ? desk.lastNewsUpdate(_agent.id)
      : null;

  final _pulling = <String>{};
  Future<void> _pullNews() async {
    if (desk.transient || !widget.active || _agents?.isNotEmpty != true) return;
    final current = _agent;
    final id = current.id;
    if (_pulling.contains(id)) return;
    bool visible() =>
        widget.active &&
        _agents?.isNotEmpty == true &&
        _agent.id == id &&
        ModalRoute.isCurrentOf(context) == true;
    setState(() => _pulling.add(id));
    try {
      // Cache hits may finish before the first frame. Keep only the visual
      // feedback alive, without delaying the request or extending its TTL.
      await Future.wait<void>([
        WidgetsBinding.instance.endOfFrame.then(
          (_) => Future<void>.delayed(const Duration(milliseconds: 500)),
        ),
        Future.sync(() => desk.refreshWorkspace(current)),
      ]);
      if (mounted && visible() && desk.failed.contains(id)) {
        CenterToast.warning(context, L10n.t('aiRefreshFailed'));
      }
    } catch (error) {
      if (mounted && visible()) CenterToast.error(context, _problem(error));
    } finally {
      if (mounted) setState(() => _pulling.remove(id));
    }
  }

  @override
  Widget? get homeActions =>
      widget.preview || _agents == null ? null : _settingsMenu();

  @override
  Future<void> addAgent() async {
    await _initialLoad;
    if (mounted &&
        widget.active &&
        _agents != null &&
        !widget.preview &&
        !_creating) {
      _creating = true;
      try {
        await _create();
      } finally {
        _creating = false;
      }
    }
  }

  @override
  Future<bool> openStock(
    ResearchStock stock,
    String name,
    bool Function() active,
  ) async {
    await _initialLoad;
    if (!mounted || !active() || _agents == null) return false;
    final linked = CompanyAgent.linkedIndex(_agents!, stock, _index);
    if (linked >= 0) {
      _visited.clear();
      _selectAgent(linked, reopen: true);
      if (_homeScroll.hasClients) _homeScroll.jumpTo(0);
      return true;
    }
    final template = await CompanyAgent.forStock(stock, name, library);
    if (!mounted || !active()) return false;
    final before = _agents!.length;
    await _edit(_Section.create, template: template, active: active);
    return mounted && _agents!.length > before;
  }

  @override
  ResearchAgent get agent => _agent;
  @override
  _ReportNotebook get notebook => _notebook;
  @override
  late final ResearchDesk desk =
      widget.desk ??
      (widget.store is SqliteResearchStore
          ? ResearchDesk.shared
          : ResearchDesk(transient: true));
  List<ResearchAgent>? _agents;
  final _catalog = ValueNotifier<Map<String, CompanyAgent>>(const {});
  Map<String, CompanyAgent> get _companies => _catalog.value;

  List<ResearchAgent> _localized(List<ResearchAgent> agents) => [
    for (final agent in localizedAgents(agents))
      _companies.localizeAgent(agent),
  ];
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

  ResearchFailure? _loadFailure;
  int _index = 0;
  WidgetBuilder? _alertReader;
  bool _loadingReader = false;
  ({String agentId, String sourceId})? _notificationTarget;
  final _homeScroll = ScrollController();
  final _visited = <String>{};

  @override
  void didUpdateWidget(ExplorePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.home ||
        oldWidget.active ||
        !widget.active ||
        widget.creatingStock) {
      return;
    }
    // The tab stays mounted. Recheck the selected agent using the usual feed cache.
    _visited.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.active &&
          !widget.creatingStock &&
          _agents?.isNotEmpty == true) {
        unawaited(_refreshOnOpen(_agent));
      }
    });
  }

  Future<void> _refreshOnOpen(ResearchAgent current) async {
    if (desk.transient ||
        desk.generatingReport(current.id) ||
        current.plan.paused ||
        current.plan.sources.isEmpty ||
        !_visited.add(current.id)) {
      return;
    }
    try {
      await desk.refresh(current, onOpen: true);
    } catch (error) {
      _visited.remove(current.id);
      if (mounted && _agents!.isNotEmpty && _agent.id == current.id) {
        CenterToast.error(context, _problem(error));
      }
    }
  }

  ResearchAgent get _agent => _agents![_index];

  @override
  void initState() {
    super.initState();
    L10n.notifier.addListener(_languageChanged);
    desk.transferRevision.addListener(_load);
    unawaited(desk.headlines.initialize());
    if (Platform.isIOS) unawaited(_loadProgressMode());
    _initialLoad = _load();
    unawaited(_loadCompanyNames());
  }

  Future<void> _loadCompanyNames() async {
    // The optional catalog must not delay opening saved agents or reports.
    try {
      final companies = await CompanyAgent.load();
      if (!mounted) return;
      _catalog.value = {
        for (final company in companies) 'US:${company.stock.code}': company,
      };
      _languageChanged();
    } catch (_) {
      // Keep the names already saved with each agent.
    }
  }

  void _languageChanged() {
    if (_agents != null) setState(() => _agents = _localized(_agents!));
  }

  @override
  void dispose() {
    L10n.notifier.removeListener(_languageChanged);
    desk.transferRevision.removeListener(_load);
    _homeScroll.dispose();
    _catalog.dispose();
    super.dispose();
  }

  Future<List<ResearchAgent>> _loadWorkspace() async {
    final store = widget.store;
    if (!await store.initialized()) {
      final agents = await starterAgents(
        alerts: !desk.transient && await NotificationAccess.defaultAlerts(),
      );
      final initial = await store.loadLibrary(const []);
      final sources = CompanySources.extend(
        initial,
        agents.expand((a) => a.plan.sources),
      );
      await store.save(agents, library: sources, onlyIfNew: true);
      // Startup scheduling runs before the first workspace exists.
      final saved = await store.load();
      try {
        await desk.schedule(saved);
      } catch (_) {
        if (mounted) CenterToast.warning(context, L10n.t('exploreFailure'));
      }
      return saved;
    }
    return store.load();
  }

  Future<void> _load() async {
    if (_loadFailure != null) setState(() => _loadFailure = null);
    try {
      // Manual progress belongs to this isolate. Only worker notifications need a merge.
      await (widget.alert == null ||
              widget.alert == continuedReportList ||
              widget.alert?.taskId != null
          ? desk.load()
          : desk.loadForAlert());
      models = await widget.store.loadModels();
      await _refreshReady();
      final loaded = switch (desk) {
        DemoResearchDesk demo => await demo.samples(researchPresets(L10n.t)),
        _ => await _loadWorkspace(),
      };
      library = await widget.store.loadLibrary(loaded);
      if (mounted) {
        widget.onReady?.call();
        final alert = widget.alert;
        if (alert == continuedReportList) {
          setState(() => _agents = _localized(loaded));
          return;
        }
        if (alert?.taskId case final id?) {
          final target = desk.reportTaskTarget(loaded, id);
          setState(() {
            _agents = _localized(loaded);
            _index = loaded.indexWhere((a) => a.id == target?.agentId);
          });
          return;
        }
        final report = alert != null && alert.reports
            ? desk.reportAlertTarget(loaded, alert.key)
            : null;
        if (alert != null && !alert.reports) {
          _notificationTarget = desk.notificationTarget(loaded, alert.key);
        }
        final target = _notificationTarget ?? widget.initialNews;
        final destination = loaded.indexWhere((a) {
          if (report != null) return a.id == report.agentId;
          if (target == null || a.id != target.agentId) return false;
          if (_notificationTarget != null) return true;
          return desk.journal(a.id).unread.containsKey(target.sourceId) &&
              a.plan.sources.any(
                (f) => FeedSource(f.address, f.branch).id == target.sourceId,
              );
        });
        final previousId = _agents?.isNotEmpty == true && _index >= 0
            ? _agent.id
            : null;
        setState(() {
          _agents = _localized(loaded);
          final previous = _agents!.indexWhere((a) => a.id == previousId);
          final ongoing = _agents!.indexWhere(
            (a) => desk.generatingReport(a.id),
          );
          final pending = _agents!.indexWhere(
            (a) => desk.manualReport(a.id) != null,
          );
          _index = destination >= 0
              ? destination
              : previous >= 0
              ? previous
              : ongoing >= 0
              ? ongoing
              : pending >= 0
              ? pending
              : 0;
        });
        if (widget.destinationOnly && alert?.reports == true) {
          // A notification over an existing route must return directly to it.
          if (report?.report case final saved?) {
            _loadingReader = true;
            try {
              await _report(
                saved,
                showInline: (reader) => _alertReader = reader,
              );
            } finally {
              if (mounted) setState(() => _loadingReader = false);
            }
          }
          return;
        }
        if (!widget.destinationOnly && (alert != null || destination >= 0)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                ModalRoute.isCurrentOf(context) != true ||
                _agents!.isEmpty ||
                (destination >= 0 &&
                    _agent.id != (report?.agentId ?? target?.agentId))) {
              return;
            }
            if (report?.report case final saved?) {
              unawaited(_report(saved));
            } else if (alert?.reports == true) {
              _history();
            } else {
              _openNews(destination >= 0 ? target?.sourceId : null);
            }
          });
        }
        if (loaded.isNotEmpty && !widget.creatingStock) {
          unawaited(_refreshOnOpen(_agent));
        }
      }
    } catch (error) {
      if (mounted) setState(() => _loadFailure = ResearchFailure.from(error));
    }
  }

  void _openNews([String? initialSource]) {
    final owner = _agent.id;
    _navigation.push<void>(
      ('news', desk, owner),
      (page) => _HeadlinePage(
        desk,
        L10n.t('exploreNews'),
        StatefulBuilder(
          builder: (_, refresh) {
            if (_agents!.isEmpty || _agent.id != owner) {
              return const SizedBox.shrink();
            }
            return _News(
              agent: _agent,
              desk: desk,
              detail: true,
              initialSource: initialSource,
              notebook: _notebook,
              needsModel: !desk.transient && !_ready(_agent.profile),
              edit: () async {
                await _edit(_Section.agent);
                if (!mounted ||
                    !page.mounted ||
                    ModalRoute.isCurrentOf(page) != true) {
                  return;
                }
                if (_agents!.isEmpty || _agent.id != owner) {
                  Navigator.pop(page);
                } else {
                  refresh(() {});
                }
              },
            );
          },
        ),
      ),
    );
  }

  _ReportNotebook get _notebook => (
    companies: _catalog,
    holdingName: widget.holdingName,
    read: () => _agent,
    openTask: (id) {
      final navigation = _navigation;
      navigation.push<void>(
        ('task', desk, id),
        (_) => ExplorePage(
          store: widget.store,
          desk: desk,
          holdingName: widget.holdingName,
          alert: (reports: true, key: id),
          destinationOnly: true,
        ),
        allowCovered: true,
      );
    },
    stopSharing: () async {
      final updated = await desk.stopSharing(_agent);
      if (!mounted) return;
      setState(
        () => _agents = [
          for (final a in _agents!) a.id == updated.id ? updated : a,
        ],
      );
    },
    edit: (note) => _edit(_Section.note, note: note),
    save: (owner, report, draft) async {
      if (_agent.id != owner) throw StateError('Agent changed');
      final updated = await desk.saveContributions(
        _agent,
        report,
        draft,
        saveDemo: (a) => widget.store.save([
          for (final item in _agents!) item.id == owner ? a : item,
        ]),
      );
      if (mounted) {
        setState(
          () => _agents = [
            for (final a in _agents!) a.id == updated.id ? updated : a,
          ],
        );
      }
    },
    removed: (owner, report) {
      if (!mounted) return;
      final index = _agents!.indexWhere((a) => a.id == owner);
      if (index < 0) return;
      final original = _agents![index];
      final kept = original.notes.where((n) => n.origin != report.key).toList();
      if (kept.length != original.notes.length) {
        setState(
          () =>
              _agents = [..._agents!]..[index] = original.copyWith(notes: kept),
        );
      }
    },
  );

  Future<void> _models() async {
    await _openModels(null);
    if (mounted) setState(() {});
  }

  Future<ModelProfile?> _openModels(ModelProfile? selection) =>
      _navigation.push<ModelProfile>(
        'models',
        (_) => _ModelList(
          selection: selection,
          ready: _ready,
          models: () => models,
          users: (m) => _agents!
              .where((a) => m.matches(a.profile))
              .map((a) => a.name)
              .toList(),
          edit: (initial, replacing) async {
            await _edit(_Section.model, initial: initial, replacing: replacing);
            await _refreshReady();
          },
          remove: (old) => _changeLibrary(old, null),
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
    ResearchAgent? template,
    bool Function()? active,
    ResearchNote? note,
    ModelProfile? initial,
    ModelProfile? replacing,
  }) async {
    final original = _agents!;
    final position = _index;
    // Global settings and creation also work with an empty workspace.
    final agent = original.isEmpty
        ? ResearchAgent(id: 'draft', name: 'iAssets')
        : _agent;
    final creating = section == _Section.create;
    final initialPlan = creating
        ? ResearchPlan(
            alerts: !desk.transient && await NotificationAccess.defaultAlerts(),
          )
        : agent.plan;
    if (!mounted ||
        active?.call() == false ||
        (creating && ModalRoute.isCurrentOf(context) != true)) {
      return;
    }
    Future<void> save(ResearchAgent? updated, FeedLibrary? sources) async {
      if (section == _Section.model) {
        await _changeLibrary(replacing, updated!.profile);
        return;
      }
      if (updated != null &&
          (section == _Section.agent || section == _Section.create)) {
        final previousModel = creating ? const ModelProfile() : agent.profile;
        if ((updated.plan.startsReportComparedTo(initialPlan) ||
                !updated.profile.matches(previousModel)) &&
            (!_ready(updated.profile) ||
                !await widget.store.isModelReady(updated.profile))) {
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
            if (!listEquals(
              a.plan.savedSources,
              rebound[i].plan.savedSources,
            )) {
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
        if (section == _Section.note && updated != null) {
          desk.notesEdited(agent, updated);
        } else if (section != _Section.create) {
          await desk.edited(agent, updated);
        }
        await desk.schedule(next);
      } catch (_) {
        if (mounted) {
          CenterToast.warning(context, L10n.t('exploreFailure'));
        }
      }
      if (updated != null &&
          (section == _Section.create ||
              (section == _Section.agent &&
                  (agent.plan.paused ||
                      !listEquals(
                        agent.plan.sources,
                        updated.plan.sources,
                      )))) &&
          updated.plan.sources.isNotEmpty &&
          !updated.plan.paused) {
        _visited.remove(updated.id);
        unawaited(_refreshOnOpen(updated));
      }
      if (mounted) {
        setState(() {
          _agents = _localized(next);
          if (section != _Section.model) {
            _index = updated == null
                ? next.isEmpty
                      ? 0
                      : position.clamp(0, next.length - 1)
                : next.indexOf(updated);
          }
        });
        widget.onReady?.call();
      }
    }

    await _navigation.push<void>(
      ('editor', section),
      (_) => ValueListenableBuilder(
        valueListenable: L10n.notifier,
        builder: (_, _, _) {
          final localized = _localized(original);
          final current = localized.isEmpty ? agent : localized[position];
          return _Editor(
            desk: desk,
            initialPlan: creating ? initialPlan : current.plan,
            section: section,
            demo: desk.transient,
            protocols: desk.protocols,
            calls: section == _Section.model && !desk.transient
                ? ModelCalls(desk.archive.db, agent.id)
                : null,
            original: current,
            template: template != null
                ? _localized([template]).single
                : template,
            chooseModel: _openModels,
            ready: _ready,
            initialModel: initial,
            replacing: replacing,
            library: library,
            holdingName: widget.holdingName,
            companies: _companies,
            note: note,
            names: localized
                .where((a) => section == _Section.create || a.id != agent.id)
                .map((a) => a.name.toLowerCase())
                .toSet(),
            save: save,
          );
        },
      ),
    );
  }

  bool? _systemProgress;
  Future<void> _loadProgressMode() async {
    final mode = await ManualReportSession.systemProgress();
    if (mounted && mode != null) setState(() => _systemProgress = mode);
  }

  void _progressSettings() {
    var busy = false;
    _navigation.push<void>(
      'reportProgress',
      (_) => StatefulBuilder(
        builder: (context, update) => _frame(
          context,
          L10n.t('reportDisplay'),
          ListView(
            padding: _pagePadding,
            children: [
              _options([
                appSwitchTile(
                  value: _systemProgress!,
                  title: Text(
                    L10n.t('systemReportProgress'),
                    style: _ExploreText.title,
                  ),
                  subtitle: _tileDetail(
                    Text(
                      L10n.t(
                        _systemProgress!
                            ? 'systemReportHint'
                            : 'customReportHint',
                      ),
                      style: _ExploreText.detail,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  onChanged: busy
                      ? null
                      : (value) async {
                          update(() => busy = true);
                          final saved =
                              await ManualReportSession.systemProgress(
                                enabled: value,
                              );
                          if (saved != null) _systemProgress = saved;
                          if (context.mounted) update(() => busy = false);
                        },
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingsMenu() => AppSettingsMenu(
    key: const ValueKey('explore-settings'),
    inGlassGroup: !widget.home,
    entries: [
      (Icons.hub_outlined, L10n.t('exploreModel'), _models),
      (Icons.rss_feed, L10n.t('exploreFeed'), () => _edit(_Section.feed)),
      if (desk.headlines.available)
        (
          Icons.language_rounded,
          L10n.t('translationSettings'),
          () {
            _navigation.push<void>(
              'translation',
              (_) => _TranslationSettings(desk.headlines),
            );
          },
        ),
      if (_systemProgress != null)
        (Icons.timelapse_rounded, L10n.t('reportDisplay'), _progressSettings),
      if (!widget.preview)
        (
          Icons.import_export,
          L10n.t('homeMenuImportExport'),
          () => BackupDialog.show(context, initialScope: BackupScope.research),
        ),
    ],
  );

  Widget _agentSettings(ResearchAgent agent, {required bool setup}) =>
      appOptionTile(
        key: const ValueKey('agent-settings'),
        leading: Icon(Icons.tune, size: 20, color: AppColors.accent),
        title: Text(L10n.t(_Section.agent.label), style: _ExploreText.title),
        subtitle: _tileDetail(
          Text(
            setup
                ? L10n.t('selectTestedModel')
                : [
                    agent.profile.model,
                    if (agent.plan.stocks.isNotEmpty)
                      _stockCount(agent.plan.stocks.length),
                    _countLabel('exploreFeed', agent.plan.sources.length),
                  ].join(' · '),
            style: _ExploreText.detail,
          ),
        ),
        trailing: _disclosure,
        onTap: () => _edit(_Section.agent),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_agents == null) {
      return _frame(
        context,
        L10n.t('exploreTitle'),
        home: widget.home,
        _loadFailure != null
            ? Center(
                child: SingleChildScrollView(
                  padding: _pagePadding,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_loadFailure!.key != 'exploreFailure') ...[
                        Text(
                          _problem(_loadFailure!),
                          textAlign: TextAlign.center,
                          style: _ExploreText.detail,
                        ),
                        _gap,
                      ],
                      AppActionButton(
                        onTap: _load,
                        text: L10n.t('activityRetry'),
                      ),
                    ],
                  ),
                ),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }
    if (widget.alert == continuedReportList) {
      return _continuedTasks(context, desk, _agents!, _notebook.openTask);
    }
    if (widget.alert?.taskId case final id?) {
      if (_index < 0 || _index >= _agents!.length) return _missingTask(context);
      return _ReportTaskDestination(
        id,
        desk,
        _notebook,
        () => _edit(_Section.agent),
        !desk.transient && !_ready(_agent.profile),
      );
    }
    if (_agents!.isEmpty) {
      return _frame(
        context,
        L10n.t('exploreTitle'),
        home: widget.home,
        CustomScrollView(
          slivers: [
            SliverEmptyState(
              child: EmptyAddAction(
                key: const ValueKey('new-researcher'),
                label: L10n.t('exploreNew'),
                onAdd: addAgent,
                child: EmptyStateWidget(
                  icon: Icons.smart_toy_outlined,
                  title: L10n.t('exploreNoAgents'),
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
          ],
        ),
        actions: [_settingsMenu()],
      );
    }
    if (widget.destinationOnly && widget.alert?.reports == true) {
      if (_loadingReader) {
        return _frame(
          context,
          L10n.t('exploreReport'),
          const Center(child: CircularProgressIndicator()),
        );
      }
      return _alertReader?.call(context) ??
          _History(desk, journal, scopeName, _report, notebook);
    }
    // A split pane already has its own workspace below this route.
    final target = _notificationTarget ?? widget.initialNews;
    if (widget.destinationOnly &&
        (widget.alert != null || _agent.id == target?.agentId)) {
      return _frame(
        context,
        L10n.t('exploreNews'),
        _News(
          agent: _agent,
          desk: desk,
          detail: true,
          initialSource: _agent.id == target?.agentId ? target?.sourceId : null,
          notebook: _notebook,
          needsModel: !desk.transient && !_ready(_agent.profile),
          edit: () => _edit(_Section.agent),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.maxWidth - MediaQuery.paddingOf(context).horizontal;
        // A landscape phone can be wider than a portrait iPad.
        final height =
            constraints.maxHeight + MediaQuery.viewInsetsOf(context).bottom;
        return _workspace(context, width >= 744 && height > 600);
      },
    );
  }

  void _selectAgent(int i, {bool reopen = false}) {
    if (i < 0 || i >= _agents!.length) return;
    unawaited(desk.markAgentRead(_agents![i].id));
    if (i == _index && !reopen) return;
    setState(() => _index = i);
    widget.onReady?.call();
    unawaited(_refreshOnOpen(_agent));
  }

  Widget _workspace(BuildContext context, bool split) {
    final agent = _agent;
    final setup = !desk.transient && !_ready(agent.profile);
    final overview = <Widget>[
      _interactivePanel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionHeading(
              Icons.smart_toy_outlined,
              L10n.t('exploreAgents'),
              trailing: _sectionAction(
                Icons.search,
                L10n.t('exploreAgents'),
                () => _browse(_AgentList.mine),
                key: const ValueKey('find-agent'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: AppLayout.sectionGap),
              child: _AgentStrip(
                desk: desk,
                agents: _agents!,
                selectedId: agent.id,
                onPick: _selectAgent,
              ),
            ),
          ],
        ),
      ),
      _gap,
      if (setup) ...[
        _options([_agentSettings(agent, setup: true)]),
        _gap,
      ],
      _News(
        // 仅重置当前智能体的资讯状态，保留选择栏和页面滚动位置。
        key: ValueKey('researcher-${agent.id}'),
        showHistory: !split,
        openList: _openNews,
        detailNavigation: () => _navigation,
        agent: agent,
        desk: desk,
        notebook: _notebook,
        needsModel: setup,
        edit: () => _edit(_Section.agent),
      ),
      if (!widget.preview && !setup) ...[
        _gap,
        _options([_agentSettings(agent, setup: false)]),
      ],
    ];
    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      controller: widget.home ? _homeScroll : null,
      primary: !widget.home && !split,
      padding: _pagePadding,
      children: [
        if (widget.preview) ...[
          Text(L10n.t('guideDemo'), style: _ExploreText.detail),
          _gap,
        ],
        ...overview,
        if (widget.preview && widget.canStart) ...[
          _gap,
          AppActionButton(
            key: const ValueKey('start-explore'),
            text: '${L10n.t("exploreTitle")} · Pro',
            onTap: () => Navigator.pop(context, true),
          ),
        ],
      ],
    );
    final overviewList = desk.transient
        ? list
        : PageLoadOverlay(
            phase: _pulling.contains(agent.id)
                ? DataLoadPhase.refreshing
                : null,
            child: RefreshIndicator.noSpinner(
              key: const ValueKey('research-pull-refresh'),
              onRefresh: _pullNews,
              child: list,
            ),
          );
    // Keep the same navigator mounted if an iPad window narrows mid-edit.
    final detailOnly = !split && (_detail.currentState?.canPop() ?? false);
    final active = widget.active && TickerMode.valuesOf(context).enabled;
    final panes = LayoutBuilder(
      builder: (context, bounds) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Offstage(
            offstage: detailOnly,
            child: SizedBox(
              width: bounds.maxWidth * (split ? 0.46 : 1),
              child: overviewList,
            ),
          ),
          if (split) const VerticalDivider(width: 1, thickness: 0.5),
          if (split || detailOnly)
            Expanded(
              key: const ValueKey('research-detail'),
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: HeroControllerScope.none(
                  child: NavigatorPopHandler<Object?>(
                    enabled: active,
                    onPopWithResult: (_) {
                      if (active) _detail.currentState?.maybePop();
                    },
                    child: NotificationListener<NavigationNotification>(
                      onNotification: (event) {
                        if (detailOnly && !event.canHandlePop) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) setState(() {});
                          });
                        }
                        return false;
                      },
                      child: Navigator(
                        key: _detail,
                        pages: [
                          MaterialPage<void>(
                            key: ValueKey(agent.id),
                            child: _History(
                              desk,
                              journal,
                              scopeName,
                              _report,
                              notebook,
                              embedded: true,
                            ),
                          ),
                        ],
                        onDidRemovePage: (_) {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return _frame(
      context,
      L10n.t(widget.preview && !widget.home ? 'demoResearch' : 'exploreTitle'),
      home: widget.home,
      panes,
      maxWidth: split ? 1240 : 720,
      actions: widget.preview || widget.home ? null : [_settingsMenu()],
      floatingActionButton: widget.preview || widget.home
          ? null
          : _navGlass(
              IconButton(
                key: const ValueKey('new-researcher'),
                tooltip: L10n.t('exploreNew'),
                onPressed: addAgent,
                icon: Icon(Icons.add_rounded, color: AppColors.headerAction),
              ),
            ),
    );
  }

  Future<void> _create() async {
    final canCopy = researchTemplates(_agents!, L10n.t).isNotEmpty;
    final action = await showAppBottomSheet<VoidCallback>(
      context: context,
      builder: (sheet) {
        return AppActionSheet(
          title: L10n.t('exploreNew'),
          child: AppOptionList(
            children: [
              AppMethodTile(
                key: const ValueKey('agent-entry-blank'),
                title: L10n.t('marketCustom'),
                icon: Icons.edit_outlined,
                color: AppColors.accent,
                onTap: () => Navigator.pop<VoidCallback>(
                  sheet,
                  () => _edit(_Section.create),
                ),
              ),
              AppMethodTile(
                key: const ValueKey('agent-from-preset'),
                title: L10n.t('createFromPreset'),
                icon: Icons.dashboard_outlined,
                color: AppColors.accent,
                onTap: () => Navigator.pop<VoidCallback>(
                  sheet,
                  () => _browse(_AgentList.presets),
                ),
              ),
              AppMethodTile(
                key: const ValueKey('agent-copy'),
                title: L10n.t('copyAgent'),
                icon: Icons.copy_outlined,
                color: AppColors.accent,
                onTap: canCopy
                    ? () => Navigator.pop<VoidCallback>(
                        sheet,
                        () => _browse(_AgentList.copies),
                      )
                    : null,
              ),
            ],
          ),
        );
      },
    );
    if (mounted) action?.call();
  }

  Future<void> _deleteAgents(Set<String> ids) async {
    final before = _agents!;
    final removed = before.where((a) => ids.contains(a.id)).toList();
    if (removed.isEmpty) return;
    final next = before.where((a) => !ids.contains(a.id)).toList();
    await widget.store.deleteAgents(ids);
    if (mounted) {
      final current = next.indexWhere((a) => a.id == _agent.id);
      setState(() {
        _index = current >= 0
            ? current
            : next.isEmpty
            ? 0
            : _index.clamp(0, next.length - 1);
        _agents = next;
        _visited.removeAll(ids);
      });
      widget.onReady?.call();
    }
    try {
      await Future.wait([for (final a in removed) desk.edited(a, null)]);
    } catch (_) {
      if (mounted) CenterToast.warning(context, L10n.t('exploreFailure'));
    }
    try {
      await desk.schedule(next);
    } catch (_) {
      if (mounted) CenterToast.warning(context, L10n.t('exploreFailure'));
    }
  }

  Future<void> _browse(_AgentList mode) async {
    final choice = await _navigation.push<_AgentEntry>(
      'agents',
      (_) => _AgentDirectory(
        _agents!,
        mode,
        onDelete: mode == _AgentList.mine ? _deleteAgents : null,
      ),
    );
    if (!mounted || choice == null) return;
    if (mode == _AgentList.mine) {
      _selectAgent(_agents!.indexWhere((a) => a.id == choice.agent!.id));
      return;
    }
    ResearchAgent? template = choice.agent;
    if (choice.company case final company?) {
      template = company.build(await CompanySources.load(), library);
    } else if (template != null) {
      template = mode == _AgentList.presets
          ? sectorTemplate(template, library)
          : resolveTemplate(template, library);
    }
    if (mounted && ModalRoute.isCurrentOf(context) == true) {
      await _edit(_Section.create, template: template);
    }
  }
}
