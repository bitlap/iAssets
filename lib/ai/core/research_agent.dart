import 'dart:math';

import '../../l10n/l10n.dart';
import 'research_plan.dart';

import 'research_types.dart';
export 'research_types.dart';

enum ModelService {
  rules(''),
  apple('Apple Foundation Models'),
  openAI('OpenAI'),
  anthropic('Anthropic'),
  gemini('Gemini'),
  deepSeek('DeepSeek'),
  custom('HTTPS');

  const ModelService(this.label);
  final String label;
}

enum ModelProtocol {
  chat('Chat Completions'),
  responses('Responses'),
  messages('Messages'),
  generate('generateContent'),
  converse('Bedrock Converse');

  const ModelProtocol(this.label);
  final String label;
}

/// A preference, never a credential or authorization to send a request.
class ModelProfile {
  const ModelProfile({
    this.service = ModelService.rules,
    this.model = '',
    this.endpoint = '',
    this.protocol = ModelProtocol.chat,
    this.provider = '',
  });
  final ModelService service;
  final String model, endpoint, provider;
  final ModelProtocol protocol;
  bool matches(ModelProfile other) =>
      service == other.service &&
      model == other.model &&
      endpoint == other.endpoint &&
      protocol == other.protocol &&
      provider == other.provider;

  bool get remote =>
      service != ModelService.rules && service != ModelService.apple;
  ModelProtocol get wire => switch (service) {
    ModelService.custom => protocol,
    ModelService.anthropic => ModelProtocol.messages,
    _ => ModelProtocol.chat,
  };

  bool get valid {
    if (service != ModelService.custom &&
        (provider.isNotEmpty || protocol != ModelProtocol.chat)) {
      return false;
    }
    if (!RegExp(r'^[a-zA-Z0-9._-]{0,96}$').hasMatch(provider)) return false;
    if (service == ModelService.rules || service == ModelService.apple) {
      return model.isEmpty && endpoint.isEmpty;
    }
    if (!RegExp(r'^[a-zA-Z0-9@~][a-zA-Z0-9@~._:/-]{0,159}$').hasMatch(model) ||
        model.startsWith('sk-')) {
      return false;
    }
    if (service != ModelService.custom) return endpoint.isEmpty;
    final url = Uri.tryParse(endpoint);
    return url != null &&
        url.scheme == 'https' &&
        url.host.isNotEmpty &&
        url.userInfo.isEmpty &&
        !url.hasQuery &&
        !url.hasFragment &&
        !endpoint.contains('@') &&
        !endpoint.contains(r'\') &&
        !endpoint.contains(r'$') &&
        !endpoint.contains(RegExp(r'\s'));
  }

  Json toJson() => {
    'service': service.name,
    'model': model,
    'endpoint': endpoint,
    'protocol': protocol.name,
    'provider': provider,
  };
  factory ModelProfile.fromJson(Json j) {
    final profile = ModelProfile(
      service: ModelService.values.byName(j['service']),
      model: j['model'],
      endpoint: j['endpoint'],
      protocol: ModelProtocol.values.byName(j['protocol']),
      provider: j['provider'],
    );
    if (!profile.valid) throw const FormatException('Invalid model profile');
    return profile;
  }
}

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
  combined('promptCombined', 'defaultCombined');

  const PromptKind(this.label, this.preset);
  final String label, preset;
}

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
    List<ResearchNote> notes = const [],
  }) : prompts =
           prompts ??
           AgentPrompts(template: id.startsWith("preset.") ? id : ""),
       notes = List.unmodifiable(notes) {
    if (id.isEmpty ||
        name.trim().isEmpty ||
        notes.map((n) => n.id).toSet().length != notes.length ||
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
  final List<ResearchNote> notes;
  ResearchAgent copyWith({
    String? name,
    ResearchPlan? plan,
    AgentPrompts? prompts,
    ModelProfile? profile,
    List<ResearchNote>? notes,
  }) => ResearchAgent(
    id: id,
    name: name ?? this.name,
    plan: plan ?? this.plan,
    prompts: prompts ?? this.prompts,
    profile: profile ?? this.profile,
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
    'notes': notes.map((n) => n.toJson()).toList(),
  };
  factory ResearchAgent.fromJson(Json j) => ResearchAgent(
    id: j['id'],
    name: j['name'],
    plan: ResearchPlan.fromJson(j['plan']),
    prompts: j['prompts'] is Json ? AgentPrompts.fromJson(j['prompts']) : null,
    profile: ModelProfile.fromJson(j['profile']),
    notes: (j['notes'] as List)
        .cast<Json>()
        .map(ResearchNote.fromJson)
        .toList(),
  );
}
