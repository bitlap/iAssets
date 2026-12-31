import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import 'explore/stock_explore_action.dart';
import 'common/action_sheet.dart';
import 'common/app_colors.dart';
import 'common/app_option_tile.dart';
import 'common/app_ui.dart';
import 'common/currency_selector.dart';

enum GuideAction { stock, cash, demo, explore }

typedef GuideChoice = ({GuideAction action, String currency});

Future<GuideChoice?> showUsageGuide(
  BuildContext context,
  String currency, {
  bool first = false,
}) => showAppBottomSheet<GuideChoice>(
  context: context,
  builder: (ctx) => StatefulBuilder(
    builder: (context, update) {
      void select(GuideAction action) =>
          Navigator.pop(ctx, (action: action, currency: currency));
      void chooseCurrency(BuildContext anchor) => CurrencySelector.show(
        context: anchor,
        selectedCurrency: currency,
        onCurrencyChanged: (value) {
          if (context.mounted) update(() => currency = value);
        },
      );
      return AppActionSheet(
        title: L10n.t(first ? 'guideStart' : 'guideTitle'),
        footer: first
            ? TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(L10n.t('guideSkip')),
              )
            : null,
        child: AppOptionList(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppOptionSpacing.height,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          L10n.t('sectionCurrency'),
                          style: TextStyles.bodyRegular,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          L10n.t('guideCurrency'),
                          style: TextStyles.body13Grey,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  CurrencySelectorButton(
                    currency: currency,
                    onTap: chooseCurrency,
                  ),
                ],
              ),
            ),
            AppSheetAction(
              icon: Icons.trending_up_rounded,
              title: L10n.t('addStockMethodTitle'),
              subtitle: L10n.t('guideStock'),
              onTap: () => select(GuideAction.stock),
            ),
            if (!first)
              AppSheetAction(
                icon: Icons.account_balance_wallet_outlined,
                iconColor: AppColors.greenAccent,
                title: L10n.t('titleAddCash'),
                subtitle: L10n.t('guideCash'),
                onTap: () => select(GuideAction.cash),
              ),
            AppSheetAction(
              icon: Icons.layers_outlined,
              iconColor: AppColors.purple,
              title: L10n.t('demoTitle'),
              subtitle: L10n.t('guideDemo'),
              onTap: () => select(GuideAction.demo),
            ),
            if (!first && StockExploreAction.supported)
              AppSheetAction(
                key: const ValueKey('guide-explore'),
                icon: Icons.auto_awesome,
                title: L10n.t('demoResearch'),
                subtitle: L10n.t('guideDemo'),
                onTap: () => select(GuideAction.explore),
              ),
          ],
        ),
      );
    },
  ),
);
