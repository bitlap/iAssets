import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../../ai/research/research_desk.dart';
import '../../services/pro_service.dart';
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
          minimumSize: const Size(56, 58),
          onTap: checking ? null : onOpen ?? () => openExplore(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _icon(),
              const SizedBox(height: 3),
              Text(
                L10n.t('exploreTitle'),
                textAlign: TextAlign.center,
                style: TextStyles.sectionTitle.copyWith(
                  color: AppColors.accent,
                  height: 1.15,
                ),
              ),
            ],
          ),
        );
  Widget _icon() => SizedBox(
    width: 64,
    height: 26,
    child: checking
        ? Center(
            child: SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accent,
              ),
            ),
          )
        : ListenableBuilder(
            listenable: Listenable.merge([
              ProService.instance,
              ResearchDesk.shared,
            ]),
            child: Icon(Icons.auto_awesome, size: 26, color: AppColors.accent),
            builder: (context, icon) {
              final count =
                  DemoScope.read(context) == null && ProService.instance.isPro
                  ? ResearchDesk.shared.unreadSourceCount
                  : 0;
              return Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  icon!,
                  if (count > 0)
                    PositionedDirectional(
                      top: -5,
                      end: 0,
                      child: _unreadBadge(count),
                    ),
                ],
              );
            },
          ),
  );

  Widget _unreadBadge(int count) => Semantics(
    label: '${L10n.t("exploreUpdate")} · $count',
    excludeSemantics: true,
    child: Container(
      key: const ValueKey('stock-explore-unread'),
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

  Future<void> openExplore(
    BuildContext context, {
    bool Function(Widget)? present,
    NavigatorState? existingPane,
    bool Function()? isActive,
  }) async {
    if (!supported) return;
    final demo = DemoScope.read(context) != null;
    final target = !demo && ProService.instance.isPro
        ? ResearchDesk.shared.latestUnread
        : null;
    if (existingPane != null && target == null) return;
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
            initialNews: target,
            newsOnly: existingPane != null,
            holdingName: holdingName,
          );
    if (existingPane != null) {
      if (existingPane.mounted) {
        existingPane.push(MaterialPageRoute<void>(builder: (_) => page));
      }
      return;
    }
    if (present?.call(page) == true) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }
}

/// Keep the stock page mounted while drilling into reports and settings.
class StockExplorePane extends StatelessWidget {
  const StockExplorePane({
    super.key,
    required this.navigator,
    required this.page,
    required this.onClose,
    required this.active,
  });
  final Widget page;
  final VoidCallback onClose;
  final bool active;

  final GlobalKey<NavigatorState> navigator;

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
          enabled: active,
          onPopWithResult: (_) => navigator.currentState?.maybePop(),
          child: Navigator(
            key: navigator,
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
                      child: page,
                    ),
                  ),
                ),
              ),
            ],
            onDidRemovePage: (page) {
              if (page.key == const ValueKey('explore')) onClose();
            },
          ),
        ),
      ),
    );
  }
}
