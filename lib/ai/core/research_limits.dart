/// Shared by prompt construction, response validation, storage and the UI.
abstract final class ResearchLimits {
  static const storiesPerSource = 8;
  static const screeningBatch = 32;
  static const recentEvents = 250;
  static const feedbackEntries = 3;
  static const modelTimeout = Duration(seconds: 45);
  static const cacheLifetime = Duration(days: 1);
}
