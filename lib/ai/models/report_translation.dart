part of 'research_models.dart';

/// Never translate private topic names or notes. The original packet remains
/// the source of truth for validation, caching and saved evidence.
Future<Map<String, String>> reportTranslations(
  ResearchReport report,
  String target, {
  bool includeTitles = true,
}) async {
  final lines = <String>{
    if (includeTitles)
      for (final event in report.citations) event.fact,
    for (final claim in report.claims) claim.text,
  };
  if (lines.isEmpty) return const {};
  try {
    return await exploreChannel
            .invokeMapMethod<String, String>('reportTranslations', {
              'target': target,
              'lines': lines.toList(),
            })
            .timeout(const Duration(seconds: 12)) ??
        const {};
  } catch (_) {
    return const {};
  }
}
