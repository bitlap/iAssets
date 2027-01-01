import '../../utils/date_time_util.dart';

import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_borders.dart';
import 'sensitive_text.dart';
import 'app_tap_surface.dart';
import 'app_button_style.dart';
import 'app_action_button.dart';

class AppLayout {
  AppLayout._();

  static const double dialogWidthRatio = 0.75;
  // 分析、明细和表单内容采用统一的实色圆角卡片。
  static const double cardRadius = 16;
  // 参照股息页：主要组件留 8 点，卡片及分类内部使用 4 点。
  static const double sectionGap = 8;
  static const double listItemGap = 4;

  // 汇总卡、账户选择和筛选按钮按可见边缘等距排列。
  static const double portfolioControlGap = 14;
  static const double portfolioActionHeight = 44;
  static const double portfolioActionInset = 12;
  // 股票、平仓记录和资产变更记录共用列表卡片留白。
  static const EdgeInsets listCardPadding = EdgeInsets.symmetric(
    horizontal: 10,
    vertical: 8,
  );
  static const double listHeaderGap = sectionGap;
}

// ═══════════════════════════════════════
//  通用文本样式
// ═══════════════════════════════════════

class TextStyles {
  TextStyles._();

  static TextStyle get caption =>
      TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.2);

  static TextStyle get captionMono => TextStyle(
    fontSize: 11,
    color: AppColors.textSecondary,
    height: 1.2,
    fontFamily: 'SFMono',
  );

  static TextStyle get label =>
      TextStyle(fontSize: 10, color: AppColors.textSecondary, height: 1.2);

  static TextStyle get bodySmall =>
      TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.2);

  /// 筛选及分段选项共用字号、字重和行高；颜色由选中状态决定。
  static TextStyle get filterLabel =>
      bodySmall.copyWith(fontWeight: FontWeight.w500);

  static TextStyle get valueSmall => TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
    height: 1.2,
  );

  static TextStyle get valueSmallMono => TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
    height: 1.2,
    fontFamily: 'SFMono',
  );

  static const valueMedium = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    height: 1.1,
    fontFamily: 'SFMono',
  );

  static const valueLarge = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    height: 1.1,
    fontFamily: 'SFMono',
  );

  static TextStyle get headline => TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
    height: 1.2,
  );

  static TextStyle get accentLink => TextStyle(
    fontSize: 11,
    color: AppColors.accent,
    fontWeight: FontWeight.w500,
    height: 1.2,
  );

  // ── 标题类 ──
  static TextStyle get dialogTitle => TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );

  static TextStyle get sectionTitle => TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static TextStyle get sectionTitleRegular =>
      TextStyle(fontSize: 16, color: AppColors.textPrimary);

  // ── 正文类 ──
  static TextStyle get subtitle => TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static TextStyle get subtitleRegular =>
      TextStyle(fontSize: 14, color: AppColors.textPrimary);

  static TextStyle get bodyMedium => TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static TextStyle get bodyRegular =>
      TextStyle(fontSize: 15, color: AppColors.textPrimary);

  static TextStyle get body13 =>
      TextStyle(fontSize: 13, color: AppColors.textPrimary);

  /// 13px 灰色正文
  static TextStyle get body13Grey =>
      TextStyle(fontSize: 13, color: AppColors.grey, height: 1.2);

  /// 15px 主题主文字色列表标题
  static TextStyle get listTileTitle =>
      TextStyle(fontSize: 15, color: AppColors.textPrimary);

  /// 16px 主题主文字色输入框文字
  static TextStyle get inputText =>
      TextStyle(fontSize: 16, color: AppColors.textPrimary);

  /// 12px 主题主文字色加粗
  static TextStyle get whiteBold12 => TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );

  /// 13px 主题主文字色加粗正文
  static TextStyle get body13Bold => TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );

  /// 11px 主题主文字色半粗体
  static TextStyle get whiteBold11 => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  /// 34px 主题主文字色加粗（总资产金额）
  static TextStyle get amountLarge => TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: 1.1,
  );

  /// 17px 主题主文字色半粗体（应用栏标题）
  static TextStyle get appBarTitle => TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  /// 14px 灰色提示文字（hintStyle 备用）
  static TextStyle get hintText =>
      TextStyle(fontSize: 14, color: AppColors.textSecondary);

  // ── 小型强调 ──
  static TextStyle get smallBold => TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
    height: 1.2,
  );
}

// ═══════════════════════════════════════
//  通用工具函数
// ═══════════════════════════════════════

/// 创建、更新等时间戳共用的分钟级展示。
String formatRefreshTime(DateTime t) => AppDateTime.timestamp(t);

// ═══════════════════════════════════════
//  标签组件
// ═══════════════════════════════════════

/// 收益率展示瓦片（主题卡片底色，标签在上，大号值在下）
class YieldTile extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const YieldTile({
    super.key,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyles.caption),
          const SizedBox(height: 4),
          SensitiveText(
            value,
            style: TextStyles.valueMedium.copyWith(color: valueColor),
          ),
        ],
      ),
    );
  }
}

/// 列表、表单及弹窗共用的细分隔线；高度仅控制周围留白。
class AppDivider extends StatelessWidget {
  static const double thickness = AppBorders.width;
  static BorderSide get side =>
      BorderSide(color: AppColors.overlayBorder, width: thickness);

  static Color colorFor(Brightness brightness) =>
      AppBorders.dividerColorFor(brightness);

  final double height;

  final bool _sheetHeader;

  const AppDivider({super.key, this.height = 16}) : _sheetHeader = false;

  const AppDivider.sheetHeader({super.key}) : height = 1, _sheetHeader = true;

