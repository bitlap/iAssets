part of 'asset_activity_page.dart';

class _ActivityDetail extends StatefulWidget {
  final _ActivityDisplay item;
  final Future<void> Function() onSaved;
  const _ActivityDetail({required this.item, required this.onSaved});
  @override
  State<_ActivityDetail> createState() => _ActivityDetailState();
}

class _ActivityDetailState extends State<_ActivityDetail> {
  AssetActivity get record => widget.item.row;
  late final TextEditingController _note = TextEditingController(
    text: record.note,
  );
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _note.addListener(_refresh);
  }

  void _refresh() => setState(() {});
  bool get _changed =>
      _note.text.trim() != record.note.trim() && _note.text.length <= 500;
  Future<void> _save() async {
    if (_saving || !_changed) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await (DemoScope.read(context)?.annotateAssetActivity ??
          IcloudStorage.annotateAssetActivity)(record.id, _note.text);
      await widget.onSaved();
      if (mounted) {
        CenterToast.saved(context);
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        CenterToast.failure(context, error);
        setState(() {
          _saving = false;
          _error = CenterToast.failureText(error);
        });
      }
    }
  }

  String _value(String key, dynamic value, String currency) {
    if (value is bool) {
      return L10n.t(value ? 'activityEnabled' : 'activityDisabled');
    }
    if (key == 'startDate') {
      return DateFormat.yMd(L10n.intlLocale)
          .format(DateTime.parse(value as String));
    }
    if (value is num) {
      final number = value.toDouble();
      return switch (key) {
        'principal' => CurrencyUtil.formatMoney(number, currency),
        'nav' => CurrencyUtil.formatMoney(number, currency, digits: 4),
        'annualRate' => '${CurrencyUtil.formatDecimal(number)}%',
        'shares' => CurrencyUtil.formatQuantity(number),
        'durationMonths' => CurrencyUtil.formatDecimal(number, digits: 0),
        _ => CurrencyUtil.formatDecimal(number),
      };
    }
    return value.toString();
  }

  Widget _fact(
    String label,
    String value, {
    bool accent = false,
    bool sensitive = true,
  }) {
    final style = accent
        ? TextStyles.body13Bold.copyWith(color: AppColors.accent)
        : TextStyles.body13;
    return LayoutBuilder(
      builder: (context, box) {
        final field = Text(label, style: TextStyles.body13Grey);
        final result = sensitive
            ? SensitiveText(value, style: style, textAlign: TextAlign.end)
            : Text(value, style: style, textAlign: TextAlign.end);
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(235)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppLayout.listItemGap,
            children: [field, result],
          );
        }
        return Row(
          spacing: 12,
          children: [
            Expanded(flex: 2, child: field),
            Expanded(flex: 3, child: result),
          ],
        );
      },
    );
  }

  // 保留原有快照字段。相同字段只展示一次，发生变化时按时间先后排列。
  List<Widget> _facts() {
    final item = widget.item;
    final a = record.before, b = record.after;
    final before = item.before, after = item.after;
    final arrow = L10n.isRtl ? ' ← ' : ' → ';
    String compare(String? from, String? to) {
      if (a == null || b == null || from == to) return to ?? from ?? '—';
      return "${from ?? '—'}$arrow${to ?? '—'}";
    }

    if (item.transfer && before != null && after != null) {
      return [
        _fact(
          L10n.t('movementSource'),
          '${item.transferLabel(item.data, after)} · ${item.amount(before)}$arrow${item.amount(after)}',
        ),
        if (item.targetBefore case final target?)
          _fact(
            L10n.t('movementDestination'),
            '${item.transferLabel(record.destinationAfter!, target)} · ${item.amount(target)}$arrow${item.amount(item.targetAfter!)}',
          ),
        _fact(L10n.t('activityTime'), item.time, sensitive: false),
      ];
    }

    final balance = item.asset is! TimeDeposit && item.asset is! WealthProduct;
    final delta = item.delta;
    return [
      if (before != null && after != null) ...[
        _fact(
          item.renewal
              ? L10n.t('activityPreviousPrincipal')
              : L10n.t(balance ? 'activityOldBalance' : 'activityBefore'),
          item.differentCurrency
              ? '${item.amount(before)} · ${before.currency}'
              : item.amount(before),
        ),
        if (delta != null)
          _fact(
            L10n.t(balance ? 'activityBalanceChange' : 'activityChange'),
            delta,
            accent: true,
          ),
      ],
      if (a != null && b != null && a['name'] != b['name'])
        _fact(L10n.t('fieldName'), compare(_assetName(a), _assetName(b))),
      if (before != null &&
          after != null &&
          (before.institutionId != after.institutionId ||
              before.walletCardId != after.walletCardId))
        _fact(
          L10n.t('institution'),
          compare(item.cardLabel(before), item.cardLabel(after)),
        ),
      _fact(
        L10n.t('assetCategoryName'),
        compare(
          a == null ? null : _category(a),
          b == null ? null : _category(b),
        ),
      ),
      for (final field in const {
        'principal': 'fieldPrincipal',
        'annualRate': 'fieldAnnualRate',
        'durationMonths': 'fieldDuration',
        'shares': 'searchShares',
        'nav': 'fieldNav',
        'startDate': 'fieldStartDate',
        'autoRenew': 'depositAutoRenew',
      }.entries)
        if ((a?[field.key] != null || b?[field.key] != null) &&
            !(item.renewal && field.key == 'principal'))
          _fact(
            field.key == 'annualRate'
                ? AssetConfig.annualRateLabel
                : L10n.t(field.value),
            compare(
              a?[field.key] == null
                  ? null
                  : _value(field.key, a![field.key], before!.currency),
              b?[field.key] == null
                  ? null
                  : _value(field.key, b![field.key], after!.currency),
            ),
          ),
      _fact(L10n.t('activityTime'), item.time, sensitive: false),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final balance = item.asset is! TimeDeposit && item.asset is! WealthProduct;
    return Scaffold(
      appBar: AppBar(
        title: Text(L10n.t('activityDetails'), style: TextStyles.appBarTitle),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    children: [
                      _ActivityIdentity(item, detail: true),
                      const SizedBox(height: AppLayout.sectionGap),
                      Container(
                        key: const ValueKey('activity-snapshot'),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(
                            AppLayout.cardRadius,
                          ),
                        ),
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: AppLayout.sectionGap,
                          children: [
                            Text(
                              item.transfer
                                  ? L10n.t('feeAmountLabel')
                                  : balance &&
                                        item.before != null &&
                                        item.after != null
                                  ? L10n.t('activityNewBalance')
                                  : item.totalLabel,
                              style: TextStyles.body13Grey,
                            ),
                            SensitiveText(
                              item.transfer
                                  ? item.movedAmount ?? item.amount(item.asset)
                                  : item.amount(item.asset),
                              style: TextStyles.amountLarge,
                              fitWidth: true,
                            ),
                            const AppDivider(),
                            ..._facts(),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppLayout.sectionGap),
                      Text(
                        L10n.t('activitySnapshotHint'),
                        style: TextStyles.caption,
                      ),
                      const SizedBox(height: 20),
                      Text(
                        L10n.t('activityNote'),
                        style: TextStyles.sectionTitle,
                      ),
                      const SizedBox(height: AppLayout.sectionGap),
                      TextField(
                        key: const ValueKey('activity-note'),
                        controller: _note,
                        enabled: !_saving,
                        minLines: 3,
                        maxLines: 3,
                        maxLength: 500,
                        style: TextStyles.inputText,
                        decoration: appInputDecoration(),
                      ),
                      if (_error != null)
                        Text(
                          _error!,
                          style: TextStyles.caption.copyWith(
                            color: AppColors.danger,
                          ),
                        ),
                    ],
                  ).withScrollEdges(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: confirmButton(
                      onTap: _saving || !_changed ? null : _save,
                      text: L10n.t('activitySaveNote'),
                      bgColor: AppColors.primaryButton,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }
}
