import 'research_agent.dart';
import 'research_plan.dart';

/// The three built-in agents use deep research only when generating reports.
List<ResearchAgent> researchPresets(
  String Function(String) translate, {
  bool alerts = false,
}) => [
  ResearchAgent(
    webResearch: true,
    id: 'preset.us-macro',
    name: translate('exploreUSMacro'),
    plan: ResearchPlan(
      alerts: alerts,
      description: translate('researchMacroDesc'),
      subscriptions: [
        (
          branch: ResearchBranch.central,
          address: 'https://www.federalreserve.gov/feeds/press_monetary.xml',
          purpose: 'Federal Reserve',
        ),
        (
          branch: ResearchBranch.macro,
          address: 'https://apps.bea.gov/rss/rss.xml',
          purpose: 'U.S. BEA',
        ),
      ],
    ),
  ),
  ResearchAgent(
    webResearch: true,
    id: 'preset.company',
    name: translate('exploreCompany'),
    plan: ResearchPlan(
      alerts: alerts,
      description: translate('researchCompanyDesc'),
      stocks: const [
        ResearchStock('105.AAPL', 'AAPL', 'Apple'),
        ResearchStock('105.MSFT', 'MSFT', 'Microsoft'),
        ResearchStock('106.KO', 'KO', 'Coca-Cola'),
      ],
      subscriptions: [
        (
          branch: ResearchBranch.competition,
          address: 'https://www.gov.uk/cma-cases.atom?keywords=Apple',
          purpose: 'CMA · Apple',
        ),
        (
          branch: ResearchBranch.competition,
          address: 'https://www.gov.uk/cma-cases.atom?keywords=Microsoft',
          purpose: 'CMA · Microsoft',
        ),
        (
          branch: ResearchBranch.competition,
          address: 'https://www.gov.uk/cma-cases.atom?keywords=%22Coca-Cola%22',
          purpose: 'CMA · Coca-Cola',
        ),
      ],
    ),
  ),
  ResearchAgent(
    webResearch: true,
    id: 'preset.ai-chips',
    name: translate('exploreAIChips'),
    plan: ResearchPlan(
      alerts: alerts,
      description: translate('researchChipDesc'),
      stocks: const [
        ResearchStock('105.AMD', 'AMD', 'Advanced Micro Devices'),
        ResearchStock('105.NVDA', 'NVDA', 'NVIDIA'),
      ],
      subscriptions: [
        (
          branch: ResearchBranch.chips,
          address: 'https://www.gov.uk/search/news-and-communications.atom?keywords=AMD&organisations%5B%5D=department-for-science-innovation-and-technology',
          purpose: 'DSIT · AMD',
        ),
        (
          branch: ResearchBranch.chips,
          address: 'https://www.gov.uk/search/news-and-communications.atom?keywords=NVIDIA&organisations%5B%5D=department-for-science-innovation-and-technology',
          purpose: 'DSIT · NVIDIA',
        ),
        (
          branch: ResearchBranch.chips,
          address: 'https://www.gov.uk/search/news-and-communications.atom?keywords=semiconductor&organisations%5B%5D=department-for-science-innovation-and-technology',
          purpose: 'DSIT · semiconductor',
        ),
      ],
    ),
  ),
];

String sourceKey(FeedSpec s) => '${s.branch.name}:${s.address}';

FeedLibrary initialLibrary(List<ResearchAgent> agents) => {
  for (final a in [...researchPresets((key) => key), ...agents])
    for (final f in a.plan.sources) sourceKey(f): f,
};

/// Keep user edits to a preset feed, and never recreate a deleted feed.
ResearchAgent resolveTemplate(ResearchAgent preset, FeedLibrary library) =>
    preset.copyWith(
      plan: preset.plan.withSources([
        for (final f in preset.plan.sources)
          if (library[sourceKey(f)] case final current?)
            current
          else
            ?library.values
                .where((s) => sourceKey(s) == sourceKey(f))
                .firstOrNull,
      ]),
    );

List<ResearchAgent> rebindSources(
  List<ResearchAgent> agents,
  FeedLibrary before,
  FeedLibrary after,
) {
  final ids = {for (final e in before.entries) sourceKey(e.value): e.key};
  return [
    for (final a in agents)
      a.copyWith(
        plan: a.plan.withSources([
          for (final f in a.plan.sources) ?after[ids[sourceKey(f)]],
        ]),
      ),
  ];
}

/// Saved settings take precedence over a same-named starter template.
List<ResearchAgent> researchTemplates(
  List<ResearchAgent> agents,
  String Function(String) translate,
) {
  final names = agents.map((a) => a.name.toLowerCase()).toSet();
  return [
    for (final a in agents)
      ResearchAgent(
        id: 'saved.${a.id}',
        name: a.name,
        profile: a.profile,
        plan: a.plan,
        prompts: a.prompts,
        reading: a.reading,
        webResearch: a.webResearch,
      ),
    for (final preset in researchPresets(translate))
      if (!names.contains(preset.name.toLowerCase())) preset,
  ];
}
