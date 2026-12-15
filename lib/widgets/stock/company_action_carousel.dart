import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import 'company_action_notice.dart';
export 'company_action_notice.dart' show CompanyActionItem;

/// One stable-height slot per stock. Only gestures change pages; never auto-plays.
class CompanyActionCarousel extends StatefulWidget {
  final List<CompanyActionItem> items;
  const CompanyActionCarousel({super.key, required this.items});
  @override
  State<CompanyActionCarousel> createState() => _CompanyActionCarouselState();
}

class _CompanyActionCarouselState extends State<CompanyActionCarousel> {
  final _controller = PageController();
  int _page = 0;
  @override
  void didUpdateWidget(CompanyActionCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.items.map((e) => e.id).toList(),
        ids = widget.items.map((e) => e.id).toList();
    if (oldIds.join('|') == ids.join('|')) return;
    final current = oldIds.isNotEmpty
        ? oldIds[_page.clamp(0, oldIds.length - 1)]
        : null;
    final retained = ids.indexOf(current ?? '');
    _page = retained >= 0
        ? retained
        : (_page.clamp(0, math.max(0, ids.length - 1)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controller.hasClients && widget.items.isNotEmpty) {
        _controller.jumpToPage(_page);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _height(BuildContext context, double width) {
    double measure(String value, TextStyle style) {
      final p = TextPainter(
        text: TextSpan(
          text: value,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: math.max(1, width - 72));
      final h = p.height;
      p.dispose();
      return h;
    }

    return widget.items
        .fold(
          56.0,
          (height, item) => math.max(
            height,
            16 +
                math.max(
                  18,
                  measure(
                        item.title,
                        TextStyles.body13.copyWith(fontWeight: FontWeight.w600),
                      ) +
                      4 +
                      measure(item.subtitle, TextStyles.caption),
                ),
          ),
        )
        .ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    if (widget.items.length == 1 && widget.items.single.compactDividend) {
      return Padding(
        padding: const EdgeInsets.only(top: AppLayout.listItemGap),
        child: CompanyActionNotice(item: widget.items.single, compact: true),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppLayout.listItemGap),
      child: LayoutBuilder(
        builder: (context, c) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: _height(context, c.maxWidth),
              child: PageView.builder(
                key: const ValueKey('company-action-pages'),
                controller: _controller,
                itemCount: widget.items.length,
                onPageChanged: (value) {
                  if (mounted && widget.items.isNotEmpty) {
                    setState(
                      () => _page = value.clamp(0, widget.items.length - 1),
                    );
                  }
                },
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  return item.split != null
                      ? CorporateActionNotice(
                          event: item.split!,
                          onTap: item.onTap,
                          presentation: item,
                        )
                      : CompanyActionNotice(item: item);
                },
              ),
            ),
            if (widget.items.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 2,
                  children: [
                    for (var i = 0; i < widget.items.length; i++)
                      Semantics(
                        button: true,
                        selected: i == _page,
                        label: L10n.t('corporateActions'),
                        value: '${i + 1}/${widget.items.length}',
                        child: GestureDetector(
                          onTap: () => _controller.animateToPage(
                            i,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                          ),
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i == _page
                                    ? AppColors.accent
                                    : AppColors.textTertiary.withValues(
                                        alpha: .35,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
