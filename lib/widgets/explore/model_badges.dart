part of 'explore_page.dart';

/// Labels describe integrations, not an account's current permissions.
List<String> _modelLabels(ModelProfile model) => [
  if (model.nativeSearch) L10n.t('capSearch'),
  L10n.t(model.supports(ModelFeature.read) ? 'capRead' : 'capAppRead'),
  if (model.supports(ModelFeature.structured))
    model.jsonObject ? 'JSON' : L10n.t('capStructured'),
];

Widget _modelBadges(ModelProfile model) => Wrap(
  spacing: AppLayout.listItemGap,
  runSpacing: AppLayout.listItemGap,
  children: [
    for (final label in _modelLabels(model))
      DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.accent.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Text(
            label,
            style: TextStyles.caption.copyWith(
              color: AppColors.accent,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
  ],
);

Widget _modelSubtitle(ModelProfile model, String detail) => _tileDetail(
  Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppFormSpacing.label,
    children: [
      Text(detail, style: _ExploreText.detail),
      _modelBadges(model),
    ],
  ),
);

Widget _capabilityPanel(ModelProfile model, Set<ModelFeature> verified) {
  Widget row(ModelFeature feature) {
    final used = verified.contains(feature);
    final supported = model.supports(feature);
    final label = feature == ModelFeature.structured && supported
        ? '${L10n.t(feature.label)} · ${model.jsonObject ? 'JSON' : 'JSON Schema'}'
        : L10n.t(feature.label);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppLayout.sectionGap),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: AppLayout.sectionGap,
        runSpacing: AppLayout.listItemGap,
        children: [
          Text(label, style: _ExploreText.title),
          Text(
            L10n.t(
              used
                  ? 'capVerified'
                  : supported
                  ? 'capPreset'
                  : 'capUnavailable',
            ),
            style: _ExploreText.detail.copyWith(
              color: used ? AppColors.accent : null,
            ),
          ),
        ],
      ),
    );
  }

  return DetailPanel.list(
    child: Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        key: const ValueKey('model-capabilities'),
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        collapsedShape: const Border(),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        title: _sectionHeading(Icons.extension_outlined, L10n.t('capTitle')),
        subtitle: Padding(
          padding: const EdgeInsets.only(
            top: AppFormSpacing.label,
            bottom: AppLayout.listItemGap,
          ),
          child: _modelBadges(model),
        ),
        childrenPadding: const EdgeInsets.only(bottom: AppLayout.sectionGap),
        children: [
          for (final feature in ModelFeature.values) ...[
            const AppDivider(height: 1),
            row(feature),
          ],
        ],
      ),
    ),
  );
}
