import '../../models/stock_model.dart';
import 'trading_account.dart';
import '../../utils/custom_stock_image.dart';
import '../common/app_borders.dart';
import '../common/app_option_tile.dart';
import '../common/action_sheet.dart';
import '../../utils/currency_util.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../common/app_colors.dart';
import '../../config/app_config.dart';
import '../common/currency_selector.dart';
import '../common/dialog_utils.dart';
import '../../utils/center_toast.dart';
import '../common/operation_feedback_anchor.dart';
import '../common/app_number_field.dart';
import '../common/app_ui.dart';
import '../common/form_sheet.dart';
import 'stock_style.dart';
import 'trade_execution_time_field.dart';

enum AddStockMethod { search, custom }

class CustomStockDraft {
  final String companyName;
  final String stockCode;
  final String? institutionId;
  final double shares;
  final double currentPrice;
  final String currency;
  final Uint8List? imageBytes;
  final DateTime? executedAt;

  const CustomStockDraft({
    required this.companyName,
    required this.stockCode,
    this.institutionId,
    required this.shares,
    required this.currentPrice,
    required this.currency,
    this.imageBytes,
    this.executedAt,
  });
}

Future<AddStockMethod?> showAddStockMethodSheet(BuildContext context) {
  return showAppBottomSheet<AddStockMethod>(
    context: context,
    builder: (context) => AppActionSheet(
      title: StockConfig.addStockMethodTitle,
      child: AppOptionList(
        children: [
          _MethodTile(
            icon: Icons.search,
            color: AppColors.accent,
            title: StockConfig.addStockBySearch,
            onTap: () => Navigator.pop(context, AddStockMethod.search),
          ),
          _MethodTile(
            icon: Icons.edit_note,
            color: AppColors.warning,
            title: StockConfig.addCustomStock,
            onTap: () => Navigator.pop(context, AddStockMethod.custom),
          ),
        ],
      ),
    ),
  );
}

Future<CustomStockDraft?> showCustomStockSheet(
  BuildContext context, {
  required String initialCurrency,
  Future<void> Function(CustomStockDraft)? onSave,
  Set<String> existingSymbols = const {},
  List<StockModel> holdings = const [],
}) {
  return showModalBottomSheet<CustomStockDraft>(
    context: context,
    sheetAnimationStyle: appSheetAnimationStyle(context),
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CustomStockSheet(
      initialCurrency: initialCurrency,
      onSave: onSave,
      existingSymbols: existingSymbols,
      holdings: holdings,
    ),
  );
}

class _MethodTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback onTap;

  const _MethodTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return appOptionTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: color),
      ),
      title: Text(title, style: TextStyles.bodyMedium),
      trailing: Icon(Icons.chevron_right, color: AppColors.textSecondary),
    );
  }
}

class _CustomStockSheet extends StatefulWidget {
  final String initialCurrency;
  final Future<void> Function(CustomStockDraft)? onSave;
  final Set<String> existingSymbols;
  final List<StockModel> holdings;

  const _CustomStockSheet({
    required this.initialCurrency,
    this.onSave,
    required this.existingSymbols,
    required this.holdings,
  });

  @override
  State<_CustomStockSheet> createState() => _CustomStockSheetState();
}

