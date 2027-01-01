import 'dart:convert';
import 'dart:math';

import '../../l10n/l10n.dart';
import '../models/model_catalog.dart';
import 'previous_macro_defaults.dart';
import 'research_plan.dart';
import 'research_limits.dart';
import 'research_types.dart';

export '../models/model_catalog.dart';
export 'research_types.dart';

/// IDs remain local. Two notes can have the same content and timestamp.
class ResearchNote {
  ResearchNote(
    this.text,
    this.created, {
    String? id,
    this.revision = 1,
    this.origin,
    bool? remember,
  }) : remember = remember ?? (origin != null),
       id = id ?? _newId();

  static final _random = Random.secure();
  static String _newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  final String id, text;
  final int revision;
  final DateTime created;

  /// Creation time of the originating report, scoped to this agent.
  final int? origin;
  final bool remember;

  ResearchNote edited(String value, {bool? remember}) => ResearchNote(
    value,
    created,
    id: id,
    origin: origin,
    revision: revision + (value == text ? 0 : 1),
    remember: remember ?? this.remember,
  );

  static Map<String, int> versions(Iterable<ResearchNote> notes) => {
    for (final note in notes) note.id: note.revision,
  };

  Json toJson() => {
    'text': text,
    'created': created.toUtc().toIso8601String(),
    'id': id,
    'revision': revision,
    'origin': origin,
    'remember': remember,
  };
  factory ResearchNote.fromJson(Json j) => ResearchNote(
    j['text'],
    DateTime.parse(j['created']).toLocal(),
    id: j['id'],
    revision: j['revision'] ?? 1,
    origin: j['origin'],
    remember: j['remember'] == true,
  );
}

enum PromptKind {
  role('promptRole', 'defaultRole'),
  source('promptSource', 'defaultSource'),
  combined('promptCombined', 'defaultCombined'),
  trend('promptTrend', 'defaultTrend');

  const PromptKind(this.label, this.preset);
  final String label, preset;
}

typedef ReportPrompts = ({String role, String task});

/// Agent navigation is independent of feed branches and subscription IDs.
enum AgentCategory {
  macro('agentMacro'),
  company('exploreCompany'),
  chips('feedChips'),
  tech('feedTech'),
  finance('feedFinance'),
  health('feedHealth'),
  energy('feedEnergy'),
  consumer('feedConsumer'),
  transport('feedTransport'),
  industry('feedIndustry'),
  custom('marketCustom');

  const AgentCategory(this.label);
  final String label;
}

enum AgentPreset {
  macro('preset.us-macro', 'exploreUSMacro', 'researchMacroDesc'),
  economic(
    'preset.us-economic-data',
    'exploreUSEconomic',
    'researchEconomicDesc',
  ),
  liquidity('preset.us-liquidity', 'usLiquidity', 'usLiquidityGoal'),
  institutions(
    'preset.us-institutions',
    'usInstitutions',
    'usInstitutionsGoal',
  ),
  oil('preset.us-oil', 'usOil', 'usOilGoal'),
  rates('preset.us-rates', 'usRates', 'usRatesGoal'),
  credit('preset.us-credit', 'usCredit', 'usCreditGoal'),
  jobs('preset.us-jobs', 'usJobs', 'usJobsGoal'),
  inflation('preset.us-inflation', 'usInflation', 'usInflationGoal'),
  growth('preset.us-growth', 'usGrowth', 'usGrowthGoal'),
  treasuries('preset.us-treasuries', 'usTreasuries', 'usTreasuriesGoal'),
  trade('preset.us-trade', 'usTrade', 'usTradeGoal'),
  dollar('preset.us-dollar', 'usDollar', 'usDollarGoal'),
  banks('preset.us-banks', 'usBanks', 'usBanksGoal', ['JPM', 'BAC', 'WFC']),
  energy('preset.us-energy', 'usEnergy', 'usEnergyGoal', ['XOM', 'CVX', 'COP']),
  industrials('preset.us-industrials', 'usIndustrials', 'usIndustrialsGoal', [
    'CAT',
    'DE',
  ]),
  etfs('preset.us-etfs', 'usEtfs', 'usEtfsGoal'),
  company('preset.company', 'exploreCompany', 'researchCompanyDesc'),
  chips('preset.ai-chips', 'exploreAIChips', 'researchChipDesc'),
  tech('preset.nasdaq-tech', 'feedTech', 'marketNASDAQ', [
    'MSFT',
    'GOOGL',
    'META',
  ], 'Azure · Gemini · Instagram'),
  consumer('preset.nasdaq-consumer', 'feedConsumer', 'marketNASDAQ', [
    'AMZN',
    'COST',
  ], 'Prime · Kirkland'),
  health('preset.nasdaq-health', 'feedHealth', 'marketNASDAQ', [
    'AMGN',
    'GILD',
  ], 'Repatha · Biktarvy');

