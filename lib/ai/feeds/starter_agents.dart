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
  final index = await CompanySources.load();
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
        subscriptions: [
          for (final match in index.suggest(linked, {}))
            if (match.kind == MatchKind.filing || match.kind == MatchKind.facts)
              match.feed,
          for (final url in _themes[preset]!) ?catalog[url],
        ],
      ),
    );
  }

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
        MatchKind.facts,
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
        subscriptions: [
          ...feeds,
          for (final url in switch (preset) {
            AgentPreset.consumer => [
              _census,
              MarketData.credit,
              MarketData.pce,
            ],
            AgentPreset.tech => [OfficialData.realYields, MarketData.forex],
            _ => <String>[],
          })
            ?catalog[url],
        ],
      ),
    );
  }

  return [
    for (final a in researchPresets(L10n.t, alerts: alerts))
      if (a.id == AgentPreset.macro.id) ...[
        a.copyWith(
          plan: a.plan.withSources([
            ...a.plan.sources,
            for (final url in [
              MarketData.core,
              MarketData.gdp,
              OfficialData.payroll,
              OfficialData.yields,
            ])
              ?catalog[url],
          ]),
        ),
        for (final preset in _themes.keys)
          if (preset == AgentPreset.economic || includeOptional) theme(preset),
      ] else if (a.id == AgentPreset.chips.id)
        a.copyWith(
          plan: a.plan.withSources([
            for (final match in index.suggest(a.plan.stocks, {}))
              if (match.kind == MatchKind.issuer ||
                  match.kind == MatchKind.filing ||
                  match.kind == MatchKind.facts)
                match.feed,
            ...a.plan.sources,
            ?catalog[OfficialData.realYields],
          ]),
        ),
    for (final preset in [
      AgentPreset.tech,
      AgentPreset.consumer,
      AgentPreset.health,
    ])
      sector(preset),
  ];
}

const _fed = 'https://www.federalreserve.gov/feeds';
const _policy = '$_fed/press_monetary.xml';
const _bea = 'https://apps.bea.gov/rss/rss.xml';
const _census = 'https://www.census.gov/economic-indicators/indicator.xml';
const _policyRates = '$_fed/prates.xml';
const _financeCompanies = '$_fed/g20.xml';

const _themes = {
  AgentPreset.liquidity: [
    MarketData.fed,
    MarketData.tga,
    MarketData.repo,
    MarketData.rrp,
    MarketData.sofr,
    MarketData.effr,
    OfficialData.yields,
    _policy,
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
    MarketData.core,
    MarketData.pce,
    MarketData.gdp,
    MarketData.ip,
    OfficialData.jobless,
    OfficialData.participation,
    OfficialData.wages,
    OfficialData.openings,
    OfficialData.ppi,
    OfficialData.realYields,
    OfficialData.cpi,
    OfficialData.payroll,
    OfficialData.yields,
    FeedRights.dolReleases,
    _bea,
    _census,
    '$_fed/g17.xml',
    '$_fed/h15.xml',
    _policy,
  ],
  AgentPreset.rates: [
    MarketData.effr,
    MarketData.sofr,
    MarketData.core,
    OfficialData.realYields,
    OfficialData.yields,
    _policy,
    '$_fed/speeches.xml',
    '$_fed/h15.xml',
    _policyRates,
    '$_fed/h41.xml',
  ],
  AgentPreset.credit: [
    MarketData.credit,
    MarketData.banks,
    MarketData.sofr,
    '$_fed/g19.xml',
    '$_fed/chgdel.xml',
    '$_fed/sloos.xml',
    _financeCompanies,
    _bea,
    _census,
  ],
  AgentPreset.jobs: [
    MarketData.gdp,
    OfficialData.jobless,
    OfficialData.participation,
    OfficialData.wages,
    OfficialData.openings,
    OfficialData.payroll,
    FeedRights.dolReleases,
    'https://www.hrdive.com/feeds/news/',
    '$_fed/speeches.xml',
  ],
  AgentPreset.inflation: [
    MarketData.core,
    MarketData.pce,
    MarketData.wti,
    OfficialData.ppi,
    OfficialData.cpi,
    _bea,
    _policy,
    '$_fed/speeches.xml',
    'https://www.eia.gov/rss/todayinenergy.xml',
  ],
  AgentPreset.growth: [
    MarketData.gdp,
    MarketData.ip,
    MarketData.credit,
    _bea,
    _census,
    '$_fed/g17.xml',
    '$_fed/g19.xml',
  ],
  AgentPreset.treasuries: [
    MarketData.auctions,
    MarketData.tga,
    MarketData.fed,
    OfficialData.realYields,
    OfficialData.yields,
    '$_fed/h15.xml',
    '$_fed/h41.xml',
    _policy,
    '$_fed/scoos.xml',
  ],
  AgentPreset.trade: [
    MarketData.trade,
    MarketData.forex,
    'https://www.whitehouse.gov/presidential-actions/feed/',
    'https://www.whitehouse.gov/fact-sheets/feed/',
    _census,
    _bea,
  ],
  AgentPreset.dollar: [
    MarketData.forex,
    MarketData.effr,
    OfficialData.realYields,
    OfficialData.yields,
    '$_fed/h10.xml',
    '$_fed/h15.xml',
    _policy,
    'https://www.ecb.europa.eu/rss/press.html',
  ],
  AgentPreset.banks: [
    MarketData.banks,
    MarketData.credit,
    MarketData.effr,
    '$_fed/h8.xml',
    '$_fed/sloos.xml',
    '$_fed/chgdel.xml',
    '$_fed/press_bcreg.xml',
    'https://www.bankingdive.com/feeds/news/',
  ],
  AgentPreset.energy: [
    MarketData.wti,
    MarketData.hub,
    MarketData.crude,
    MarketData.storage,
    'https://www.eia.gov/rss/todayinenergy.xml',
    'https://www.offshore-technology.com/feed/',
  ],
  AgentPreset.industrials: [
    MarketData.ip,
    MarketData.trade,
    '$_fed/g17.xml',
    _census,
    'https://www.manufacturingdive.com/feeds/news/',
  ],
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
              SecFilings.matches(Uri.parse(source.address)) ||
              source.address == _policyRates ||
              source.address == _financeCompanies)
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
