import '../../l10n/l10n.dart';
import '../core/research_agent.dart';
import '../core/research_plan.dart';
import '../core/research_presets.dart';
import 'company_agents.dart';
import 'company_sources.dart';
import 'feed_catalog.dart';
import 'feed_rights.dart';
import 'sec_filings.dart';
import 'sec_facts.dart';
import 'market_data.dart';
import 'official_data.dart';

/// Build from the local source directory. No model requests or scheduled reports.
Future<List<ResearchAgent>> starterAgents({bool alerts = false}) =>
    _buildAgents(alerts: alerts, includeOptional: false);

Future<List<ResearchAgent>> agentTemplates() =>
    _buildAgents(alerts: false, includeOptional: true);

Future<List<ResearchAgent>> _buildAgents({
  required bool alerts,
  required bool includeOptional,
}) async {
  final index = includeOptional ? await CompanySources.load() : null;
  final stocks = includeOptional
      ? {for (final c in await CompanyAgent.load()) c.stock.code: c.stock}
      : const <String, ResearchStock>{};
  final catalog = {
    for (final item in await CatalogFeed.load())
      item.source.address: item.source,
    // The starter library takes precedence over catalog display names.
    // A shared subscription must match the full stored FeedSpec.
    for (final feed in initialLibrary([]).values) feed.address: feed,
  };
  ResearchAgent theme(AgentPreset preset) {
    final linked = [for (final code in preset.codes) ?stocks[code]];
    return ResearchAgent(
      id: preset.id,
      name: L10n.t(preset.nameKey),
      webResearch: true,
      plan: ResearchPlan(
        alerts: alerts,
        description: preset.describe(L10n.t),
        stocks: linked,
        subscriptions: ResearchPlan.pickSources([
          if (index != null)
            for (final match in index.suggest(linked, {}))
              if (match.kind == MatchKind.filing) match.feed,
          for (final url in _themes[preset]!) ?catalog[url],
        ]),
      ),
    );
  }

  ResearchAgent sector(AgentPreset preset) {
    final stocks = [
      for (final code in preset.codes)
        ResearchStock('105.$code', code, index!.companyName('US:$code')),
    ];
    final matches = index!.suggest(stocks, {});
    final industry = switch (preset) {
      AgentPreset.consumer => [_census, MarketData.credit, MarketData.pce],
      AgentPreset.tech => [OfficialData.realYields, MarketData.forex],
      _ => <String>[],
    };
    return ResearchAgent(
      id: preset.id,
      name: L10n.t(preset.nameKey),
      webResearch: true,
      plan: ResearchPlan(
        alerts: alerts,
        description: preset.describe(L10n.t),
        stocks: stocks,
        subscriptions: ResearchPlan.pickSources([
          for (final match in matches)
            if (match.kind == MatchKind.filing) match.feed,
          for (final url in industry) ?catalog[url],
          for (final match in matches)
            if (match.kind == MatchKind.issuer ||
                match.kind == MatchKind.facts ||
                match.kind == MatchKind.industry)
              match.feed,
        ]),
      ),
    );
  }

  final base = researchPresets(L10n.t, alerts: alerts);
  final macroBase = base.singleWhere((item) => item.id == AgentPreset.macro.id);
  final macro = macroBase.copyWith(
    plan: macroBase.plan.withSources(
      ResearchPlan.pickSources([
        ...macroBase.plan.sources,
        for (final url in [
          MarketData.core,
          MarketData.gdp,
          OfficialData.yields,
        ])
          ?catalog[url],
      ]),
    ),
  );
  const defaults = [AgentPreset.rates, AgentPreset.jobs, AgentPreset.inflation];
  return [
    theme(AgentPreset.economic),
    macro,
    for (final preset in defaults) theme(preset),
    if (includeOptional) ...[
      for (final preset in _themes.keys)
        if (preset != AgentPreset.economic && !defaults.contains(preset))
          theme(preset),
      for (final a in base)
        if (a.id == AgentPreset.chips.id)
          a.copyWith(
            plan: a.plan.withSources(
              ResearchPlan.pickSources([
                for (final kind in [
                  MatchKind.filing,
                  MatchKind.facts,
                  MatchKind.issuer,
                ])
                  for (final match in index!.suggest(a.plan.stocks, {}))
                    if (match.kind == kind) match.feed,
                ...a.plan.sources,
                ?catalog[OfficialData.realYields],
              ]),
            ),
          ),
      for (final preset in [
        AgentPreset.tech,
        AgentPreset.consumer,
        AgentPreset.health,
      ])
        sector(preset),
    ],
  ];
}

