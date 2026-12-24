import 'package:material_ui/material_ui.dart';

/// 确保列表表头与卡片内容的列边界一致。
class StockColumns extends StatelessWidget {
  static const double logoWidth = 40;
  static const double logoGap = 8;

  final Widget name;
  final Widget holdings;

  const StockColumns({super.key, required this.name, required this.holdings});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(flex: 3, child: name),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: holdings),
      ],
    );
  }
}
