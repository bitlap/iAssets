part of 'explore_page.dart';

class _TranslationSettings extends StatefulWidget {
  const _TranslationSettings(this.service);
  final HeadlineTranslations service;

  @override
  State<_TranslationSettings> createState() => _TranslationSettingsState();
}

class _TranslationSettingsState extends State<_TranslationSettings> {
  HeadlineTranslations get service => widget.service;
  String get locale => L10n.currentLocale.toLanguageTag();
  List<ReadingLanguage> languages = [];
  final picker = ExpansibleController();
  int revision = 0;
  bool loading = true;
  String? downloading;
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onResume: _refresh);
    L10n.notifier.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    L10n.notifier.removeListener(_refresh);
    picker.dispose();
    lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (downloading != null) return;
    final ticket = ++revision;
    setState(() => loading = true);
    List<ReadingLanguage> rows;
    try {
      rows = await service.languages(locale);
    } catch (_) {
      rows = [];
    }
    if (!mounted || ticket != revision) return;
    setState(() {
      languages = rows;
      loading = false;
    });
  }

  Future<void> _save(Future<void> save) async {
    try {
      await save;
    } catch (_) {
      if (mounted) CenterToast.error(context, L10n.t('operationStorageError'));
    }
  }

  Future<void> _pick(String? next) async {
    if (service.saving || downloading != null || loading) return;
    picker.collapse();
    if (next == service.target) return;
    await _save(service.setTarget(next));
    if (mounted) await _refresh();
  }

  Widget _languagePicker(String name, bool busy) => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: ExpansionTile(
      key: const ValueKey('reading-target'),
      controller: picker,
      enabled: !busy && !loading,
      minTileHeight: AppOptionSpacing.height,
      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(Icons.language_rounded, color: AppColors.accent),
      title: Text(L10n.t('readingTarget'), style: TextStyles.bodyMedium),
      subtitle: Text(
        service.target == null ? '${L10n.t("readingFollowApp")} · $name' : name,
        style: TextStyles.body13Grey,
      ),
      children: [
        SettingsSelectableItem(
          key: const ValueKey('reading-target-'),
          label: L10n.t('readingFollowApp'),
          isSelected: service.target == null,
          onTap: () => _pick(null),
        ),
        for (final row in languages)
          SettingsSelectableItem(
            key: ValueKey('reading-target-${row.tag}'),
            label: row.name,
            isSelected: service.target != null && row.status == 'target',
            onTap: () => _pick(row.tag),
          ),
      ],
    ),
  );

  Widget _pack(ReadingLanguage row, bool busy) {
    final available = row.status == 'download';
    final active = downloading == row.tag;
    final label = L10n.t(switch (row.status) {
      'installed' => 'readingInstalled',
      'download' => 'readingDownload',
      _ => 'readingUnsupported',
    });
    final color = available && !busy
        ? AppColors.accent
        : AppColors.textSecondary;
    final content = Container(
      alignment: AlignmentDirectional.centerStart,
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(
        horizontal: 4,
        vertical: AppOptionSpacing.vertical,
      ),
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: AppOptionSpacing.gap,
        overflowSpacing: 4,
        overflowAlignment: OverflowBarAlignment.start,
        children: [
          Text(row.name, style: TextStyles.bodyMedium),
          if (active)
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Text.rich(
              TextSpan(
                children: [
                  if (available)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 4),
                        child: Icon(
                          Icons.download_rounded,
                          size: 17,
                          color: color,
                        ),
                      ),
                    ),
                  TextSpan(text: label),
                ],
              ),
              style: TextStyles.body13Grey.copyWith(color: color),
            ),
        ],
      ),
    );
    final key = ValueKey('reading-pack-${row.tag}');
    return available
        ? AppTapSurface(
            key: key,
            onTap: busy ? null : () => _download(row),
            child: content,
          )
        : KeyedSubtree(key: key, child: content);
  }

  Future<void> _download(ReadingLanguage row) async {
    if (downloading != null) return;
    setState(() => downloading = row.tag);
    try {
      final result = await service.download(
        row.tag,
        locale,
        L10n.t('btnCancel'),
      );
      if (mounted && result != 'cancelled' && result != 'ready') {
        CenterToast.warning(context, L10n.t('translationUnavailable'));
      }
    } catch (_) {
      if (mounted) {
        CenterToast.warning(context, L10n.t('translationUnavailable'));
      }
    } finally {
      if (mounted) {
        downloading = null;
        await _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (_, _) {
      final target = languages.where((l) => l.status == 'target').firstOrNull;
      final name = target?.name ?? service.resolve(locale);
      final busy = downloading != null || service.saving;
      return _frame(
        context,
        L10n.t('translationSettings'),
        ListView(
          padding: _pagePadding,
          children: [
            _options([
              appSwitchTile(
                key: const ValueKey('auto-headlines'),
                secondary: Icon(
                  Icons.autorenew_rounded,
                  color: AppColors.accent,
                ),
                title: Text(
                  L10n.t('autoTranslateResearch'),
                  style: TextStyles.bodyMedium,
                ),
                value: service.automatic,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                onChanged: busy
                    ? null
                    : (value) => _save(service.setAutomatic(value)),
              ),
              _languagePicker(name, busy),
            ]),
            _gap,
            _sectionHeading(
              Icons.download_for_offline_outlined,
              L10n.t('readingPacks'),
            ),
            _gap,
            if (loading)
              const SearchLoadingIndicator()
            else if (languages.isEmpty)
              TextButton(
                onPressed: _refresh,
                child: Text(L10n.t('activityRetry')),
              )
            else if (target == null)
              _explanation('translationUnavailable')
            else
              _options([
                for (final row in languages)
                  if (row.status != 'target') _pack(row, busy),
              ]),
          ],
        ),
      );
    },
  );
}
