import 'asset/reminder_page.dart';
import 'sync_recovery_page.dart';
import 'dart:async';
import 'common/app_borders.dart';
import 'common/app_tap_surface.dart';
import 'common/app_choice_chip.dart';
import 'common/app_option_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/l10n.dart';
import '../services/pro_service.dart';
import 'pro/pro_page.dart';
import '../utils/currency_util.dart';
import '../services/exchange_rate_service.dart';
import '../utils/center_toast.dart';
import '../services/settings_service.dart';
import '../services/privacy_service.dart';
import '../config/app_config.dart';
import 'common/app_colors.dart';
import 'common/app_theme.dart';
import '../config/sort_options.dart';
import '../widgets/common/app_ui.dart';
import '../models/settings/open_source_lib.dart';
import 'common/app_number_field.dart';
import 'common/settings_expansion_card.dart';
import 'common/exchange_rate_notice.dart';
import 'common/dialog_utils.dart';

/// 全屏设置页面
class SettingsPage extends StatefulWidget {
  final VoidCallback? onGuide;
  final String currentCurrency;
  final FutureOr<void> Function(String) onCurrencyChanged;
  final FutureOr<void> Function(String) onSortChanged;
  final FutureOr<void> Function(bool) onSortDirectionChanged;
  final FutureOr<void> Function()? onSyncToggled;
  final FutureOr<void> Function()? onSettingsChanged;

