import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';

class ExploreUnreadBadge extends StatelessWidget {
  const ExploreUnreadBadge(this.count, {super.key});
  final int count;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '${L10n.t("exploreUpdate")} · $count',
    excludeSemantics: true,
    child: Container(
      alignment: Alignment.center,
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: AppColors.danger,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textScaler: TextScaler.noScaling,
        style: TextStyles.valueSmall.copyWith(color: Colors.white, height: 1),
      ),
    ),
  );
}
