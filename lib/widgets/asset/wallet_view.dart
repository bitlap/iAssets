part of 'assets_page.dart';

extension _WalletView on AssetsPageState {
  Future<void> _readDisplay() async {
    final previous = _display;
    final prefs = await SettingsService.walletPreferences();
    if (mounted && identical(previous, _display)) {
      _changeWallet(() => _display = prefs);
    }
  }

  Future<void> _updateDisplay(String key, String? value) async {
    final before = _display;
    final next = {...before}..remove(key);
    if (value != null) next[key] = value;
    _changeWallet(() => _display = next);
    _notifyWallet();
    if (_demo != null) return;
    try {
      await SettingsService.saveWalletPreferences(next);
    } catch (error) {
      if (!mounted) return;
      if (identical(next, _display)) {
        _changeWallet(() => _display = before);
        _notifyWallet();
      }
      CenterToast.failure(context, error);
    }
  }

  bool get _list => _display['view'] == 'list';

  Widget _walletToolbar(bool wide) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 12, 0),
    child: Row(
      children: [
        Expanded(
          child: Text(
            _managing ? AssetConfig.categoryManage : L10n.t('assetListTitle'),
            style: TextStyles.sectionTitle,
          ),
        ),
        ..._walletActions(wide),
      ],
    ),
  );

  List<Widget> _walletActions(bool wide) => [
    if (!_managing)
      IconButton(
        key: const ValueKey('wallet-view'),
        tooltip: L10n.t(_list ? 'walletCards' : 'walletList'),
        icon: Icon(
          _list ? Icons.style_outlined : Icons.format_list_bulleted,
          color: AppColors.accent,
        ),
        onPressed: () {
          _resetExpansion();
          _updateDisplay('view', _list ? 'cards' : 'list');
        },
      ),
    IconButton(
      key: const ValueKey('wallet-manage'),
      tooltip: _managing ? StockConfig.tabAsset : AssetConfig.categoryManage,
      icon: Icon(
        _managing ? Icons.done : Icons.category_outlined,
        color: AppColors.accent,
      ),
      onPressed: () => _changeWallet(() {
        _resetExpansion();
        _managing = !_managing;
        _inlineDetailsId = null;
      }),
    ),
    if (!wide && (_managing || _assets.isEmpty))
      IconButton(
        key: const ValueKey('asset-activity'),
        tooltip: L10n.t('activityTitle'),
        icon: Icon(Icons.history, color: AppColors.accent),
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const AssetActivityPage()),
        ),
      ),
  ];

  List<T> _ordered<T>(String key, Iterable<T> source, String Function(T) id) {
    final remaining = {for (final value in source) id(value): value};
    final saved = _display[key];
    if (saved != null) {
      try {
        final ids = jsonDecode(saved);
        if (ids is List) {
          return [
            for (final name in ids)
              if (remaining.remove(name) case final T value) value,
            ...remaining.values,
          ];
        }
      } on FormatException {
        // A damaged display preference must never hide an account.
      }
    }
    return remaining.values.toList();
  }

  Map<WalletGroup, List<WalletAccount>> _groupedAccounts() {
    final order = _ordered('groups', WalletGroup.values, (g) => g.name);
    final groups = {for (final group in order) group: <WalletAccount>[]};
    for (final account in WalletAccount.group(_assets)) {
      groups[WalletGroup.of(account.first)]!.add(account);
    }
    return {
      for (final g in order)
        g: _ordered('items.${g.name}', groups[g]!, (a) => a.id),
    };
  }

  void _resetExpansion() {
    _expandedAccount = null;
    _beforeExpansion = null;
    _revealExpanded = null;
  }

  void _toggleCard(BuildContext row, WalletAccount account) {
    final position = Scrollable.of(row, axis: Axis.vertical).position;
    if (_expandedAccount == account.id) {
      final offset = _beforeExpansion;
      _changeWallet(_resetExpansion);
      if (offset != null) {
        final target = offset.clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
        if (MediaQuery.disableAnimationsOf(row)) {
          position.jumpTo(target);
        } else {
          position.animateTo(
            target,
            duration: _walletDuration,
            curve: _walletSpring,
          );
        }
      }
      return;
    }
    _changeWallet(() {
      _beforeExpansion ??= position.pixels;
      _expandedAccount = account.id;
      _revealExpanded = account.id;
    });
  }

  List<Widget> _walletGroups(
    bool wide,
    Map<WalletGroup, List<WalletAccount>> groups,
    String? selectedId,
  ) {
    final order = groups.keys.toList();
    final visible = order.where((g) => groups[g]!.isNotEmpty).toList();
    void moveGroup(WalletGroup from, WalletGroup to) {
      final next = List.of(order);
      final index = next.indexOf(to);
      next.remove(from);
      next.insert(index, from);
      _updateDisplay('groups', jsonEncode(next.map((g) => g.name).toList()));
    }

    final slivers = <Widget>[];
    for (final group in visible) {
      final key = 'items.${group.name}';
      final items = groups[group]!;
      slivers.add(
        SliverToBoxAdapter(
          key: ValueKey('wallet-heading-${group.name}'),
          child: _WalletDrop<WalletGroup>(
            accepts: (value) => value != group,
            onDrop: (value) => moveGroup(value, group),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: _WalletDrag<WalletGroup>(
                      key: ValueKey('wallet-group-${group.name}'),
                      data: group,
                      label: L10n.t(group.label),
                      enabled: visible.length > 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            L10n.t(group.label),
                            style: TextStyles.sectionTitle,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (group == visible.first) ..._walletActions(wide),
                ],
              ),
            ),
          ),
        ),
      );
      slivers.add(
        SliverPadding(
          key: ValueKey('wallet-stack-${group.name}'),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          sliver: SliverList.builder(
            itemCount: items.length,
            itemBuilder: (row, index) {
              final asset = items[index];
              final inline = !wide && !_list;
              final expanded = inline && _expandedAccount == asset.id;
              final previous = index == 0 ? null : items[index - 1];
              final card = _WalletDrag<_CardDrag>(
                data: (group: group, id: asset.id),
                enabled: items.length > 1 && _inlineMovement == null,
                label: _accountName(asset),
                child: _walletCard(
                  asset,
                  list: _list,
                  selected: selectedId == asset.id,
                  last: expanded || index == items.length - 1,
                  roundBottom:
                      inline &&
                      index + 1 < items.length &&
                      items[index + 1].id == _expandedAccount,
                  previous:
                      expanded ||
                          previous == null ||
                          (inline && previous.id == _expandedAccount)
                      ? null
                      : _face(previous),
                  onTap: _inlineMovement != null
                      ? null
                      : inline
                      ? () => _toggleCard(row, asset)
                      : () => _openAccount(asset, wide),
                ),
              );
              return _WalletDrop<WalletGroup>(
                key: ValueKey('wallet-drag-${asset.id}'),
                accepts: (value) => value != group,
                onDrop: (value) => moveGroup(value, group),
                child: _WalletDrop<_CardDrag>(
                  accepts: (value) =>
                      value.group == group && value.id != asset.id,
                  onDrop: (value) {
                    final next = items.map((a) => a.id).toList();
                    if (!next.remove(value.id)) return;
                    next.insert(index, value.id);
                    _updateDisplay(key, jsonEncode(next));
                  },
                  child: !inline
                      ? card
                      : Builder(
                          builder: (anchor) =>
                              _expandableCard(anchor, asset, card, expanded),
                        ),
                ),
              );
            },
          ),
        ),
      );
    }
    return slivers;
  }

  Widget _expandableCard(
    BuildContext row,
    WalletAccount asset,
    Widget card,
    bool expanded,
  ) {
    return _WalletFold(
      expanded: expanded,
      reveal: _revealExpanded == asset.id,
      onRevealed: () {
        if (_revealExpanded == asset.id) _revealExpanded = null;
      },
      collapse: () => _toggleCard(row, asset),
      card: card,
      details: expanded
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._accountContents(
                  asset,
                  false,
                  collapse: () => _toggleCard(row, asset),
                ),
                const SizedBox(height: 12),
              ],
            )
          : null,
    );
  }

  WalletFace? _customFace(String id) => WalletFace.values
      .where((f) => f.name == _display['face.$id'])
      .firstOrNull;

  WalletFace _face(WalletAccount a) =>
      _customFace(a.id) ?? WalletFace.forId(a.institutionId);

  Widget _walletCard(
    WalletAccount a, {
    bool list = false,
    bool last = true,
    bool roundBottom = false,
    bool selected = false,
    WalletFace? previous,
    WalletFace? previewFace,
    VoidCallback? onTap,
  }) {
    final (:currency, balance: value) = a.valuation(widget.currency);
    final categories = a.assets.map((asset) => asset.categoryKey).toSet();
    final name = _accountName(a);
    final numbers = NumberFormat.decimalPattern(L10n.intlLocale);
    return WalletCard(
      key: ValueKey('wallet-${a.first.id}'),
      asset: a.first,
      currency: currency,
      assetCountLabel: AssetConfig.assetCountLabel.replaceAll(
        '{count}',
        numbers.format(a.assets.length),
      ),
      name: name,
      amount: value.isFinite
          ? CurrencyUtil.formatMoney(value, currency)
          : L10n.t('exchangeRateCannotValue'),
      categoryCountLabel: L10n.t('walletCategoryCount')
          .replaceAll('{count}', numbers.format(categories.length)),
      face: previewFace ?? _face(a),
      previous: previous,
      list: list,
      last: last,
      roundBottom: roundBottom,
      onTap: onTap,
      selected: selected,
    );
  }

  Widget _accountActions(AssetBase a, bool wide, VoidCallback close) =>
      DetailPanel.list(
        child: Material(
          type: MaterialType.transparency,
          child: AppOptionList(
            children: [
              for (final (icon, label, action) in _assetActions(
                a,
                _assetInfo(a).$3,
              ))
                appOptionTile(
                  leading: Icon(icon, color: AppColors.accent),
                  title: Text(label, style: TextStyles.listTileTitle),
                  onTap: () {
                    close();
                    action();
                  },
                ),
              if (AssetMovement.supports(a))
                appOptionTile(
                  leading: Icon(Icons.swap_horiz, color: AppColors.accent),
                  title: Text(
                    L10n.t('movementTitle'),
                    style: TextStyles.listTileTitle,
                  ),
                  onTap: () {
                    close();
                    _openMovement(a, wide);
                  },
                ),
              appOptionTile(
                leading: Icon(Icons.delete_outline, color: AppColors.danger),
                title: Text(
                  AppConfig.btnDelete,
                  style: TextStyles.listTileTitle.copyWith(
                    color: AppColors.danger,
                  ),
                ),
                onTap: () async {
                  close();
                  if (!_isLoading && await _confirmDelete(a) && mounted) {
                    await _deleteAsset(a.id);
                  }
                },
              ),
            ],
          ),
        ),
      );
}

