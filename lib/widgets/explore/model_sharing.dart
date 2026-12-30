part of 'explore_page.dart';

class _ModelSharingPanel extends StatelessWidget {
  const _ModelSharingPanel({
    required this.profile,
    required this.allowed,
    required this.onChanged,
  });
  final ModelProfile profile;
  final bool allowed;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => DetailPanel(
    children: [
      Material(
        type: MaterialType.transparency,
        child: appSwitchTile(
          key: const ValueKey('model-sharing-switch'),
          value: allowed,
          onChanged: onChanged,
          title: Text(L10n.t('allowSharing'), style: _ExploreText.title),
          subtitle: _tileDetail(
            Text(
              '${profile.vendorLabel} · ${profile.model}\n${BriefProvider.target(profile)}',
              textDirection: TextDirection.ltr,
              style: _ExploreText.detail,
            ),
          ),
          contentPadding: EdgeInsets.zero,
        ),
      ),
      Text(L10n.t('modelSharingScope'), style: _ExploreText.detail),
      _explanation('researchDisclaimer'),
    ],
  );
}
