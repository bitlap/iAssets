import 'package:flutter/services.dart' show TextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../../config/institution.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../services/privacy_service.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import 'institution_picker.dart';
import '../common/app_ui.dart';
import '../common/form_sheet.dart';
import 'wallet_account.dart';

bool validWalletDigits(String text) => RegExp(r'^[0-9]{4}$').hasMatch(text);

List<String> walletIdentifiers(Map<String, String> display, String key) {
  final digits = display['digits.$key'] ?? '';
  return [
    ?display['alias.$key'],
    if (validWalletDigits(digits) && !PrivacyService.instance.hideAmounts.value)
      '\u2066•••• $digits\u2069',
  ];
}

/// A draft lives only for the lifetime of one asset editor. Never use a
/// user-editable alias or the last digits as a grouping key.
class WalletBankCards {
  WalletBankCards(List<AssetBase> assets, this.display, this.save)
    : accounts = WalletAccount.group(assets);

  final List<WalletAccount> accounts;
  final Map<String, String> display;
  final Future<void> Function(String key, String alias, String digits) save;
  static const _add = '+';
  final _newId = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  String? _bank, _originalBank, _originalCard;
  String selection = '';
  String _alias = '', _digits = '';
  bool get _creating => selection == _add;
  String? get cardId => _creating
      ? _newId
      : selection.isEmpty
      ? null
      : selection;
  List<WalletAccount> _options = const [];
  String _defaultId = '';

  bool _isUnmarked(WalletAccount account) =>
      (display['alias.${account.id}'] ?? '').trim().isEmpty &&
      (display['digits.${account.id}'] ?? '').isEmpty;

  void initialize(String? bank, String? card) {
    _originalBank = bank;
    _originalCard = card;
    selectBank(bank);
  }

  void selectBank(String? bank) {
    _bank = bank;
    _options = const [];
    _defaultId = '';
    _alias = _digits = '';
    selection = bank == _originalBank ? _originalCard ?? '' : '';
    final institution = Institution.find(bank);
    if (institution == null ||
        institution.isWallet ||
        institution.isBrokerage) {
      _bank = null;
      return;
    }
    _options = accounts.where((a) => a.institutionId == bank).toList();
    // The original institution-only card may already have a nickname or
    // suffix. Keep it intact and allocate a blank card only on asset save.
    final blank = _options.where(_isUnmarked).firstOrNull;
    _defaultId = blank != null
        ? blank.first.walletCardId ?? ''
        : _options.any((a) => a.first.walletCardId == null)
        ? _newId
        : '';
    if (bank != _originalBank) selection = _defaultId;
  }

  bool conflicts(String? bank, String? except, String alias, String digits) =>
      bank != null &&
      accounts.any(
        (a) =>
            a.institutionId == bank &&
            a.id != except &&
            (display['alias.${a.id}'] ?? '').toLowerCase() ==
                alias.trim().toLowerCase() &&
            (display['digits.${a.id}'] ?? '') == digits,
      );

  bool get _missing => _alias.trim().isEmpty && _digits.isEmpty;
  bool get valid =>
      !_creating ||
      (!_missing &&
          (_digits.isEmpty || validWalletDigits(_digits)) &&
          !conflicts(_bank, null, _alias, _digits));

  Future<void> commit() async {
    if (!_creating || !valid) return;
    await save(WalletAccount.keyFor(_bank, '', _newId), _alias.trim(), _digits);
  }

