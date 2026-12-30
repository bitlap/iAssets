part of 'assets_page.dart';

extension _WalletAccountView on AssetsPageState {
  AssetCategory? _categoryFor(AssetBase a) =>
      _categories.where((c) => c.id == a.categoryKey).firstOrNull;
  String _categoryName(AssetBase a) {
    final c = _categoryFor(a);
    return c == null
        ? AssetConfig.labelForType(a.type)
        : AssetConfig.labelForCategory(c);
  }

  String _accountName(WalletAccount account) =>
      Institution.find(account.institutionId)?.displayName ??
      _assetInfo(account.first).$1;

  void _openAccount(WalletAccount account, bool wide) {
    if (wide) {
      _changeWallet(() {
        _inlineDetailsId = null;
        _selectedAccount = account.id;
      });
      return;
    }
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (page) => ValueListenableBuilder<int>(
          valueListenable: _walletRevision,
          builder: (context, revision, _) {
            final current = WalletAccount.group(_assets)
                .where((a) => a.id == account.id)
                .firstOrNull;
            if (current == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (page.mounted && ModalRoute.of(page)?.isCurrent == true) {
                  Navigator.pop(page);
                }
              });
              return const SizedBox.shrink();
            }
            return Scaffold(
              appBar: AppBar(
                actions: [_faceButton(current)],
                title: Text(
                  L10n.t('walletDetails'),
                  style: TextStyles.appBarTitle,
                ),
              ),
              body: SafeArea(child: _accountBody(current, false)),
            );
          },
        ),
      ),
    );
  }

  WalletAccount? _activeAccount(Map<WalletGroup, List<WalletAccount>> groups) {
    final accounts = groups.values.expand((items) => items);
    return accounts.where((a) => a.id == _selectedAccount).firstOrNull ??
        accounts.firstOrNull;
  }

  Widget _accountButton(
    String key,
    String tooltip,
    IconData icon,
    VoidCallback action,
  ) => SizedBox.square(
    dimension: 44,
    child: IconButton(
      key: ValueKey(key),
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      // The chevron occupies less of its icon box than the palette.
      iconSize: icon == Icons.keyboard_arrow_up ? 30 : 20,
      icon: Icon(icon, color: AppColors.accent),
      onPressed: action,
    ),
  );

  Widget _faceButton(WalletAccount account) => _accountButton(
    'walletFace',
    L10n.t('walletFace'),
    Icons.palette_outlined,
    () => _selectFace(account),
  );

  String _maturityLabel(TimeDeposit deposit) {
    final date = DateFormat.yMd(L10n.intlLocale).format(deposit.endDate);
    return DateUtils.dateOnly(deposit.endDate)
            .isAfter(DateUtils.dateOnly(DateTime.now()))
        ? AssetConfig.depositMaturityDate.replaceAll('{date}', date)
        : '${AssetConfig.expired} · $date';
  }

  List<Widget> _memberRows(WalletAccount account, bool wide) {
    final key = 'members.${account.id}';
    final members = _ordered(key, account.assets, (a) => a.id);
    return [
      for (final (index, asset) in members.indexed)
        _WalletDrop<_MemberDrag>(
          key: ValueKey('member-drop-${asset.id}'),
          accepts: (drag) =>
              drag.accountId == account.id && drag.id != asset.id,
          onDrop: (drag) {
            final ids = members.map((a) => a.id).toList();
            if (!ids.remove(drag.id)) return;
            ids.insert(index, drag.id);
            _updateDisplay(key, jsonEncode(ids));
          },
          child: _WalletDrag<_MemberDrag>(
            data: (accountId: account.id, id: asset.id),
            enabled: members.length > 1 && _inlineMovement == null,
            preview: () => _memberRow(asset, null),
            child: _memberRow(asset, () => _openAssetDetails(asset, wide)),
          ),
        ),
    ];
  }

  Widget _memberRow(AssetBase asset, VoidCallback? onTap) {
    final (name, value, _) = _assetInfo(asset);
    final category = _categoryFor(asset);
    final label = _categoryName(asset);
    return WalletRow(
      key: onTap == null ? null : ValueKey('wallet-member-${asset.id}'),
      title: name,
      subtitle: [
        if (name != label && !name.startsWith('$label · ')) label,
        if (asset is TimeDeposit) ...[
          _maturityLabel(asset),
          if (asset.autoRenew) AssetConfig.depositAutoRenew,
        ],
      ].join(' · '),
      icon: category == null
          ? Icons.account_balance_wallet_outlined
          : assetCategoryIcon(category),
      amount: CurrencyUtil.formatMoney(value, asset.currency),
      onTap: onTap,
    );
  }

  Future<void> _selectFace(WalletAccount account) async {
    final id = account.id;
    final allowDigits = WalletGroup.of(account.first) != WalletGroup.other;
    var selected = _customFace(id);
    var alias = _display['alias.$id'] ?? '';
    var digits = allowDigits ? _display['digits.$id'] ?? '' : '';
    final cards = _bankCards;
    bool duplicate() =>
        cards?.conflicts(account.institutionId, id, alias, digits) ?? false;
    final saved = await showAppBottomSheet<bool>(
      context: context,
      builder: (sheet) {
        return StatefulBuilder(
          builder: (context, redraw) => AppFormSheet(
            title: L10n.t('walletFace'),
            onClose: () => Navigator.pop(sheet),
            child: AppSheetBody(
              footer: confirmButton(
                onTap:
                    !duplicate() &&
                        (digits.isEmpty || validWalletDigits(digits))
                    ? () => Navigator.pop(sheet, true)
                    : null,
                text: AppConfig.btnSave,
                bgColor: AppColors.primaryButton,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  _walletCard(
                    account,
                    previewAlias: alias.trim(),
                    previewDigits: digits,
                    previewFace:
                        selected ?? WalletFace.forId(account.institutionId),
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 4,
                    children: [
                      for (final f in WalletFace.values)
                        IconButton(
                          tooltip: "${L10n.t('walletCards')} · ${f.index + 1}",
                          onPressed: () => redraw(() => selected = f),
                          icon: CircleAvatar(
                            radius: 14,
                            backgroundColor: Color(f.end),
                            child: f == selected
                                ? Icon(
                                    Icons.check,
                                    color: f == WalletFace.silver
                                        ? Colors.black
                                        : Colors.white,
                                    size: 17,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                  TextButton(
                    onPressed: selected == null
                        ? null
                        : () => redraw(() => selected = null),
                    child: Text(L10n.t('marketHoursReset')),
                  ),
                  WalletLabelFields(
                    allowDigits: allowDigits,
                    alias: alias,
                    digits: digits,
                    hint: _accountName(account),
                    duplicate: duplicate(),
                    onAlias: (name) => redraw(() => alias = name),
                    onDigits: (suffix) => redraw(() => digits = suffix),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || saved != true) return;
    final next = {..._display};
    void setValue(String key, String value) {
      if (value.isEmpty) {
        next.remove('$key.$id');
      } else {
        next['$key.$id'] = value;
      }
    }

    setValue('face', selected?.name ?? '');
    setValue('alias', alias.trim());
    setValue('digits', digits);
    await _saveDisplay(next);
  }

  Widget _accountBody(WalletAccount account, bool wide) {
    return ListView(
      primary: !wide,
      key: ValueKey('account-${account.id}'),
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        wide ? FloatingBottomBar.contentInset(context) : 24,
      ),
      children: [
        if (wide)
          Row(
            children: [
              Expanded(
                child: Text(
                  L10n.t('walletDetails'),
                  style: TextStyles.sectionTitle,
                ),
              ),
              _faceButton(account),
            ],
          ),
        _walletCard(account),
        ..._accountContents(account, wide),
      ],
    );
  }

  List<Widget> _accountContents(
    WalletAccount account,
    bool wide, {
    VoidCallback? collapse,
  }) => [
    if (collapse == null) const SizedBox(height: 16),
    Row(
      children: [
        Expanded(
          child: Text(L10n.t('walletAssets'), style: TextStyles.sectionTitle),
        ),
        if (collapse != null) ...[
          _faceButton(account),
          _accountButton(
            'wallet-collapse',
            L10n.t('profitCollapse'),
            Icons.keyboard_arrow_up,
            collapse,
          ),
        ],
      ],
    ),
    const SizedBox(height: 8),
    ..._memberRows(account, wide),
    const SizedBox(height: 8),
    AssetActivityPage(
      key: ValueKey('recent-${account.id}'),
      account: account,
      inlineAssets: _assets,
      walletDisplay: _display,
      recent: true,
    ),
  ];
}
