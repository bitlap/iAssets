/// Shared by prompt construction, response validation, storage and the UI.
abstract final class ResearchLimits {
  static const storiesPerSource = 8;
  // Keep below screeningBatch so re-ranking converges.
  static const maxArticles = 20;
  static const reading = (articles: storiesPerSource, characters: 1200);
  static const excerptSizes = [
    200,
    400,
    600,
    800,
    1200,
    1600,
    2000,
    3000,
    4000,
    5000,
    6000,
    8000,
    10000,
    12000,
  ];
  static const screeningSummaryRunes = 120;
  static const screeningBatch = 32;
  static const recentEventsPerSource = 250;
  static const maxSources = 5;
  static const maxStocks = 10;
  static const maxCombinedSources = maxSources;
  static const defaultCombinedSourceLimit = maxSources;
  static const combinedSourceLimits = [1, 2, 3, 4, maxCombinedSources];
  static const trendCounts = [20, 50, 100, 200];
  static const defaultTrendCount = 50;
  static const synthesisBatch = 8;
  static const synthesisCharacters = 24000;
  static const feedbackEntries = 3;
  static const modelTimeout = Duration(seconds: 45);
  static const defaultTrendDays = 90;
}

typedef ReadingLimits = ({int articles, int characters});

extension ReadingBounds on ReadingLimits {
  bool get valid =>
      articles >= 1 &&
      articles <= ResearchLimits.maxArticles &&
      ResearchLimits.excerptSizes.contains(characters);
}
