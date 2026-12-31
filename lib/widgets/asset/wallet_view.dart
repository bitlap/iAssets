part of 'assets_page.dart';

extension _WalletView on AssetsPageState {
  Future<void> _readDisplay() async {
    final previous = _display;
    final prefs = await SettingsService.walletPreferences();
    if (mounted && identical(previous, _display)) {
      _changeWallet(() => _display = prefs);
    }
  }

  Future<void> _clearRemovedAccountLabels(List<AssetBase> previous) async {
    final removed = previous.map(WalletAccount.keyOf).toSet()
      ..removeAll(_assets.map(WalletAccount.keyOf));
    if (removed.isEmpty) return;
    final next = {..._display};
    for (final id in removed) {
      next.remove('alias.$id');
      next.remove('digits.$id');
    }
    if (next.length != _display.length) await _saveDisplay(next);
  }

  Future<void> _prioritizeAddedAsset(AssetBase asset) async {
    final id = WalletAccount.keyOf(asset);
    if (_accountFilter != null && _accountFilter != id) {
      _changeWallet(() {
        _accountFilter = null;
        _resetExpansion();
      });
    }
    final group = WalletGroup.of(asset);
    final accounts = _groupedAccounts()[group]!;
    final account = accounts.where((a) => a.id == id).firstOrNull;
    if (account == null || !account.assets.any((a) => a.id == asset.id)) return;

    final key = 'members.$id';
    final members = _ordered(key, account.assets, (a) => a.id);
    String promoted(String first, Iterable<String> ids) =>
        jsonEncode([first, ...ids.where((value) => value != first)]);
    await _saveDisplay({
      ..._display,
      'items.${group.name}': promoted(id, accounts.map((a) => a.id)),
      key: promoted(asset.id, members.map((a) => a.id)),
    });
  }

  Future<void> _updateDisplay(String key, String? value) {
    final next = {..._display}..remove(key);
    if (value != null) next[key] = value;
    return _saveDisplay(next);
  }

  Future<void> _saveDisplay(Map<String, String> next) async {
    final before = _display;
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

  Widget _walletFilterBar(Map<WalletGroup, List<WalletAccount>> groups) {
    final accounts = groups.values.expand((items) => items).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        16,
        AppLayout.portfolioControlGap,
        16,
        0,
      ),
      child: ValueListenableBuilder<bool>(
        valueListenable: PrivacyService.instance.hideAmounts,
        builder: (context, _, _) {
          final labels = <String>[];
          final counts = <String, int>{};
          for (final account in accounts) {
            final name = _accountName(account);
            final label = [
              name,
              ...walletIdentifiers(
                _display,
                account.id,
              ).where((v) => v != name),
            ].join(' · ');
            labels.add(label);
            counts[label] = (counts[label] ?? 0) + 1;
          }
          final filter = AppFilterDropdown<String>(
            accountAccent: AssetStyle.deposit,
            key: const ValueKey('wallet-account-filter'),
            value: _accountFilter,
            items: [
              DropdownMenuItem(value: null, child: Text(L10n.t('cryptoAll'))),
              for (final (index, account) in accounts.indexed)
                DropdownMenuItem(
                  value: account.id,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppLayout.sectionGap,
                    children: [
                      if (Institution.find(account.institutionId)
                          case final item?)
                        InstitutionIcon(item, size: 20),
                      Flexible(
                        child: Text(
                          counts[labels[index]] == 1
                              ? labels[index]
                              : '${labels[index]} · ${index + 1}',
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            onChanged: (id) {
              if (_accountFilter == id || _inlineMovement != null) return;
              _changeWallet(() {
                _resetExpansion();
                _inlineDetailsId = null;
                _accountFilter = id;
                _selectedAccount = id;
              });
            },
          );
          if (_inlineMovement == null) return filter;
          return ExcludeFocus(
            child: IgnorePointer(child: Opacity(opacity: .5, child: filter)),
          );
        },
      ),
    );
  }

  Widget _walletToolbar() => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(
      16,
      AppLayout.sectionGap,
      AppLayout.portfolioActionInset,
      0,
    ),
    child: WalletSectionHeading(L10n.t('cryptoAll'), actions: _walletActions()),
  );

  void _showAllActivity() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            AssetActivityPage(allAccounts: true, walletDisplay: _display),
      ),
    );
  }

