import '../core/research_types.dart';
import 'model_catalog.dart';

enum ModelFeature {
  search('capSearch'),
  read('capRead'),
  tools('capTools'),
  structured('capStructured');

  const ModelFeature(this.label);
  final String label;
}

/// Protocol compatibility alone does not imply access to hosted tools.
extension ModelCapabilities on ModelProfile {
  bool get nativeSearch =>
      service.models.contains(model) &&
      switch (service) {
        ModelService.openAI ||
        ModelService.xai ||
        ModelService.anthropic => true,
        ModelService.deepSeek => model == 'deepseek-flash',
        _ => false,
      };

  bool supports(ModelFeature feature) => switch (feature) {
    ModelFeature.search || ModelFeature.tools => nativeSearch,
    ModelFeature.read =>
      nativeSearch &&
          switch (service) {
            ModelService.deepSeek ||
            ModelService.anthropic ||
            ModelService.openAI => true,
            _ => false,
          },
    ModelFeature.structured => outputOptions(screening: false).isNotEmpty,
  };

  Json outputOptions({required bool screening}) {
    if (!service.models.contains(model)) return {};
    final item = screening
        ? {'type': 'integer'}
        : {
            'type': 'object',
            'properties': {
              'ids': {
                'type': 'array',
                'items': {'type': 'integer'},
              },
              'text': {'type': 'string'},
            },
            'required': ['ids', 'text'],
            'additionalProperties': false,
          };
    final schema = {
      'type': 'object',
      'properties': {
        'items': {'type': 'array', 'items': item},
      },
      'required': ['items'],
      'additionalProperties': false,
    };
    return switch (service) {
      ModelService.openAI || ModelService.xai => {
        'text': {
          'format': {
            'type': 'json_schema',
            'name': screening ? 'selection' : 'report',
            'strict': true,
            'schema': schema,
          },
        },
      },
      ModelService.anthropic => {
        'output_config': {
          'format': {'type': 'json_schema', 'schema': schema},
        },
      },
      ModelService.gemini => {
        'generationConfig': {
          'responseMimeType': 'application/json',
          'responseJsonSchema': schema,
        },
      },
      ModelService.deepSeek => {
        'response_format': {'type': 'json_object'},
      },
      _ => {},
    };
  }

  Json searchOptions(List<String> hosts) {
    if (!nativeSearch || hosts.isEmpty) {
      throw ArgumentError('Search not available');
    }
    final domains = hosts.toSet().take(5).toList();
    return switch (service) {
      ModelService.deepSeek => {
        'tools': [
          {'type': 'deepseek_web_search'},
          {'type': 'deepseek_read_url'},
        ],
        'thinking': {'type': 'disabled'},
      },
      ModelService.anthropic => {
        'tools': [
          {
            'type': 'web_search_20250305',
            'name': 'web_search',
            'max_uses': 2,
            'allowed_domains': domains,
          },
          {
            'type': 'web_fetch_20250910',
            'name': 'web_fetch',
            'max_uses': 3,
            'allowed_domains': domains,
            'max_content_tokens': 2500,
          },
        ],
      },
      ModelService.openAI => {
        'tools': [
          {
            'type': 'web_search',
            'filters': {'allowed_domains': domains},
          },
        ],
        'max_tool_calls': 4,
      },
      ModelService.xai => {
        'tools': [
          {'type': 'web_search', 'allowed_domains': domains},
        ],
      },
      _ => throw StateError('Unknown search tools'),
    };
  }
}
