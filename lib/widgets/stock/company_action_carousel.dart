import '../common/app_button_style.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import 'company_action_notice.dart';
export 'company_action_notice.dart' show CompanyActionItem;

/// One stable-height slot per stock. Only gestures change pages; never auto-plays.
class CompanyActionCarousel extends StatefulWidget {
  // 圆点触控区的上下内边距已占用部分视觉间距。
  static const _dotPadding = 6.0;
  static const dotOuterGap = AppLayout.sectionGap - _dotPadding;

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

  ({double height, Map<CompanyActionItem, String> titles}) _layout(
    BuildContext context,
    double width,
  ) {
    final base = DefaultTextStyle.of(context).style;
    final bold = MediaQuery.boldTextOf(context);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    Size measure(String value, TextStyle style, double available) {
      final textStyle = base.merge(style);
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: bold
              ? textStyle.copyWith(fontWeight: FontWeight.bold)
              : textStyle,
        ),
        textDirection: direction,
        textScaler: scaler,
        locale: locale,
      )..layout(maxWidth: math.max(1, available));
      final size = painter.size;
      painter.dispose();
      return size;
    }

    // 按最高一页预留空间。派息优先同排，放不下时和 Wrap 一样将日期移至下一行。
    double height = 44;
    final titles = <CompanyActionItem, String>{};
    for (final item in widget.items) {
      if (item.compactDividend) {
        const padding = CompanyActionNotice.dividendPadding;
        final available =
            width -
            padding.horizontal -
            CompanyActionNotice.arrowSize -
            (item.manuallyAdjusted
                ? CompanyActionNotice.editSize + AppLayout.listItemGap
                : 0);
        final style = CompanyActionNotice.dividendStyle;
        var title = measure(item.title, style, double.infinity);
        // 只有金额一行本身已经放不下时，才改用派息记录的「每股」短标签。
        if (title.width > available) {
          final text = item.shortTitle ?? item.title;
          titles[item] = text;
          title = measure(text, style, available);
        }
        if (widget.items.length == 1) continue;
        final date = measure(item.subtitle, TextStyles.caption, available);
        final lines =
            title.width + AppLayout.sectionGap + date.width <= available
            ? math.max(title.height, date.height)
            : title.height + AppLayout.listItemGap + date.height;
        height = math.max(height, padding.vertical + lines);
      } else if (item.split != null) {
        // 拆合股无前置图标，标题和时间优先同排，放不下时再换行。
        final available = width - 20 - 8 - (item.onDismiss != null ? 48 : 18);
        final style = TextStyles.body13.copyWith(fontWeight: FontWeight.w600);
        final title = measure(item.title, style, available);
        final subtitle = measure(item.subtitle, TextStyles.caption, available);
        final lines =
            title.width + AppLayout.sectionGap + subtitle.width <= available
            ? math.max(title.height, subtitle.height)
            : title.height + AppLayout.listItemGap + subtitle.height;
        height = math.max(height, 16 + lines);
      } else {
        final title = measure(
          item.title,
          TextStyles.body13.copyWith(fontWeight: FontWeight.w600),
          width - 72,
        );
        final subtitle = measure(item.subtitle, TextStyles.caption, width - 72);
        height = math.max(
          height,
          math.max(
            56,
            16 + title.height + AppLayout.listItemGap + subtitle.height,
          ),
        );
      }
    }
    return (height: height.ceilToDouble(), titles: titles);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppLayout.listItemGap),
      child: LayoutBuilder(
        builder: (context, c) {
          final layout = _layout(context, c.maxWidth);
          if (widget.items.length == 1 && widget.items.single.compactDividend) {
            final item = widget.items.single;
            return CompanyActionNotice(
              item: item,
              compactTitle: layout.titles[item],
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: layout.height,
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
                        : CompanyActionNotice(
                            item: item,
                            compactTitle: layout.titles[item],
                          );
                  },
                ),
              ),
              if (widget.items.length > 1)
                Padding(
                  padding: const EdgeInsets.only(
                    top: CompanyActionCarousel.dotOuterGap,
                  ),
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
                            onTap: () {
                              final duration = AppButtonStyle.duration(
                                context,
                                220,
                              );
                              if (duration == Duration.zero) {
                                _controller.jumpToPage(i);
                              } else {
                                _controller.animateToPage(
                                  i,
                                  duration: duration,
                                  curve: Curves.easeOut,
                                );
                              }
                            },
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.all(
                                CompanyActionCarousel._dotPadding,
                              ),
                              child: AnimatedContainer(
                                duration: AppButtonStyle.duration(context),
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
          );
        },
      ),
    );
  }
}
