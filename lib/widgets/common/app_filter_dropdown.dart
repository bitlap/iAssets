import 'app_press_motion.dart';
import 'app_glass.dart';

import 'package:material_ui/material_ui.dart';

import 'app_button_style.dart';
import 'app_colors.dart';
import 'app_menu_layout.dart';
import 'app_popup_menu.dart';
import 'app_menu_selection.dart';
import 'app_ui.dart';
import 'form_sheet.dart';

/// 统一账户图标和名称的起点，长按可查看被截断的完整名称。
class AccountFilterLabel extends StatelessWidget {
  const AccountFilterLabel({super.key, required this.icon, required this.name});
  final Widget icon;
  final String name;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: name,
    excludeFromSemantics: true,
    child: Row(
      spacing: AppLayout.sectionGap,
      children: [
        SizedBox.square(dimension: 20, child: icon),
        Expanded(
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
  );
}

/// 表单与资产组合筛选共用的选择器，支持以空值表示“全部”。
class AppFilterDropdown<T> extends StatefulWidget {
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final TextStyle? style;
  final bool wrapSelectedLabel;
  final Color? accountAccent;

  /// Optional compact representation for the field only, not the menu.
  final Widget? selectedChild;

  const AppFilterDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.style,
    this.accountAccent,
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
    final enabled = items.any((item) => item.enabled);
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
      return DefaultTextStyle(
        style: textStyle,
        maxLines: compact ? 1 : null,
        overflow: compact ? TextOverflow.ellipsis : TextOverflow.clip,
        child: child,
      );
    }

    final inSheet =
        context.findAncestorWidgetOfExactType<AppFormSheet>() != null;
    final accent = inSheet ? null : widget.accountAccent;
    final account = accent != null;

    Widget menuRow(int index) {
      final current = index == selected;
      final row = AppMenuSelection(
        selected: current,
        checkColor: accent,
        child: label(index),
      );
      if (accent == null) return row;
      return Container(
        constraints: const BoxConstraints(minHeight: 44),
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: current
            ? BoxDecoration(
                color: accent.withValues(alpha: AppColors.isDark ? .12 : .07),
                borderRadius: BorderRadius.circular(12),
              )
            : null,
        child: row,
      );
    }

    Future<void> open() async {
      if (_open || !enabled) return;
      final choices = [for (final item in items) item.value];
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
                padding: account
                    ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
                    : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: menuRow(i),
              ),
          ],
        );
        if (!mounted || index == null) return;
        // 刷新可能重排、移除或禁用选项，按值核对最新状态。
        final value = choices[index];
        final choice = widget.items
            .where((item) => item.value == value)
            .firstOrNull;
        if (choice == null || !choice.enabled) return;
        choice.onTap?.call();
        if (mounted) widget.onChanged(value);
      } finally {
        if (mounted) {
          _focusNode.unfocus();
          setState(() => _open = false);
        }
      }
    }

    var decoration = appInputDecoration().copyWith(enabled: enabled);
    if (accent != null) {
      final filtered = selectedValue != null;
      final dark = AppColors.isDark;
      final tint = dark ? .09 : .05;
      final outline = decoration.border!;
      decoration = decoration.copyWith(
        fillColor: filtered || _open
            ? Color.alphaBlend(
                accent.withValues(alpha: tint),
                AppColors.surface,
              )
            : AppColors.surfaceMuted,
        enabledBorder: outline.copyWith(
          borderSide: outline.borderSide.copyWith(
            color: filtered
                ? accent.withValues(alpha: .32)
                : AppColors.controlBorder,
          ),
        ),
        focusedBorder: outline.copyWith(
          borderSide: outline.borderSide.copyWith(
            color: accent.withValues(alpha: .65),
          ),
        ),
      );
    } else if (!inSheet) {
      decoration = decoration.copyWith(fillColor: Colors.transparent);
    }
    final field = TapRegion(
      onTapOutside: (_) => _focusNode.unfocus(),
      child: Semantics(
        button: true,
        expanded: _open,
        enabled: enabled,
        child: InkWell(
          onTap: enabled ? open : null,
          focusNode: _focusNode,
          borderRadius: BorderRadius.circular(16),
          child: InputDecorator(
            decoration: decoration,
            isFocused: _open,
            isEmpty: selected < 0,
            child: Row(
              children: [
                Expanded(
                  child: selected < 0
                      ? const SizedBox.shrink()
                      : widget.selectedChild ??
                            label(selected, compact: !widget.wrapSelectedLabel),
                ),
                AnimatedRotation(
                  turns: _open ? .5 : 0,
                  duration: AppButtonStyle.duration(
                    context,
                    appMenuTransitionMs,
                  ),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    account
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.arrow_drop_down,
                    color:
                        enabled && (_open || (account && selectedValue != null))
                        ? accent ?? AppColors.accent
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return AppPressMotion(
      enabled: enabled,
      effect: AppPress.choice,
      child: account || inSheet
          ? field
          : AppGlass(
              shadow: false,
              borderRadius: BorderRadius.circular(16),
              child: field,
            ),
    );
  }
}
