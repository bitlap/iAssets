import 'wallet_bank_cards.dart';
import '../../services/privacy_service.dart';
import '../common/app_filter_dropdown.dart';

import '../common/record_card_frame.dart';
import '../common/form_sheet.dart';
import '../common/dialog_utils.dart';
import '../common/app_popup_menu.dart';
import '../../config/institution.dart';
import 'reminder_page.dart';
import '../../models/stock_model.dart';
import '../../utils/deposit_income.dart';
import '../common/demo_scope.dart';
import '../common/portfolio_panes.dart';
import '../../services/serde/reliable_asset_store.dart';
import '../common/portfolio_section_heading.dart';
import '../common/app_tap_surface.dart';
import '../common/sliver_empty_state.dart';
import '../common/floating_bottom_bar.dart';
import '../../services/settings_service.dart';
import '../common/app_option_tile.dart';
import '../common/action_sheet.dart';
import 'asset_activity_page.dart';
import 'asset_movement_sheet.dart';
import 'asset_details.dart';

import '../../models/asset_movement.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/rendering.dart'
    show RenderSliverMultiBoxAdaptor, RenderAbstractViewport;
import 'package:flutter/gestures.dart' show Drag;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';
import '../../services/icloud_storage.dart';
import '../../services/app_review.dart';
import '../../models/asset_account.dart';
import '../../models/asset_category.dart';
import '../../models/asset_flat_item.dart';
import '../../utils/currency_util.dart';
import '../../utils/center_toast.dart';
import '../../utils/asset_calculator.dart';
import '../../utils/asset_reorder_util.dart';
import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../../services/asset_data_manager.dart';
import '../../services/exchange_rate_service.dart';
import '../common/empty_state_widget.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/app_ui.dart';
import 'asset_card.dart';
import 'asset_header.dart';
import 'asset_dialogs.dart';
import 'asset_style.dart';
import '../common/sensitive_text.dart';
import 'asset_category_sheet.dart';
import '../../services/pro_service.dart';
import '../pro/pro_page.dart';

import '../common/detail_panel.dart';
import 'wallet_card.dart';
import 'wallet_row.dart';
import 'wallet_section_heading.dart';
import 'wallet_account.dart';

part 'wallet_view.dart';
part 'wallet_fold.dart';
part 'wallet_account_view.dart';

class AssetsPage extends StatefulWidget {
  final bool wallet;
  final List<StockModel> stocks;
  final ValueChanged<int>? onViewTab;
  final double stockTotalValue;
  final bool stockUsesExchangeRates;
  final double cryptoTotalValue;
  final bool cryptoIncomplete;
  final DateTime? cryptoUpdatedAt;
  final DateTime? stockUpdatedAt;
  final Future<void> Function()? onRefreshValuation;
  final String currency;
  final VoidCallback? onHeaderChanged;

  const AssetsPage({
    super.key,
    this.wallet = false,
    required this.stockTotalValue,
    this.stocks = const [],
    this.onViewTab,
    this.stockUsesExchangeRates = false,
    this.cryptoTotalValue = 0,
    this.cryptoIncomplete = false,
    this.cryptoUpdatedAt,
    this.stockUpdatedAt,
    this.onRefreshValuation,
    required this.currency,
    this.onHeaderChanged,
  });

  @override
  State<AssetsPage> createState() => AssetsPageState();
}

