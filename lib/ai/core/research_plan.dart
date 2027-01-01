import 'research_limits.dart';
import 'research_types.dart';
import 'report_schedule.dart';
export 'report_schedule.dart';

typedef FeedSpec = ({ResearchBranch branch, String address, String purpose});

typedef FeedLibrary = Map<String, FeedSpec>;

class ResearchStock {
  const ResearchStock(this.id, this.code, this.name, [this.alias = '']);
  final String id, code, name, alias;
  Json toJson() => {'id': id, 'code': code, 'name': name, 'alias': alias};
  factory ResearchStock.fromJson(Json j) =>
      ResearchStock(j['id'], j['code'], j['name'], j['alias']);
}

/// Official statistics use fixed series or annual queries. Search feeds may contain
/// a published keyword, never a dynamically appended portfolio or alias.
class ResearchPlan {
  static const fed = 'https://www.federalreserve.gov/feeds/press_all.xml';
  static const intervals = [0, 1, 3, 6, 12, 24];
  // Keep older selections intact until the user explicitly edits this agent.
  final List<FeedSpec> savedSources;
  final List<ResearchStock> savedStocks;
  final bool _restored;
  bool get withinLimits =>
      savedSources.length <= ResearchLimits.maxSources &&
      savedStocks.length <= ResearchLimits.maxStocks;
  List<FeedSpec> get sources => savedSources.length <= ResearchLimits.maxSources
      ? savedSources
      : pickSources(savedSources);
  List<ResearchStock> get stocks =>
      savedStocks.length <= ResearchLimits.maxStocks
      ? savedStocks
      : List.unmodifiable(savedStocks.take(ResearchLimits.maxStocks));
  static List<FeedSpec> pickSources(Iterable<FeedSpec> feeds) {
    final seen = <String>{};
    return List.unmodifiable(
      feeds
          .where((f) => seen.add(canonicalFeedUrl(f.address)))
          .take(ResearchLimits.maxSources),
    );
  }

  ResearchPlan get forCopy => ResearchPlan(
    subscriptions: sources,
    stocks: stocks,
    description: description,
    hours: hours,
    reports: reports,
    alerts: alerts,
    paused: paused,
  );
  final String description;

  ResearchPlan withSources(List<FeedSpec> selected) =>
      copyWith(sources: List.unmodifiable(selected));

  ResearchPlan copyWith({List<FeedSpec>? sources, String? description}) =>
      ResearchPlan._read(
        subscriptions: sources ?? savedSources,
        restored:
            _restored &&
            (sources == null || sources.length <= savedSources.length),
        description: description ?? this.description,
        stocks: savedStocks,
        hours: hours,
        reports: reports,
        alerts: alerts,
        paused: paused,
      );

  final int hours;
  final Map<ReportKind, ReportSchedule> reports;
  ReportSchedule schedule(ReportKind kind) =>
      reports[kind] ?? const ReportSchedule();
  bool get hasReports => reports.values.any((s) => s.enabled);

  /// Changing local settings or disabling a schedule cannot start a paid job.
  bool startsReportComparedTo(ResearchPlan previous) =>
      ReportKind.values.any((kind) {
        final next = schedule(kind), old = previous.schedule(kind);
        return next.enabled &&
            (next.enabledSince != old.enabledSince ||
                next.minute != old.minute ||
                next.weekday != old.weekday);
      });

  bool get hasAlerts => alerts || reports.values.any((s) => s.notify);
  final bool alerts, paused;

  const ResearchPlan({
    List<FeedSpec> subscriptions = const [],
    this.description = '',
    List<ResearchStock> stocks = const [],

    this.hours = 3,
    this.reports = const {},
    this.alerts = false,
    this.paused = false,
  }) : savedSources = subscriptions,
       savedStocks = stocks,
       _restored = false;

  ResearchPlan._read({
    required List<FeedSpec> subscriptions,
    required List<ResearchStock> stocks,
    required this._restored,
    required this.description,
    required this.hours,
    required this.reports,
    required this.alerts,
    required this.paused,
  }) : savedSources = subscriptions,
       savedStocks = stocks;

  /// Match the HTTPS request target. Query ordering, repeated parameters,
  /// path case and non-root trailing slashes can carry publisher semantics.
  static String canonicalFeedUrl(String address) {
    final uri = Uri.parse(address).normalizePath();
    final url = (uri.path.isEmpty ? uri.replace(path: '/') : uri).toString();
    // Keep existing subscription IDs and history. Only these exact legacy
    // addresses have a verified equivalent on the same publisher's host.
    return switch (url) {
      'https://americanpacificmining.com/feed/' ||
      'https://news.lgensol.com/feed/' => '${url}atom/',
      _ => url,
    };
  }

  static bool accepts(String s) {
    final uri = Uri.tryParse(s);
    return s.length <= 512 &&
        uri != null &&
        uri.scheme == 'https' &&
        uri.host.contains('.') &&
        uri.userInfo.isEmpty &&
        !uri.hasFragment &&
        !s.contains(RegExp(r'[\s@\\]')) &&
        !uri.queryParameters.keys.any(
          (k) =>
              !(uri.host == 'www.gov.uk' && k == 'keywords') &&
              RegExp(
                'token|secret|password|key|signature',
                caseSensitive: false,
              ).hasMatch(k),
        );
  }

  bool get valid => (withinLimits || _restored) && validData;
  bool get validData =>
      savedSources.every(
        (f) => accepts(f.address) && f.purpose.length <= 512,
      ) &&
      savedSources.map((f) => (f.branch, f.address)).toSet().length ==
          savedSources.length &&
      intervals.contains(hours) &&
      reports.values.every((s) => s.valid) &&
      description.length <= 512 &&
      savedStocks.every((s) => s.id.isNotEmpty && s.code.trim().isNotEmpty) &&
      savedStocks.map((s) => s.id).toSet().length == savedStocks.length;

  Json toJson() => {
    'subscriptions': [
      for (final f in savedSources)
        {'branch': f.branch.name, 'address': f.address, 'purpose': f.purpose},
    ],
    'description': description,
    'stocks': savedStocks.map((s) => s.toJson()).toList(),
    'hours': hours,
    'reports': {
      for (final k in ReportKind.values)
        if (reports.containsKey(k)) k.name: reports[k]!.toJson(),
    },
    'alerts': alerts,
    'paused': paused,
  };
  factory ResearchPlan.fromJson(Json j) {
    final plan = ResearchPlan._read(
      restored: true,
      subscriptions: List<FeedSpec>.unmodifiable([
        for (final f in (j['subscriptions'] as List).cast<Json>())
          (
            branch: ResearchBranch.values.byName(f['branch']),
            address: f['address'] as String,
            purpose: f['purpose'] as String,
          ),
      ]),
      description: j['description'] ?? '',
      stocks: List.unmodifiable([
        for (final item in j['stocks'] ?? []) ResearchStock.fromJson(item),
      ]),
      hours: j['hours'],
      reports: Map.unmodifiable({
        for (final kind in ReportKind.values)
          if (j['reports']?[kind.name] case final Json data)
            kind: ReportSchedule.fromJson(data),
      }),
      alerts: j['alerts'],
      paused: j['paused'],
    );
    if (!plan.valid) throw const FormatException('Unknown plan');
    return plan;
  }
}
