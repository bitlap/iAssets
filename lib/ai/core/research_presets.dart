import '../../l10n/l10n.dart';
import 'previous_macro_defaults.dart';
import 'research_agent.dart';
import 'research_plan.dart';

/// Seed examples for the demo. The live workspace only loads saved agents.
List<ResearchAgent> researchPresets(
  String Function(String) translate, {
  bool alerts = false,
}) => [
  ResearchAgent(
    webResearch: true,
    id: AgentPreset.macro.id,
    name: translate(AgentPreset.macro.nameKey),
    plan: ResearchPlan(
      alerts: alerts,
      description: translate(AgentPreset.macro.descriptionKey),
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
    id: AgentPreset.company.id,
    name: translate(AgentPreset.company.nameKey),
    plan: ResearchPlan(
      alerts: alerts,
      description: translate(AgentPreset.company.descriptionKey),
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
    id: AgentPreset.chips.id,
    name: translate(AgentPreset.chips.nameKey),
    plan: ResearchPlan(
      alerts: alerts,
      description: translate(AgentPreset.chips.descriptionKey),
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
    for (final f in a.plan.savedSources) sourceKey(f): f,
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
          for (final f in a.plan.savedSources) ?after[ids[sourceKey(f)]],
        ]),
      ),
  ];
}

// Older rows contain rendered text. Match each field independently so editing
// the description does not freeze the name (or vice versa).
bool _defaultText(String key, String text) =>
    L10n.translations.values.any((strings) => strings[key] == text);

// The editor appends a number when a template name is already taken.
String? _defaultNameSuffix(AgentPreset preset, String name) {
  if (preset != AgentPreset.macro) {
    return _defaultText(preset.nameKey, name) ? '' : null;
  }
  final suffix =
      RegExp(r' (?:[2-9]|[1-9]\d+)$').firstMatch(name)?.group(0) ?? '';
  final base = name.substring(0, name.length - suffix.length);
  return previousMacroNames.containsValue(base) ||
          _defaultText(AgentPreset.macro.nameKey, base)
      ? suffix
      : null;
}

bool _defaultDescription(AgentPreset preset, String text) =>
    (preset == AgentPreset.macro &&
        previousMacroDescriptions.containsValue(text)) ||
    L10n.translations.values.any(
      (strings) => preset.describe((key) => strings[key] ?? key) == text,
    );

ResearchAgent _localized(ResearchAgent agent, String Function(String) t) {
  final preset = AgentPreset.byId(agent.prompts.template);
  final focus = agent.prompts.focus;
  if (focus.isNotEmpty) {
    final description = agent.plan.description;
    final prefix = '$focus\n';
    if (!description.startsWith(prefix) ||
        !_defaultText(
          'researchCompanyDesc',
          description.substring(prefix.length),
        )) {
      return agent;
    }
    final localized = '$prefix${t("researchCompanyDesc")}';
    return localized == description
        ? agent
        : agent.copyWith(plan: agent.plan.copyWith(description: localized));
  }
  if (preset == null) return agent;
  final suffix = _defaultNameSuffix(preset, agent.name);
  final name = suffix == null ? agent.name : '${t(preset.nameKey)}$suffix';
  final plan = agent.plan;
  final description = _defaultDescription(preset, plan.description)
      ? preset.describe(t)
      : plan.description;
  if (name == agent.name && description == plan.description) return agent;
  return agent.copyWith(
    name: name,
    plan: plan.copyWith(description: description),
  );
}

List<ResearchAgent> localizedAgents(List<ResearchAgent> agents) => [
  for (final agent in agents) _localized(agent, L10n.t),
];

bool _canCopy(ResearchAgent agent) {
  // Company templates keep their focus across languages. _localized translates
  // the default description and leaves user edits intact.
  if (agent.prompts.focus.isNotEmpty) return true;
  final preset = AgentPreset.byId(agent.prompts.template);
  if (preset != null &&
      _defaultNameSuffix(preset, agent.name) != null &&
      _defaultDescription(preset, agent.plan.description)) {
    return true;
  }
  if (agent.language.isNotEmpty) return agent.language == L10n.currentLang;

  // Untagged copies may still have a generated name such as “US Macro 2”.
  // Do not guess a language from arbitrary user text.
  final base = agent.name.replaceFirst(RegExp(r' [0-9]+$'), '');
  final strings = L10n.translations[L10n.currentLang]!;
  return AgentPreset.values.any(
    (p) =>
        (strings[p.nameKey] == base ||
            (p == AgentPreset.macro &&
                previousMacroNames[L10n.currentLang] == base)) &&
        (agent.plan.description.isEmpty ||
            p.describe(L10n.t) == agent.plan.description),
  );
}

/// Personal copies never displace the original entries in the catalog.
List<ResearchAgent> researchTemplates(
  List<ResearchAgent> agents,
  String Function(String) translate,
) {
  final saved = [
    for (final agent in agents)
      if (_canCopy(agent)) _localized(agent, translate),
  ];
  return [
    for (final a in saved)
      ResearchAgent(
        id: 'saved.${a.id}',
        name: a.name,
        language: a.language,
        profile: a.profile,
        plan: a.plan.forCopy,
        prompts: a.prompts,
        reading: a.reading,
        combinedSourceLimit: a.combinedSourceLimit,
        trendCount: a.trendCount,
        reuseReports: a.reuseReports,
        webResearch: a.webResearch,
      ),
  ];
}
