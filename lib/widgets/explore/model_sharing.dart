part of 'explore_page.dart';

// A page and its pushed report views must agree after a grant or revocation.
final _sharingRevision = ValueNotifier<int>(0);

String _recipient(ModelProfile p) =>
    '${p.vendorLabel} · ${p.model}\n${BriefProvider.target(p).origin}';

Future<bool> _requestModelSharing(
  BuildContext context,
  ResearchDesk desk,
  ModelProfile profile,
) async {
  if (desk.transient || !profile.remote) return true;
  if (!profile.valid) return false;
  final credential = ResearchCredential.forModel(profile);
  try {
    if (await credential.allowsReports(desk.archive.db)) return true;
    if (!context.mounted || ModalRoute.isCurrentOf(context) == false) {
      return false;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => dialogFrame(
        context: ctx,
        footer: actionButtonRow(
          onCancel: () => Navigator.pop(ctx, false),
          onConfirm: () => Navigator.pop(ctx, true),
          confirmText: L10n.t('allowSharing'),
          confirmBgColor: AppColors.primaryButton,
        ),
        child: Column(
          key: const ValueKey('model-sharing-dialog'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.shield_outlined, color: AppColors.accent, size: 32),
            const SizedBox(height: 10),
            Text(
              L10n.t('researchPrivacy'),
              style: TextStyles.dialogTitle,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              _recipient(profile),
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.center,
              style: _ExploreText.title,
            ),
            const SizedBox(height: 16),
            Text(L10n.t('modelSharing'), style: _ExploreText.body),
            const SizedBox(height: 10),
            Text(L10n.t('researchDisclaimer'), style: _ExploreText.detail),
          ],
        ),
      ),
    );
    if (accepted != true || !context.mounted) return false;
    await credential.setReportSharing(desk.archive.db, true);
    _sharingRevision.value++;
    return true;
  } catch (_) {
    if (context.mounted) {
      CenterToast.error(context, L10n.t('operationStorageError'));
    }
    return false;
  }
}

class _ModelSharingPanel extends StatefulWidget {
  const _ModelSharingPanel({
    super.key,
    required this.desk,
    required this.profile,
  });
  final ResearchDesk desk;
  final ModelProfile profile;
  @override
  State<_ModelSharingPanel> createState() => _ModelSharingPanelState();
}

class _ModelSharingPanelState extends State<_ModelSharingPanel> {
  bool? allowed;
  bool busy = false;
  bool failed = false;
  ResearchCredential get credential =>
      ResearchCredential.forModel(widget.profile);
  @override
  void initState() {
    super.initState();
    _sharingRevision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _sharingRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final state = await credential.allowsReports(widget.desk.archive.db);
      if (mounted) {
        setState(() {
          allowed = state;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> _toggle(bool next) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (next) {
        await _requestModelSharing(context, widget.desk, widget.profile);
      } else {
        await credential.setReportSharing(widget.desk.archive.db, false);
        _sharingRevision.value++;
      }
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => failed
      ? TextButton(onPressed: _load, child: Text(L10n.t('analysisRetry')))
      : Material(
          type: MaterialType.transparency,
          child: appSwitchTile(
            key: const ValueKey('model-sharing-switch'),
            value: allowed == true,
            onChanged: busy || allowed == null ? null : _toggle,
            title: Text(L10n.t('allowSharing'), style: _ExploreText.title),
            subtitle: Text(
              _recipient(widget.profile),
              textDirection: TextDirection.ltr,
              style: _ExploreText.detail,
            ),
            contentPadding: EdgeInsets.zero,
          ),
        );
}
