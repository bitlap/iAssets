import '../../l10n/l10n.dart';
import '../core/research_agent.dart';
import '../core/research_plan.dart';
import '../core/research_presets.dart';
import 'company_sources.dart';
import 'sec_filings.dart';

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
      for (final kind in [
        MatchKind.issuer,
        MatchKind.filing,
        MatchKind.industry,
      ])
        for (final match in matches)
          if (match.kind == kind) match.feed,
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
      if (a.id == AgentPreset.macro.id)
        a
      else if (a.id == AgentPreset.chips.id)
        a.copyWith(
          plan: a.plan.withSources([
            for (final match in index.suggest(a.plan.stocks, {}))
              if (match.kind == MatchKind.issuer ||
                  match.kind == MatchKind.filing)
                match.feed,
            ...a.plan.sources,
          ]),
        ),
    for (final preset in AgentPreset.values)
      if (preset.codes.isNotEmpty) sector(preset),
  ];
}

/// A user explicitly choosing a sector preset can review its new filings
/// before saving. Existing agents, copies and the global library are untouched.
ResearchAgent sectorTemplate(ResearchAgent template, FeedLibrary library) {
  final filings = template.plan.sources.where(
    (f) => SecFilings.matches(Uri.parse(f.address)),
  );
  return resolveTemplate(template, CompanySources.extend(library, filings));
}