  const AgentPreset(
    this.id,
    this.nameKey,
    this.descriptionKey, [
    this.codes = const [],
    this.topic = '',
  ]);
  final List<String> codes;
  final String topic;
  AgentCategory get category => switch (this) {
    macro ||
    economic ||
    rates ||
    credit ||
    jobs ||
    inflation ||
    growth ||
    treasuries ||
    trade ||
    liquidity ||
    dollar => AgentCategory.macro,
    institutions || banks || etfs => AgentCategory.finance,
    oil || energy => AgentCategory.energy,
    industrials => AgentCategory.industry,
    company => AgentCategory.company,
    chips => AgentCategory.chips,
    tech => AgentCategory.tech,
    consumer => AgentCategory.consumer,
    health => AgentCategory.health,
  };

  String describe(String Function(String) t) => [
    t(descriptionKey),
    if (topic.isNotEmpty) ...[t(nameKey), topic],
  ].join(' · ');
  final String id, nameKey, descriptionKey;

  static AgentPreset? byId(String id) =>
      values.where((preset) => preset.id == id).firstOrNull;
}

/// Keep only overrides so restored defaults continue to follow the app language.
class AgentPrompts {
  const AgentPrompts({
    this.template = '',
    this.focus = '',
    this.overrides = const {},
  });
  final String template, focus;
  final Map<PromptKind, String> overrides;

  String preset(PromptKind kind) => _preset(kind, L10n.t);

  String _preset(PromptKind kind, String Function(String) t) {
    final task = AgentPreset.byId(template);
    return [
      t(kind.preset),
      if (kind == PromptKind.role && task != null) task.describe(t),
      if (kind == PromptKind.role && focus.isNotEmpty) ...[
        t('researchCompanyDesc'),
        focus,
      ],
    ].join(' ');
  }

  // Only exact built-in text can be localized. The archived text remains
  // authoritative even if the agent has since been edited.
  String localizedSnapshot(
    PromptKind kind,
    String saved, {
    Iterable<String> companyTopics = const [],
  }) {
    for (final strings in L10n.translations.values) {
      String t(String key) => strings[key] ?? key;
      if (saved == _preset(kind, t)) return preset(kind);
      if (kind != PromptKind.role) continue;
      final base = t(kind.preset);
      if (saved == base) return L10n.t(kind.preset);
      final prefix = '$base\n${t("researchDescription")} · ';
      if (!saved.startsWith(prefix)) continue;
      final objective = saved.substring(prefix.length);
      var localized = objective;
      for (final item in AgentPreset.values) {
        if (objective == jsonEncode(item.describe(t))) {
          localized = jsonEncode(item.describe(L10n.t));
          break;
        }
      }
      if (focus.isNotEmpty &&
          companyTopics.any(
            (topic) =>
                objective == jsonEncode('$topic\n${t("researchCompanyDesc")}'),
          )) {
        localized = jsonEncode('$focus\n${L10n.t("researchCompanyDesc")}');
      }
      return '${L10n.t(kind.preset)}\n${L10n.t("researchDescription")} · $localized';
    }
    return saved;
  }

  String operator [](PromptKind kind) => overrides[kind] ?? preset(kind);
  // Resolve localized defaults once for the entire generation, including
  // screening, cache keys and any source reports used by the final summary.
  AgentPrompts resolved() => AgentPrompts(
    template: template,
    focus: focus,
    overrides: Map.unmodifiable({
      for (final kind in PromptKind.values) kind: this[kind],
    }),
  );

  ReportPrompts snapshot(PromptKind task) =>
      (role: this[PromptKind.role], task: this[task]);

  AgentPrompts change(PromptKind kind, String value) {
    final next = {...overrides};
    if (value.trim() == preset(kind)) {
      next.remove(kind);
    } else {
      next[kind] = value.trim();
    }
    return AgentPrompts(
      template: template,
      focus: focus,
      overrides: Map.unmodifiable(next),
    );
  }

  bool get valid => overrides.values.every((value) => value.trim().isNotEmpty);
  Json toJson() => {
    'template': template,
    if (focus.isNotEmpty) 'focus': focus,
    for (final kind in PromptKind.values)
      if (overrides.containsKey(kind)) kind.name: overrides[kind],
  };
  factory AgentPrompts.fromJson(Json data) {
    final defaults = AgentPrompts(
      template: data['template'] ?? '',
      focus: data['focus'] ?? '',
    );
    final overrides = <PromptKind, String>{};
    for (final kind in PromptKind.values) {
      final value = data[kind.name];
      if (value is! String) continue;
      // Some saved settings contain an already rendered preset.
      if (L10n.translations.entries.any((entry) {
        String t(String key) => entry.value[key] ?? key;
        if (value == defaults._preset(kind, t)) return true;
        if (kind != PromptKind.role ||
            defaults.template != AgentPreset.macro.id ||
            defaults.focus.isNotEmpty) {
          return false;
        }
        final previous = previousMacroDescriptions[entry.key];
        return previous != null && value == '${t(kind.preset)} $previous';
      })) {
        continue;
      }
      overrides[kind] = value;
    }
    return AgentPrompts(
      template: defaults.template,
      focus: defaults.focus,
      overrides: Map.unmodifiable(overrides),
    );
  }
}

