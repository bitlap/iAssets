import 'package:flutter/material.dart';

/// 标题按内容自然增高，避免最小行高在统一间距之外再叠加留白。
class PortfolioSectionHeading extends StatelessWidget {
  final Widget title;
  final Widget? action;

  const PortfolioSectionHeading({super.key, required this.title, this.action});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: title),
      if (action != null) ...[
        const SizedBox(width: 8),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: action!,
          ),
        ),
      ],
    ],
  );
}
