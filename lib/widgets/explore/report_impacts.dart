part of 'explore_page.dart';

class _ReportImpacts extends StatelessWidget {
  const _ReportImpacts(this.desk, this.report, this.open, this.book);
  final _ReportNotebook? book;
  final ResearchDesk desk;
  final ResearchReport report;
  final ValueChanged<PublicEvidence> open;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([L10n.notifier, book?.companies]),
    builder: (_, _) => _reportSection(
      sectionKey: 'report-impacts',
      icon: Icons.trending_up,
      title: L10n.t('stockImpactTitle'),
      subtitle: _stockCount(report.impacts.length),
      children: [
        Builder(
          builder: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _explanation('stockImpactGuide'),
              for (final (index, impact) in report.impacts.indexed) ...[
                if (index > 0) const AppDivider(height: 1),
                _row(impact, index),
              ],
            ],
          ),
        ),
      ],
    ),
  );

  Widget _row(StockImpact i, int index) {
    final stock = i.stock;
    final name =
        _knownStockName(
          stock,
          book?.holdingName?.call(stock),
          book?.companies.value ?? const {},
        ) ??
        stock.name;
    final color = switch (i.direction) {
      ImpactDirection.positive => AppColors.rise,
      ImpactDirection.negative => AppColors.fall,
      _ => AppColors.textSecondary,
    };
    final strength = i.severity ?? 0;
    final cited = report.citations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: ValueKey('impact-$index'),
          constraints: const BoxConstraints(minHeight: AppOptionSpacing.height),
          padding: const EdgeInsets.symmetric(
            vertical: AppOptionSpacing.vertical,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppLayout.listItemGap,
            children: [
              Row(
                spacing: AppLayout.sectionGap,
                children: [
                  Expanded(
                    flex: 3,
                    child: Wrap(
                      spacing: AppLayout.sectionGap,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (name.isNotEmpty && name != stock.code)
                          Text(name, style: _ExploreText.title),
                        Text(
                          stock.code,
                          textDirection: TextDirection.ltr,
                          style: name.isEmpty || name == stock.code
                              ? _ExploreText.title
                              : _ExploreText.detail,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      L10n.t('impact_${i.direction.name}'),
                      style: _ExploreText.title.copyWith(color: color),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
              if (strength > 0 ||
                  i.horizon.isNotEmpty ||
                  i.direction == ImpactDirection.uncertain)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppLayout.sectionGap,
                  runSpacing: AppLayout.listItemGap,
                  children: [
                    if (strength > 0) ...[
                      ExcludeSemantics(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var j = 0; j < 3; j++)
                              Icon(
                                Icons.star_rounded,
                                size: 16,
                                color: j < strength
                                    ? AppColors.warningText
                                    : AppColors.textSecondary.withValues(
                                        alpha: .32,
                                      ),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        L10n.t('impactLevel$strength'),
                        style: _ExploreText.detail,
                      ),
                    ],
                    if (i.direction == ImpactDirection.uncertain)
                      Text(L10n.t('weakEvidence'), style: _ExploreText.detail),
                    if (i.horizon.isNotEmpty)
                      _ReadingText(desk, i.horizon, style: _ExploreText.detail),
                    if (i.change case final change?)
                      Text(
                        L10n.t('impact_${change.name}'),
                        style: _ExploreText.detail.copyWith(
                          color: AppColors.accent,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        _ReadingText(desk, i.reason, style: _ExploreText.body),
        if (i.risk.isNotEmpty) ...[
          const SizedBox(height: AppLayout.listItemGap),
          _ReadingText(desk, i.risk, style: _ExploreText.detail),
        ],
        if (i.ids.isNotEmpty)
          Wrap(
            spacing: AppLayout.sectionGap,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(L10n.t('analysisSource'), style: _ExploreText.detail),
              for (final (n, event) in cited.indexed)
                if (i.ids.contains(event.id)) _reportCitation(n, event, open),
            ],
          )
        else
          _gap,
      ],
    );
  }
}
