import 'package:material_ui/material_ui.dart';

import '../../config/institution.dart';
import '../common/app_colors.dart';
import '../common/app_tap_surface.dart';
import '../common/app_ui.dart';
import '../common/record_card_frame.dart';
import '../common/sensitive_text.dart';
import 'institution_picker.dart';

/// The same record layout is used for accounts, members and breakdowns.
/// Amounts, ratios and principal/rate captions respect the privacy setting.
class WalletRow extends StatelessWidget {
  const WalletRow({
    super.key,
    required this.title,
    required this.amount,
    this.subtitle = '',
    this.trailing,
    this.footer,
    this.onTap,
    this.icon = Icons.account_balance_wallet_outlined,
    this.institution,
    this.color,
    this.selected = false,
    this.sensitiveSubtitle = false,
    this.sensitiveTrailing = false,
    this.progress,
  });

  final String title, subtitle, amount;
  final String? trailing, footer;
  final IconData icon;
  final Institution? institution;
  final Color? color;
  final VoidCallback? onTap;
  final bool selected, sensitiveSubtitle, sensitiveTrailing;
  final Widget? progress;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppColors.accent;
    final bank = institution;
    final card = RecordCardFrame(
      selected: selected,
      accent: accent,
      logo: bank == null
          ? Icon(icon, color: accent, size: 21)
          : InstitutionIcon(bank, size: RecordCardFrame.logoSize),
      child: LayoutBuilder(
        builder: (context, box) {
          final stacked =
              box.maxWidth < 222 ||
              MediaQuery.textScalerOf(context).scale(14) > 18;
          final balance = SensitiveText(
            amount,
            fitWidth: true,
            textAlign: TextAlign.end,
            style: RecordCardFrame.summaryStyle(color ?? AppColors.textPrimary),
          );
          final heading = Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: RecordCardFrame.titleStyle,
          );
          final caption = sensitiveSubtitle
              ? SensitiveText(subtitle, style: TextStyles.caption)
              : Text(subtitle, style: TextStyles.caption);
          final end = sensitiveTrailing
              ? SensitiveText(
                  trailing ?? '',
                  style: TextStyles.caption,
                  textAlign: TextAlign.end,
                )
              : Text(
                  trailing ?? '',
                  style: TextStyles.caption,
                  textAlign: TextAlign.end,
                );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (stacked) ...[
                heading,
                const SizedBox(height: AppLayout.listItemGap),
                balance,
              ] else
                Row(
                  spacing: RecordCardFrame.columnGap,
                  children: [
                    Expanded(child: heading),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .5),
                      child: balance,
                    ),
                  ],
                ),
              if (subtitle.isNotEmpty || trailing != null) ...[
                const SizedBox(height: AppLayout.listItemGap),
                if (stacked && subtitle.isNotEmpty && trailing != null) ...[
                  caption,
                  end,
                ] else
                  Row(
                    spacing: RecordCardFrame.columnGap,
                    children: [
                      if (subtitle.isNotEmpty) Expanded(child: caption),
                      if (trailing != null)
                        Flexible(flex: 1, fit: FlexFit.tight, child: end),
                    ],
                  ),
              ],
              if (footer != null) ...[
                const SizedBox(height: 2),
                Text(footer!, style: TextStyles.caption),
              ],
              if (progress != null) ...[
                const SizedBox(height: AppLayout.sectionGap),
                progress!,
              ],
            ],
          );
        },
      ),
    );
    return onTap == null ? card : AppTapSurface(onTap: onTap, child: card);
  }
}
