import 'dart:math';

import '../../l10n/l10n.dart';
import '../models/model_catalog.dart';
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

/// Keep only overrides so restored defaults continue to follow the app language.
class AgentPrompts {
  const AgentPrompts({this.template = '', this.overrides = const {}});
  final String template;
  final Map<PromptKind, String> overrides;

  String preset(PromptKind kind) {
    final task = switch (template) {
      'preset.us-macro' => 'researchMacroDesc',
      'preset.company' => 'researchCompanyDesc',
      'preset.ai-chips' => 'researchChipDesc',
      _ => '',
    };
    return [
      L10n.t(kind.preset),
      if (kind == PromptKind.role && task.isNotEmpty) L10n.t(task),
    ].join(' ');
  }

  String operator [](PromptKind kind) => overrides[kind] ?? preset(kind);
  // Resolve localized defaults once for the entire generation, including
  // screening, cache keys and any source reports used by the final summary.
  AgentPrompts resolved() => AgentPrompts(
    template: template,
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
    return AgentPrompts(template: template, overrides: Map.unmodifiable(next));
  }

  bool get valid => overrides.values.every((value) => value.trim().isNotEmpty);
  Json toJson() => {
    'template': template,
    for (final kind in PromptKind.values)
      if (overrides.containsKey(kind)) kind.name: overrides[kind],
  };
  factory AgentPrompts.fromJson(Json data) => AgentPrompts(
    template: data['template'] ?? '',
    overrides: Map.unmodifiable({
      for (final kind in PromptKind.values)
        if (data[kind.name] is String) kind: data[kind.name] as String,
    }),
  );
}

class ResearchAgent {
  ResearchAgent({
    required this.name,
    required this.id,
    this.plan = const ResearchPlan(),
    AgentPrompts? prompts,
    this.profile = const ModelProfile(),
    this.webResearch = false,
    this.reading = ResearchLimits.reading,
    List<ResearchNote> notes = const [],
  }) : prompts =
           prompts ??
           AgentPrompts(template: id.startsWith("preset.") ? id : ""),
       notes = List.unmodifiable(notes) {
    if (id.isEmpty ||
        name.trim().isEmpty ||
        notes.map((n) => n.id).toSet().length != notes.length ||
        !reading.valid ||
        !this.prompts.valid ||
        !plan.valid ||
        !profile.valid) {
      throw const FormatException('Invalid research agent');
    }
  }

  final String id, name;
  final ResearchPlan plan;
  final AgentPrompts prompts;
  final ModelProfile profile;
  final bool webResearch;
  final ReadingLimits reading;
  final List<ResearchNote> notes;
  ResearchAgent copyWith({
    String? name,
    ResearchPlan? plan,
    AgentPrompts? prompts,
    ModelProfile? profile,
    bool? webResearch,
    ReadingLimits? reading,
    List<ResearchNote>? notes,
  }) => ResearchAgent(
    id: id,
    name: name ?? this.name,
    plan: plan ?? this.plan,
    prompts: prompts ?? this.prompts,
    profile: profile ?? this.profile,
    webResearch: webResearch ?? this.webResearch,
    reading: reading ?? this.reading,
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
    'plan': plan.toJson(),
    'prompts': prompts.toJson(),
    'profile': profile.toJson(),
    'webResearch': webResearch,
    'articleLimit': reading.articles,
    'excerptLimit': reading.characters,
    'notes': notes.map((n) => n.toJson()).toList(),
  };
  factory ResearchAgent.fromJson(Json j) => ResearchAgent(
    id: j['id'],
    name: j['name'],
    plan: ResearchPlan.fromJson(j['plan']),
    prompts: j['prompts'] is Json ? AgentPrompts.fromJson(j['prompts']) : null,
    profile: ModelProfile.fromJson(j['profile']),
    webResearch: j['webResearch'] == true,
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