class _CustomStockSheetState extends State<_CustomStockSheet> {
  String? _account;
  bool get _duplicate =>
      positionExists(widget.holdings, _codeController.text, _account);
  bool _saving = false;
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();
  final _sharesController = TextEditingController();
  final _priceController = TextEditingController();
  final _imagePicker = ImagePicker();
  late String _currency;
  Uint8List? _imageBytes;
  DateTime? _executedAt;
  bool _pickingImage = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _currency = widget.initialCurrency;
    for (final controller in [
      _nameController,
      _codeController,
      _sharesController,
      _priceController,
    ]) {
      controller.addListener(_refresh);
    }
  }

  void _refresh() => setState(() {});
  bool get _canSave {
    final code = _codeController.text.trim().toUpperCase();
    final shares = CurrencyUtil.parseInput(_sharesController.text);
    final price = CurrencyUtil.parseInput(_priceController.text);
    return !_duplicate &&
        !_saving &&
        !_pickingImage &&
        _nameController.text.trim().isNotEmpty &&
        code.isNotEmpty &&
        !widget.existingSymbols.any(
          (symbol) => symbol.trim().toUpperCase() == code,
        ) &&
        shares != null &&
        shares > 0 &&
        price != null &&
        price > 0 &&
        (shares * price).isFinite;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _sharesController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  Future<void> _pickFromPhotos() async {
    await _pickImage(() async {
      final file = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
        maxWidth: 1024,
        maxHeight: 1024,
      );
      return file?.readAsBytes();
    });
  }

  Future<void> _pickFromFiles() async {
    await _pickImage(() async {
      // iOS 的 image 类型会打开相册；自定义扩展名才会使用系统文件选择器。
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'jpg',
          'jpeg',
          'png',
          'webp',
          'gif',
          'bmp',
          'heic',
          'heif',
        ],
      );
      final file = files.firstOrNull;
      if (file == null) return null;
      final length = await file.length();
      if (length != null && length > CustomStockImage.maxSourceBytes) {
        throw const CustomStockImageException(CustomStockImageFailure.tooLarge);
      }
      return file.readAsBytes();
    });
  }

  Future<void> _pickImage(Future<Uint8List?> Function() pick) async {
    if (_pickingImage) return;
    setState(() => _pickingImage = true);
    try {
      final bytes = await pick();
      if (bytes != null) {
        final normalized = await CustomStockImage.normalize(bytes);
        if (mounted) setState(() => _imageBytes = normalized);
      }
    } catch (error) {
      if (mounted) {
        CenterToast.failure(
          context,
          error,
          message: StockConfig.customStockImageFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  Future<void> _submit() async {
    if (!_canSave) return;
    final name = _nameController.text.trim();
    final code = _codeController.text.trim().toUpperCase();
    final shares = CurrencyUtil.parseInput(_sharesController.text);
    final price = CurrencyUtil.parseInput(_priceController.text);
    if (name.isEmpty) {
      CenterToast.warning(context, StockConfig.customStockNameRequired);
      return;
    }
    if (code.isEmpty) {
      CenterToast.warning(context, StockConfig.customStockCodeRequired);
      return;
    }
    final hasConflict = widget.existingSymbols.any(
      (symbol) => symbol.trim().toUpperCase() == code,
    );
    if (hasConflict) {
      CenterToast.warning(
        context,
        StockConfig.customStockCodeConflict.replaceAll('{code}', code),
      );
      return;
    }
    if (shares == null || shares <= 0) {
      CenterToast.warning(context, StockConfig.customStockInvalidShares);
      return;
    }
    if (price == null || price <= 0) {
      CenterToast.warning(context, StockConfig.customStockInvalidPrice);
      return;
    }
    final draft = CustomStockDraft(
      companyName: name,
      stockCode: code,
      institutionId: _account,
      shares: shares,
      currentPrice: price,
      currency: _currency,
      imageBytes: _imageBytes,
      executedAt: _executedAt,
    );
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.onSave?.call(draft);
      if (mounted) Navigator.pop(context, draft);
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFormSheet(
      title: StockConfig.addCustomStock,
      onClose: _saving ? null : () => Navigator.pop(context),
      closeButtonOnRight: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: AppFormSpacing.bodyWithFooterPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildImagePicker(),
                  const SizedBox(height: AppFormSpacing.inputField),
                  _buildIdentityFields(),
                  const SizedBox(height: AppFormSpacing.inputField),
                  TradingAccountField(
                    value: _account,
                    holdings: widget.holdings,
                    symbol: _codeController.text.toUpperCase(),
                    duplicate: _duplicate,
                    onChanged: (v) => setState(() => _account = v),
                  ),
                  const SizedBox(height: AppFormSpacing.inputField),
                  AppNumberField(
                    controller: _sharesController,
                    label: StockConfig.customStockShares,
                    hintText: StockConfig.customStockSharesHint,
                  ),
                  const SizedBox(height: AppFormSpacing.inputField),
                  _buildPriceField(),
                  const SizedBox(height: AppFormSpacing.inputField),
                  TradeExecutionTimeField(
                    value: _executedAt,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _executedAt = value),
                  ),
                ],
              ),
            ),
          ),
          const AppDivider(height: 1),
          OperationFeedbackAnchor(
            onFailure: (text) {
              if (_saving && mounted) setState(() => _saveError = text);
            },
            child: Padding(
              padding: AppFormSpacing.footerPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_saveError != null) ...[
                    Text(
                      _saveError!,
                      style: TextStyles.body13.copyWith(
                        color: AppColors.danger,
                      ),
                    ),
                    const SizedBox(height: AppFormSpacing.label),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: confirmButton(
                      onTap: _canSave ? _submit : null,
                      text: AppConfig.btnSave,
                      bgColor: AppColors.primaryButton,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImagePicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(StockConfig.customStockImage, style: TextStyles.body13Grey),
        const SizedBox(height: AppFormSpacing.label),
        Row(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.border,
                  width: AppBorders.width,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: _imageBytes == null
                  ? Icon(Icons.image_outlined, color: AppColors.textTertiary)
                  : Image.memory(_imageBytes!, fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickingImage ? null : _pickFromPhotos,
                    style: _imagePickerButtonStyle(),
                    icon: Icon(
                      Icons.photo_library_outlined,
                      size: 18,
                      color: AppColors.accent,
                    ),
                    label: Text(StockConfig.customStockChooseAlbum),
                  ),
                  const SizedBox(height: AppFormSpacing.label),
                  OutlinedButton.icon(
                    onPressed: _pickingImage ? null : _pickFromFiles,
                    style: _imagePickerButtonStyle(),
                    icon: Icon(
                      Icons.folder_open_outlined,
                      size: 18,
                      color: AppColors.accent,
                    ),
                    label: Text(StockConfig.customStockChooseFile),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  ButtonStyle _imagePickerButtonStyle() {
    return OutlinedButton.styleFrom(
      foregroundColor: AppColors.accent,
      backgroundColor: StockStyle.imagePickerBackground,
      disabledBackgroundColor: StockStyle.imagePickerBackground,
      side: BorderSide(
        color: StockStyle.imagePickerBorder,
        width: AppBorders.width,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  Widget _buildIdentityFields() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _buildTextField(
            label: StockConfig.customStockName,
            hint: StockConfig.customStockNameHint,
            controller: _nameController,
          ),
        ),
        const SizedBox(width: AppFormSpacing.inputField),
        Expanded(
          child: _buildTextField(
            label: StockConfig.customStockCode,
            hint: StockConfig.customStockCodeHint,
            controller: _codeController,
            capitalization: TextCapitalization.characters,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9._-]')),
              _UpperCaseTextFormatter(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTextField({
    required String label,
    required String hint,
    required TextEditingController controller,
    TextCapitalization capitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyles.body13Grey),
        const SizedBox(height: AppFormSpacing.label),
        TextField(
          controller: controller,
          textInputAction: TextInputAction.next,
          textCapitalization: capitalization,
          inputFormatters: inputFormatters,
          style: TextStyles.inputText,
          decoration: _inputDecoration(hint),
        ),
      ],
    );
  }

  Widget _buildPriceField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(StockConfig.customStockPrice, style: TextStyles.body13Grey),
        const SizedBox(height: AppFormSpacing.label),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AppNumberField(
                controller: _priceController,
                hintText: StockConfig.customStockPriceHint,
              ),
            ),
            const SizedBox(width: AppFormSpacing.inputField),
            CompactCurrencySelector(
              currency: _currency,
              onChanged: (value) => setState(() => _currency = value),
            ),
          ],
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(String hint) =>
      appInputDecoration(hintText: hint);
}

class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}
