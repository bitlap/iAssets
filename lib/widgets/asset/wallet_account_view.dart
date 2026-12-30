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

  Widget _faceButton(WalletAccount account) => IconButton(
    key: const ValueKey('walletFace'),
    tooltip: L10n.t('walletFace'),
    icon: Icon(Icons.palette_outlined, color: AppColors.accent),
    onPressed: () => _selectFace(account),
  );

  String _maturityLabel(TimeDeposit deposit) {
    final date = DateFormat.yMd(L10n.intlLocale).format(deposit.endDate);
    return DateUtils.dateOnly(deposit.endDate)
            .isAfter(DateUtils.dateOnly(DateTime.now()))
        ? AssetConfig.depositMaturityDate.replaceAll('{date}', date)
        : '${AssetConfig.expired} · $date';
  }

  Widget _memberRow(AssetBase asset, VoidCallback onTap) {
    final (name, value, _) = _assetInfo(asset);
    final category = _categoryFor(asset);
    final label = _categoryName(asset);
    return WalletRow(
      key: ValueKey('wallet-member-${asset.id}'),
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
    final result = await showAppBottomSheet<({WalletFace? face})>(
      context: context,
      builder: (sheet) {
        var selected = _customFace(account.id);
        return StatefulBuilder(
          builder: (context, redraw) => AppFormSheet(
            title: L10n.t('walletFace'),
            onClose: () => Navigator.pop(sheet),
            child: AppSheetBody(
              footer: confirmButton(
                onTap: () => Navigator.pop(sheet, (face: selected)),
                text: AppConfig.btnSave,
                bgColor: AppColors.primaryButton,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  _walletCard(
                    account,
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
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || result == null) return;
    await _updateDisplay('face.${account.id}', result.face?.name);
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
          IconButton(
            key: const ValueKey('wallet-collapse'),
            tooltip: L10n.t('profitCollapse'),
            onPressed: collapse,
            icon: const Icon(Icons.keyboard_arrow_up),
          ),
        ],
      ],
    ),
    const SizedBox(height: 8),
    for (final asset in account.assets)
      _memberRow(asset, () => _openAssetDetails(asset, wide)),
    const SizedBox(height: 8),
    AssetActivityPage(
      key: ValueKey('recent-${account.id}'),
      account: account,
      inlineAssets: _assets,
      recent: true,
    ),
  ];
}
