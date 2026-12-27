import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../../ai/core/research_plan.dart';
import '../../ai/storage/research_store.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../common/app_colors.dart';
import '../common/app_tap_surface.dart';
import '../common/app_ui.dart';
import '../common/demo_scope.dart';
import '../pro/pro_page.dart';
import 'explore_page.dart';

class AnalysisExploreAction extends StatelessWidget {
  const AnalysisExploreAction(this.stocks, {super.key});
  static bool get supported =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;
  final List<StockModel> stocks;
  @override
  Widget build(BuildContext context) => !supported
      ? const SizedBox.shrink()
      : AppTapSurface(
          key: const ValueKey('analysis-explore'),
          minimumSize: const Size(44, 24),
          onTap: () => openExplore(context),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome, size: 16, color: AppColors.accent),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  L10n.t('exploreTitle'),
                  style: TextStyles.body13Bold.copyWith(
                    height: 1.1,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ],
          ),
        );
  Future<void> openExplore(BuildContext context) async {
    if (!supported) return;
    final demo = DemoScope.read(context) != null;
    final allowed = demo || await ensurePro(context, reason: ProReason.explore);
    if (!allowed || !context.mounted) return;

    bool held(ResearchStock s) => stocks.any(
      (h) =>
          !h.isCustom &&
          h.shares > 0 &&
          (h.secid == s.id || (h.secid.isEmpty && h.symbol == s.code)),
    );
    final page = demo
        ? ExplorePage.preview(isHeld: held)
        : ExplorePage(store: const SqliteResearchStore(), isHeld: held);
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }
}