// Different drag types keep group moves separate from account moves.
// Target the row under the finger, even when the last card is much taller.
typedef _CardDrag = ({WalletGroup group, String id});

class _WalletDrop<T extends Object> extends StatelessWidget {
  const _WalletDrop({
    super.key,
    required this.accepts,
    required this.onDrop,
    required this.child,
  });
  final bool Function(T) accepts;
  final ValueChanged<T> onDrop;
  final Widget child;
  @override
  Widget build(BuildContext context) => DragTarget<T>(
    onWillAcceptWithDetails: (details) => accepts(details.data),
    onAcceptWithDetails: (details) => onDrop(details.data),
    builder: (_, candidate, _) => DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: candidate.isEmpty
            ? null
            : Border.all(color: AppColors.accent, width: 2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    ),
  );
}

class _WalletDrag<T extends Object> extends StatefulWidget {
  const _WalletDrag({
    super.key,
    required this.data,
    required this.child,
    required this.label,
    required this.enabled,
  });
  final T data;
  final String label;
  final Widget child;
  final bool enabled;
  @override
  State<_WalletDrag<T>> createState() => _WalletDragState<T>();
}

class _WalletDragState<T extends Object> extends State<_WalletDrag<T>>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => _scroll != null;
  EdgeDraggingAutoScroller? _scroll;
  Rect? _pointer;

  void _scrollAtPointer() {
    if (_pointer case final rect?) _scroll?.startAutoScrollIfNecessary(rect);
  }

  @override
  void dispose() {
    _pointer = null;
    _scroll?.stopAutoScroll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!widget.enabled) return widget.child;
    return LongPressDraggable<T>(
      data: widget.data,
      maxSimultaneousDrags: 1,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      hitTestBehavior: HitTestBehavior.opaque,
      onDragStarted: () {
        _scroll = EdgeDraggingAutoScroller(
          Scrollable.of(context, axis: Axis.vertical),
          velocityScalar: 10,
          onScrollViewScrolled: _scrollAtPointer,
        );
        updateKeepAlive();
      },
      onDragUpdate: (event) {
        _pointer = Rect.fromCenter(
          center: event.globalPosition,
          width: 1,
          height: 140,
        );
        _scrollAtPointer();
      },
      onDragEnd: (_) {
        _scroll?.stopAutoScroll();
        _pointer = null;
        _scroll = null;
        updateKeepAlive();
      },
      feedback: FractionalTranslation(
        translation: const Offset(-.5, -1.2),
        child: Material(
          color: AppColors.surfaceOverlay,
          elevation: 5,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .7,
            ),
            padding: const EdgeInsets.all(14),
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyles.sectionTitle,
            ),
          ),
        ),
      ),
      child: widget.child,
    );
  }
}
