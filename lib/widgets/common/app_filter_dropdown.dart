import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'app_ui.dart';
import 'form_sheet.dart';
import 'app_menu_layout.dart';

/// 表单与资产组合筛选共用的选择器，支持以空值表示“全部”。
class AppFilterDropdown<T> extends StatefulWidget {
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final TextStyle? style;

  const AppFilterDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.style,
  });

  @override
  State<AppFilterDropdown<T>> createState() => _AppFilterDropdownState<T>();
}

class _AppFilterDropdownState<T> extends State<AppFilterDropdown<T>> {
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
    final textStyle = Theme.of(
      context,
    ).textTheme.bodyMedium!.merge(widget.style ?? TextStyles.body13);
    final labels = widget.items.map((item) {
      final child = item.child;
      return child is Text
          ? child.data ?? child.textSpan?.toPlainText() ?? ''
          : '';
    }).toList();
    final menu = appMenuConstraints(context, labels, style: textStyle);
    return TapRegion(
      onTapOutside: (_) => _focusNode.unfocus(),
      child: ButtonTheme.fromButtonThemeData(
        data: ButtonTheme.of(context).copyWith(alignedDropdown: false),
        child: AnimatedBuilder(
          animation: _focusNode,
          builder: (context, _) => InputDecorator(
            isFocused: _focusNode.hasFocus,
            decoration: appInputDecoration(),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: selectedValue,
                focusNode: _focusNode,
                dropdownColor: AppColors.surfaceMenu,
                style: textStyle,
                isExpanded: true,
                isDense: true,
                itemHeight: null,
                menuWidth: menu.maxWidth,
                borderRadius: BorderRadius.circular(12),
                menuMaxHeight: menu.maxHeight,
                iconEnabledColor: AppColors.textSecondary,
                selectedItemBuilder: (_) => [
                  for (var i = 0; i < widget.items.length; i++)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: labels[i].isNotEmpty
                          ? Text(
                              labels[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : widget.items[i].child,
                    ),
                ],
                items: [
                  for (var i = 0; i < widget.items.length; i++)
                    DropdownMenuItem<T>(
                      value: widget.items[i].value,
                      enabled: widget.items[i].enabled,
                      onTap: widget.items[i].onTap,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: labels[i].isNotEmpty
                            ? Text(labels[i], style: textStyle)
                            : widget.items[i].child,
                      ),
                    ),
                ],
                onChanged: (value) {
                  _focusNode.unfocus();
                  widget.onChanged(value);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
