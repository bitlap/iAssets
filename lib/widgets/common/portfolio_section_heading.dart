import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_ui.dart';

/// 标题按内容自然增高，避免最小行高在统一间距之外再叠加留白。
class PortfolioSectionHeading extends StatelessWidget {
  final Widget title;
  final Widget? action;

  const PortfolioSectionHeading({super.key, required this.title, this.action});

  @override
  Widget build(BuildContext context) {
    if (action == null) {
      return Align(alignment: AlignmentDirectional.centerStart, child: title);
    }
    // 标题优先使用自然宽度，给右侧记录图标保留点击空间。
    return LayoutBuilder(
      builder: (context, box) => Row(
        spacing: 8,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (box.maxWidth - 8 - PortfolioHistoryButton.minWidth)
                  .clamp(0.0, double.infinity),
            ),
            child: title,
          ),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: action!,
            ),
          ),
        ],
      ),
    );
  }
}

/// 平仓记录和资产操作记录共用单行入口。空间不足时只保留图标。
class PortfolioHistoryButton extends StatelessWidget {
  static const minWidth = 44.0;
  static const _iconSize = 18.0;
  static const _gap = 6.0;

  final String label;
  final VoidCallback onPressed;
  final double fontSize;

  const PortfolioHistoryButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.fontSize,
  });

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: TextButton(
      style: TextButton.styleFrom(
        alignment: AlignmentDirectional.centerEnd,
        foregroundColor: AppColors.accent,
        padding: EdgeInsets.zero,
        minimumSize: const Size(minWidth, 0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: TextStyles.sectionTitle.copyWith(fontSize: fontSize),
      ),
      onPressed: onPressed,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 使用按钮实际继承的字体及系统缩放，避免按字符数猜测宽度。
          final text = TextPainter(
            text: TextSpan(
              text: label,
              style: DefaultTextStyle.of(context).style,
            ),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
            locale: Localizations.maybeLocaleOf(context),
          )..layout();
          final compact = text.width + _iconSize + _gap > constraints.maxWidth;
          text.dispose();
          if (compact) {
            return Icon(Icons.history, size: _iconSize, semanticLabel: label);
          }
          return Row(
            mainAxisSize: MainAxisSize.min,
            spacing: _gap,
            children: [
              const Icon(Icons.history, size: _iconSize),
              Text(label, maxLines: 1, softWrap: false),
            ],
          );
        },
      ),
    ),
  );
}
