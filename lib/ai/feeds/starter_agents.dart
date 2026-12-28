import '../../l10n/l10n.dart';
import '../core/research_agent.dart';
import '../core/research_plan.dart';
import '../core/research_presets.dart';
import 'company_sources.dart';

/// Build from the local source directory. No model requests or scheduled reports.
Future<List<ResearchAgent>> starterAgents({bool alerts = false}) async {
  final index = await CompanySources.load();
  ResearchAgent sector(AgentPreset preset) {
    final stocks = [
      for (final code in preset.codes)
        ResearchStock('105.$code', code, index.companyName('US:$code')),
    ];
    final matches = index.suggest(stocks, {});
    final feeds = [
      for (final match in matches)
        if (match.kind == MatchKind.industry || match.kind == MatchKind.search)
          match.feed,
      ...matches
          .where((m) => m.kind == MatchKind.issuer)
          .take(2)
          .map((m) => m.feed),
    ];
    return ResearchAgent(
      id: preset.id,
      name: L10n.t(preset.nameKey),
      webResearch: true,
      plan: ResearchPlan(
        alerts: alerts,
        description: preset.describe(L10n.t),
        stocks: stocks,
        subscriptions: feeds,
      ),
    );
  }

  return [
    for (final a in researchPresets(L10n.t, alerts: alerts))
      if (a.id != AgentPreset.company.id) a,
    for (final preset in AgentPreset.values)
      if (preset.codes.isNotEmpty) sector(preset),
  ];
}
