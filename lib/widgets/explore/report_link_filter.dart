part of 'explore_page.dart';

class _ReportLinkTabs extends StatelessWidget {
  const _ReportLinkTabs({
    required this.value,
    required this.total,
    required this.linked,
    required this.onChanged,
  });

  final ReportLinkFilter value;
  final int total, linked;
  final ValueChanged<ReportLinkFilter> onChanged;

  String label(ReportLinkFilter option) => L10n.t(switch (option) {
    ReportLinkFilter.all => 'activityAll',
    ReportLinkFilter.linked => 'reportsLinked',
    ReportLinkFilter.unlinked => 'reportsUnlinked',
  });

  @override
  Widget build(BuildContext context) {
    const options = ReportLinkFilter.values;
    const inset = AppSlidingTabTrack.inset;
    final style = AppSlidingTabTrack.labelStyle(context);
    return AppSlidingTabTrack(
      child: Stack(
        children: [
          const Positioned.fill(child: AppSlidingTabDividers(count: 3)),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(inset),
              child: AnimatedAlign(
                alignment: AlignmentDirectional(value.index - 1.0, 0),
                duration: AppButtonStyle.duration(
                  context,
                  AppSlidingTabTrack.animationMilliseconds,
                ),
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: 1 / options.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: AppSlidingTabTrack.selectionDecoration,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(inset),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final option in options)
                    Expanded(
                      child: Semantics(
                        selected: option == value,
                        child: AppTapSurface(
                          key: ValueKey('report-filter-${option.name}'),
                          minimumSize: const Size(
                            0,
                            AppSlidingTabTrack.minSelectionHeight,
                          ),
                          onTap: () {
                            if (option == value) return;
                            appSelectionFeedback();
                            onChanged(option);
                          },
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 7,
                                horizontal: 3,
                              ),
                              child: Text(
                                '${label(option)} ${_count(option.count(total, linked))}',
                                style: style.copyWith(
                                  color: AppSlidingTabTrack.labelColor(
                                    value.index.toDouble(),
                                    option.index,
                                  ),
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
