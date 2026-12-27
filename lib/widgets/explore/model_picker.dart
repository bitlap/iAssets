part of 'explore_page.dart';

class _ModelPicker extends StatefulWidget {
  const _ModelPicker();
  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<_ModelPicker> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final terms = query.toLowerCase().split(RegExp(r'\s+'));
    final results = ModelProfile.presets.where((m) {
      final text = [
        m.vendorLabel,
        switch (m.service) {
          ModelService.gemini => '谷歌',
          ModelService.zai || ModelService.bigmodel => '智谱 智譜 zhipu',
          ModelService.moonshot => '月之暗面',
          ModelService.alibaba => '阿里 通义千问 通義千問',
          _ => '',
        },
        m.model,
        m.baseUrl,
        m.wire.label,
        ..._modelLabels(m),
        for (final feature in ModelFeature.values)
          if (m.supports(feature)) L10n.t(feature.label),
      ].join(' ').toLowerCase();
      return terms.every(text.contains);
    }).toList();
    return _frame(
      context,
      L10n.t('addModelSearch'),
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: _SearchInput(
              '${L10n.t("exploreModel")} · ${results.length}',
              (value) => setState(() => query = value.trim()),
            ),
          ),
          Expanded(
            child: results.isEmpty
                ? _noMatches()
                : ListView.builder(
                    key: ValueKey(query),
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
                          '${m.vendorLabel} · ${m.model}',
                          style: TextStyles.bodyMedium,
                        ),
                        subtitle: _modelSubtitle(
                          m,
                          '${BriefProvider.target(m).host} · ${m.wire.label}',
                        ),
                        trailing: Icon(
                          Icons.add_circle_outline,
                          color: AppColors.accent,
                          size: 20,
                        ),
                        onTap: () => Navigator.pop(context, m),
                      );
                    },
                  ),
          ),
        ],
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
}