class AssetsPageState extends State<AssetsPage> with WidgetsBindingObserver {
  late final _demo = DemoScope.read(context);
  late final _loadCategories =
      _demo?.loadCategoryState ?? AssetDataManager.loadCategoryState;
  late final _saveCategories =
      _demo?.saveCategoryState ?? AssetDataManager.saveCategoryState;
  late final _readAssets = _demo?.loadAssets ?? IcloudStorage.loadAssets;
  Future<void> _writeAssets(List<AssetBase> assets, {AssetSnapshot? base}) =>
      _demo?.saveAssets(assets) ??
      AssetDataManager.saveAssets(assets, requireSuccess: true, base: base);
  Map<String, String> _display = {};
  void _changeWallet(VoidCallback update) => setState(update);
  List<AssetBase> _assets = [];
  bool _isLoading = false;
  bool _hasLoaded = false;
  AssetSnapshot? _storageBase;
  bool _rolloverOpen = false;
  bool _assetDialogOpen = false;
  AssetBase? _inlineMovement;
  String? _inlineDetailsId;
  String? _accountFilter;
  String? _selectedAccount;
  String? _expandedAccount;
  double? _beforeExpansion;
  String? _revealExpanded;
  final _walletRevision = ValueNotifier<int>(0);
  void _notifyWallet() {
    if (!widget.wallet) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _walletRevision.value++;
    });
  }

  final _movementFormKey = GlobalKey();
  Timer? _autoRenewTimer;
  Future<void>? _refreshInFlight;
  // 本地资产没有行情接口；只展示估值所用外部数据的请求时间。
  DateTime? get _lastRefreshTime {
    final times = [
      if (!widget.wallet) widget.stockUpdatedAt,
      if (!widget.wallet) widget.cryptoUpdatedAt,
      ExchangeRateService().lastUpdatedAt,
    ].whereType<DateTime>().toList()..sort();
    return times.isEmpty ? null : times.first;
  }

  final Set<String> _expandedCategories = {};
  List<AssetCategory> _categories = AssetCategory.builtIns;
  List<String> _sectionOrder = AssetType.values
      .map((type) => type.name)
      .toList();
  List<AssetFlatItem> _flatItems = [];
  final _assetListKey = GlobalKey();
  int _assetRevealRequest = 0;

  bool get _usesExchangeRates =>
      (!widget.wallet && widget.stockUsesExchangeRates) ||
      (!widget.wallet &&
          widget.cryptoTotalValue != 0 &&
          widget.currency != 'USD') ||
      _assets.any(
        (a) =>
            ExchangeRateService.requiresExchangeRate(
              a.currency,
              widget.currency,
            ) &&
            AssetCalculator.getAssetValue(a, a.currency) != 0,
      );

  double get _totalAssets => AssetCalculator.calculateTotalAssets(
    _assets,
    widget.wallet ? 0 : widget.stockTotalValue,
    widget.currency,
    cryptoTotalValue: widget.wallet ? 0 : widget.cryptoTotalValue,
  );
  String get headerSubtitle => _buildSubtitle();

  Map<AssetType, double> _totalByType(String currency) =>
      AssetCalculator.getTotalByType(_assets, currency);

  Map<String, double> _totalByCategory(String currency) {
    final totals = <String, double>{};
    for (final asset in _assets) {
      totals.update(
        asset.categoryKey,
        (value) => value + AssetCalculator.getAssetValue(asset, currency),
        ifAbsent: () => AssetCalculator.getAssetValue(asset, currency),
      );
    }
    return totals;
  }

  void _rebuildFlatItems() {
    if (_accountFilter != null &&
        !_assets.any((a) => WalletAccount.keyOf(a) == _accountFilter)) {
      _accountFilter = null;
    }
    if (_expandedAccount != null &&
        !_assets.any((a) => WalletAccount.keyOf(a) == _expandedAccount)) {
      _resetExpansion();
    }
    _notifyWallet();
    _flatItems = AssetDataManager.buildCategoryFlatItems(
      _assets,
      _categories,
      _sectionOrder,
      _expandedCategories,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_demo == null) {
      IcloudStorage.dataRevision.addListener(_reloadAfterRecovery);
    }
    if (widget.wallet && _demo == null) _readDisplay();
    _load();
  }

  void _reloadAfterRecovery() {
    if (widget.wallet && _demo == null) _readDisplay();
    _load(preserveExpansion: true);
  }

  @override
  void dispose() {
    IcloudStorage.dataRevision.removeListener(_reloadAfterRecovery);
    _walletRevision.dispose();
    _autoRenewTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkAutoRenewals();
  }

  void _scheduleAutoRenewals() {
    _autoRenewTimer?.cancel();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    DateTime? next;
    for (final td in _assets.whereType<TimeDeposit>()) {
      // 未开启转存也需要在起存、跨日与到期时刷新收益展示。
      final end = td.endDate;
      if (!td.autoRenew && !end.isAfter(now)) continue;
      final start = DateUtils.dateOnly(td.startDate);
      final check = !end.isAfter(now)
          ? end
          : start.isAfter(now)
          ? start
          : tomorrow;
      if (next == null || check.isBefore(next)) next = check;
    }
    if (next == null) return;
    final delay = next.difference(now);
    _autoRenewTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      _checkAutoRenewals,
    );
  }

  void _checkAutoRenewals() {
    if (!mounted) return;
    if (_isLoading || _assetDialogOpen || _rolloverOpen) {
      _autoRenewTimer?.cancel();
      _autoRenewTimer = Timer(const Duration(minutes: 1), _checkAutoRenewals);
      return;
    }
    final now = DateTime.now();
    if (_assets.whereType<TimeDeposit>().any(
      (td) => td.autoRenew && !td.endDate.isAfter(now),
    )) {
      unawaited(_load(preserveExpansion: true));
    } else {
      if (_assets.any((asset) => asset is TimeDeposit)) setState(() {});
      _scheduleAutoRenewals();
    }
  }

  Object? _lastLoadError;

  Future<void>? _loadInFlight;
  Future<void> _load({
    bool showOverlay = true,
    bool preserveExpansion = false,
  }) {
    final active = _loadInFlight;
    if (active != null) return active;
    late final Future<void> future;
    future =
        _performLoad(
          showOverlay: showOverlay,
          preserveExpansion: preserveExpansion,
        ).whenComplete(() {
          if (identical(_loadInFlight, future)) _loadInFlight = null;
        });
    _loadInFlight = future;
    return future;
  }

  Future<void> _performLoad({
    bool showOverlay = true,
    bool preserveExpansion = false,
  }) async {
    if (showOverlay) setState(() => _isLoading = true);
    var renewalFailed = false;
    Object? renewalError;
    try {
      late (List<AssetBase>, List<AssetCategory>, List<String>) state;
      try {
        state = await _loadCategories();
      } catch (error) {
        renewalError = error;
        renewalFailed = true;
        state = await _loadCategories(renewDeposits: false);
      }
      if (!mounted) return;
      final (assets, categories, order) = state;
      setState(() {
        _storageBase = IcloudStorage.assetSnapshotFor(assets);
        _assets = assets;
        _hasLoaded = true;
        _categories = categories;
        if (!preserveExpansion) _expandedCategories.clear();
        _sectionOrder = order;
        _rebuildFlatItems();
      });
      widget.onHeaderChanged?.call();
      if (!renewalFailed) _scheduleAutoRenewals();
    } catch (error) {
      renewalError = error;
      renewalFailed = true;
      debugPrint('[资产] 读取失败: ${error.runtimeType}');
    } finally {
      _lastLoadError = renewalFailed
          ? (renewalError ?? StateError('renewal'))
          : null;
      if (mounted && (showOverlay || !_hasLoaded)) {
        setState(() => _isLoading = false);
      }
    }
    if (mounted && renewalFailed) {
      _autoRenewTimer?.cancel();
      CenterToast.failure(
        context,
        renewalError ?? StateError('renewal'),
        message: AssetConfig.assetSaveFailed,
      );
    }
  }

  Future<void> _refreshAssets() async {
    if (_refreshInFlight != null) return _refreshInFlight!;
    final future = Future.wait([
      _load(showOverlay: false),
      if (widget.onRefreshValuation != null) widget.onRefreshValuation!(),
    ]);
    setState(() {
      _refreshInFlight = future;
    });
    try {
      await future;
      if (mounted && _lastLoadError == null) {
        CenterToast.success(context, L10n.t('operationCompleted'));
      }
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      if (mounted) setState(() => _refreshInFlight = null);
    }
  }

  Future<void> _save() async {
    await _writeAssets(_assets, base: _storageBase);
    final saved = await _readAssets();
    if (mounted) {
      setState(() {
        _storageBase = IcloudStorage.assetSnapshotFor(saved);
        _assets = saved;
        _rebuildFlatItems();
      });
    }
    _scheduleAutoRenewals();
    widget.onHeaderChanged?.call();
  }

  bool _canAddAsset(AssetType type, String categoryId) {
    if (_isLoading) return false;
    if (_demo != null ||
        ProService.instance.access.canAddAsset(
          _assets,
          type,
          categoryId: categoryId,
        )) {
      return true;
    }
    showProPage(
      context,
      reason: _assets.any((a) => a.categoryKey == categoryId)
          ? ProReason.assetRecordLimit
          : ProReason.assetTypeLimit,
    );
    return false;
  }

  Future<void> _saveMovement(AssetMovement movement) async {
    if (_isLoading) throw AssetMovementProblem.unavailable;
    setState(() => _isLoading = true);
    try {
      final saved =
          await (_demo?.recordAssetMovement ??
              IcloudStorage.recordAssetMovement)(movement);
      if (!mounted) return;
      setState(() {
        _storageBase = IcloudStorage.assetSnapshotFor(saved);
        _assets = saved;
        _rebuildFlatItems();
      });
      _scheduleAutoRenewals();
      widget.onHeaderChanged?.call();
      CenterToast.saved(context);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _openMovement(AssetBase asset, bool wide) async {
    if (_isLoading || _assetDialogOpen || _inlineMovement != null) return;
    if (wide) {
      setState(() {
        _inlineDetailsId = null;
        _inlineMovement = asset;
      });
      return;
    }
    _assetDialogOpen = true;
    try {
      var saved = false;
      final completed = await showAppBottomSheet<bool>(
        context: context,
        builder: (sheetContext) => AssetMovementSheet(
          initialAsset: asset,
          assets: _assets,
          assetName: _movementLabel,
          onSave: (movement) async {
            await _saveMovement(movement);
            saved = true;
          },
          onClose: () => Navigator.pop(sheetContext, saved),
        ),
      );
      if (completed == true && mounted && !widget.wallet) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => AssetActivityPage(walletDisplay: _display),
          ),
        );
      }
    } finally {
      _assetDialogOpen = false;
    }
  }

  void _openAssetDetails(AssetBase asset, bool wide) {
    if (_inlineMovement != null) return;
    if (wide) {
      setState(() => _inlineDetailsId = asset.id);
      return;
    }
    showAppBottomSheet<void>(
      context: context,
      builder: (sheetContext) => AssetDetails(
        asset: asset,
        name: _assetInfo(asset).$1,

        actions: widget.wallet
            ? _accountActions(asset, wide, () => Navigator.pop(sheetContext))
            : null,
        onClose: () => Navigator.pop(sheetContext),
      ),
    );
  }

  Widget? _detailsPane() {
    final asset = _assets
        .where((asset) => asset.id == _inlineDetailsId)
        .firstOrNull;
    if (asset == null || (!widget.wallet && !AssetDetails.supports(asset))) {
      return null;
    }
    return AssetDetails(
      asset: asset,
      name: _assetInfo(asset).$1,
      embedded: true,

      actions: widget.wallet
          ? _accountActions(
              asset,
              true,
              () => setState(() => _inlineDetailsId = null),
            )
          : null,
      onClose: () => setState(() => _inlineDetailsId = null),
    );
  }

  Widget? _movementPane() {
    final asset = _inlineMovement;
    if (asset == null) return null;
    return AssetMovementSheet(
      key: _movementFormKey,
      initialAsset: asset,
      assets: _assets,
      assetName: _movementLabel,
      onSave: _saveMovement,
      onClose: () => setState(() => _inlineMovement = null),
      embedded: true,
    );
  }

  Future<bool> _persistAssets(List<AssetBase> updated) async {
    setState(() => _isLoading = true);
    try {
      await _writeAssets(updated);
      final saved = await _readAssets(renewDeposits: false);
      if (!mounted) return false;
      final previousAssets = _assets;
      setState(() {
        _assets = saved;
        for (final asset in saved) {
          if (!_sectionOrder.contains(asset.categoryKey)) {
            _sectionOrder.add(asset.categoryKey);
          }
        }
        _rebuildFlatItems();
      });
      if (widget.wallet && saved.length <= previousAssets.length) {
        await _clearRemovedAccountLabels(previousAssets);
        if (!mounted) return false;
      }
      _scheduleAutoRenewals();
      widget.onHeaderChanged?.call();
      return true;
    } catch (error) {
      if (mounted) {
        CenterToast.failure(
          context,
          error,
          message: AssetConfig.assetSaveFailed,
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<bool> _addAsset(AssetBase asset) async {
    if (!mounted || !_canAddAsset(asset.type, asset.categoryKey)) return false;
    final saved = await _persistAssets([..._assets, asset]);
    if (saved && mounted && widget.wallet) await _prioritizeAddedAsset(asset);
    return saved;
  }

  Future<bool> _updateAsset(String id, AssetBase asset) async {
    if (!mounted || _isLoading) return false;
    final idx = _assets.indexWhere((a) => a.id == id);
    if (idx == -1) return false;
    asset.categoryId = _assets[idx].categoryId;
    return _persistAssets(List<AssetBase>.of(_assets)..[idx] = asset);
  }

  Future<void> _deleteAsset(String id) async {
    if (!mounted) return;
    final idx = _assets.indexWhere((a) => a.id == id);
    if (idx == -1) return;
    final name = _assets[idx].name;
    final updated = List<AssetBase>.of(_assets)..removeAt(idx);
    if (!await _persistAssets(updated)) return;
    if (mounted) {
      CenterToast.success(
        context,
        AssetConfig.toastDeleted.replaceAll('{name}', name),
      );
    }
  }

  List<AssetCategory> _moveDestinations(AssetBase asset) => _categories
      .where(
        (category) =>
            category.id != asset.categoryKey && category.accepts(asset.type),
      )
      .toList();

  Future<void> _onChangeCategory(AssetBase asset) async {
    if (_isLoading) return;
    final destinations = _moveDestinations(asset);
    if (destinations.isEmpty) {
      CenterToast.warning(context, AssetConfig.toastCrossSection);
      return;
    }
    final target = await showAppBottomSheet<AssetCategory>(
      context: context,
      builder: (sheetContext) => AppActionSheet(
        title: AssetConfig.categoryMove,
        child: AppOptionList(
          children: [
            for (var i = 0; i < destinations.length; i++)
              appOptionTile(
                key: ValueKey('move_category_${destinations[i].id}'),
                leading: Icon(
                  assetCategoryIcon(destinations[i]),
                  color: assetCategoryColor(destinations[i]),
                ),
                title: Text(AssetConfig.labelForCategory(destinations[i])),
                onTap: () => Navigator.pop(sheetContext, destinations[i]),
              ),
          ],
        ),
      ),
    );
    if (!mounted || target == null) return;
    await _moveAssetToCategory(asset, target);
  }

  Future<void> _moveAssetToCategory(
    AssetBase asset,
    AssetCategory category, {
    int? position,
  }) async {
    if (!mounted || _isLoading) return;
    if (!_categories.any((item) => item.id == category.id) ||
        !category.accepts(asset.type)) {
      CenterToast.warning(context, AssetConfig.toastCrossSection);
      return;
    }
    if (asset.categoryKey == category.id) return;
    final remaining = _assets.where((item) => item.id != asset.id).toList();
    if (_demo == null &&
        !ProService.instance.access.canAddAsset(
          remaining,
          asset.type,
          categoryId: category.id,
        )) {
      if (mounted) {
        showProPage(
          context,
          reason: remaining.any((item) => item.categoryKey == category.id)
              ? ProReason.assetRecordLimit
              : ProReason.assetTypeLimit,
        );
      }
      return;
    }
    final moved = category.moveAsset(asset);
    final updated = List<AssetBase>.of(remaining);
    final targetAssets = updated
        .where((a) => a.categoryKey == category.id)
        .toList();
    final targetPosition = (position ?? targetAssets.length).clamp(
      0,
      targetAssets.length,
    );
    final insertAt = targetPosition < targetAssets.length
        ? updated.indexOf(targetAssets[targetPosition])
        : targetAssets.isEmpty
        ? updated.length
        : updated.indexOf(targetAssets.last) + 1;
    updated.insert(insertAt, moved);
    setState(() => _isLoading = true);
    try {
      await _writeAssets(updated);
      final saved = await _readAssets(renewDeposits: false);
      if (!mounted) return;
      setState(() {
        _assets = saved;
        _rebuildFlatItems();
      });
      _scheduleAutoRenewals();
      widget.onHeaderChanged?.call();
      CenterToast.saved(context, message: AssetConfig.toastSaved);
    } catch (error) {
      if (mounted) {
        CenterToast.failure(
          context,
          error,
          message: AssetConfig.assetSaveFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _onFlatReorder(int oldIndex, int newIndex) async {
    if (_isLoading) return;
    try {
      final item = _flatItems[oldIndex];

      if (item is SectionHeader) {
        if (newIndex < _flatItems.length - 1) {
          final targetIdx = newIndex < oldIndex ? newIndex : newIndex + 1;
          if (_flatItems[targetIdx] is AssetCardItem) {
            if (mounted) {
              CenterToast.warning(
                context,
                StockConfig.dragBetweenCategoriesHint,
              );
            }
            return;
          }
        }
        final order = reorderCategorySectionOrder(
          _sectionOrder,
          _flatItems,
          item.categoryId,
          oldIndex,
          newIndex,
        );
        if (identical(order, _sectionOrder)) return;
        setState(() => _sectionOrder = order);
      } else if (item is AssetCardItem) {
        final categoryId = item.asset.categoryKey;
        final categoryAssetsLen = _assets
            .where((asset) => asset.categoryKey == categoryId)
            .length;

        final (sectionStart, sectionEnd) = findCategorySectionRange(
          _flatItems,
          categoryId,
        );
        if (sectionStart < 0) return;

        int adjEnd = sectionEnd;
        if (oldIndex < sectionStart) {
          adjEnd--;
        } else if (oldIndex < sectionEnd) {
          adjEnd--;
        }
        if (newIndex <= sectionStart || newIndex > adjEnd) {
          // 目标下标以移除被拖动卡片后的列表为准。
          final remainingItems = List<AssetFlatItem>.of(_flatItems)
            ..removeAt(oldIndex);
          String? targetId;
          for (var i = 0; i < newIndex && i < remainingItems.length; i++) {
            final entry = remainingItems[i];
            if (entry is SectionHeader) targetId = entry.categoryId;
          }
          final targets = _categories.where(
            (category) => category.id == targetId,
          );
          if (targets.isEmpty) {
            CenterToast.warning(context, AssetConfig.toastCrossSection);
          } else {
            final target = targets.first;
            await _moveAssetToCategory(
              item.asset,
              target,
              position: computeSameCategoryCount(
                _flatItems,
                target.id,
                oldIndex,
                newIndex,
              ),
            );
          }
          return;
        }
        if (categoryAssetsLen <= 1) return;

        final sameCategoryCount = computeSameCategoryCount(
          _flatItems,
          categoryId,
          oldIndex,
          newIndex,
        );
        final newAssets = reorderCategoryAssets(
          _assets,
          item.asset,
          categoryId,
          sameCategoryCount,
        );
        setState(() => _assets = newAssets);
      } else {
        return;
      }

      _rebuildFlatItems();
      await _saveSectionOrder();
      await _save();
      if (mounted) CenterToast.saved(context);
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
      _rebuildFlatItems();
    }
  }

  Future<void> _saveSectionOrder() async {
    await _saveCategories(_categories, _sectionOrder);
  }

  void _toggleSection(String categoryId) {
    setState(() {
      if (_expandedCategories.contains(categoryId)) {
        _expandedCategories.remove(categoryId);
      } else {
        _expandedCategories.add(categoryId);
      }
    });
    _rebuildFlatItems();
  }

  WalletBankCards? get _bankCards => !widget.wallet
      ? null
      : WalletBankCards(_assets, _display, (key, alias, digits) async {
          if (!mounted) return;
          await _saveDisplay({
            ..._display,
            if (alias.isNotEmpty) 'alias.$key': alias,
            if (digits.isNotEmpty) 'digits.$key': digits,
          });
        });

  String _movementLabel(AssetBase asset) {
    final name = _assetInfo(asset).$1;
    if (!widget.wallet || asset.institutionId == null) return name;
    return [
      name,
      Institution.label(asset.institutionId),
      ...walletIdentifiers(_display, WalletAccount.keyOf(asset)),
    ].join(' · ');
  }

  // 弹窗

  void _onAddCash(String categoryId) => _openDialog<CashAccount>(
    showCashAssetDialog(
      context,
      defaultCurrency: widget.currency,
      assetCount: _assets.length,
      recent: Institution.recent(_assets),
      cards: _bankCards,
      onSave: (r) => _addDialogAsset(r, categoryId),
    ),
  );

  void _onEditCash(CashAccount cash) => _openDialog<CashAccount>(
    showCashAssetDialog(
      context,
      cash: cash,
      defaultCurrency: widget.currency,
      assetCount: _assets.length,
      recent: Institution.recent(_assets),
      cards: _bankCards,
      onSave: (r) => _updateAsset(cash.id, r),
    ),
  );

  void _onAddTD(String categoryId) => _openDialog<TimeDeposit>(
    showTimeDepositDialog(
      context,
      defaultCurrency: widget.currency,
      assetCount: _assets.length,
      recent: Institution.recent(_assets),
      cards: _bankCards,
      onSave: (r) => _addDialogAsset(r, categoryId),
    ),
  );

  Future<void> revealAsset(String id) async {
    final request = ++_assetRevealRequest;
    if (!_hasLoaded) await _load(preserveExpansion: true);
    if (!mounted || request != _assetRevealRequest) return;
    final asset = _assets.where((item) => item.id == id).firstOrNull;
    if (asset == null) {
      CenterToast.error(context, L10n.t('analysisUnavailable'));
      return;
    }
    if (widget.wallet) {
      final account = WalletAccount.keyOf(asset);
      setState(() {
        if (_accountFilter != account) _accountFilter = null;
        _resetExpansion();
        _selectedAccount = account;
      });
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || request != _assetRevealRequest) return;
      final current = _assets.where((item) => item.id == id).firstOrNull;
      if (current == null) return;
      final wide = PortfolioPanes.fits(
        context,
        BoxConstraints.tight(context.size!),
        minWidth: 780,
      );
      _openAssetDetails(current, wide);
      return;
    }
    setState(() {
      _expandedCategories.add(asset.categoryKey);
      _rebuildFlatItems();
    });

    // 懒加载列表只为可见内容构建卡片。先滚到目标附近，再精确对齐。
    while (mounted && request == _assetRevealRequest) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || request != _assetRevealRequest) return;
      final index = _flatItems.indexWhere(
        (item) => item is AssetCardItem && item.asset.id == id,
      );
      final anchor = _assetListKey.currentContext;
      if (index < 0 || anchor == null || !anchor.mounted) return;
      final sliver = anchor.findRenderObject();
      if (sliver is! RenderSliverMultiBoxAdaptor) return;
      final scrollable = Scrollable.of(anchor, axis: Axis.vertical);
      final position = scrollable.position;
      final first = sliver.firstChild;
      for (var child = first; child != null; child = sliver.childAfter(child)) {
        if (sliver.indexOf(child) == index) {
          await position.ensureVisible(child, alignment: .25);
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted || !anchor.mounted || request != _assetRevealRequest) {
            return;
          }
          final current = _assets.where((item) => item.id == id).firstOrNull;
          if (current != null && AssetDetails.supports(current)) {
            final wide =
                anchor
                    .findAncestorWidgetOfExactType<PortfolioPanes>()
                    ?.history !=
                null;
            _openAssetDetails(current, wide);
          }
          return;
        }
      }
      final offset = first == null
          ? sliver.constraints.precedingScrollExtent
          : position.pixels +
                (index < sliver.indexOf(first) ? -1 : 1) *
                    position.viewportDimension *
                    .8;
      final target = offset.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((position.pixels - target).abs() < .5) return;
      position.jumpTo(target);
    }
  }

  void _onEditTD(TimeDeposit td) => _openDialog<TimeDeposit>(
    showTimeDepositDialog(
      context,
      td: td,
      defaultCurrency: widget.currency,
      assetCount: _assets.length,
      recent: Institution.recent(_assets),
      cards: _bankCards,
      onSave: (r) => _updateAsset(td.id, r),
    ),
  );

  Future<void> _onRolloverTD(TimeDeposit deposit) async {
    if (_rolloverOpen || _isLoading) return;
    _rolloverOpen = true;
    try {
      final result = await showTimeDepositDialog(
        context,
        td: deposit,
        rollover: true,
        defaultCurrency: deposit.currency,
        assetCount: _assets.length,
        recent: Institution.recent(_assets),
        cards: _bankCards,
        onSave: (updated) => _updateAsset(deposit.id, updated),
      );
      if (mounted && result != null) {
        CenterToast.saved(context, message: AssetConfig.toastSaved);
      }
    } finally {
      _rolloverOpen = false;
      if (mounted && _isLoading) setState(() => _isLoading = false);
    }
  }

  void _onAddWP(String categoryId) => _openDialog<WealthProduct>(
    showWealthProductDialog(
      context,
      defaultCurrency: widget.currency,
      assetCount: _assets.length,
      recent: Institution.recent(_assets),
      cards: _bankCards,
      onSave: (r) => _addDialogAsset(r, categoryId),
    ),
  );

  void _onEditWP(WealthProduct wp) => _openDialog<WealthProduct>(
    showWealthProductDialog(
      context,
      wp: wp,
      defaultCurrency: widget.currency,
      assetCount: _assets.length,
      recent: Institution.recent(_assets),
      cards: _bankCards,
      onSave: (r) => _updateAsset(wp.id, r),
    ),
  );

  void _onAddCurrent(String categoryId) => _openDialog<CurrentAccount>(
    showCurrentAssetDialog(
      context,
      defaultCurrency: widget.currency,
      assetCount: _assets.length,
      recent: Institution.recent(_assets),
      cards: _bankCards,
      onSave: (r) => _addDialogAsset(r, categoryId),
    ),
  );

  void _onEditCurrent(CurrentAccount account) => _openDialog<CurrentAccount>(
    showCurrentAssetDialog(
      context,
      account: account,
      defaultCurrency: widget.currency,
      assetCount: _assets.length,
      recent: Institution.recent(_assets),
      cards: _bankCards,
      onSave: (r) => _updateAsset(account.id, r),
    ),
  );

  void _onAddProvidentFund(String categoryId) =>
      _openDialog<ProvidentFundAccount>(
        showProvidentFundAssetDialog(
          context,
          defaultCurrency: widget.currency,
          assetCount: _assets.length,
          recent: Institution.recent(_assets),
          cards: _bankCards,
          onSave: (r) => _addDialogAsset(r, categoryId),
        ),
      );

  void _onEditProvidentFund(ProvidentFundAccount account) =>
      _openDialog<ProvidentFundAccount>(
        showProvidentFundAssetDialog(
          context,
          account: account,
          defaultCurrency: widget.currency,
          assetCount: _assets.length,
          recent: Institution.recent(_assets),
          cards: _bankCards,
          onSave: (r) => _updateAsset(account.id, r),
        ),
      );

  Future<bool> _addDialogAsset(AssetBase asset, String categoryId) {
    asset.categoryId = categoryId;
    return _addAsset(asset);
  }

  void _openDialog<T extends AssetBase>(Future<T?> dialog) async {
    _assetDialogOpen = true;
    try {
      final result = await dialog;
      if (result != null && mounted) {
        CenterToast.saved(context, message: AssetConfig.toastSaved);
        AppReview.instance.afterSave(
          context,
          entries: _assets.length + widget.stocks.length,
        );
      }
    } finally {
      _assetDialogOpen = false;
      if (mounted) _checkAutoRenewals();
    }
  }

  Future<void> showAddCash() async {
    await _loadInFlight;
    if (!mounted) return;
    if (_lastLoadError != null) {
      CenterToast.failure(context, _lastLoadError!);
      return;
    }
    onAddAsset(AssetType.cash);
  }

  Future<void> showAddAssetPicker() async {
    await _loadInFlight;
    if (!mounted) return;
    if (_lastLoadError != null) {
      CenterToast.failure(context, _lastLoadError!);
      return;
    }
    if (_isLoading) return;
    final category = await showAssetCategorySheet(
      context,
      categories: _categories,
      usedCategoryIds: _assets.map((asset) => asset.categoryKey).toSet(),
      onCreate: _createCategory,
      onRename: _renameCategory,
      onDelete: _deleteCategory,
    );
    if (category != null && mounted) {
      onAddAsset(category.calculationType, categoryId: category.id);
    }
  }

  Future<bool> _createCategory(AssetCategory category) async {
    if (_categories.any((item) => item.id == category.id)) {
      // 仅适用于中国大陆的内置分类仍保留在存储中，以兼容已有账户。
      // 在其他地区的设备上选择中国大陆模板时，仍可打开添加资产表单，
      // 无需重复创建该分类。
      return category.id == AssetType.providentFund.name &&
          !_assets.any((asset) => asset.categoryKey == category.id);
    }
    if (_categories.any(
      (item) =>
          AssetConfig.labelForCategory(item).toLowerCase() ==
          AssetConfig.labelForCategory(category).toLowerCase(),
    )) {
      return false;
    }
    setState(() {
      _categories.add(category);
      _sectionOrder.add(category.id);
    });
    await _saveSectionOrder();
    if (mounted) CenterToast.saved(context);
    return true;
  }

  Future<bool> _renameCategory(AssetCategory category, String name) async {
    if (category.isBuiltIn) return false;
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        _categories.any(
          (item) =>
              item.id != category.id &&
              AssetConfig.labelForCategory(item).toLowerCase() ==
                  trimmed.toLowerCase(),
        )) {
      return false;
    }
    final index = _categories.indexWhere((item) => item.id == category.id);
    if (index < 0) return false;
    setState(() => _categories[index] = category.renamed(trimmed));
    try {
      await _saveSectionOrder();
      if (mounted) CenterToast.saved(context);
      return true;
    } catch (_) {
      // 分类文件可能已保存、日志暂时失败；界面按实际持久化结果恢复。
      if (_demo != null) rethrow;
      final saved = await SettingsService.getAssetCategories();
      final matches = saved.where((item) => item['id'] == category.id);
      final persisted = matches.isEmpty
          ? category
          : AssetCategory.fromJson(matches.first) ?? category;
      if (mounted) {
        setState(() => _categories[index] = persisted);
      }
      rethrow;
    }
  }

  Future<bool> _deleteCategory(AssetCategory category) async {
    if (category.isBuiltIn ||
        _assets.any((asset) => asset.categoryKey == category.id)) {
      return false;
    }
    setState(() {
      _categories.removeWhere((item) => item.id == category.id);
      _sectionOrder.remove(category.id);
      _expandedCategories.remove(category.id);
    });
    await _saveSectionOrder();
    if (mounted) CenterToast.success(context, L10n.t('resultDeleteSuccess'));
    return true;
  }

  // 页面构建

  @override
  Widget build(BuildContext context) {
    if (!_hasLoaded) {
      return PortfolioPanes(
        onRefresh: _refreshAssets,
        reading: _lastLoadError == null || _loadInFlight != null,
        showRefreshStatus: _refreshInFlight != null,
        slivers: [
          SliverEmptyState(
            bottomInset: FloatingBottomBar.contentInset(context),
            child: _lastLoadError != null && _loadInFlight == null
                ? TextButton(
                    onPressed: _load,
                    child: Text(L10n.t('activityRetry')),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      );
    }
    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final wide = PortfolioPanes.fits(
              context,
              box,
              minWidth: widget.wallet ? 780 : 840,
            );
            final allGroups = widget.wallet ? _groupedAccounts() : null;
            final groups = allGroups == null || _accountFilter == null
                ? allGroups
                : {
                    for (final entry in allGroups.entries)
                      entry.key: entry.value
                          .where((a) => a.id == _accountFilter)
                          .toList(),
                  };
            final selected = wide && groups != null
                ? _activeAccount(groups)
                : null;
            final detailPane = _movementPane() ?? _detailsPane();
            if (!wide && detailPane != null) return detailPane;
            return PortfolioPanes(
              onRefresh: _refreshAssets,
              showRefreshStatus: _refreshInFlight != null,
              history: wide
                  ? detailPane ??
                        (selected != null
                            ? _accountBody(selected, true)
                            : AssetActivityPage(
                                inlineAssets: _assets,
                                walletDisplay: _display,
                              ))
                  : null,
              slivers: [
                SliverToBoxAdapter(
                  child: AssetHeader(
                    wallet: widget.wallet,
                    usesExchangeRates: _usesExchangeRates,
                    assets: _assets,
                    stocks: widget.wallet ? const [] : widget.stocks,
                    onViewTab: widget.onViewTab,
                    onViewAsset: (asset) => revealAsset(asset.id),
                    deposits: _assets.whereType<TimeDeposit>().toList(),
                    totalAssets: _totalAssets,
                    stockTotalValue: widget.wallet ? 0 : widget.stockTotalValue,
                    cryptoTotalValue: widget.wallet
                        ? 0
                        : widget.cryptoTotalValue,
                    cryptoIncomplete: !widget.wallet && widget.cryptoIncomplete,
                    cryptoUpdatedAt: widget.cryptoUpdatedAt,
                    currency: widget.currency,
                    totalsByType: widget.wallet
                        ? const {}
                        : _totalByType(widget.currency),
                    categories: _categories,
                    totalsByCategory: widget.wallet
                        ? const {}
                        : _totalByCategory(widget.currency),
                  ),
                ),
                if (allGroups != null && _assets.isNotEmpty)
                  SliverToBoxAdapter(child: _walletFilterBar(allGroups)),
                if (widget.wallet && _assets.isEmpty)
                  SliverToBoxAdapter(child: _walletToolbar(wide)),
                if (!widget.wallet)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        AppLayout.sectionGap,
                        16,
                        0,
                      ),
                      child: PortfolioSectionHeading(
                        key: const ValueKey('asset-list-heading'),
                        title: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: L10n.t('assetListTitle')),
                              TextSpan(
                                text: ' (${_assets.length})',
                                style: TextStyles.body13.copyWith(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                          style: TextStyles.sectionTitle.copyWith(fontSize: 18),
                        ),
                        action: wide
                            ? null
                            : PortfolioHistoryButton(
                                key: const ValueKey('asset-activity'),
                                label: L10n.t('activityTitle'),
                                fontSize: 18,
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => AssetActivityPage(
                                      walletDisplay: _display,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                if (widget.wallet ? _assets.isEmpty : _flatItems.isEmpty)
                  SliverEmptyState(
                    bottomInset: FloatingBottomBar.contentInset(context),
                    child: EmptyStateWidget(
                      icon: Icons.account_balance_wallet_outlined,
                      title: AssetConfig.emptyTitle,
                    ),
                  )
                else if (groups != null)
                  ..._walletGroups(wide, groups, selected?.id)
                else
                  SliverReorderableList(
                    key: _assetListKey,
                    itemCount: _flatItems.length,
                    onReorderItem: _onFlatReorder,
                    itemBuilder: (context, index) {
                      final item = _flatItems[index];
                      return switch (item) {
                        SectionHeader(:final categoryId, :final expanded) =>
                          _buildSectionHeader(categoryId, expanded, index),
                        AssetCardItem(:final asset) => _buildAssetCardItem(
                          asset,
                          index,
                          wide: wide,
                        ),
                      };
                    },
                  ),
                if (_flatItems.isNotEmpty)
                  SliverToBoxAdapter(
                    child: SizedBox(
                      key: const ValueKey('portfolio-content-inset'),
                      height: FloatingBottomBar.contentInset(context),
                    ),
                  ),
              ],
            );
          },
        ),
        if (_isLoading && _loadInFlight == null)
          Container(
            color: Colors.black26,
            alignment: Alignment.center,
            child: CircularProgressIndicator(color: AppColors.accent),
          ),
      ],
    );
  }

  // 分类标题

  Widget _buildSectionHeader(String categoryId, bool expanded, int index) {
    final category = _categories.firstWhere((item) => item.id == categoryId);
    final count = _assets
        .where((asset) => asset.categoryKey == categoryId)
        .length;
    final total = _totalByCategory(widget.currency)[categoryId] ?? 0;
    final label = AssetConfig.labelForCategory(category);
    return ReorderableDelayedDragStartListener(
      key: ValueKey('section_$categoryId'),
      index: index,
      child: Padding(
        // 首行已有完整触控高度，其余分类沿用列表项间距。
        padding: EdgeInsetsDirectional.fromSTEB(
          16,
          index == 0 ? 0 : AppLayout.listItemGap,
          16,
          0,
        ),
        child: AppTapSurface(
          scaleOnPress: false,
          minimumSize: const Size.square(44),
          onTap: () => _toggleSection(categoryId),
          child: RecordCardFrame(
            bottomGap: 0,
            accent: assetCategoryColor(category),
            logo: Icon(
              assetCategoryIcon(category),
              size: 21,
              color: assetCategoryColor(category),
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final title = Text(
                  '$label ($count)',
                  style: RecordCardFrame.titleStyle,
                );
                final amount = SensitiveText(
                  CurrencyUtil.formatMoney(
                    total,
                    widget.currency,
                    compact: true,
                  ),
                  style: RecordCardFrame.summaryStyle(AppColors.textPrimary),
                  textAlign: TextAlign.end,
                  fitWidth: true,
                );
                final stacked =
                    box.maxWidth < 222 ||
                    MediaQuery.textScalerOf(context).scale(14) > 18;
                return Row(
                  spacing: AppLayout.listItemGap,
                  children: [
                    Expanded(
                      child: stacked
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: AppLayout.listItemGap,
                              children: [title, amount],
                            )
                          : Row(
                              spacing: RecordCardFrame.columnGap,
                              children: [
                                Expanded(child: title),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: box.maxWidth * .48,
                                  ),
                                  child: amount,
                                ),
                              ],
                            ),
                    ),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 18,
                      color: AppColors.textTertiary,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // 资产条目

  Widget _buildAssetCardItem(AssetBase asset, int index, {required bool wide}) {
    return ReorderableDelayedDragStartListener(
      key: ValueKey('asset_${asset.id}'),
      index: index,
      child: Dismissible(
        key: ValueKey('del_${asset.id}'),
        direction: DismissDirection.endToStart,
        background: const AppDeleteBackground(
          radius: 12,
          margin: EdgeInsets.fromLTRB(16, AppLayout.listItemGap, 16, 0),
        ),
        confirmDismiss: (_) async {
          if (_isLoading || !await _confirmDelete(asset) || !mounted) {
            return false;
          }
          // 保存成功后才移除卡片；保存失败时保留卡片，允许重试。
          await _deleteAsset(asset.id);
          return false;
        },
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, AppLayout.listItemGap, 16, 0),
          child: _buildAssetCard(asset, wide: wide),
        ),
      ),
    );
  }

  Future<bool> _confirmDelete(AssetBase asset) async {
    final name = asset.name.isNotEmpty
        ? asset.name
        : AssetConfig.defaultNameFallback;
    return ConfirmDeleteDialog.show(
      context,
      title: AppConfig.btnConfirm,
      content: AssetConfig.deleteConfirm.replaceAll('{name}', name),
    );
  }

  (String, double, VoidCallback) _assetInfo(AssetBase asset) => switch (asset) {
    CashAccount cash => (
      cash.name.isNotEmpty
          ? cash.name
          : AssetConfig.defaultNameCash.replaceAll('{currency}', cash.currency),
      cash.balance,
      () => _onEditCash(cash),
    ),
    TimeDeposit td => (
      td.name.isNotEmpty ? td.name : AssetConfig.defaultNameTD,
      td.totalValue,
      () => _onEditTD(td),
    ),
    WealthProduct wp => (
      wp.name.isNotEmpty ? wp.name : AssetConfig.defaultNameWP,
      wp.totalValue,
      () => _onEditWP(wp),
    ),
    CurrentAccount account => (
      account.name.isNotEmpty
          ? account.name
          : AssetConfig.defaultNameCurrent.replaceAll(
              '{currency}',
              account.currency,
            ),
      account.balance,
      () => _onEditCurrent(account),
    ),
    ProvidentFundAccount account => (
      account.name.isNotEmpty
          ? account.name
          : AssetConfig.defaultNameProvidentFund.replaceAll(
              '{currency}',
              account.currency,
            ),
      account.balance,
      () => _onEditProvidentFund(account),
    ),
  };

  List<(IconData, String, VoidCallback)> _assetActions(
    AssetBase asset,
    VoidCallback edit,
  ) => <(IconData, String, VoidCallback)>[
    (Icons.edit_outlined, L10n.t('assetEdit'), edit),
    if (_moveDestinations(asset).isNotEmpty)
      (
        Icons.category_outlined,
        AssetConfig.categoryMove,
        () {
          _onChangeCategory(asset);
        },
      ),
    if (asset is TimeDeposit) ...[
      if (!DateUtils.dateOnly(asset.endDate)
          .isAfter(DateUtils.dateOnly(DateTime.now())))
        (
          Icons.autorenew,
          AssetConfig.depositRollover,
          () => _onRolloverTD(asset),
        ),
      if (_demo == null)
        (
          Icons.notifications_outlined,
          L10n.t('reminderTitle'),
          () {
            showDepositReminder(context, asset);
          },
        ),
    ],
  ];

  Widget _buildAssetCard(AssetBase asset, {required bool wide}) {
    final (name, value, edit) = _assetInfo(asset);
    String? detail;
    Color? detailColor;
    if (asset is TimeDeposit) {
      final daysLeft = DateUtils.dateOnly(asset.endDate)
          .difference(DateUtils.dateOnly(DateTime.now()))
          .inDays;
      final term = daysLeft > 0
          ? AssetConfig.remainingDays(daysLeft)
          : AssetConfig.expired;
      detail =
          '$term\n${AssetConfig.annualRateLabel} ${CurrencyUtil.formatDecimal(asset.annualRate)}%\n${AssetConfig.depositMaturityDate.replaceAll('{date}', DateFormat.yMd(L10n.intlLocale).format(asset.endDate))}${asset.autoRenew ? ' · ${AssetConfig.depositAutoRenew}' : ''}';
      if (daysLeft <= 0) detailColor = AssetStyle.deposit;
    } else if (asset is WealthProduct) {
      detail =
          '${AssetConfig.fieldNav} ${CurrencyUtil.formatPrice(asset.nav)}\n${AssetConfig.fieldShares} ${CurrencyUtil.formatCompact(asset.shares, formatBase: CurrencyUtil.formatQuantity)}';
    }
    final category = _categories.firstWhere(
      (category) => category.id == asset.categoryKey,
      orElse: () => AssetCategory(
        id: asset.categoryKey,
        calculationType: asset.type,
        labelKey: asset.type.name,
      ),
    );
    final actions = _assetActions(asset, edit);
    return AssetCardFrame(
      institution: Institution.find(asset.institutionId),
      // The entire row uses the same long press, including this visual hint.
      leading: SizedBox(
        width: 28,
        height: 50,
        child: Icon(Icons.drag_indicator, size: 20, color: AppColors.iconMuted),
      ),
      categoryColor: assetCategoryColor(category),
      name: name,
      colorSeed: asset.name.trim().isNotEmpty
          ? asset.name
          : '${asset.type.name}:${asset.currency}',
      currency: asset.currency,
      amount: CurrencyUtil.formatMoney(value, asset.currency, compact: true),
      amountCaption:
          asset is TimeDeposit && DepositIncome.active(asset, DateTime.now())
          ? "${L10n.t('depositMonthlyAverage')} ${CurrencyUtil.formatMoney(DepositIncome.monthly(asset), asset.currency)}"
          : null,
      detail: detail,
      detailColor: detailColor,
      detailMaxLines: asset is TimeDeposit ? 3 : 2,
      fitDetailLines: asset is TimeDeposit,
      onTap: AssetDetails.supports(asset) && _inlineMovement == null
          ? () => _openAssetDetails(asset, wide)
          : null,
      selected: _inlineMovement?.id == asset.id || _inlineDetailsId == asset.id,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (AssetMovement.supports(asset))
            Tooltip(
              message: L10n.t('movementTitle'),
              child: AppTapSurface(
                key: ValueKey('asset-movement-${asset.id}'),
                onTap: _isLoading || _inlineMovement != null
                    ? null
                    : () => _openMovement(asset, wide),
                child: Icon(
                  Icons.swap_horiz,
                  size: 19,
                  color: AppColors.accent,
                ),
              ),
            ),
          SizedBox(
            height: 44,
            child: Builder(
              builder: (anchor) => IconButton(
                key: ValueKey('asset-actions-${asset.id}'),
                tooltip: AssetConfig.assetActions,
                style: IconButton.styleFrom(
                  minimumSize: const Size(48, 44),
                  padding: EdgeInsets.zero,
                  backgroundColor: Colors.transparent,
                ),
                icon: Icon(
                  Icons.more_horiz,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
                onPressed: () async {
                  final selected = await showAnchoredPanel<VoidCallback>(
                    context: anchor,
                    withinPane: true,
                    constraints: AppActionSheet.anchoredConstraints,
                    child: AppActionSheet(
                      anchored: true,
                      title: AssetConfig.assetActions,
                      subtitle: name,
                      child: AppOptionList(
                        children: [
                          for (final (icon, label, action) in actions)
                            AppSheetAction(
                              compact: true,
                              icon: icon,
                              title: label,
                              onTap: () => Navigator.of(anchor).pop(action),
                            ),
                        ],
                      ),
                    ),
                  );
                  if (anchor.mounted) selected?.call();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 由底部 + 号按钮调用
  void onAddAsset(AssetType type, {String? categoryId}) {
    final id = categoryId ?? type.name;
    if (!_canAddAsset(type, id)) return;
    switch (type) {
      case AssetType.cash:
        _onAddCash(id);
      case AssetType.timeDeposit:
        _onAddTD(id);
      case AssetType.wealthProduct:
        _onAddWP(id);
      case AssetType.current:
        _onAddCurrent(id);
      case AssetType.providentFund:
        _onAddProvidentFund(id);
    }
  }

  String _buildSubtitle() {
    if (_lastRefreshTime == null) {
      return AssetConfig.assetSubtitleRefresh.replaceAll('{time}', '-');
    }
    return AssetConfig.assetSubtitleRefresh.replaceAll(
      '{time}',
      formatRefreshTime(_lastRefreshTime!),
    );
  }
}