  @override
  Widget build(BuildContext context) => Divider(
    height: height,
    thickness: thickness,
    // Translucent white stays visible as the glass background changes.
    color: _sheetHeader && Theme.brightnessOf(context) == Brightness.dark
        ? const Color(0x33FFFFFF)
        : colorFor(Theme.brightnessOf(context)),
    indent: 0,
    endIndent: 0,
  );
}

// ═══════════════════════════════════════
//  虚线分割线
// ═══════════════════════════════════════

class DashedDivider extends StatelessWidget {
  const DashedDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(double.infinity, AppDivider.thickness),
      painter: _DashedLinePainter(
        AppDivider.colorFor(Theme.brightnessOf(context)),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  final Color color;

  const _DashedLinePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    const dashWidth = 4.0;
    const dashGap = 3.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = AppDivider.thickness;
    double x = 0;
    while (x < size.width) {
      final end = min(x + dashWidth, size.width);
      canvas.drawLine(Offset(x, 0), Offset(end, 0), paint);
      x += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

// ═══════════════════════════════════════
//  筛选/排序药丸按钮
// ═══════════════════════════════════════

IconButton portfolioActionButton({
  required Key key,
  required String tooltip,
  required IconData icon,
  required VoidCallback onPressed,
}) => IconButton(
  key: key,
  tooltip: tooltip,
  style: IconButton.styleFrom(
    shape: const CircleBorder(),
    side: BorderSide.none,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  ),
  constraints: const BoxConstraints.tightFor(
    width: AppLayout.portfolioActionHeight,
    height: AppLayout.portfolioActionHeight,
  ),
  padding: EdgeInsets.zero,
  icon: Icon(icon, size: 24, color: AppColors.accent),
  onPressed: onPressed,
);

/// The 44 pt hit area already provides vertical space around the 24 pt icon.
class EmptyAccountHeader extends StatelessWidget {
  const EmptyAccountHeader(this.title, {super.key, this.history});

  final String title;
  final Widget? history;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(
      start: 16,
      end: AppLayout.portfolioActionInset,
      top:
          AppLayout.portfolioControlGap -
          (AppLayout.portfolioActionHeight - 24) / 2,
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppLayout.portfolioActionHeight,
      ),
      child: Row(
        children: [
          Expanded(child: Text(title, style: TextStyles.sectionTitle)),
          ?history,
        ],
      ),
    ),
  );
}

/// 可选中的药丸按钮
class FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? trailingIcon;
  final Color? color;
  final Color? selectionColor;
  final bool compact;
  final Color? borderColor;

  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailingIcon,
    this.color,
    this.selectionColor,
    this.compact = false,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    // 蓝底选中态统一白字；未选中时保留市场颜色，显式 selectionColor 用于彩色筛选。
    final solidSelection = selectionColor == null;
    return AppTapSurface(
      effect: AppPress.choice,
      selected: selected,
      onTap: () {
        if (!selected) appSelectionFeedback();
        onTap();
      },
      child: AnimatedContainer(
        duration: AppButtonStyle.duration(context),
        constraints: const BoxConstraints(
          minHeight: AppLayout.portfolioActionHeight,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 12,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: selected && solidSelection
              ? AppColors.primaryButton
              : selected
              ? selectionColor?.withValues(alpha: .12) ??
                    AppColors.surfaceElevated
              : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected && solidSelection
                ? AppColors.primaryButton
                : selected && selectionColor != null
                ? selectionColor!.withValues(alpha: .35)
                : borderColor ??
                      (MediaQuery.highContrastOf(context)
                          ? AppColors.textSecondary
                          : AppColors.textPrimary.withValues(
                              alpha: AppColors.isDark ? .14 : .09,
                            )),
            width: AppBorders.width,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyles.filterLabel.copyWith(
                  color:
                      (selected && solidSelection
                          ? AppColors.onAccent
                          : color) ??
                      (selected && selectionColor != null
                          ? selectionColor
                          : selected
                          ? AppColors.textPrimary
                          : AppColors.textSecondary),
                ),
              ),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: 2),
              Icon(
                trailingIcon,
                size: 12,
                color: selected && solidSelection
                    ? AppColors.onAccent
                    : color ?? AppColors.textPrimary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════
//  统计指标卡片
// ═══════════════════════════════════════

/// 通用统计指标卡片（圆角主题卡片底色，用于汇总展示）
class StatMetricCard extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const StatMetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppLayout.cardRadius),
        border: Border.all(color: AppColors.border, width: AppBorders.width),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyles.caption),
          const SizedBox(height: 6),
          SensitiveText(
            value,
            style: TextStyles.valueLarge.copyWith(color: valueColor),
          ),
        ],
      ),
    );
  }
}

/// 股票、资产与加密货币顶部共用的汇总卡片。
class SummaryCardFrame extends StatelessWidget {
  static const double bottomInset = 10;
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final double bottomPadding;
  final Gradient? gradient;
  final Color? borderColor;
  const SummaryCardFrame({
    super.key,
    required this.child,
    this.margin,
    this.bottomPadding = bottomInset,
    this.gradient,
    this.borderColor,
  });
  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    padding: EdgeInsets.fromLTRB(12, 10, 12, bottomPadding),
    decoration: BoxDecoration(
      color: AppColors.surface,
      gradient: gradient,
      borderRadius: BorderRadius.circular(24),
      boxShadow: AppColors.summaryCardShadow,
      border: Border.all(
        color: borderColor ?? AppColors.border,
        width: AppBorders.width,
      ),
    ),
    child: child,
  );
}