  Widget _option(IconData icon, String text, {bool action = false}) => Row(
    children: [
      Icon(
        icon,
        size: 22,
        color: action ? AppColors.accent : AppColors.textSecondary,
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          text,
          style: TextStyles.inputText.copyWith(
            color: action ? AppColors.accent : null,
          ),
        ),
      ),
    ],
  );

  String _cardLabel(WalletAccount account) {
    final parts = walletIdentifiers(display, account.id);
    return parts.isEmpty
        ? '•••• · ${_options.indexOf(account) + 1}'
        : parts.join(' · ');
  }

  Widget _cardRow(Institution bank, WalletAccount account) {
    return Row(
      children: [
        InstitutionIcon(bank, size: 32),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: AppFormSpacing.label,
            children: [
              Text(
                bank.displayName,
                style: TextStyles.bodyMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(_cardLabel(account), style: TextStyles.body13Grey),
            ],
          ),
        ),
      ],
    );
  }

  Widget field(VoidCallback changed) {
    final bank = Institution.find(_bank);
    if (bank == null) return const SizedBox.shrink();
    final selectedCard = selection == _defaultId || _creating
        ? null
        : _options
              .where((a) => (a.first.walletCardId ?? '') == selection)
              .firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(top: AppFormSpacing.inputField),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppFormSpacing.label,
        children: [
          AppFormFieldGroup(
            label: L10n.t('walletBankCard'),
            child: AppFilterDropdown<String>(
              key: const ValueKey('wallet-card-picker'),
              value: selection,
              selectedChild: selectedCard == null
                  ? null
                  : Text(_cardLabel(selectedCard), style: TextStyles.inputText),
              wrapSelectedLabel: true,
              items: [
                DropdownMenuItem(
                  value: _defaultId,
                  child: _option(
                    Icons.credit_card_outlined,
                    L10n.t('walletDefaultCard'),
                  ),
                ),
                for (final a in _options)
                  if ((a.first.walletCardId ?? '') != _defaultId)
                    DropdownMenuItem(
                      value: a.first.walletCardId ?? '',
                      child: _cardRow(bank, a),
                    ),
                DropdownMenuItem(
                  value: _add,
                  child: _option(
                    Icons.add,
                    L10n.t('walletAddCard'),
                    action: true,
                  ),
                ),
              ],
              onChanged: (value) {
                if (value == null) return;
                selection = value;
                changed();
              },
            ),
          ),
          if (_creating) ...[
            Text(L10n.t('walletCardHint'), style: TextStyles.caption),
            WalletLabelFields(
              alias: _alias,
              digits: _digits,
              allowDigits: true,
              hint: Institution.label(_bank),
              duplicate: !_missing && conflicts(_bank, null, _alias, _digits),
              onAlias: (value) {
                _alias = value;
                changed();
              },
              onDigits: (value) {
                _digits = value;
                changed();
              },
            ),
          ],
        ],
      ),
    );
  }
}

class WalletLabelFields extends StatelessWidget {
  const WalletLabelFields({
    super.key,
    required this.alias,
    required this.digits,
    required this.allowDigits,
    required this.hint,
    required this.duplicate,
    required this.onAlias,
    required this.onDigits,
  });
  final String alias, digits, hint;
  final bool allowDigits, duplicate;
  final ValueChanged<String> onAlias, onDigits;

  @override
  Widget build(BuildContext context) => Column(
    spacing: AppFormSpacing.inputField,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppFormFieldGroup(
        label: L10n.t('walletAlias'),
        child: TextFormField(
          key: const ValueKey('wallet-alias'),
          initialValue: alias,
          style: TextStyles.sectionTitleRegular,
          decoration: appInputDecoration(hintText: hint),
          textInputAction: allowDigits
              ? TextInputAction.next
              : TextInputAction.done,
          onChanged: onAlias,
        ),
      ),
      if (allowDigits)
        AppFormFieldGroup(
          label: L10n.t('walletLastFour'),
          child: TextFormField(
            key: const ValueKey('wallet-digits'),
            initialValue: digits,
            style: TextStyles.sectionTitleRegular,
            decoration: appInputDecoration(hintText: '•••• 1234'),
            keyboardType: TextInputType.number,
            enableSuggestions: false,
            autocorrect: false,
            inputFormatters: [
              TextInputFormatter.withFunction(
                (old, next) =>
                    RegExp(r'^[0-9]{0,4}$').hasMatch(next.text) ? next : old,
              ),
            ],
            onChanged: onDigits,
          ),
        ),
      if (duplicate)
        Text(L10n.t('walletCardConflict'), style: TextStyles.caption),
    ],
  );
}
