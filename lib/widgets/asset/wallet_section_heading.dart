import 'package:material_ui/material_ui.dart';

import '../common/app_ui.dart';

/// Keep the title centered even when a section has no trailing controls.
class WalletSectionHeading extends StatelessWidget {
  const WalletSectionHeading(this.title, {super.key, this.actions = const []});

  static const constraints = BoxConstraints(minHeight: 48);

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: constraints,
    child: Row(
      children: [
        Expanded(child: Text(title, style: TextStyles.sectionTitle)),
        ...actions,
      ],
    ),
  );
}
