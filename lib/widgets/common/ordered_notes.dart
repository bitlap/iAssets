import 'package:material_ui/material_ui.dart';

import 'app_ui.dart';

/// Each localized paragraph is one item. Filtered views renumber visible items.
class OrderedNotes extends StatelessWidget {
  const OrderedNotes(this.notes, {super.key, this.style});

  final List<String> notes;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final note in notes)
        for (final line in note.split('\n\n'))
          if (line.trim().isNotEmpty) line.trim(),
    ];
    final textStyle = style ?? TextStyles.caption;
    if (items.isEmpty) return const SizedBox.shrink();
    if (items.length == 1) return Text(items.single, style: textStyle);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppLayout.listItemGap,
      children: [
        for (final (index, item) in items.indexed)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text('${index + 1}.', style: textStyle),
              Expanded(child: Text(item, style: textStyle)),
            ],
          ),
      ],
    );
  }
}
