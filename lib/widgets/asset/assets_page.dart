import 'institution_picker.dart' show InstitutionIcon;
import 'wallet_bank_cards.dart';
import '../../services/privacy_service.dart';
import '../common/app_filter_dropdown.dart';

import '../common/form_sheet.dart';
import '../common/dialog_utils.dart';
import '../../config/institution.dart';
import 'reminder_page.dart';
import '../common/demo_scope.dart';
import '../common/portfolio_panes.dart';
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

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/gestures.dart' show Drag;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';
import '../../services/icloud_storage.dart';
import '../../services/app_review.dart';
import '../../models/asset_account.dart';
import '../../models/asset_category.dart';

import '../../utils/currency_util.dart';
import '../../utils/center_toast.dart';
import '../../utils/asset_calculator.dart';

import '../../config/app_config.dart';
import '../common/app_colors.dart';
import '../../services/asset_data_manager.dart';
import '../../services/exchange_rate_service.dart';
import '../common/empty_state_widget.dart';
import '../common/confirm_delete_dialog.dart';
import '../common/app_ui.dart';

import 'asset_header.dart';
import 'asset_style.dart';
import 'asset_dialogs.dart';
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
  final int stockCount;
  final Future<void> Function()? onRefreshValuation;
  final String currency;
  final VoidCallback? onHeaderChanged;

  const AssetsPage({
    super.key,
    this.onRefreshValuation,
    this.stockCount = 0,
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
  Map<String, String> _display = {};
  void _changeWallet(VoidCallback update) => setState(update);
  List<AssetBase> _assets = [];
  bool _isLoading = false;
  bool _hasLoaded = false;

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _walletRevision.value++;
    });
  }

  final _movementFormKey = GlobalKey();
  Timer? _autoRenewTimer;
  Future<void>? _refreshInFlight;
  List<AssetCategory> _categories = AssetCategory.builtIns;
  int _assetRevealRequest = 0;

  bool get _usesExchangeRates => _assets.any(
    (a) =>
        ExchangeRateService.requiresExchangeRate(a.currency, widget.currency) &&
        AssetCalculator.getAssetValue(a, a.currency) != 0,
  );

  double get _totalAssets =>
      AssetCalculator.calculateTotalAssets(_assets, 0, widget.currency);

  void _syncWalletSelection() {
    if (_accountFilter != null &&
        !_assets.any((a) => WalletAccount.keyOf(a) == _accountFilter)) {
      _accountFilter = null;
    }
    if (_expandedAccount != null &&
        !_assets.any((a) => WalletAccount.keyOf(a) == _expandedAccount)) {
      _resetExpansion();
    }
    _notifyWallet();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_demo == null) {
      IcloudStorage.dataRevision.addListener(_reloadAfterRecovery);
    }
    if (_demo == null) _readDisplay();
    _load();
  }

  void _reloadAfterRecovery() {
    if (_demo == null) _readDisplay();
    _load();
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
      unawaited(_load());
    } else {
      if (_assets.any((asset) => asset is TimeDeposit)) setState(() {});
      _scheduleAutoRenewals();
    }
  }

  Object? _lastLoadError;

  Future<void>? _loadInFlight;
  Future<void> _load({bool showOverlay = true}) {
    final active = _loadInFlight;
    if (active != null) return active;
    late final Future<void> future;
    future = _performLoad(showOverlay: showOverlay).whenComplete(() {
      if (identical(_loadInFlight, future)) _loadInFlight = null;
    });
    _loadInFlight = future;
    return future;
  }

  Future<void> _performLoad({bool showOverlay = true}) async {
    if (showOverlay) setState(() => _isLoading = true);
    var renewalFailed = false;
    Object? renewalError;
    try {
      late (List<AssetBase>, List<AssetCategory>) state;
      try {
        state = await _loadCategories();
      } catch (error) {
        renewalError = error;
        renewalFailed = true;
        state = await _loadCategories(renewDeposits: false);
      }
      if (!mounted) return;
      final (assets, categories) = state;
      setState(() {
        _assets = assets;
        _hasLoaded = true;
        _categories = categories;
        _syncWalletSelection();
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

  Future<bool> _canAddAsset(AssetType type, String categoryId) async {
    if (_isLoading) return false;
    if (_demo != null ||
        ProService.instance.access.canAddAsset(
          _assets,
          type,
          categoryId: categoryId,
        )) {
      return true;
    }
    return ensurePro(
      context,
      reason: _assets.any((a) => a.categoryKey == categoryId)
          ? ProReason.assetRecordLimit
          : ProReason.assetTypeLimit,
    );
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
        _assets = saved;
        _syncWalletSelection();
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
      await showAppBottomSheet<void>(
        context: context,
        builder: (sheetContext) => AssetMovementSheet(
          initialAsset: asset,
          assets: _assets,
          assetName: _movementLabel,
          onSave: _saveMovement,
          onClose: () => Navigator.pop(sheetContext),
        ),
      );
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
        actions: _accountActions(
          asset,
          wide,
          () => Navigator.pop(sheetContext),
        ),
        onClose: () => Navigator.pop(sheetContext),
      ),
    );
  }

  Widget? _detailsPane() {
    final asset = _assets
        .where((asset) => asset.id == _inlineDetailsId)
        .firstOrNull;
    if (asset == null) {
      return null;
    }
    return AssetDetails(
      asset: asset,
      name: _assetInfo(asset).$1,
      embedded: true,
      actions: _accountActions(
        asset,
        true,
        () => setState(() => _inlineDetailsId = null),
      ),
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
      await (_demo?.saveAssets(updated) ??
          IcloudStorage.saveAssets(updated, requireSuccess: true));
      final saved = await _readAssets(renewDeposits: false);
      if (!mounted) return false;
      final previousAssets = _assets;
      setState(() {
        _assets = saved;
        _syncWalletSelection();
      });
      if (saved.length <= previousAssets.length) {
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
    if (!mounted ||
        !await _canAddAsset(asset.type, asset.categoryKey) ||
        !mounted) {
      return false;
    }
    final saved = await _persistAssets([..._assets, asset]);
    if (saved && mounted) await _prioritizeAddedAsset(asset);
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
    AssetCategory category,
  ) async {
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
    final updated = [
      for (final item in _assets)
        if (item.id == asset.id) category.moveAsset(item) else item,
    ];
    if (await _persistAssets(updated) && mounted) {
      CenterToast.saved(context, message: AssetConfig.toastSaved);
    }
  }

  WalletBankCards get _bankCards =>
      WalletBankCards(_assets, _display, (key, alias, digits) async {
        if (!mounted) return;
        await _saveDisplay({
          ..._display,
          if (alias.isNotEmpty) 'alias.$key': alias,
          if (digits.isNotEmpty) 'digits.$key': digits,
        });
      });

  String _movementLabel(AssetBase asset) {
    final name = _assetInfo(asset).$1;
    if (asset.institutionId == null) return name;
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
    if (!_hasLoaded) await _load();
    if (!mounted || request != _assetRevealRequest) return;
    final asset = _assets.where((item) => item.id == id).firstOrNull;
    if (asset == null) {
      CenterToast.error(context, L10n.t('analysisUnavailable'));
      return;
    }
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
          entries: _assets.length + widget.stockCount,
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
    });
    await _saveCategories(_categories);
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
      await _saveCategories(_categories);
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
    });
    await _saveCategories(_categories);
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
            final wide = PortfolioPanes.fits(context, box, minWidth: 780);
            final allGroups = _groupedAccounts();
            final groups = _accountFilter == null
                ? allGroups
                : {
                    for (final entry in allGroups.entries)
                      entry.key: entry.value
                          .where((a) => a.id == _accountFilter)
                          .toList(),
                  };
            final selected = wide ? _activeAccount(groups) : null;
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
                    usesExchangeRates: _usesExchangeRates,
                    deposits: _assets.whereType<TimeDeposit>().toList(),
                    totalAssets: _totalAssets,
                    currency: widget.currency,
                  ),
                ),
                if (_assets.isNotEmpty)
                  SliverToBoxAdapter(child: _walletFilterBar(allGroups)),
                if (_assets.isEmpty)
                  SliverToBoxAdapter(
                    child: EmptyAccountHeader(
                      L10n.t("cryptoAll"),
                      history: _walletHistory(),
                    ),
                  ),
                if (_assets.isEmpty)
                  SliverEmptyState(
                    bottomInset: FloatingBottomBar.contentInset(context),
                    child: EmptyAddAction(
                      label: L10n.t('titleAddAsset'),
                      onAdd: showAddAssetPicker,
                      child: EmptyStateWidget(
                        icon: Icons.account_balance_wallet_outlined,
                        title: AssetConfig.emptyTitle,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  )
                else ...[
                  ..._walletGroups(wide, groups, selected?.id),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      key: const ValueKey('portfolio-content-inset'),
                      height: FloatingBottomBar.contentInset(context),
                    ),
                  ),
                ],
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

  Future<void> onAddAsset(AssetType type, {String? categoryId}) async {
    final id = categoryId ?? type.name;
    if (!await _canAddAsset(type, id) || !mounted) return;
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
}
