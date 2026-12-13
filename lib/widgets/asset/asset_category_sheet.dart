import '../common/app_borders.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_menu_layout.dart';
import '../common/app_menu_selection.dart';
import '../common/app_option_tile.dart';
import '../common/action_sheet.dart';
import 'package:flutter/material.dart';

import '../../config/asset_config.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../models/asset_category.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';
import '../common/form_sheet.dart';
import '../../utils/center_toast.dart';
import 'asset_style.dart';

IconData assetCategoryIcon(AssetCategory category) {
  if (category.id.contains('property')) return Icons.home_outlined;
  if (category.id.contains('retirement') ||
      category.id.contains('Retirement') ||
      category.id.contains('Mpf') ||
      category.id.contains('Pension')) {
    return Icons.account_balance_wallet_outlined;
  }
  return switch (category.calculationType) {
    AssetType.cash => Icons.payments_outlined,
    AssetType.current => Icons.account_balance_outlined,
    AssetType.timeDeposit => Icons.savings_outlined,
    AssetType.wealthProduct => Icons.monetization_on_outlined,
    AssetType.providentFund => Icons.home_work_outlined,
  };
}

Color assetCategoryColor(AssetCategory category) {
  if (category.id.contains('property')) return AssetStyle.provident;
  if (category.id.contains('retirement') ||
      category.id.contains('Retirement') ||
      category.id.contains('Mpf') ||
      category.id.contains('Pension')) {
    return AssetStyle.deposit;
  }
  return switch (category.calculationType) {
    AssetType.cash => AssetStyle.cash,
    AssetType.current => AssetStyle.current,
    AssetType.timeDeposit => AssetStyle.deposit,
    AssetType.wealthProduct => AssetStyle.wealth,
    AssetType.providentFund => AssetStyle.provident,
  };
}

Future<AssetCategory?> showAssetCategorySheet(
  BuildContext context, {
  required List<AssetCategory> categories,
  Set<String> usedCategoryIds = const {},
  required Future<bool> Function(AssetCategory) onCreate,
  required Future<bool> Function(AssetCategory, String) onRename,
  required Future<bool> Function(AssetCategory) onDelete,
}) => showAppBottomSheet<AssetCategory>(
  context: context,
  builder: (sheetContext) => _CategorySheet(
    categories: categories.where((category) {
      return AssetCategory.availableInPicker(
        category,
        AssetCategory.defaultTemplateRegion(L10n.deviceLocale.countryCode),
        hasAssets: usedCategoryIds.contains(category.id),
      );
    }).toList(),
    onCreate: onCreate,
    onRename: onRename,
    onDelete: onDelete,
  ),
);

class _CategorySheet extends StatefulWidget {
  final List<AssetCategory> categories;
  final Future<bool> Function(AssetCategory) onCreate;
  final Future<bool> Function(AssetCategory, String) onRename;
  final Future<bool> Function(AssetCategory) onDelete;

  const _CategorySheet({
    required this.categories,
    required this.onCreate,
    required this.onRename,
    required this.onDelete,
  });

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  late List<AssetCategory> categories;

  @override
  void initState() {
    super.initState();
    categories = List.of(widget.categories);
  }

  Future<void> _createTemplate() async {
    try {
      final category = await _showTemplateDialog(context, categories);
      if (category == null || !mounted) return;
      if (!await widget.onCreate(category)) {
        if (mounted) {
          CenterToast.error(context, AssetConfig.categoryAlreadyExists);
        }
        return;
      }
      if (mounted) Navigator.of(context).pop(category);
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    }
  }

  Future<void> _createCustom() async {
    try {
      final category = await _showCustomDialog(context);
      if (category == null || !mounted) return;
      if (!await widget.onCreate(category)) {
        if (mounted) {
          CenterToast.error(context, AssetConfig.categoryAlreadyExists);
        }
        return;
      }
      if (mounted) Navigator.of(context).pop(category);
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    }
  }

  Future<void> _rename(AssetCategory category) async {
    if (category.isBuiltIn) return;
    final name = await showRenameAssetCategoryDialog(context, category);
    if (name == null || !mounted) return;
    try {
      if (!await widget.onRename(category, name)) {
        if (mounted) {
          CenterToast.error(context, AssetConfig.categoryNameInvalid);
        }
        return;
      }
    } catch (error) {
      if (mounted) {
        CenterToast.failure(
          context,
          error,
          message: AssetConfig.assetSaveFailed,
        );
      }
      return;
    }
    setState(() {
      final index = categories.indexWhere((item) => item.id == category.id);
      if (index >= 0) categories[index] = category.renamed(name);
    });
  }

