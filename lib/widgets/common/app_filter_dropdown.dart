import 'app_glass.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_menu_layout.dart';
import 'app_popup_menu.dart';
import 'app_menu_selection.dart';
import 'app_ui.dart';
import 'form_sheet.dart';

/// 表单与资产组合筛选共用的选择器，支持以空值表示“全部”。
class AppFilterDropdown<T> extends StatefulWidget {
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final TextStyle? style;
  final bool wrapSelectedLabel;

  /// Optional compact representation for the field only, not the menu.
  final Widget? selectedChild;

  const AppFilterDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.style,
    this.wrapSelectedLabel = false,
    this.selectedChild,
  });

  @override
  State<AppFilterDropdown<T>> createState() => _AppFilterDropdownState<T>();
}

class _AppFilterDropdownState<T> extends State<AppFilterDropdown<T>> {
  bool _open = false;
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedValue = widget.items.any((item) => item.value == widget.value)
        ? widget.value
        : null;
    final textStyle = Theme.of(context).textTheme.bodyMedium!
        .merge(widget.style ?? TextStyles.body13);
    final items = widget.items;
    final selected = items.indexWhere((item) => item.value == selectedValue);
    Widget label(int index, {bool compact = false}) {
      final child = items[index].child;
      if (child is Text && child.data != null) {
        return Text(
          child.data!,
          style: textStyle,
          maxLines: compact ? 1 : null,
          overflow: compact ? TextOverflow.ellipsis : null,
        );
      }
      return DefaultTextStyle(style: textStyle, child: child);
    }

    Future<void> open() async {
      if (_open || items.isEmpty) return;
      FocusScope.of(context).unfocus();
      setState(() => _open = true);
      // 表单下方有固定操作区，向上展开时同时避开字段标题。
      BuildContext? group;
      context.visitAncestorElements((ancestor) {
        if (ancestor.widget is AppFormFieldGroup) {
          group = ancestor;
          return false;
        }
        if (ancestor.widget is AppFormSheet) return false;
        return true;
      });
      final box = context.findRenderObject()! as RenderBox;
      try {
        // 返回索引，以便区分选中空值（全部）和在外面点按关闭。
        final index = await showAppMenu<int>(
          context: group ?? context,
          constraints: appFieldMenuConstraints(context, box.size.width),
          preferAbove: group != null,
          menuPadding: const EdgeInsets.symmetric(vertical: 4),
          items: [
            for (var i = 0; i < items.length; i++)
              PopupMenuItem<int>(
                value: i,
                enabled: items[i].enabled,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: AppMenuSelection(
                  selected: i == selected,
                  child: label(i),
                ),
              ),
          ],
        );
        if (!mounted || index == null) return;
        items[index].onTap?.call();
        if (mounted) widget.onChanged(items[index].value);
      } finally {
        if (mounted) {
          _focusNode.unfocus();
          setState(() => _open = false);
        }
      }
    }

    final field = TapRegion(
      onTapOutside: (_) => _focusNode.unfocus(),
      child: Semantics(
        button: true,
        expanded: _open,
        child: InkWell(
          onTap: items.isEmpty ? null : open,
          focusNode: _focusNode,
          borderRadius: BorderRadius.circular(16),
          child: InputDecorator(
            decoration:
                context.findAncestorWidgetOfExactType<AppFormSheet>() != null
                ? appInputDecoration()
                : appInputDecoration().copyWith(fillColor: Colors.transparent),
            isFocused: _open,
            child: Row(
              children: [
                Expanded(
                  child: selected < 0
                      ? const SizedBox.shrink()
                      : widget.selectedChild ??
                            label(selected, compact: !widget.wrapSelectedLabel),
                ),
                Icon(
                  _open ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                  color: _open ? AppColors.accent : AppColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (context.findAncestorWidgetOfExactType<AppFormSheet>() != null) {
      return field;
    }
    return AppGlass(
      shadow: false,
      borderRadius: BorderRadius.circular(16),
      child: field,
    );
  }
}
