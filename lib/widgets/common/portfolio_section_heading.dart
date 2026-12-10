import 'package:flutter/material.dart';

/// 首页列表标题共用紧凑行高；长标题与辅助操作随字号自然增高。
class PortfolioSectionHeading extends StatelessWidget {
  final Widget title;
  final Widget? action;

  const PortfolioSectionHeading({super.key, required this.title, this.action});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 28),
    child: Row(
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
    ),
  );
}
