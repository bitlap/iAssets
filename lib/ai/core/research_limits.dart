/// Shared by prompt construction, response validation, storage and the UI.
abstract final class ResearchLimits {
  static const storiesPerSource = 8;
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
  ];
  static const screeningBatch = 32;
  static const recentEvents = 250;
  static const feedbackEntries = 3;
  static const modelTimeout = Duration(seconds: 45);
  static const cacheLifetime = Duration(days: 1);
}

typedef ReadingLimits = ({int articles, int characters});

extension ReadingBounds on ReadingLimits {
  bool get valid =>
      articles >= 1 &&
      articles <= ResearchLimits.storiesPerSource &&
      ResearchLimits.excerptSizes.contains(characters);
}
