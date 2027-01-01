part of 'explore_page.dart';

Widget _missingTask(BuildContext context) => _frame(
  context,
  L10n.t('exploreReport'),
  _emptyResults(
    icon: Icons.description_outlined,
    title: L10n.t('profitNoData'),
  ),
);

/// Pin this route to a request, not to the currently selected agent or latest report.
class _ReportTaskDestination extends StatefulWidget {
  const _ReportTaskDestination(
    this.id,
    this.desk,
    this.book,
    this.edit,
    this.needsModel,
  );
  final String id;
  final ResearchDesk desk;
  final _ReportNotebook book;
  final VoidCallback edit;
  final bool needsModel;
  @override
  State<_ReportTaskDestination> createState() => _ReportTaskDestinationState();
}

class _ReportTaskDestinationState extends State<_ReportTaskDestination>
    with
        _ReportReader<_ReportTaskDestination>,
        _Reporting<_ReportTaskDestination> {
  @override
  ResearchDesk get desk => widget.desk;
  @override
  _ReportNotebook get notebook => widget.book;
  @override
  ResearchAgent get agent => notebook.read();

  WidgetBuilder? _reader;
  bool _opening = false;
  bool _missing = false;
  // After a failure the original page owns retries, including their new request IDs.
  ManualReportTask? _failed;

  void _openSaved(ResearchReport report) {
    if (_opening || ModalRoute.isCurrentOf(context) != true) return;
    _opening = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await _report(report, showInline: (builder) => _reader = builder);
        _missing =
            _reader == null &&
            mounted &&
            ModalRoute.isCurrentOf(context) == true;
      } finally {
        if (mounted) setState(() => _opening = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_reader != null) return _reader!(context);
    if (_missing) return _missingTask(context);
    return ListenableBuilder(
      listenable: desk,
      builder: (_, _) {
        final failed = _failed;
        if (failed != null) return _retryPage(failed);
        final target = desk.reportTaskTarget([agent], widget.id);
        if (target == null) return _missingTask(context);
        if (target.report case final saved?) {
          _openSaved(saved);
          return _frame(
            context,
            L10n.t('exploreReport'),
            const Center(child: CircularProgressIndicator()),
          );
        }
        final job = target.job!;
        if (!job.running) {
          // Reuse the original controls, including quota, cooldown, fee and cache checks.
          _failed = job;
          return _retryPage(job);
        }
        return _progress(job);
      },
    );
  }

  Widget _retryPage(ManualReportTask job) {
    if (job.kind == ReportKind.trend) {
      return _MemoryPage(agent, desk, notebook);
    }
    final news = _News(
      agent: agent,
      desk: desk,
      notebook: notebook,
      edit: widget.edit,
      detail: job.kind == ReportKind.news,
      initialSource: job.sourceId,
      needsModel: widget.needsModel,
    );
    return _frame(
      context,
      agent.name,
      job.kind == ReportKind.news
          ? news
          : ListView(padding: _pagePadding, children: [news]),
    );
  }

  Widget _progress(ManualReportTask job) {
    return _frame(
      context,
      agent.name,
      ListView(
        padding: _pagePadding,
        children: [
          DetailPanel(
            children: [
              _sectionHeading(Icons.description_outlined, _taskLabel(job.kind)),
              _taskStatus(job, interactive: false),
            ],
          ),
        ],
      ),
    );
  }
}

String _taskLabel(ReportKind kind) => L10n.t(switch (kind) {
  ReportKind.combined => 'combinedReport',
  ReportKind.news => 'newsReportLabel',
  ReportKind.trend => 'memoryTitle',
});

Widget _continuedTasks(
  BuildContext context,
  ResearchDesk desk,
  List<ResearchAgent> agents,
  ValueChanged<String> open,
) => _frame(
  context,
  L10n.t('reportDisplay'),
  ListenableBuilder(
    listenable: desk,
    builder: (context, _) {
      final cards = <Widget>[];
      for (final agent in agents) {
        final job = desk.manualReport(agent.id);
        if (job == null || !job.continued) continue;
        void select() => open(job.requestId);
        cards.add(
          DetailPanel(
            key: ValueKey(job.requestId),
            children: [
              appPressTile(
                onTap: select,
                child: _sectionHeading(
                  Icons.description_outlined,
                  agent.name,
                  subtitle: _taskLabel(job.kind),
                  trailing: _disclosure,
                ),
              ),
              _liveProgress(job, onOpen: select),
            ],
          ),
        );
      }
      if (cards.isEmpty) {
        return _emptyResults(
          icon: Icons.description_outlined,
          title: L10n.t('profitNoData'),
        );
      }
      return ListView.separated(
        padding: _pagePadding,
        itemCount: cards.length,
        separatorBuilder: (_, _) => _gap,
        itemBuilder: (_, i) => cards[i],
      );
    },
  ),
);

Widget _liveProgress(ManualReportTask job, {VoidCallback? onOpen}) =>
    ListenableBuilder(
      listenable: job,
      builder: (_, _) => ReportProgress(
        key: ValueKey(job.requestId),
        stage: L10n.t(job.cancelled ? 'btnProcessing' : job.stage),
        detail: job.detail,
        units: job.progressUnits,
        elapsed: () => job.elapsed,
        onOpen: onOpen,
        onCancel: job.cancelled ? null : job.cancel,
      ),
    );
