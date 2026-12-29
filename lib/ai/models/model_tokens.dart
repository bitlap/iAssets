import 'model_catalog.dart';

typedef ModelTokens = ({int input, int output});
typedef TokenRecorder = Future<void> Function(
  ModelTokens tokens, {
  required DateTime startedAt,
});

/// Count only complete provider measurements. Nested cached/reasoning details
/// in Chat Completions and Responses are already included in their totals.
ModelTokens? readModelTokens(ModelProtocol wire, Map<String, dynamic> body) {
  final usage =
      body[wire == ModelProtocol.generate ? 'usageMetadata' : 'usage'];
  if (usage is! Map) return null;
  int? read(String key) {
    final n = usage[key];
    return n is int && n >= 0 && n <= 0xffffffff ? n : null;
  }

  final (input, output) = switch (wire) {
    ModelProtocol.chat => ('prompt_tokens', 'completion_tokens'),
    ModelProtocol.responses ||
    ModelProtocol.messages => ('input_tokens', 'output_tokens'),
    ModelProtocol.generate => ('promptTokenCount', 'candidatesTokenCount'),
    ModelProtocol.converse => ('inputTokens', 'outputTokens'),
  };
  final sent = read(input), received = read(output);
  if (sent == null || received == null) return null;
  final cached = switch (wire) {
    ModelProtocol.messages =>
      (read('cache_creation_input_tokens') ?? 0) +
          (read('cache_read_input_tokens') ?? 0),
    ModelProtocol.converse =>
      (read('cacheReadInputTokens') ?? 0) +
          (read('cacheWriteInputTokens') ?? 0),
    _ => 0,
  };
  final thoughts = wire == ModelProtocol.generate
      ? read('thoughtsTokenCount') ?? 0
      : 0;
  return (input: sent + cached, output: received + thoughts);
}