  Future<void> _delete(AssetCategory category) async {
    try {
      if (!await widget.onDelete(category)) {
        if (mounted) {
          CenterToast.error(context, AssetConfig.categoryDeleteBlocked);
        }
        return;
      }
      setState(() => categories.removeWhere((item) => item.id == category.id));
    } catch (error) {
      if (mounted) CenterToast.failure(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppActionSheet(
      title: AssetConfig.titleAddAsset,
      footer: LayoutBuilder(
        builder: (context, constraints) {
          final template = ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: cancelButton(
              onTap: _createTemplate,
              text: AssetConfig.categoryTemplates,
            ),
          );
          final custom = ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: confirmButton(
              onTap: _createCustom,
              autoLoading: false,
              text: AssetConfig.categoryCustom,
              bgColor: AppColors.primaryButton,
            ),
          );
          if ((constraints.maxWidth < 360 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.2) &&
              appSheetConstraints(context).maxHeight > 400) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [template, const SizedBox(height: 12), custom],
            );
          }
          return Row(
            children: [
              Expanded(child: template),
              const SizedBox(width: 12),
              Expanded(child: custom),
            ],
          );
        },
      ),
      child: AppOptionList(
        children: [for (final category in categories) _categoryTile(category)],
      ),
    );
  }

  Widget _categoryTile(AssetCategory category) {
    final color = assetCategoryColor(category);
    final menuTextStyle = DefaultTextStyle.of(
      context,
    ).style.merge(TextStyles.bodyRegular);
    return appOptionTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: .12),
        child: Icon(assetCategoryIcon(category), color: color),
      ),
      title: Text(
        AssetConfig.labelForCategory(category),
        style: TextStyles.bodyRegular,
      ),
      subtitle: Text(
        _valueTypeLabel(category.calculationType),
        style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
      ),
      trailing: category.isBuiltIn
          ? null
          : PopupMenuButton<String>(
              tooltip: AssetConfig.categoryManage,
              color: AppColors.surfaceMenu,
              icon: Icon(
                Icons.more_horiz,
                size: 18,
                color: AppColors.textSecondary,
              ),
              iconSize: 18,
              padding: EdgeInsets.zero,
              menuPadding: const EdgeInsets.symmetric(vertical: 4),
              constraints: appTextMenuConstraints(context, [
                AssetConfig.categoryRename,
                if (!category.isBuiltIn) AssetConfig.categoryDelete,
              ], menuTextStyle),
              onSelected: (action) =>
                  action == 'rename' ? _rename(category) : _delete(category),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'rename',
                  height: 48,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Text(AssetConfig.categoryRename, style: menuTextStyle),
                ),
                if (!category.isBuiltIn)
                  PopupMenuItem(
                    value: 'delete',
                    height: 48,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Text(
                      AssetConfig.categoryDelete,
                      style: menuTextStyle,
                    ),
                  ),
              ],
            ),
      onTap: () => Navigator.of(context).pop(category),
    );
  }
}

String _valueTypeLabel(AssetType type) => switch (type) {
  AssetType.timeDeposit => AssetConfig.categoryValueDeposit,
  AssetType.wealthProduct => AssetConfig.categoryValueNav,
  _ => AssetConfig.categoryValueBalance,
};

Future<AssetCategory?> _showTemplateDialog(
  BuildContext context,
  List<AssetCategory> existing,
) => showAppBottomSheet<AssetCategory>(
  context: context,
  builder: (dialogContext) {
    var region = AssetCategory.defaultTemplateRegion(
      L10n.deviceLocale.countryCode,
    );
    return StatefulBuilder(
      builder: (context, setState) {
        final templates = AssetCategory.templatesForRegion(region);
        return AppFormSheet(
          title: AssetConfig.categoryTemplates,
          closeButtonOnRight: true,
          onClose: () => Navigator.pop(context),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppFormSpacing.inset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppFormFieldGroup(
                  label: AssetConfig.categoryRegion,
                  child: _templateRegionMenu(
                    value: region,
                    onSelected: (value) => setState(() => region = value),
                  ),
                ),
                const SizedBox(height: 12),
                AppOptionList(
                  children: [
                    for (final template in templates)
                      _templateTile(dialogContext, template, existing),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  },
);

Widget _templateTile(
  BuildContext context,
  AssetCategory template,
  List<AssetCategory> existing,
) => appOptionTile(
  contentPadding: EdgeInsets.zero,
  title: Text(
    AssetConfig.labelForCategory(template),
    style: TextStyles.bodyRegular,
  ),
  subtitle: Text(
    _valueTypeLabel(template.calculationType),
    style: TextStyles.body13.copyWith(color: AppColors.textSecondary),
  ),
  enabled: !existing.any((item) => item.id == template.id),
  onTap: existing.any((item) => item.id == template.id)
      ? null
      : () => Navigator.of(context).pop(template),
);

Future<AssetCategory?> _showCustomDialog(BuildContext context) =>
    showAppBottomSheet<AssetCategory>(
      context: context,
      builder: (dialogContext) => const _CustomCategoryDialog(),
    );

class _CustomCategoryDialog extends StatefulWidget {
  const _CustomCategoryDialog();

  @override
  State<_CustomCategoryDialog> createState() => _CustomCategoryDialogState();
}

Widget _templateRegionMenu({
  required String value,
  required ValueChanged<String> onSelected,
}) => LayoutBuilder(
  builder: (context, constraints) => PopupMenuButton<String>(
    key: const ValueKey('asset-template-region-selector'),
    tooltip: AssetConfig.categoryRegion,
    initialValue: value,
    position: PopupMenuPosition.under,
    offset: const Offset(0, 4),
    constraints: appFieldMenuConstraints(context, constraints.maxWidth),
    color: AppColors.surfaceMenu,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: AppColors.overlayBorder, width: AppBorders.width),
    ),
    onSelected: onSelected,
    itemBuilder: (context) => [
      for (final region in ['global', 'US', 'HK', 'CN'])
        PopupMenuItem(
          value: region,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: AppMenuSelection(
            selected: region == value,
            child: Text(
              AssetConfig.regionLabel(region),
              style: TextStyles.bodyRegular,
            ),
          ),
        ),
    ],
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(
          color: AppColors.controlBorder,
          width: AppBorders.width,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              AssetConfig.regionLabel(value),
              style: TextStyles.bodyRegular,
            ),
          ),
          Icon(Icons.arrow_drop_down, color: AppColors.textSecondary),
        ],
      ),
    ),
  ),
);

