import '../common/app_press_motion.dart';

import 'package:material_ui/material_ui.dart';

import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../stock/trading_account.dart';

class DividendAccounts extends StatelessWidget {
  final List<Widget> children;
  const DividendAccounts({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 6, bottom: 4),
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: AppColors.surfaceMuted,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(children: children),
  );
}

class DividendAccountRow extends StatelessWidget {
  final String? institutionId;
  final Widget trailing;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool selected;
  const DividendAccountRow({
    super.key,
    required this.institutionId,
    required this.trailing,
    this.subtitle,
    this.onTap,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(8);
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        TradingAccountLabel(
          institutionId,
          size: 17,
          style: TextStyles.body13Bold,
        ),
        if (subtitle != null) Text(subtitle!, style: TextStyles.caption),
      ],
    );
    final row = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? AppColors.accent.withValues(alpha: .12) : null,
        borderRadius: radius,
      ),
      child: LayoutBuilder(
        builder: (context, box) =>
            box.maxWidth < MediaQuery.textScalerOf(context).scale(196)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [label, trailing],
              )
            : Row(
                spacing: 8,
                children: [
                  Expanded(flex: 5, child: label),
                  Expanded(flex: 4, child: trailing),
                ],
              ),
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      selected: selected,
      button: true,
      child: appPressTile(onTap: onTap, borderRadius: radius, child: row),
    );
  }
}
