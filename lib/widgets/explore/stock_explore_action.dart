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
import '../common/floating_bottom_bar.dart';
import '../pro/pro_page.dart';
import 'explore_page.dart';

class StockExploreAction extends StatelessWidget {
  const StockExploreAction(
    this.stocks, {
    super.key,
    this.onOpen,
    this.checking = false,
  });
  static bool get supported =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;
  final List<StockModel> stocks;
  final VoidCallback? onOpen;
  final bool checking;
  @override
  Widget build(BuildContext context) => !supported
      ? const SizedBox.shrink()
      : AppTapSurface(
          key: const ValueKey('stock-explore'),
          minimumSize: const Size(44, 24),
          onTap: checking ? null : onOpen ?? () => openExplore(context),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (checking)
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.accent,
                  ),
                )
              else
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
  Future<void> openExplore(
    BuildContext context, {
    bool Function(Widget)? present,
    bool Function()? isActive,
  }) async {
    if (!supported) return;
    final demo = DemoScope.read(context) != null;
    final allowed =
        demo ||
        await ensurePro(context, reason: ProReason.explore, isActive: isActive);
    if (!allowed || !context.mounted || isActive?.call() == false) return;

    String? holdingName(ResearchStock s) => stocks
        .where(
          (h) =>
              !h.isCustom &&
              h.shares > 0 &&
              (h.secid == s.id || (h.secid.isEmpty && h.symbol == s.code)),
        )
        .firstOrNull
        ?.companyName;
    final page = demo
        ? ExplorePage.preview(holdingName: holdingName)
        : ExplorePage(
            store: const SqliteResearchStore(),
            holdingName: holdingName,
          );
    if (present?.call(page) == true) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }
}

/// Keep the stock page mounted while drilling into reports and settings.
class StockExplorePane extends StatefulWidget {
  const StockExplorePane({
    super.key,
    required this.page,
    required this.onClose,
    required this.active,
  });
  final Widget page;
  final VoidCallback onClose;
  final bool active;

  @override
  State<StockExplorePane> createState() => _StockExplorePaneState();
}

class _StockExplorePaneState extends State<StockExplorePane> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final inset = FloatingBottomBar.contentInset(context);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(bottom: inset),
        viewPadding: media.viewPadding.copyWith(bottom: inset),
      ),
      child: HeroControllerScope.none(
        child: NavigatorPopHandler(
          enabled: widget.active,
          onPopWithResult: (_) => _navigator.currentState?.maybePop(),
          child: Navigator(
            key: _navigator,
            pages: [
              // The first route represents the stock content behind this pane.
              const MaterialPage<void>(
                key: ValueKey('stocks'),
                child: SizedBox.shrink(),
              ),
              MaterialPage<void>(
                key: const ValueKey('explore'),
                child: ColoredBox(
                  color: AppColors.surfaceMuted,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: widget.page,
                    ),
                  ),
                ),
              ),
            ],
            onDidRemovePage: (page) {
              if (page.key == const ValueKey('explore')) widget.onClose();
            },
          ),
        ),
      ),
    );
  }
}