class _CustomCategoryDialogState extends State<_CustomCategoryDialog> {
  @override
  void initState() {
    super.initState();
    nameController.addListener(_refresh);
  }

  void _refresh() => setState(() {});
  final nameController = TextEditingController();
  AssetType type = AssetType.cash;

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppSheetForm(
    title: AssetConfig.categoryCustom,
    confirmText: L10n.t('btnSave'),
    confirmEnabled: nameController.text.trim().isNotEmpty,
    onConfirm: () {
      final name = nameController.text.trim();
      if (name.isEmpty) {
        CenterToast.error(context, AssetConfig.categoryNameInvalid);
        return;
      }
      Navigator.of(context).pop(AssetCategory.custom(name, type));
    },
    fields: [
      AppFormFieldGroup(
        label: AssetConfig.categoryName,
        child: TextField(
          controller: nameController,
          maxLength: 32,
          autofocus: true,
          style: TextStyles.bodyRegular,
          decoration: appInputDecoration(hintText: AssetConfig.categoryName),
        ),
      ),
      const SizedBox(height: 12),
      AppFormFieldGroup(
        label: AssetConfig.categoryCalculation,
        child: _categoryDropdown<AssetType>(
          value: type,
          items: [
            for (final value in [
              AssetType.cash,
              AssetType.timeDeposit,
              AssetType.wealthProduct,
            ])
              DropdownMenuItem(
                value: value,
                child: Text(_valueTypeLabel(value)),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => type = value);
          },
        ),
      ),
    ],
  );
}

Future<String?> showRenameAssetCategoryDialog(
  BuildContext context,
  AssetCategory category,
) => category.isBuiltIn
    ? Future.value(null)
    : showAppBottomSheet<String>(
        context: context,
        builder: (dialogContext) => _RenameCategoryDialog(category: category),
      );

class _RenameCategoryDialog extends StatefulWidget {
  final AssetCategory category;

  const _RenameCategoryDialog({required this.category});

  @override
  State<_RenameCategoryDialog> createState() => _RenameCategoryDialogState();
}

class _RenameCategoryDialogState extends State<_RenameCategoryDialog> {
  late final TextEditingController controller;

  @override
  void initState() {
    super.initState();
    controller = TextEditingController(
      text: AssetConfig.labelForCategory(widget.category),
    );
    controller.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppSheetForm(
    title: AssetConfig.categoryRename,
    confirmText: AssetConfig.categorySave,
    confirmEnabled:
        controller.text.trim().isNotEmpty &&
        controller.text.trim() !=
            AssetConfig.labelForCategory(widget.category).trim(),
    onConfirm: () => Navigator.of(context).pop(controller.text.trim()),
    fields: [
      AppFormFieldGroup(
        label: AssetConfig.categoryName,
        child: TextField(
          controller: controller,
          maxLength: 32,
          autofocus: true,
          style: TextStyles.bodyRegular,
          decoration: appInputDecoration(hintText: AssetConfig.categoryName),
        ),
      ),
    ],
  );
}

Widget _categoryDropdown<T>({
  required T value,
  required List<DropdownMenuItem<T>> items,
  required ValueChanged<T?> onChanged,
}) => AppFilterDropdown<T>(
  value: value,
  items: items,
  style: TextStyles.bodyRegular,
  onChanged: onChanged,
);
