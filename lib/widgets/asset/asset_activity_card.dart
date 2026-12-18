part of 'asset_activity_page.dart';

String _assetName(Map<String, dynamic> snapshot) {
  final name = (snapshot['name'] as String?)?.trim();
  return name == null || name.isEmpty
      ? L10n.t(snapshot['type'] as String)
      : name;
}

String _category(Map<String, dynamic> data) {
  if (data['_categoryName'] is String) return data['_categoryName'] as String;
  final id = data['categoryId'] as String? ?? data['type'] as String;
  for (final category in AssetCategory.builtIns) {
    if (category.id == id) return L10n.t(category.labelKey);
  }
  return id;
}

/// 卡片与详情只读操作时的快照。转存比较两期本金，不计入下一期预计利息。
class _ActivityDisplay {
  _ActivityDisplay(this.row);
  final AssetActivity row;
  late final action = _Action.values.firstWhere(
    (e) => e.name == row.action,
    orElse: () => _Action.edit,
  );
  late final before = row.before == null
      ? null
      : AssetBase.fromJson(row.before!);
  late final after = row.after == null ? null : AssetBase.fromJson(row.after!);
  AssetBase get asset => after ?? before!;
  Map<String, dynamic> get data => row.after ?? row.before!;
  String get time => AppDateTime.timestamp(row.time, seconds: true);
  bool get renewal => action == _Action.renew && asset is TimeDeposit;
  bool get differentCurrency =>
      before != null && after != null && before!.currency != after!.currency;
  bool get moved =>
      row.before != null &&
      row.after != null &&
      (before!.categoryKey != after!.categoryKey ||
          _category(row.before!) != _category(row.after!));

  double _value(AssetBase a) => renewal && a is TimeDeposit
      ? a.principal
      : AssetCalculator.getAssetValue(a, a.currency);

  String amount(AssetBase a) => CurrencyUtil.formatMoney(_value(a), a.currency);

  String? get delta {
    if (before == null || after == null || differentCurrency) return null;
    final old = _value(before!), current = _value(after!);
    if (!old.isFinite || !current.isFinite) return null;
    final change =
        (Decimal.parse(current.toString()) - Decimal.parse(old.toString()))
            .round(scale: 2);
    if (change == Decimal.zero) return null;
    final sign = change > Decimal.zero ? '+' : '';
    return CurrencyUtil.moneyFromNumericText(
      '$sign${change.toStringAsFixed(2)}',
      asset.currency,
    );
  }

  String get totalLabel {
    if (action == _Action.delete) return L10n.t('activityBeforeDelete');
    if (action == _Action.create) return L10n.t('activityAddedAmount');
    if (renewal) return L10n.t('activityRenewPrincipal');
    return L10n.t('activityAfter');
  }
}

class _ActivityIdentity extends StatelessWidget {
  const _ActivityIdentity(this.item, {this.detail = false});
  final _ActivityDisplay item;
  final bool detail;

