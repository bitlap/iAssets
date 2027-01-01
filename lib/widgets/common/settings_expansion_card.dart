import 'app_press_motion.dart';
import 'app_borders.dart';
import 'app_option_tile.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_menu_selection.dart';
import 'app_ui.dart';

/// 设置的当前值或说明固定在标题下，行尾留给操作控件。
class SettingsLabel extends StatelessWidget {
  const SettingsLabel(
    this.label, {
    super.key,
    this.detail,
    this.detailDirection,
  });
  final String label;
  final String? detail;
  final TextDirection? detailDirection;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppLayout.listItemGap,
    children: [
      Text(label, style: TextStyles.bodyMedium),
      if (detail != null && detail!.isNotEmpty)
        Text(
          detail!,
          style: TextStyles.body13Grey.copyWith(height: 1.4),
          textDirection: detailDirection,
        ),
    ],
  );
}

/// 设置页通用折叠卡片 - 统一设置页中所有 ExpansionTile 卡片的样式
class SettingsExpansionCard extends StatefulWidget {
  final Widget title;
  final Widget? trailing;
  final List<Widget> children;
  final bool initiallyExpanded;
  final ValueChanged<bool>? onExpansionChanged;

  const SettingsExpansionCard({
    super.key,
    required this.title,
    this.trailing,
    required this.children,
    this.initiallyExpanded = false,
    this.onExpansionChanged,
  });

  @override
  State<SettingsExpansionCard> createState() => _SettingsExpansionCardState();
}

class _SettingsExpansionCardState extends State<SettingsExpansionCard> {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border, width: AppBorders.width),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            minTileHeight: AppOptionSpacing.height,
            initiallyExpanded: widget.initiallyExpanded,
            onExpansionChanged: widget.onExpansionChanged,
            tilePadding: const EdgeInsets.symmetric(horizontal: 16),
            childrenPadding: EdgeInsets.zero,
            title: widget.title,
            trailing: widget.trailing,
            children: widget.children,
          ),
        ),
      ),
    );
  }
}

/// 设置页可选列表项 - 用于 ExpansionTile 内的每一行
class SettingsSelectableItem extends StatelessWidget {
  final String label;
  final String? detailText;
  final bool isSelected;
  final VoidCallback onTap;

  const SettingsSelectableItem({
    super.key,
    required this.label,
    this.detailText,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return appPressTile(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: AppOptionSpacing.vertical,
        ),
        child: AppMenuSelection(
          selected: isSelected,
          child: SettingsLabel(label, detail: detailText),
        ),
      ),
    );
  }
}
