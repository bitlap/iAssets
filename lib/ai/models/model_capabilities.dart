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
        ModelService.alibaba => wire == ModelProtocol.responses,
        ModelService.zai ||
        ModelService.bigmodel ||
        ModelService.moonshot ||
        ModelService.openAI ||
        ModelService.xai ||
        ModelService.anthropic => true,
        ModelService.deepSeek => model == 'deepseek-flash',
        _ => false,
      };

  bool get nativeRead =>
      service.models.contains(model) &&
      switch (service) {
        ModelService.gemini ||
        ModelService.anthropic ||
        ModelService.openAI => true,
        ModelService.deepSeek => nativeSearch,
        _ => false,
      };
  bool get webTools => nativeSearch || nativeRead;
  bool get jsonObject =>
      service.models.contains(model) &&
      switch (service) {
        ModelService.deepSeek => true,
        ModelService.zai || ModelService.bigmodel => const {
          'glm-5.4',
          'glm-5.3',
          'glm-5.3-flash',
        }.contains(model),
        _ => false,
      };

  bool supports(ModelFeature feature) => switch (feature) {
    ModelFeature.search => nativeSearch,
    ModelFeature.tools => webTools,
    ModelFeature.read => nativeRead,
    ModelFeature.structured => outputOptions(screening: false).isNotEmpty,
  };

  Json outputOptions({
    required bool screening,
    bool impacts = false,
    bool trend = false,
  }) {
    if (!service.models.contains(model)) return {};
    if (jsonObject) {
      return {
        'response_format': {'type': 'json_object'},
      };
    }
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
    final impactFields = {
      'stock': {'type': 'integer'},
      'symbol': {'type': 'string'},
      'direction': {
        'type': 'string',
        'enum': ['positive', 'negative', 'neutral', 'uncertain'],
      },
      'severity': {
        'type': ['integer', 'null'],
      },
      for (final k in ['horizon', 'reason', 'risk', if (trend) 'change'])
        k: {'type': 'string'},
      'ids': {
        'type': 'array',
        'items': {'type': 'integer'},
      },
    };
    final schema = {
      'type': 'object',
      'properties': {
        'items': {'type': 'array', 'items': item},
        if (impacts && !screening)
          'stockImpacts': {
            'type': 'array',
            'items': {
              'type': 'object',
              'properties': impactFields,
              'required': impactFields.keys.toList(),
              'additionalProperties': false,
            },
          },
      },
      'required': ['items', if (impacts && !screening) 'stockImpacts'],
      'additionalProperties': false,
    };
    return switch (service) {
      ModelService.moonshot || ModelService.openAI || ModelService.xai => {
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
      _ => {},
    };
  }

  Json searchOptions(List<String> hosts) {
    if (!webTools || hosts.isEmpty) {
      throw ArgumentError('Search not available');
    }
    final domains = hosts.toSet().take(5).toList();
    return switch (service) {
      // URL Context reads only supplied articles. Google Search grounding
      // results cannot enter the report cache or subsequent analysis.
      ModelService.gemini => {
        'tools': [
          {'urlContext': <String, dynamic>{}},
        ],
      },
      ModelService.zai || ModelService.bigmodel => {
        'tools': [
          {
            'type': 'web_search',
            'web_search': {
              'enable': true,
              'search_engine': service == ModelService.zai
                  ? 'search-prime'
                  : 'search_pro',
              'search_result': true,
              if (domains.length == 1) 'search_domain_filter': domains.single,
            },
          },
        ],
      },
      ModelService.moonshot || ModelService.alibaba => {
        'tools': [
          {'type': 'web_search'},
        ],
        if (service == ModelService.moonshot)
          'include': ['web_search_call.action.sources'],
      },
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
