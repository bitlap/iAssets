part of 'explore_page.dart';

String _count(int count) =>
    NumberFormat.decimalPattern(L10n.intlLocale).format(count);

String _countLabel(String key, int count) =>
    '${L10n.t(key)} · ${_count(count)}';

String _sectionTotal(int count) =>
    L10n.t('sectionTotal').replaceAll('{n}', _count(count));

String _stockCount(int count) =>
    L10n.t('dividendStockCount').replaceAll('{n}', _count(count));

/// Glass belongs to navigation, never to every row of a long feed.
Widget _navGlass(Widget child) {
  final glass = AppGlass(
    shadow: false,
    borderRadius: BorderRadius.circular(24),
    child: Material(type: MaterialType.transparency, child: child),
  );

  return child is IconButton && child.onPressed != null
      ? AppPressMotion(effect: AppPress.icon, child: glass)
      : glass;
}

typedef _ExploreText = ExploreText;

// Interactive rows already supply vertical padding and a minimum tap target.
Widget _interactivePanel(Widget child) => DetailPanel.list(
  child: Material(type: MaterialType.transparency, child: child),
);

const _pageInset = 16.0;
const _pagePadding = EdgeInsets.fromLTRB(
  _pageInset,
  AppLayout.sectionGap,
  _pageInset,
  _pageInset,
);
const _gap = SizedBox(height: AppLayout.sectionGap);
const _searchPadding = EdgeInsets.symmetric(
  horizontal: _pageInset,
  vertical: AppLayout.sectionGap,
);

Widget _sourceSelection(bool selected) => Icon(
  selected ? Icons.check_circle : Icons.radio_button_unchecked,
  color: selected ? AppColors.accent : AppColors.textSecondary,
);

// The dark red used for solid buttons needs a lighter foreground on dark cards.
Color get _deleteColor =>
    AppColors.isDark ? AppColors.danger : AppColors.destructiveButton;

Widget _deleteAction(String label, VoidCallback? onPressed, {Key? key}) =>
    TextButton(
      key: key,
      style: TextButton.styleFrom(
        foregroundColor: _deleteColor,
        disabledForegroundColor: AppColors.textSecondary,
        textStyle: _ExploreText.title,
      ),
      onPressed: onPressed,
      child: Text(label),
    );

Widget get _disclosure =>
    Icon(Icons.chevron_right, size: 18, color: AppColors.textSecondary);

InputDecoration _searchDecoration(
  BuildContext context,
  String hint,
  VoidCallback? clear,
) => appInputDecoration(hintText: hint).copyWith(
  hintMaxLines: 1,
  prefixIcon: const Icon(Icons.search, size: 20),
  suffixIcon: clear == null
      ? null
      : IconButton(
          tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
          icon: const Icon(Icons.close, size: 18),
          onPressed: clear,
        ),
);

/// Keep title-to-detail spacing inside the row, including expandable rows.
Widget _tileDetail(Widget child) => Padding(
  padding: const EdgeInsets.only(top: AppLayout.listItemGap),
  child: child,
);

Widget _explanation(String key) =>
    Text(L10n.t(key), style: _ExploreText.detail);
