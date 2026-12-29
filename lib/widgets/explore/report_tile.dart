part of 'explore_page.dart';

String _reportModelLabel(ResearchReport report, {bool reused = false}) => [
  report.model,
  if (reused || report.cached) L10n.t('exchangeRateCached'),
  if (report.claims.isNotEmpty &&
      report.locale != L10n.currentLocale.toLanguageTag())
    report.locale,
].join(' · ');

/// Keep the finding and the context that led to it above the model and date.
Widget _reportTile(
  ResearchDesk desk,
  ResearchReport report, {
  required String scope,
  required VoidCallback onTap,
  Key? key,
  String? finding,
  List<String> details = const [],
  bool current = false,
  bool showFeedback = false,
  Widget? trailing,
}) {
  final title = finding ?? report.claims.firstOrNull?.text;
  final metadata = [
    if (_ReportType.of(report) == _ReportType.news) L10n.t('reportNews'),
    if (title != null) scope,
    ...details,
  ].join(' · ');
  final feedback = showFeedback ? report.feedback : null;
  return appOptionTile(
    key: key,
    title: title == null
        ? Text(scope, style: _ExploreText.title)
        : _ReadingText(desk, title, maxLines: 3),
    subtitle: _tileDetail(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppLayout.listItemGap,
        children: [
          if (current || metadata.isNotEmpty)
            Text.rich(
              TextSpan(
                children: [
                  if (current)
                    TextSpan(
                      text: L10n.t('currentReport'),
                      style: TextStyle(color: AppColors.accent),
                    ),
                  if (current && metadata.isNotEmpty)
                    const TextSpan(text: ' · '),
                  TextSpan(text: metadata),
                ],
              ),
              style: _ExploreText.detail,
            ),
          if (feedback != null)
            Text.rich(
              TextSpan(
                children: [
                  if (feedback.rating > 0)
                    TextSpan(
                      text: '★' * feedback.rating,
                      style: TextStyle(color: AppColors.warningText),
                    ),
                  if (feedback.rating > 0 && feedback.comment.isNotEmpty)
                    const TextSpan(text: ' '),
                  TextSpan(text: feedback.comment),
                ],
              ),
              style: _ExploreText.detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          Text(_reportModelLabel(report), style: _ExploreText.detail),
          Text(AppDateTime.timestamp(report.time), style: _ExploreText.detail),
        ],
      ),
    ),
    trailing: trailing ?? _disclosure,
    onTap: onTap,
  );
}
