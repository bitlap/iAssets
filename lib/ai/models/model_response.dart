part of 'research_models.dart';

/// Extract only the final assistant text. Tool output and reasoning are not
/// report evidence. Never assemble a response from different candidates.
String _modelText(ModelProtocol wire, Json body, {required bool tools}) {
  const invalid = FormatException('Missing assistant output');
  String blocks(dynamic parts, {String? type}) {
    if (parts is! List) throw invalid;
    final result = StringBuffer();
    for (final part in parts) {
      if (part is! Json) throw invalid;
      if (part['type'] == 'refusal') throw invalid;
      if (part['thought'] == true || (type != null && part['type'] != type)) {
        continue;
      }
      if (part['text'] case final String value) result.write(value);
    }
    return result.toString();
  }

  void check(bool interrupted) {
    if (!interrupted) return;
    if (tools) throw invalid;
    throw const ResearchFailure('aiIncompleteResponse');
  }

  final String text;
  switch (wire) {
    case ModelProtocol.chat:
      final choice = body['choices'][0];
      check(choice['finish_reason'] == 'length');
      if (choice['finish_reason'] == 'content_filter') throw invalid;
      final message = choice['message'];
      if (message['refusal'] != null) throw invalid;
      final content = message['content'];
      text = content is String ? content : blocks(content, type: 'text');
    case ModelProtocol.responses:
      check(body['status'] == 'incomplete');
      if (body['status'] != null && body['status'] != 'completed') {
        throw invalid;
      }
      if (body['output'] case final List output) {
        final messages = output.whereType<Json>().where(
          (item) =>
              item['type'] == 'message' &&
              (item['role'] == null || item['role'] == 'assistant') &&
              item['phase'] != 'commentary',
        );
        text = messages.map((item) {
          check(item['status'] == 'incomplete');
          return blocks(item['content'], type: 'output_text');
        }).join();
      } else {
        text = body['output_text'] as String;
      }
    case ModelProtocol.messages:
      check(body['stop_reason'] == 'max_tokens');
      if (body['stop_reason'] == 'refusal') throw invalid;
      text = blocks(body['content'], type: 'text');
    case ModelProtocol.generate:
      final candidate = body['candidates'][0];
      check(candidate['finishReason'] == 'MAX_TOKENS');
      if (!tools &&
          candidate['finishReason'] != null &&
          candidate['finishReason'] != 'STOP') {
        throw invalid;
      }
      text = blocks(candidate['content']['parts']);
    case ModelProtocol.converse:
      check(body['stopReason'] == 'max_tokens');
      if (body['stopReason'] == 'guardrail_intervened' ||
          body['stopReason'] == 'content_filtered') {
        throw invalid;
      }
      text = blocks(body['output']['message']['content']);
  }
  return text;
}

/// Accept only a complete JSON document, optionally fenced. Do not search
/// prose for array fragments or repair truncated citations.
typedef _ModelRows = ({List rows, bool structured, Object? impacts});
_ModelRows _modelRows(String output, {bool report = false}) {
  var text = output.trim();
  if (text.startsWith('<think>')) {
    final end = text.indexOf('</think>');
    if (end < 0) throw const FormatException('Incomplete reasoning');
    text = text.substring(end + '</think>'.length).trim();
  }
  if (text.startsWith('```') && text.endsWith('```') && text.length >= 6) {
    text = text
        .substring(3, text.length - 3)
        .trim()
        .replaceFirst(RegExp(r'^json\s*', caseSensitive: false), '');
  }
  final decoded = jsonDecode(text);
  if (decoded is List) return (rows: decoded, structured: false, impacts: null);
  if (decoded is Json &&
      decoded['items'] is List &&
      (decoded.length == 1 ||
          report &&
              decoded.length == 2 &&
              decoded.containsKey('stockImpacts'))) {
    return (
      rows: decoded['items'] as List,
      structured: true,
      impacts: decoded['stockImpacts'],
    );
  }
  throw const FormatException('Invalid model output');
}