class ResearchAgent {
  ResearchAgent({
    required this.name,
    required this.id,
    String? language,
    this.plan = const ResearchPlan(),
    AgentPrompts? prompts,
    this.profile = const ModelProfile(),
    this.webResearch = false,
    this.reading = ResearchLimits.reading,
    this.combinedSourceLimit = ResearchLimits.defaultCombinedSourceLimit,
    this.trendCount = ResearchLimits.defaultTrendCount,
    this.reuseReports = true,
    List<ResearchNote> notes = const [],
  }) : language =
           language ?? (AgentPreset.byId(id) == null ? L10n.currentLang : ''),
       prompts =
           prompts ??
           AgentPrompts(template: id.startsWith("preset.") ? id : ""),
       notes = List.unmodifiable(notes) {
    if (id.isEmpty ||
        name.trim().isEmpty ||
        notes.map((n) => n.id).toSet().length != notes.length ||
        !reading.valid ||
        !ResearchLimits.combinedSourceLimits.contains(combinedSourceLimit) ||
        !ResearchLimits.trendCounts.contains(trendCount) ||
        !this.prompts.valid ||
        !plan.valid ||
        !profile.valid) {
      throw const FormatException('Invalid research agent');
    }
  }

  final String id, name;

  /// App language of custom text. Empty for defaults and untagged older rows.
  final String language;
  final ResearchPlan plan;
  final AgentPrompts prompts;

  // Only the objective, never the private display name, enters the model context.
  AgentPrompts get analysisPrompts {
    final resolved = prompts.resolved();
    final goal = plan.description.trim();
    if (goal.isEmpty) return resolved;
    // The preset subject already lives in the editable objective. Do not
    // resurrect the old topic when a user repurposes a template.
    final base =
        prompts.overrides[PromptKind.role] ?? L10n.t(PromptKind.role.preset);
    return resolved.change(
      PromptKind.role,
      '$base\n${L10n.t("researchDescription")} · ${jsonEncode(goal)}',
    );
  }

  final ModelProfile profile;
  final bool webResearch;
  final ReadingLimits reading;
  final int combinedSourceLimit;
  final int trendCount;
  final bool reuseReports;
  final List<ResearchNote> notes;
  ResearchAgent copyWith({
    String? name,
    String? language,
    ResearchPlan? plan,
    AgentPrompts? prompts,
    ModelProfile? profile,
    bool? webResearch,
    ReadingLimits? reading,
    int? combinedSourceLimit,
    int? trendCount,
    bool? reuseReports,
    List<ResearchNote>? notes,
  }) => ResearchAgent(
    id: id,
    name: name ?? this.name,
    language: language ?? this.language,
    plan: plan ?? this.plan,
    prompts: prompts ?? this.prompts,
    profile: profile ?? this.profile,
    webResearch: webResearch ?? this.webResearch,
    reading: reading ?? this.reading,
    combinedSourceLimit: combinedSourceLimit ?? this.combinedSourceLimit,
    trendCount: trendCount ?? this.trendCount,
    reuseReports: reuseReports ?? this.reuseReports,
    notes: profile != null && !profile.matches(this.profile)
        ? [
            for (final n in notes ?? this.notes)
              n.remember ? n.edited(n.text, remember: false) : n,
          ]
        : notes ?? this.notes,
  );

  Json toJson() => {
    'id': id,
    'name': name,
    if (language.isNotEmpty) 'language': language,
    'plan': plan.toJson(),
    'prompts': prompts.toJson(),
    'profile': profile.toJson(),
    'webResearch': webResearch,
    'articleLimit': reading.articles,
    'combinedSourceLimit': combinedSourceLimit,
    'trendCount': trendCount,
    'reuseReports': reuseReports,
    'excerptLimit': reading.characters,
    'notes': notes.map((n) => n.toJson()).toList(),
  };
  factory ResearchAgent.fromJson(Json j) => ResearchAgent(
    id: j['id'],
    name: j['name'],
    language: j['language'] ?? '',
    plan: ResearchPlan.fromJson(j['plan']),
    prompts: j['prompts'] is Json ? AgentPrompts.fromJson(j['prompts']) : null,
    profile: ModelProfile.fromJson(j['profile']),
    webResearch: j['webResearch'] == true,
    combinedSourceLimit: switch (j['combinedSourceLimit'] as int?) {
      null => ResearchLimits.defaultCombinedSourceLimit,
      > ResearchLimits.maxCombinedSources => ResearchLimits.maxCombinedSources,
      final value => value,
    },
    trendCount: j['trendCount'] as int? ?? ResearchLimits.defaultTrendCount,
    reuseReports: j['reuseReports'] != false,
    reading: (
      articles: j['articleLimit'] as int? ?? ResearchLimits.reading.articles,
      characters:
          j['excerptLimit'] as int? ?? ResearchLimits.reading.characters,
    ),
    notes: (j['notes'] as List)
        .cast<Json>()
        .map(ResearchNote.fromJson)
        .toList(),
  );
}