const _fed = 'https://www.federalreserve.gov/feeds';
const _policy = '$_fed/press_monetary.xml';
const _bea = 'https://apps.bea.gov/rss/rss.xml';
const _census = 'https://www.census.gov/economic-indicators/indicator.xml';

const _themes = {
  AgentPreset.liquidity: [
    MarketData.fed,
    MarketData.tga,
    MarketData.repo,
    MarketData.rrp,
    MarketData.sofr,
  ],
  AgentPreset.institutions: [
    MarketData.holdings,
    MarketData.active,
    MarketData.passive,
    MarketData.insider,
  ],
  AgentPreset.oil: [
    MarketData.crude,
    MarketData.storage,
    MarketData.wti,
    MarketData.hub,
    'https://www.eia.gov/rss/todayinenergy.xml',
  ],

  AgentPreset.economic: [
    OfficialData.cpi,
    OfficialData.payroll,
    OfficialData.jobless,
    MarketData.gdp,
    FeedRights.dolReleases,
  ],
  AgentPreset.rates: [
    _policy,
    MarketData.effr,
    MarketData.sofr,
    OfficialData.realYields,
    OfficialData.yields,
  ],
  AgentPreset.credit: [
    MarketData.credit,
    MarketData.banks,
    MarketData.sofr,
    '$_fed/g19.xml',
    '$_fed/chgdel.xml',
  ],
  AgentPreset.jobs: [
    OfficialData.payroll,
    OfficialData.jobless,
    OfficialData.participation,
    OfficialData.wages,
    FeedRights.dolReleases,
  ],
  AgentPreset.inflation: [
    MarketData.core,
    MarketData.pce,
    MarketData.wti,
    OfficialData.ppi,
    OfficialData.cpi,
  ],
  AgentPreset.growth: [
    MarketData.gdp,
    MarketData.ip,
    MarketData.credit,
    _bea,
    _census,
  ],
  AgentPreset.treasuries: [
    MarketData.auctions,
    MarketData.tga,
    MarketData.fed,
    OfficialData.realYields,
    OfficialData.yields,
  ],
  AgentPreset.trade: [
    MarketData.trade,
    MarketData.forex,
    'https://www.whitehouse.gov/presidential-actions/feed/',
    'https://www.whitehouse.gov/fact-sheets/feed/',
    _census,
  ],
  AgentPreset.dollar: [
    MarketData.forex,
    MarketData.effr,
    OfficialData.realYields,
    OfficialData.yields,
    '$_fed/h10.xml',
  ],
  AgentPreset.banks: [MarketData.banks, MarketData.credit],
  AgentPreset.energy: [MarketData.wti, MarketData.hub],
  AgentPreset.industrials: [MarketData.ip, MarketData.trade, '$_fed/g17.xml'],
  AgentPreset.etfs: [
    MarketData.funds,
    MarketData.prospectus,
    'https://www.sec.gov/news/pressreleases.rss',
    'https://www.etftrends.com/feed/',
    'https://etfexpress.com/feed/',
  ],
};

/// A user explicitly choosing a sector preset can review its new filings
/// before saving. Existing agents, copies and the global library are untouched.
ResearchAgent sectorTemplate(ResearchAgent template, FeedLibrary library) {
  if (AgentPreset.byId(template.id) != null &&
      template.id != AgentPreset.company.id) {
    // Keep an existing subscription's category, name and URL spelling.
    final byUrl = {
      for (final feed in library.values)
        ResearchPlan.canonicalFeedUrl(feed.address): feed,
    };
    return template.copyWith(
      plan: template.plan.withSources([
        for (final source in template.plan.sources)
          if (byUrl[ResearchPlan.canonicalFeedUrl(source.address)]
              case final saved?)
            saved
          else if (SecFacts.cik(source.address) != null ||
              OfficialData.matches(source.address) ||
              MarketData.matches(source.address) ||
              source.address == _census ||
              SecFilings.matches(Uri.parse(source.address)))
            source,
      ]),
    );
  }
  final filings = template.plan.sources.where(
    (f) =>
        SecFacts.cik(f.address) != null ||
        SecFilings.matches(Uri.parse(f.address)),
  );
  return resolveTemplate(template, CompanySources.extend(library, filings));
}