  List<Widget> _walletActions() => [
    portfolioActionButton(
      key: const ValueKey('wallet-view'),
      tooltip: L10n.t(_list ? 'walletCards' : 'walletList'),
      icon: _list ? Icons.style_outlined : Icons.format_list_bulleted,
      onPressed: () {
        _resetExpansion();
        _updateDisplay('view', _list ? 'cards' : 'list');
      },
    ),
    portfolioActionButton(
      key: const ValueKey('wallet-all-activity'),
      tooltip: L10n.t('walletAllActivity'),
      icon: Icons.history,
      onPressed: _showAllActivity,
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
              padding: const EdgeInsetsDirectional.fromSTEB(
                16,
                0,
                AppLayout.portfolioActionInset,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _WalletDrag<WalletGroup>(
                      key: ValueKey('wallet-group-${group.name}'),
                      data: group,
                      preview: () => Container(
                        alignment: AlignmentDirectional.centerStart,
                        padding: const EdgeInsetsDirectional.only(start: 12),
                        constraints: const BoxConstraints(
                          minHeight: AppLayout.portfolioActionHeight,
                        ),
                        color: AppColors.surfaceOverlay,
                        child: Text(
                          L10n.t(group.label),
                          style: TextStyles.sectionTitle,
                        ),
                      ),
                      enabled: visible.length > 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppLayout.portfolioActionHeight,
                        ),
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
                  if (group == visible.first) ..._walletActions(),
                ],
              ),
            ),
          ),
        ),
      );
      slivers.add(
        SliverPadding(
          key: ValueKey('wallet-stack-${group.name}'),
          padding: const EdgeInsets.symmetric(horizontal: 16),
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
                preview: () => _walletCard(
                  asset,
                  list: _list,
                  last: expanded || index == items.length - 1,
                  roundBottom: true,
                ),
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
    String? previewAlias,
    String? previewDigits,
    VoidCallback? onTap,
  }) {
    final (:currency, balance: value) = a.valuation(widget.currency);
    final categories = a.assets.map(_categoryName).toSet();
    final alias = previewAlias ?? _display['alias.${a.id}'] ?? '';
    final name = _accountName(a);
    final digits = previewDigits ?? _display['digits.${a.id}'] ?? '';
    final numbers = NumberFormat.decimalPattern(L10n.intlLocale);
    return WalletCard(
      key: ValueKey('wallet-${a.first.id}'),
      asset: a.first,
      currency: currency,
      assetCountLabel: AssetConfig.assetCountLabel.replaceAll(
        '{count}',
        numbers.format(a.assets.length),
      ),
      name: alias.isEmpty || alias == name ? name : '$name · $alias',
      lastFour:
          WalletGroup.of(a.first) != WalletGroup.other &&
              validWalletDigits(digits)
          ? digits
          : '',
      amount: value.isFinite
          ? CurrencyUtil.formatMoney(value, currency)
          : L10n.t('exchangeRateCannotValue'),
      categoryLabel: categories.join(' · '),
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
typedef _MemberDrag = ({String accountId, String id});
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
    required this.preview,
    required this.enabled,
  });
  final T data;
  final Widget Function() preview;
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
    return LayoutBuilder(
      builder: (context, box) => LongPressDraggable<T>(
        data: widget.data,
        maxSimultaneousDrags: 1,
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
        feedback: SizedBox(
          width: box.maxWidth,
          child: Builder(
            builder: (context) {
              final radius = BorderRadius.circular(AppLayout.cardRadius);
              return TweenAnimationBuilder<double>(
                key: const ValueKey('wallet-drag-feedback'),
                tween: Tween(begin: 0, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                builder: (_, t, child) => Transform.translate(
                  offset: Offset(0, -10 * t),
                  child: Transform.scale(scale: 1 - .035 * t, child: child),
                ),
                child: Material(
                  color: Colors.transparent,
                  elevation: 8,
                  borderRadius: radius,
                  clipBehavior: Clip.antiAlias,
                  child: widget.preview(),
                ),
              );
            },
          ),
        ),
        childWhenDragging: Opacity(opacity: .28, child: widget.child),
        child: widget.child,
      ),
    );
  }
}
