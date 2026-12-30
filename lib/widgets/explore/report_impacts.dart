part of 'explore_page.dart';

class _ReportImpacts extends StatefulWidget {
  const _ReportImpacts(this.desk, this.report, this.open);
  final ResearchDesk desk;
  final ResearchReport report;
  final ValueChanged<PublicEvidence> open;

  @override
  State<_ReportImpacts> createState() => _ReportImpactsState();
}

class _ReportImpactsState extends State<_ReportImpacts> {
  bool all = false, help = false;
  final expanded = <int>{0};

  @override
  Widget build(BuildContext context) {
    final impacts = widget.report.impacts;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeading(
            Icons.trending_up,
            L10n.t('stockImpactTitle'),
            trailing: _sectionAction(
              Icons.info_outline,
              L10n.t('stockImpactGuide'),
              () => setState(() => help = !help),
            ),
          ),
          if (help) ...[_explanation('stockImpactGuide'), _gap],
          for (final (index, impact)
              in impacts.take(all ? impacts.length : 3).indexed) ...[
            if (index > 0) const AppDivider(height: 1),
            _row(impact, index),
          ],
          if (impacts.length > 3)
            TextButton(
              key: const ValueKey('impact-more'),
              onPressed: () => setState(() => all = !all),
              child: Text(
                all
                    ? L10n.t('profitCollapse')
                    : _countLabel('profitExpand', impacts.length - 3),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(StockImpact i, int index) {
    final stock = i.stock;
    final name = localizedStockName(stock.name, stock.alias);
    final show = expanded.contains(index);
    final color = switch (i.direction) {
      ImpactDirection.positive => AppColors.rise,
      ImpactDirection.negative => AppColors.fall,
      _ => AppColors.textSecondary,
    };
    final strength = i.severity ?? 0;
    final cited = widget.report.citations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: show,
          child: InkWell(
            key: ValueKey('impact-$index'),
            onTap: () => setState(() {
              if (!expanded.remove(index)) expanded.add(index);
            }),
            child: Container(
              constraints: const BoxConstraints(
                minHeight: AppOptionSpacing.height,
              ),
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
                      Icon(
                        show ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                        color: AppColors.textSecondary,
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
                          Text(
                            L10n.t('weakEvidence'),
                            style: _ExploreText.detail,
                          ),
                        if (i.horizon.isNotEmpty)
                          _ReadingText(
                            widget.desk,
                            i.horizon,
                            style: _ExploreText.detail,
                          ),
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
          ),
        ),
        if (show) ...[
          _ReadingText(widget.desk, i.reason, style: _ExploreText.body),
          if (i.risk.isNotEmpty) ...[
            const SizedBox(height: AppLayout.listItemGap),
            _ReadingText(widget.desk, i.risk, style: _ExploreText.detail),
          ],
          if (i.ids.isNotEmpty)
            Wrap(
              spacing: AppLayout.sectionGap,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(L10n.t('analysisSource'), style: _ExploreText.detail),
                for (final (n, event) in cited.indexed)
                  if (i.ids.contains(event.id))
                    _reportCitation(n, event, widget.open),
              ],
            )
          else
            _gap,
        ],
      ],
    );
  }
}