  @override
  Widget build(BuildContext context) {
    final id = item.asset.institutionId;
    final bank = Institution.find(id);
    final size = detail ? 40.0 : 36.0;
    return Row(
      spacing: 8,
      children: [
        if (bank != null)
          InstitutionIcon(bank, size: size)
        else
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              switch (item.asset.type) {
                AssetType.cash => Icons.account_balance_wallet_outlined,
                AssetType.current => Icons.account_balance_outlined,
                AssetType.timeDeposit => Icons.savings_outlined,
                AssetType.wealthProduct => Icons.trending_up,
                AssetType.providentFund => Icons.home_outlined,
              },
              size: 21,
              color: AppColors.accent,
            ),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppLayout.listItemGap,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 4,
                children: [
                  Text(
                    _assetName(item.data),
                    style: TextStyles.subtitle,
                    maxLines: detail ? null : 2,
                    overflow: detail ? null : TextOverflow.ellipsis,
                  ),
                  if (id != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 1,
                          height: 12,
                          color: AppColors.separator,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            Institution.label(id),
                            style: TextStyles.caption,
                            maxLines: detail ? null : 2,
                            overflow: detail ? null : TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              Text(
                [
                  item.action.label,
                  if (item.action != _Action.move) L10n.t(item.asset.type.name),
                  item.asset.currency,
                ].join(' · '),
                style: TextStyles.caption,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AssetActivityCard extends StatelessWidget {
  const AssetActivityCard({
    required this.record,
    required this.onTap,
    super.key,
  });
  final AssetActivity record;
  final VoidCallback onTap;

  Widget _summary(_ActivityDisplay item) {
    final before = item.before, after = item.after;
    TableRow line(
      String label,
      String value, {
      bool primary = false,
      bool accent = false,
      bool money = false,
    }) {
      // 前后两行仅以颜色区分，字号、字重与列宽保持一致。
      final style = TextStyles.body13Bold.copyWith(
        color: accent
            ? AppColors.accent
            : primary
            ? AppColors.textPrimary
            : AppColors.textSecondary,
      );
      return TableRow(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              end: 6,
              bottom: AppLayout.listItemGap,
            ),
            child: Text(label, style: TextStyles.caption),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: AppLayout.listItemGap),
            child: money
                ? SensitiveText(
                    value,
                    style: style,
                    textAlign: TextAlign.end,
                    softWrap: true,
                  )
                : Text(value, style: style, textAlign: TextAlign.end),
          ),
        ],
      );
    }

    final delta = item.delta;
    return Table(
      columnWidths: const {0: FlexColumnWidth(1), 1: FlexColumnWidth(1.7)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        if (item.moved && !item.differentCurrency && delta == null) ...[
          line(L10n.t('activityOldCategory'), _category(item.row.before!)),
          line(
            L10n.t('activityNewCategory'),
            _category(item.row.after!),
            primary: true,
          ),
        ] else if (before != null &&
            after != null &&
            delta == null &&
            !item.differentCurrency &&
            before.institutionId != after.institutionId) ...[
          line(
            L10n.t('activityBefore'),
            Institution.label(before.institutionId),
          ),
          line(
            L10n.t('activityAfter'),
            Institution.label(after.institutionId),
            primary: true,
          ),
        ] else if (before != null &&
            after != null &&
            delta == null &&
            !item.differentCurrency &&
            before.name != after.name) ...[
          line(L10n.t('activityBefore'), _assetName(item.row.before!)),
          line(
            L10n.t('activityAfter'),
            _assetName(item.row.after!),
            primary: true,
          ),
        ] else ...[
          if (item.differentCurrency)
            line(
              "${L10n.t('activityBefore')} · ${before!.currency}",
              item.amount(before),
              money: true,
            ),
          line(
            item.totalLabel,
            item.amount(item.asset),
            primary: true,
            money: true,
          ),
          if (delta != null)
            line(L10n.t('activityChange'), delta, accent: true, money: true),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _ActivityDisplay(record);
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppLayout.listItemGap,
      children: [
        _ActivityIdentity(item),
        Text(item.time, style: TextStyles.caption),
      ],
    );
    return Material(
      shape: RoundedRectangleBorder(
        side: AppBorders.side(),
        borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      ),
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            spacing: 4,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final scaler = MediaQuery.textScalerOf(context);
                    final amounts = [
                      item.amount(item.asset),
                      if (item.before != null) item.amount(item.before!),
                      if (item.delta != null) item.delta!,
                    ];
                    double amountWidth = 0;
                    for (final amount in amounts) {
                      final painter = TextPainter(
                        text: TextSpan(
                          text: amount,
                          style: TextStyles.body13Bold,
                        ),
                        textDirection: Directionality.of(context),
                        textScaler: scaler,
                      )..layout();
                      if (painter.width > amountWidth) {
                        amountWidth = painter.width;
                      }
                      painter.dispose();
                    }
                    if (box.maxWidth < scaler.scale(290) ||
                        amountWidth > box.maxWidth * .46 * 1.7 / 2.7) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [identity, _summary(item)],
                      );
                    }
                    return Row(
                      spacing: 8,
                      children: [
                        Expanded(child: identity),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .46,
                          ),
                          child: _summary(item),
                        ),
                      ],
                    );
                  },
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
