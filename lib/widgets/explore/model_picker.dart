part of 'explore_page.dart';

class _ModelPicker extends StatefulWidget {
  const _ModelPicker();
  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<_ModelPicker> {
  late Future<List<CatalogModel>> catalog = CatalogModel.load();
  Timer? delay;
  void search(String value) {
    delay?.cancel();
    if (value.trim().isEmpty) {
      setState(() => query = '');
      return;
    }
    delay = Timer(
      const Duration(milliseconds: 160),
      () => setState(() => query = value.trim()),
    );
  }

  @override
  void dispose() {
    delay?.cancel();
    super.dispose();
  }

  String query = '', provider = '';
  @override
  Widget build(BuildContext context) => _frame(
    context,
    L10n.t('addModelSearch'),
    FutureBuilder<List<CatalogModel>>(
      future: catalog,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => catalog = CatalogModel.load()),
              child: Text(L10n.t('activityRetry')),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final terms = query.toLowerCase().split(RegExp(r'\s+'));
        final results = snapshot.requireData
            .where(
              (m) =>
                  m.text &&
                  (provider.isEmpty || m.provider == provider) &&
                  (query.isEmpty || terms.every(m.search.contains)),
            )
            .toList();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: _SearchInput(
                'OpenCode · models.dev · ${results.length}',
                search,
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                spacing: AppLayout.sectionGap,
                children: [
                  for (final entry in {
                    '': L10n.t('activityAll'),
                    'opencode': 'OpenCode',
                    'opencode-go': 'OpenCode Go',
                  }.entries)
                    appChoiceChip(
                      label: Text(entry.value),
                      selected: provider == entry.key,
                      onSelected: (_) => setState(() => provider = entry.key),
                    ),
                ],
              ),
            ),
            Expanded(
              child: results.isEmpty
                  ? _noMatches()
                  : ListView.builder(
                      key: ValueKey((provider, query)),
                      itemCount: results.length,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemBuilder: (_, i) {
                        final m = results[i];
                        return appOptionTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          title: Text(
                            '${m.vendor} · ${m.name}',
                            style: TextStyles.bodyMedium,
                          ),
                          subtitle: Text(
                            '${m.provider}/${m.id}',
                            style: TextStyles.body13Grey,
                          ),
                          trailing: Icon(
                            Icons.add_circle_outline,
                            color: AppColors.accent,
                            size: 20,
                          ),
                          onTap: () => Navigator.pop(
                            context,
                            ModelProfile(
                              service: ModelService.custom,
                              provider: m.provider,
                              model: m.id,
                              protocol: m.protocol,
                              endpoint: m.endpoint,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    ),
    actions: [
      TextButton.icon(
        key: const ValueKey('custom-model'),
        icon: const Icon(Icons.add, size: 18),
        label: Text(_service(ModelService.custom)),
        onPressed: () => Navigator.pop(
          context,
          const ModelProfile(service: ModelService.custom),
        ),
      ),
    ],
  );
}
