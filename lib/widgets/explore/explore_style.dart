part of 'explore_page.dart';

/// Glass belongs to navigation, never to every row of a long feed.
Widget _navGlass(Widget child) => AppGlass(
  shadow: false,
  borderRadius: BorderRadius.circular(24),
  child: Material(type: MaterialType.transparency, child: child),
);

/// The surrounding DetailPanel owns the surface and the only outline.
InputDecoration _panelInput() {
  UnderlineInputBorder line(Color color) =>
      UnderlineInputBorder(borderSide: BorderSide(color: color));
  return InputDecoration(
    filled: false,
    hintStyle: TextStyles.hintText,
    labelStyle: TextStyles.body13Grey,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    contentPadding: const EdgeInsets.symmetric(vertical: 10),
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    disabledBorder: InputBorder.none,
    focusedBorder: line(AppColors.accent),
    errorBorder: line(AppColors.danger),
    focusedErrorBorder: line(AppColors.danger),
    errorMaxLines: 3,
  );
}
