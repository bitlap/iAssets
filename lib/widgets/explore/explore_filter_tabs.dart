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
  Widget build(BuildContext context) => _ExploreFilterTabs(
    prefix: 'report-filter',
    options: ReportLinkFilter.values,
    value: value,
    label: label,
    count: (option) => option.count(total, linked),
    onChanged: onChanged,
  );
}

class _ExploreFilterTabs<T extends Object> extends StatelessWidget {
  const _ExploreFilterTabs({
    required this.prefix,
    required this.options,
    required this.value,
    required this.label,
    required this.onChanged,
    this.count,
  });

  final String prefix;
  final List<T> options;
  final T value;
  final String Function(T) label;
  final int Function(T)? count;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return AppFilterTabs<T>(
      prefix: prefix,
      options: options,
      value: value,
      label: (option) => count == null
          ? label(option)
          : '${label(option)} ${_count(count!(option))}',
      onChanged: onChanged,
    );
  }
}