  const SettingsPage({
    super.key,
    this.onGuide,
    required this.currentCurrency,
    required this.onCurrencyChanged,
    required this.onSortChanged,
    required this.onSortDirectionChanged,
    this.onSyncToggled,
    this.onSettingsChanged,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _loadingSettings = true;
  Timer? _feeDebounce;
  double? _lastSavedFee;
  late String _selectedCurrency;
  bool _isCurrencyExpanded = false;
  bool _isSortExpanded = false;
  String _selectedSortColumn = 'holdings';
  bool _isSortAscending = false;
  bool _syncSettings = SettingsService.cachedSyncEnabled;
  bool _isFeeExpanded = false;
  String _selectedFeeType = SettingsService.feeTypePercentage;
  late TextEditingController _feeValueController;
  String _selectedLanguage = SettingsService.languageSystem;
  String _selectedTheme = SettingsService.themeSystem;
  bool _redUpGreenDown = true;
  bool _isThemeExpanded = false;
  bool _isLanguageExpanded = false;

  @override
  void initState() {
    super.initState();
    _selectedCurrency = widget.currentCurrency;
    _feeValueController = TextEditingController();
    _feeValueController.addListener(_onFeeValueChanged);
    _loadSettings();
  }

  @override
  void dispose() {
    _feeDebounce?.cancel();
    _saveFeeValue(notify: false);
    _feeValueController.removeListener(_onFeeValueChanged);
    _feeValueController.dispose();
    super.dispose();
  }

  void _onFeeValueChanged() {
    if (_loadingSettings) return;
    _feeDebounce?.cancel();
    _feeDebounce = Timer(const Duration(milliseconds: 600), _saveFeeValue);
  }

  Future<void> _runSetting(Future<void> Function() action) async {
    try {
      await action();
      await widget.onSettingsChanged?.call();
      if (mounted) CenterToast.saved(context);
    } catch (error) {
      if (mounted) {
        CenterToast.failure(context, error);
        _loadSettings();
      }
    }
  }

  Future<void> _saveFeeValue({bool notify = true}) async {
    final value = CurrencyUtil.parseInput(_feeValueController.text);
    if (value == null || value == _lastSavedFee) return;
    try {
      await SettingsService.setDefaultFeeValue(value);
      _lastSavedFee = value;
      await widget.onSettingsChanged?.call();
      if (mounted && notify) CenterToast.saved(context);
    } catch (error) {
      if (mounted && notify) CenterToast.failure(context, error);
    }
  }

  void _loadSettings() async {
    _loadingSettings = true;
    final sortColumn = await SettingsService.getSortColumn();
    final sortAscending = await SettingsService.getSortAscending();
    final syncSettings = await SettingsService.getSyncSettings();
    final feeType = await SettingsService.getDefaultFeeType();
    final feeValue = await SettingsService.getDefaultFeeValue();
    final language = await SettingsService.getPreferredLanguage();
    final theme = await SettingsService.getThemeMode();
    final redUpGreenDown = await SettingsService.getRedUpGreenDown();
    if (mounted) {
      setState(() {
        _lastSavedFee = feeValue;
        _selectedSortColumn = sortColumn;
        _isSortAscending = sortAscending;
        _syncSettings = syncSettings;
        _selectedFeeType = feeType;
        _feeValueController.text = feeValue > 0
            ? CurrencyUtil.formatInput(feeValue)
            : '';
        _selectedLanguage = language;
        _selectedTheme = theme;
        _redUpGreenDown = redUpGreenDown;
        _loadingSettings = false;
      });
    }
  }

  Future<void> _onSortChanged(String column) => _runSetting(() async {
    await widget.onSortChanged(column);
    if (mounted) setState(() => _selectedSortColumn = column);
  });

  Future<void> _toggleSortDirection() => _runSetting(() async {
    final ascending = !_isSortAscending;
    await widget.onSortDirectionChanged(ascending);
    if (mounted) setState(() => _isSortAscending = ascending);
  });

  Future<void> _onCurrencySelected(String currency) => _runSetting(() async {
    await widget.onCurrencyChanged(currency);
    if (mounted) setState(() => _selectedCurrency = currency);
  });

  Future<void> _onLanguageSelected(String language) async {
    if (language == _selectedLanguage) return;
    await _runSetting(() async {
      await SettingsService.setPreferredLanguage(language);
      L10n.applyLanguage(language);
      if (mounted) setState(() => _selectedLanguage = language);
    });
  }

  Future<void> _onThemeSelected(String theme) async {
    if (theme == _selectedTheme) return;
    await _runSetting(() async {
      await SettingsService.setThemeMode(theme);
      AppTheme.apply(theme);
      if (mounted) setState(() => _selectedTheme = theme);
    });
  }

  Future<void> _onMarketColorChanged(bool value) => _runSetting(() async {
    await SettingsService.setRedUpGreenDown(value);
    AppColors.applyMarketColorPreference(value);
    if (mounted) setState(() => _redUpGreenDown = value);
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        toolbarHeight: 44,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios,
            color: AppColors.textPrimary,
            size: 18,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          SettingsConfig.settingsTitle,
          style: TextStyles.sectionTitle.copyWith(fontSize: 17),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        children: [
          ListenableBuilder(
            listenable: ProService.instance,
            builder: (context, _) => ListTile(
              // 不叠加 ListTile 的默认双行高度；组间留白由下方统一控制。
              minTileHeight: 44,
              minVerticalPadding: 0,
              leading: Icon(
                Icons.workspace_premium_outlined,
                color: AppColors.accent,
              ),
              title: const Text('iAssets Pro'),
              subtitle: Text(
                L10n.t(
                  ProService.instance.kind == 'legacy'
                      ? 'proLegacy'
                      : ProService.instance.isPro
                      ? 'proActive'
                      : 'proFree',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showProPage(context),
            ),
          ),
          const SizedBox(height: 24),
          _buildSectionHeader(Icons.tune, SettingsConfig.sectionGeneral),
          const SizedBox(height: 8),
          _buildGeneralSettingsGroup(),
          const SizedBox(height: 24),
          _buildSectionHeader(Icons.shield_outlined, L10n.t('privacySection')),
          const SizedBox(height: 8),
          _buildPrivacyGroup(),
          const SizedBox(height: 24),
          _buildSectionHeader(
            Icons.currency_exchange,
            SettingsConfig.sectionCurrency,
          ),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: ExchangeRateService(),
            builder: (context, _) => _buildCurrencySection(),
          ),
          const SizedBox(height: 24),
          _buildSectionHeader(Icons.trending_up, SettingsConfig.sectionStock),
          const SizedBox(height: 8),
          _buildStockSettingsGroup(),
          const SizedBox(height: 24),
          _buildSectionHeader(Icons.sync, SettingsConfig.sectionSync),
          const SizedBox(height: 8),
          _buildSyncGroup(),
          const SizedBox(height: 24),
          _buildSectionHeader(Icons.more_horiz, SettingsConfig.sectionOther),
          const SizedBox(height: 8),
          _buildOtherGroup(),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildGeneralSettingsGroup() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: AppBorders.width),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            _buildThemeSection(),
            _buildGroupDivider(),
            _buildLanguageSection(),
            _buildGroupDivider(),
            _buildMarketColorTile(),
            _buildGroupDivider(),
            _buildGroupItem(
              icon: Icons.notifications_none_rounded,
              iconColor: AppColors.accent,
              label: L10n.t('reminderTitle'),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const ReminderPage())),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPrivacyGroup() => Container(
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.border, width: AppBorders.width),
    ),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: PrivacyService.instance.biometricLock,
            builder: (context, enabled, _) => SwitchListTile(
              minTileHeight: AppOptionSpacing.height,
              secondary: Icon(Icons.fingerprint, color: AppColors.accent),
              title: Text(
                L10n.t('privacyBiometricLock'),
                style: TextStyles.bodyMedium,
              ),
              subtitle: Text(
                L10n.t('privacyBiometricHint'),
                style: TextStyles.body13Grey,
              ),
              value: enabled,
              activeTrackColor: AppColors.accent.withValues(alpha: .45),
              activeThumbColor: AppColors.accent,
              onChanged: (value) async {
                try {
                  if (value) {
                    final result = await PrivacyService.instance
                        .enableBiometricLock(L10n.t('privacyAuthReason'));
                    if (result == BiometricSetupResult.enabled &&
                        context.mounted) {
                      CenterToast.saved(context);
                    }
                    if (result != BiometricSetupResult.enabled &&
                        context.mounted) {
                      CenterToast.warning(
                        context,
                        L10n.t(
                          result == BiometricSetupResult.unavailable
                              ? 'privacyUnavailable'
                              : 'privacyAuthCanceled',
                        ),
                      );
                    }
                  } else {
                    await PrivacyService.instance.disableBiometricLock();
                    if (context.mounted) CenterToast.saved(context);
                  }
                } catch (error) {
                  if (context.mounted) {
                    CenterToast.failure(
                      context,
                      error,
                      message: L10n.t('privacyAuthFailed'),
                    );
                  }
                }
              },
            ),
          ),
          _buildGroupDivider(),
          ValueListenableBuilder<bool>(
            valueListenable: PrivacyService.instance.hideAmounts,
            builder: (context, hidden, _) => SwitchListTile(
              minTileHeight: AppOptionSpacing.height,
              secondary: Icon(Icons.shield_outlined, color: AppColors.accent),
              title: Text(
                L10n.t('privacyHideAmounts'),
                style: TextStyles.bodyMedium,
              ),
              subtitle: Text(
                L10n.t('privacyHideHint'),
                style: TextStyles.body13Grey,
              ),
              value: hidden,
              activeTrackColor: AppColors.accent.withValues(alpha: .45),
              activeThumbColor: AppColors.accent,
              onChanged: (value) async {
                try {
                  await PrivacyService.instance.setHideAmounts(value);
                  if (context.mounted) CenterToast.saved(context);
                } catch (error) {
                  if (context.mounted) {
                    CenterToast.failure(
                      context,
                      error,
                      message: L10n.t('privacySaveFailed'),
                    );
                  }
                }
              },
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildMarketColorTile() {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        14,
        AppOptionSpacing.vertical,
        8,
        AppOptionSpacing.vertical,
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.rise.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.swap_vert, size: 18, color: AppColors.rise),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              SettingsConfig.redUpGreenDown,
              style: TextStyles.bodyMedium,
            ),
          ),
          Switch(
            value: _redUpGreenDown,
            onChanged: _onMarketColorChanged,
            activeTrackColor: AppColors.danger.withValues(alpha: 0.45),
            activeThumbColor: AppColors.danger,
            inactiveTrackColor: AppColors.success.withValues(alpha: 0.32),
            inactiveThumbColor: AppColors.success,
          ),
        ],
      ),
    );
  }

  Widget _buildThemeSection() {
    final options = [
      (value: SettingsService.themeSystem, label: SettingsConfig.themeSystem),
      (value: SettingsService.themeLight, label: SettingsConfig.themeLight),
      (value: SettingsService.themeDark, label: SettingsConfig.themeDark),
    ];
    return _buildExpansionSetting(
      icon: _selectedTheme == SettingsService.themeDark
          ? Icons.dark_mode_outlined
          : _selectedTheme == SettingsService.themeLight
          ? Icons.light_mode_outlined
          : Icons.brightness_auto_outlined,
      label: SettingsConfig.themeLabel,
      value: _selectedTheme,
      options: options,
      isExpanded: _isThemeExpanded,
      onExpansionChanged: (expanded) =>
          setState(() => _isThemeExpanded = expanded),
      onChanged: _onThemeSelected,
    );
  }

  Widget _buildExpansionSetting({
    required IconData icon,
    required String label,
    required String value,
    required List<({String value, String label})> options,
    required bool isExpanded,
    required ValueChanged<bool> onExpansionChanged,
    required ValueChanged<String> onChanged,
  }) {
    final selectedLabel = options
        .firstWhere(
          (option) => option.value == value,
          orElse: () => options.first,
        )
        .label;

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        minTileHeight: AppOptionSpacing.height,
        initiallyExpanded: isExpanded,
        onExpansionChanged: onExpansionChanged,
        tilePadding: const EdgeInsetsDirectional.fromSTEB(14, 0, 12, 0),
        childrenPadding: EdgeInsets.zero,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 18, color: AppColors.accent),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                style: TextStyles.bodyMedium.copyWith(height: 1.2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                selectedLabel,
                overflow: TextOverflow.ellipsis,
                style: TextStyles.bodySmall,
              ),
            ),
          ],
        ),
        trailing: Icon(
          isExpanded ? Icons.expand_less : Icons.expand_more,
          color: AppColors.grey500,
          size: 22,
        ),
        children: options.map((option) {
          return SettingsSelectableItem(
            label: option.label,
            isSelected: option.value == value,
            onTap: () => onChanged(option.value),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSectionHeader(IconData icon, String title) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 6),
      child: Row(
        children: [
          Icon(icon, size: 14, color: AppColors.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              style: TextStyles.smallBold.copyWith(
                fontWeight: FontWeight.w500,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLanguageSection() {
    final options = [
      (
        value: SettingsService.languageSystem,
        label: SettingsConfig.languageAuto,
      ),
      for (final entry in L10n.languages.entries)
        (value: entry.key, label: entry.value.name),
    ];
    return _buildExpansionSetting(
      icon: Icons.translate,
      label: SettingsConfig.languageLabel,
      value: _selectedLanguage,
      options: options,
      isExpanded: _isLanguageExpanded,
      onExpansionChanged: (expanded) =>
          setState(() => _isLanguageExpanded = expanded),
      onChanged: _onLanguageSelected,
    );
  }

  Widget _buildCurrencySection() {
    final service = ExchangeRateService();
    final effectiveRates = service.effectiveRates;
    final selectedRate = effectiveRates[_selectedCurrency];
    return SettingsExpansionCard(
      initiallyExpanded: _isCurrencyExpanded,
      onExpansionChanged: (expanded) =>
          setState(() => _isCurrencyExpanded = expanded),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Text(
                _selectedCurrency.substring(0, 1),
                style: TextStyles.body13Bold.copyWith(color: AppColors.accent),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _selectedCurrency,
                      style: TextStyles.bodyMedium.copyWith(height: 1.2),
                    ),
                    Text(
                      selectedRate == null
                          ? '—'
                          : CurrencyUtil.formatMoney(
                              selectedRate,
                              _selectedCurrency,
                              digits: 4,
                              symbolSeparator: ' ',
                              grouped: false,
                            ),
                      style: TextStyles.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ExchangeRateUpdate(
                  freshness: selectedRate == null
                      ? ExchangeRateFreshness.missing
                      : service.freshness,
                  requestedAt: service.lastUpdatedAt,
                ),
              ],
            ),
          ),
        ],
      ),
      trailing: Icon(
        _isCurrencyExpanded ? Icons.expand_less : Icons.expand_more,
        color: AppColors.grey500,
        size: 22,
      ),
      children: ExchangeRateService.supportedCurrencies.map((currency) {
        final isSelected = currency == _selectedCurrency;
        final rate = effectiveRates[currency];
        return SettingsSelectableItem(
          label: currency,
          detailText: rate == null
              ? '—'
              : CurrencyUtil.formatMoney(
                  rate,
                  currency,
                  digits: 4,
                  symbolSeparator: ' ',
                  grouped: false,
                ),
          isSelected: isSelected,
          onTap: () => _onCurrencySelected(currency),
        );
      }).toList(),
    );
  }

  Widget _buildStockSettingsGroup() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: AppBorders.width),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [_buildFeeTile(), _buildGroupDivider(), _buildSortTile()],
        ),
      ),
    );
  }

  Widget _buildFeeTile() {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        minTileHeight: AppOptionSpacing.height,
        initiallyExpanded: _isFeeExpanded,
        onExpansionChanged: (expanded) =>
            setState(() => _isFeeExpanded = expanded),
        tilePadding: const EdgeInsetsDirectional.fromSTEB(14, 0, 12, 0),
        childrenPadding: EdgeInsets.zero,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: Colors.teal.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.receipt_long, size: 18, color: Colors.teal),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      SettingsConfig.sectionFee,
                      style: TextStyles.bodyMedium,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: SettingsConfig.sectionFee,
                    onPressed: _showFeeHelp,
                    icon: const Icon(
                      Icons.help_outline,
                      size: 16,
                      color: Colors.teal,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        trailing: Icon(
          _isFeeExpanded ? Icons.expand_less : Icons.expand_more,
          size: 22,
          color: AppColors.grey500,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 类型选择
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildFeeTypeChip(
                      SettingsConfig.feeTypePercentage,
                      SettingsService.feeTypePercentage,
                    ),
                    _buildFeeTypeChip(
                      SettingsConfig.feeTypeFixed,
                      SettingsService.feeTypeFixed,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // 值输入（费率或固定金额）
                AppNumberField(
                  controller: _feeValueController,
                  label: _selectedFeeType == SettingsService.feeTypePercentage
                      ? SettingsConfig.feeValueLabel
                      : SettingsConfig.feeAmountLabel,
                  hintText:
                      _selectedFeeType == SettingsService.feeTypePercentage
                      ? SettingsConfig.feeValueHint
                      : SettingsConfig.feeAmountHint,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeeTypeChip(String label, String type) {
    final isSelected = _selectedFeeType == type;
    return appChoiceChip(
      label: Text(label),
      selected: isSelected,
      showCheckmark: false,
      onSelected: (_) async {
        await _runSetting(() async {
          await SettingsService.setDefaultFeeType(type);
          if (mounted) setState(() => _selectedFeeType = type);
        });
      },
    );
  }

  void _showFeeHelp() {
    showHelpDialog(
      context,
      title: SettingsConfig.feeHelpTitle,
      icon: Icons.info_outline,
      iconColor: Colors.teal,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HintRow(
            color: Colors.greenAccent,
            label: SettingsConfig.feeTypePercentage,
            desc: SettingsConfig.feeHelpRate,
          ),
          const SizedBox(height: 12),
          HintRow(
            color: Colors.orangeAccent,
            label: SettingsConfig.feeTypeFixed,
            desc: SettingsConfig.feeHelpFixed,
          ),
        ],
      ),
    );
  }

  Widget _buildGroupDivider() {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 48),
      child: const AppDivider(height: 1),
    );
  }

  Widget _buildSortTile() {
    final sortLabel = sortOptions.firstWhere(
      (o) => o['key'] == _selectedSortColumn,
      orElse: () => sortOptions.first,
    )['label']!;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        minTileHeight: AppOptionSpacing.height,
        initiallyExpanded: _isSortExpanded,
        onExpansionChanged: (expanded) =>
            setState(() => _isSortExpanded = expanded),
        tilePadding: const EdgeInsetsDirectional.fromSTEB(14, 0, 12, 0),
        childrenPadding: EdgeInsets.zero,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: Colors.purple.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.sort, size: 18, color: Colors.purpleAccent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(SettingsConfig.sortLabel, style: TextStyles.bodyMedium),
                  Text(
                    sortLabel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyles.body13.copyWith(color: AppColors.grey500),
                  ),
                ],
              ),
            ),
          ],
        ),
        trailing: Icon(
          _isSortExpanded ? Icons.expand_less : Icons.expand_more,
          color: AppColors.grey500,
          size: 22,
        ),
        children: [
          ...sortOptions.map((option) {
            return SettingsSelectableItem(
              label: option['label']!,
              isSelected: _selectedSortColumn == option['key'],
              onTap: () => _onSortChanged(option['key']!),
            );
          }),
          // 排序方向切换
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  SettingsConfig.sortDirectionLabel,
                  style: TextStyles.body13Grey,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    appChoiceChip(
                      avatar: const Icon(Icons.arrow_upward, size: 16),
                      label: Text(SettingsConfig.sortAscending),
                      selected: _isSortAscending,
                      showCheckmark: false,
                      onSelected: (selected) {
                        if (selected && !_isSortAscending) {
                          _toggleSortDirection();
                        }
                      },
                    ),
                    appChoiceChip(
                      avatar: const Icon(Icons.arrow_downward, size: 16),
                      label: Text(SettingsConfig.sortDescending),
                      selected: !_isSortAscending,
                      showCheckmark: false,
                      onSelected: (selected) {
                        if (selected && _isSortAscending) {
                          _toggleSortDirection();
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSyncGroup() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: AppBorders.width),
      ),
      child: Column(
        children: [
          _buildSyncTile(
            Icons.cloud_outlined,
            AppColors.accent,
            SettingsConfig.syncSettingsLabel,
            _syncSettings,
            (v) => _runSetting(() async {
              await SettingsService.setSyncSettings(v);
              if (mounted) setState(() => _syncSettings = v);
              if (v) await widget.onSyncToggled?.call();
            }),
            onHelp: _showSyncHelp,
          ),
          if (!_loadingSettings && _syncSettings)
            _buildGroupItem(
              icon: Icons.sync,
              iconColor: AppColors.accent,
              label: L10n.t('syncRecovery'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SyncRecoveryPage(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showSyncHelp() {
    showHelpDialog(
      context,
      title: SettingsConfig.syncSettingsLabel,
      icon: Icons.info_outline,
      iconColor: AppColors.accent,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HintRow(
            color: AppColors.accent,
            label: SettingsConfig.syncItemSettings,
            desc: SettingsConfig.syncHelpSettingsDesc,
          ),
          const SizedBox(height: 12),
          HintRow(
            color: AppColors.greenAccent,
            label: SettingsConfig.syncItemStocks,
            desc: SettingsConfig.syncHelpStocksDesc,
          ),
          const SizedBox(height: 12),
          HintRow(
            color: Colors.orangeAccent,
            label: SettingsConfig.syncItemRecords,
            desc: SettingsConfig.syncHelpRecordsDesc,
          ),
          const SizedBox(height: 12),
          HintRow(
            color: AppColors.accent,
            label: L10n.t('syncProfitHistory'),
            desc:
                '${L10n.t('syncDailyProfits')} · ${L10n.t('syncIntradayProfits')} · ${L10n.t('syncProfitBaseline')}',
          ),
          const SizedBox(height: 12),
          HintRow(
            color: AppColors.accent,
            label: L10n.t('tabAsset'),
            desc: '${L10n.t('activityTitle')} · ${L10n.t('syncCategories')}',
          ),
          const SizedBox(height: 16),
          Text(
            SettingsConfig.syncPrivacyNote,
            style: TextStyles.bodySmall.copyWith(height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildSyncTile(
    IconData icon,
    Color iconColor,
    String label,
    bool value,
    ValueChanged<bool> onChanged, {
    VoidCallback? onHelp,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        14,
        AppOptionSpacing.vertical,
        8,
        AppOptionSpacing.vertical,
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: TextStyles.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (onHelp != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: label,
                    onPressed: onHelp,
                    icon: Icon(Icons.help_outline, size: 16, color: iconColor),
                  ),
                ],
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeTrackColor: AppColors.accent.withValues(alpha: 0.6),
            activeThumbColor: AppColors.accent,
            inactiveThumbColor: AppColors.switchInactiveThumb,
            inactiveTrackColor: AppColors.switchInactiveTrack,
          ),
        ],
      ),
    );
  }

  Widget _buildOtherGroup() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: AppBorders.width),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            if (widget.onGuide != null) ...[
              _buildGroupItem(
                icon: Icons.menu_book_outlined,
                iconColor: AppColors.accent,
                label: L10n.t('guideTitle'),
                onTap: widget.onGuide!,
              ),
              _buildGroupDivider(),
            ],
            _buildGroupItem(
              icon: Icons.rate_review_outlined,
              iconColor: AppColors.amber,
              label: SettingsConfig.feedbackLabel,
              onTap: _showFeedbackDialog,
            ),
            _buildGroupDivider(),
            _buildGroupItem(
              icon: Icons.star_outline_rounded,
              iconColor: AppColors.purple,
              label: SettingsConfig.rateAppLabel,
              onTap: _openAppStoreReview,
            ),
            _buildGroupDivider(),
            _buildGroupItem(
              icon: Icons.code,
              iconColor: AppColors.lightBlue,
              label: SettingsConfig.openSourceLabel,
              onTap: _showOpenSourceDialog,
            ),
            _buildGroupDivider(),
            _buildGroupItem(
              icon: Icons.info_outline,
              iconColor: AppColors.grey,
              label: SettingsConfig.versionLabel,
              trailing: AppConfig.appVersion,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupItem({
    required IconData icon,
    required Color iconColor,
    required String label,
    String? trailing,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppOptionSpacing.height),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: AppOptionSpacing.vertical,
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: iconColor),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(label, style: TextStyles.bodyMedium)),
              if (trailing != null)
                Text(trailing, style: TextStyles.caption.copyWith(fontSize: 14))
              else if (onTap != null)
                Icon(Icons.chevron_right, size: 18, color: AppColors.grey600),
            ],
          ),
        ),
      ),
    );
  }

  void _showFeedbackDialog() {
    showDialog(
      context: context,
      builder: (ctx) => dialogFrame(
        context: ctx,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Text(
                SettingsConfig.feedbackTitle,
                style: TextStyles.dialogTitle,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              SettingsConfig.feedbackHint,
              style: TextStyles.body13.copyWith(
                color: AppColors.grey400,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            _buildContactRow(
              Icons.email_outlined,
              SettingsConfig.contactEmail,
              AppConfig.developerEmail,
              onTap: () => _launchEmail(AppConfig.developerEmail),
            ),
            const SizedBox(height: 12),
            _buildContactRow(
              Icons.chat_bubble_outline,
              SettingsConfig.contactWechat,
              AppConfig.developerWechat,
              onTap: () => _copyToClipboard(
                AppConfig.developerWechat,
                AppConfig.toastWechatCopied,
              ),
            ),
            const SizedBox(height: 16),
            const AppDivider(height: 1),
            const SizedBox(height: 16),
            Text(
              L10n.t('feedbackOpenSource'),
              style: TextStyles.body13.copyWith(
                color: AppColors.grey400,
                height: 1.4,
              ),
            ),
            TextButton(
              onPressed: _openGitHubRepository,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: AlignmentDirectional.centerStart,
                foregroundColor: AppColors.accent,
              ),
              child: const Text(
                AppConfig.repositoryUrl,
                textDirection: TextDirection.ltr,
              ),
            ),
            const SizedBox(height: 20),
            confirmButton(
              onTap: () => Navigator.pop(ctx),
              text: AppConfig.btnClose,
              bgColor: AppColors.primaryButton,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactRow(
    IconData icon,
    String label,
    String value, {
    VoidCallback? onTap,
  }) {
    return AppTapSurface(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.grey500),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyles.body13.copyWith(color: AppColors.grey400),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    textDirection: TextDirection.ltr,
                    style: TextStyles.body13.copyWith(
                      color: onTap != null
                          ? AppColors.accent
                          : AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _openExternalLink(String url) async {
    try {
      return await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      return false;
    }
  }

  // 手动评价直接打开商店，不占用 StoreKit 自动评分请求次数。
  Future<void> _openAppStoreReview() async {
    if (!await _openExternalLink(AppConfig.reviewUrl) && mounted) {
      CenterToast.error(context, L10n.t('proLinkError'));
    }
  }

  Future<void> _openGitHubRepository() async {
    if (await _openExternalLink(AppConfig.repositoryUrl)) return;
    _copyToClipboard(
      AppConfig.repositoryUrl,
      'GitHub ',
      warning: L10n.t('proLinkError'),
    );
  }

  Future<void> _launchEmail(String email) async {
    final uri = Uri(scheme: 'mailto', path: email);
    try {
      if (await canLaunchUrl(uri) && await launchUrl(uri)) {
        return;
      }
    } catch (_) {}
    _copyToClipboard(
      email,
      AppConfig.toastEmailCopied,
      warning: L10n.t('proLinkError'),
    );
  }

  Future<void> _copyToClipboard(
    String text,
    String label, {
    String? warning,
  }) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        final message = '$label${AppConfig.toastClipboardSuffix}';
        if (warning == null) {
          CenterToast.success(context, message);
        } else {
          CenterToast.warning(context, '$warning\n$message');
        }
      }
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    }
  }

  void _showOpenSourceDialog() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surfaceOverlay,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight:
                (MediaQuery.sizeOf(ctx).height -
                        MediaQuery.viewInsetsOf(ctx).bottom -
                        MediaQuery.paddingOf(ctx).vertical -
                        48)
                    .clamp(0.0, double.infinity) *
                .9,
          ),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppColors.overlayBorder,
              width: AppBorders.width,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                SettingsConfig.openSourceTitle,
                style: TextStyles.dialogTitle.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(SettingsConfig.openSourceDesc, style: TextStyles.bodySmall),
              const SizedBox(height: 16),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    _buildLicenseSection(
                      SettingsConfig.licenseSectionLibs,
                      openSourceLibs,
                    ),
                    const SizedBox(height: 12),
                    _buildLicenseSection(
                      SettingsConfig.licenseSectionData,
                      dataSources,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: confirmButton(
                  onTap: () => Navigator.pop(ctx),
                  text: AppConfig.btnClose,
                  bgColor: AppColors.primaryButton,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLicenseSection(String title, List<OpenSourceLib> libs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyles.body13.copyWith(
            color: AppColors.grey500,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.border,
              width: AppBorders.width,
            ),
          ),
          child: Column(
            children: libs.map((lib) {
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(lib.name, style: TextStyles.subtitle),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.blue.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            lib.license,
                            style: TextStyles.label.copyWith(
                              color: AppColors.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${lib.author} · ${lib.description}',
                      style: TextStyles.caption.copyWith(
                        color: AppColors.grey600,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}
