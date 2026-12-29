import '../core/research_types.dart';

enum ModelProtocol {
  chat('Chat Completions'),
  responses('Responses'),
  messages('Messages'),
  generate('generateContent'),
  converse('Bedrock Converse');

  const ModelProtocol(this.label);
  final String label;
}

/// A publisher owns both the preset model IDs and the HTTPS base URL.
enum ModelService {
  rules(''),
  apple('Apple Foundation Models'),
  openAI(
    'OpenAI',
    base: 'https://api.openai.com/v1',
    protocol: ModelProtocol.responses,
    models: [
      'gpt-5.4-mini',
      'gpt-5.4-nano',
      'gpt-5.4',
      'gpt-5-mini',
      'gpt-5-nano',
    ],
  ),
  anthropic(
    'Anthropic',
    base: 'https://api.anthropic.com/v1',
    protocol: ModelProtocol.messages,
    models: ['claude-sonnet-4-6', 'claude-haiku-4-5', 'claude-opus-4-6'],
  ),
  gemini(
    'Google',
    base: 'https://generativelanguage.googleapis.com/v1beta',
    protocol: ModelProtocol.generate,
    models: ['gemini-3.5-flash', 'gemini-3.5-flash-lite'],
  ),
  deepSeek(
    'DeepSeek',
    base: 'https://api.deepseek.com',
    protocol: ModelProtocol.chat,
    models: ['deepseek-flash', 'deepseek-v4-pro'],
  ),
  xai(
    'xAI',
    base: 'https://api.x.ai/v1',
    protocol: ModelProtocol.responses,
    models: ['grok-4.7'],
  ),
  mistral(
    'Mistral AI',
    base: 'https://api.mistral.ai/v1',
    protocol: ModelProtocol.chat,
    models: [
      'mistral-small-latest',
      'mistral-medium-latest',
      'mistral-large-latest',
    ],
  ),
  alibaba(
    'Alibaba Cloud',
    base: 'https://dashscope-intl.aliyuncs.com/compatible-mode/v1',
    protocol: ModelProtocol.chat,
    models: [
      'qwen3.7-plus',
      'qwen3.7-flash',
      'qwen3.7-max',
      'qwen-plus',
      'qwen-flash',
      'qwen-max',
    ],
  ),
  moonshot(
    'Kimi · Moonshot AI',
    base: 'https://api.moonshot.ai/v1',
    protocol: ModelProtocol.responses,
    models: ['kimi-k3.1-pro', 'kimi-k3.1-pro-highspeed', 'kimi-k3'],
  ),
  zai(
    'Z.ai',
    base: 'https://api.z.ai/api/paas/v4',
    protocol: ModelProtocol.chat,
    models: ['glm-5.4', 'glm-5.3', 'glm-5.3-flash', 'glm-5.1', 'glm-4.7'],
  ),
  bigmodel(
    'Zhipu AI · BigModel',
    base: 'https://open.bigmodel.cn/api/paas/v4',
    models: ['glm-5.4', 'glm-5.3', 'glm-5.3-flash'],
  ),
  minimax(
    'MiniMax',
    base: 'https://api.minimax.io/v1',
    protocol: ModelProtocol.chat,
    models: ['MiniMax-M4', 'MiniMax-M4-Highspeed'],
  ),
  cohere(
    'Cohere',
    base: 'https://api.cohere.ai/compatibility/v1',
    protocol: ModelProtocol.chat,
    models: ['command-a-03-2025', 'command-a-plus-05-2026'],
  ),
  amazon(
    'Amazon Nova · US East',
    base: 'https://bedrock-runtime.us-east-1.amazonaws.com',
    protocol: ModelProtocol.converse,
    models: ['amazon.nova-lite-v1:0'],
  ),
  custom('HTTPS');

  const ModelService(
    this.label, {
    this.base = '',
    this.protocol = ModelProtocol.chat,
    this.models = const [],
  });
  final String label, base;
  final ModelProtocol protocol;
  final List<String> models;
}

/// A preference, never a credential or authorization to send a request.
class ModelProfile {
  const ModelProfile({
    this.service = ModelService.rules,
    this.model = '',
    this.endpoint = '',
    this.protocol = ModelProtocol.chat,
  });
  final ModelService service;
  final String model, endpoint;
  final ModelProtocol protocol;
  bool matches(ModelProfile other) =>
      service == other.service &&
      model == other.model &&
      endpoint == other.endpoint &&
      protocol == other.protocol;

  bool get remote =>
      service != ModelService.rules && service != ModelService.apple;
  static final presets = List<ModelProfile>.unmodifiable([
    for (final service in ModelService.values)
      for (final model in service.models)
        ModelProfile(service: service, model: model),
  ]);

  ModelProtocol get wire => switch (service) {
    ModelService.custom => protocol,
    ModelService.alibaba when model.startsWith('qwen3.7-') =>
      ModelProtocol.responses,
    _ => service.protocol,
  };
  String get baseUrl =>
      service == ModelService.custom ? endpoint : service.base;

  bool get valid {
    if (service != ModelService.custom &&
        (endpoint.isNotEmpty || protocol != ModelProtocol.chat)) {
      return false;
    }
    if (service == ModelService.rules || service == ModelService.apple) {
      return model.isEmpty;
    }
    if (!RegExp(r'^[a-zA-Z0-9@~][a-zA-Z0-9@~._:/-]{0,159}$').hasMatch(model) ||
        model.startsWith('sk-')) {
      return false;
    }
    if (service != ModelService.custom) return service.base.isNotEmpty;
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
    if (service == ModelService.custom) ...{
      'endpoint': endpoint,
      'protocol': protocol.name,
    },
  };
  factory ModelProfile.fromJson(Json j) {
    final service = ModelService.values.byName(j['service']);
    final profile = service == ModelService.custom
        ? ModelProfile(
            service: service,
            model: j['model'],
            endpoint: j['endpoint'],
            protocol: ModelProtocol.values.byName(j['protocol']),
          )
        : ModelProfile(service: service, model: j['model']);
    if (!profile.valid) throw const FormatException('Invalid model profile');
    return profile;
  }
}
