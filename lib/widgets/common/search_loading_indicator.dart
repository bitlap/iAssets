import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// Reserve room in compact sheets without squeezing the spinner above a keyboard.
class SearchLoadingIndicator extends StatelessWidget {
  const SearchLoadingIndicator({super.key});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 116),
    child: Center(child: CircularProgressIndicator(color: AppColors.accent)),
  );
}
