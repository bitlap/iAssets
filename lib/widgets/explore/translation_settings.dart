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
  bool preparing = false;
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
    if (preparing) return;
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
    if (service.saving || preparing || loading) return;
    picker.collapse();
    setState(() => preparing = true);
    try {
      final status = await service.prepareTarget(
        next,
        locale,
        L10n.t('btnCancel'),
      );
      if (!mounted || status == 'cancelled') return;
      if (status != 'ready' && status != 'deferred') {
        CenterToast.warning(
          context,
          L10n.t(
            status == 'unsupported'
                ? 'readingUnsupported'
                : 'translationUnavailable',
          ),
        );
        return;
      }
      await _save(service.setTarget(next));
    } catch (_) {
      if (mounted) {
        CenterToast.warning(context, L10n.t('translationUnavailable'));
      }
    } finally {
      if (mounted) {
        preparing = false;
        await _refresh();
      }
    }
  }

  Widget _languagePicker(String name, bool busy) => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: ExpansionTile(
      key: const ValueKey('reading-target'),
      controller: picker,
      enabled: !busy && !loading,
      trailing: preparing || loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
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
            isSelected: service.target != null && row.selected,
            onTap: () => _pick(row.tag),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (_, _) {
      final target = languages.where((l) => l.selected).firstOrNull;
      final name = target?.name ?? service.resolve(locale);
      final busy = preparing || service.saving;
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
            if (!loading && languages.isEmpty)
              TextButton(
                onPressed: _refresh,
                child: Text(L10n.t('activityRetry')),
              ),
          ],
        ),
      );
    },
  );
}
