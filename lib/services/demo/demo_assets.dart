import 'dart:math';

import '../../config/portfolio_region.dart';

import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../../models/asset_activity.dart';
import '../../models/asset_category.dart';
import '../../models/deposit_term.dart';

/// 用与编辑表单相同的快照差异生成流水，避免列表、详情与日历各自编造金额。
class DemoAssets {
  final categories = [
    ...AssetCategory.builtIns,
    for (final template in AssetCategory.globalTemplates)
      template.renamed(L10n.t(template.labelKey)),
  ];
  final assets = <AssetBase>[];
  final activity = <AssetActivity>[];

  DemoAssets(DateTime now, Random random) {
    DateTime ago(int days) => DateTime(now.year, now.month, now.day - days);
    double balance() => (1200 + random.nextInt(18800)).toDouble();
    final names = {
      for (final category in categories)
        if (category.customName != null) category.id: category.customName!,
    };
    void change(AssetBase? before, AssetBase? after, DateTime time) {
      activity.addAll(
        AssetActivity.changes(
          [?before],
          [?after],
          time: time,
          beforeCategoryNames: names,
          afterCategoryNames: names,
        ),
      );
    }

    void add(AssetBase asset, DateTime created) {
      asset.createdAt = created;
      asset.sortOrder = assets.length;
      change(null, asset, created);
      assets.add(asset);
    }

    final regional = PortfolioRegion.regionalDemo;
    final currencies = regional
        ? <String>{
            PortfolioRegion.currency,
            'USD',
            'EUR',
            'GBP',
            'CAD',
          }.take(4).toList()
        : ['USD', 'CNY', 'HKD', 'EUR'];
    final banks = switch (PortfolioRegion.code) {
      'DE' => ['DB', 'N26', 'BNP', 'CHASE'],
      'FR' => ['BNP', 'N26', 'DB', 'CHASE'],
      _ => ['CHASE', 'BOFA', 'N26', 'DB'],
    };
    String name(String key, int i, String currency) {
      const examples = {
        'cash': [
          ('日常现金', '日常現金', 'Daily cash'),
          ('日常消费', '日常消費', 'Spending'),
          ('交易备用金', '交易備用金', 'Trading cash'),
          ('家庭备用金', '家庭備用金', 'Family savings'),
          ('旅行钱包', '旅行錢包', 'Travel wallet'),
        ],
        'timeDeposit': [
          ('教育储备', '教育儲備', 'Education fund'),
          ('装修储备', '裝修儲備', 'Home renovation'),
          ('旅行计划', '旅行計畫', 'Travel plan'),
          ('家庭储蓄', '家庭儲蓄', 'Family savings'),
          ('购车计划', '購車計畫', 'Car fund'),
          ('置业储备', '置業儲備', 'Home fund'),
          ('进修计划', '進修計畫', 'Study fund'),
          ('长期储蓄', '長期儲蓄', 'Long-term savings'),
          ('假期储备', '假期儲備', 'Holiday fund'),
          ('搬家计划', '搬家計畫', 'Moving fund'),
        ],
        'current': [
          ('工资账户', '薪資帳戶', 'Payroll'),
          ('生活费', '生活費', 'Living expenses'),
          ('留学储备', '留學儲備', 'Study abroad'),
          ('旅行储备', '旅行儲備', 'Holiday savings'),
        ],
      };
      final names = examples[key];
      if (names != null && i < names.length) {
        final (zh, hant, en) = names[i];
        if (L10n.currentLang == L10n.langZh) return zh;
        if (L10n.currentLang == L10n.langZhHant) return hant;
        if (L10n.currentLang == L10n.langEn) return en;
      }
      return '${L10n.t(key)} · $currency ${i + 1}';
    }

    for (final (i, currency) in currencies.indexed) {
      final cash = CashAccount(
        id: 'cash-$i',
        name: name('cash', i, currency),
        institutionId: regional
            ? banks[i % 4]
            : const ['CHASE', 'WECHATPAY', 'FUTU', 'N26'][i],
        currency: currency,
        balance: balance(),
      );
      add(cash, ago(28 - i));
      final before = AssetBase.fromJson(cash.toJson());
      cash.balance += (i.isEven ? 1 : -1) * (100 + random.nextInt(900));
      change(before, cash, ago(i * 4 + 1));

      final current = CurrentAccount(
        id: 'current-$i',
        name: name('current', i, currency),
        institutionId: regional
            ? banks[i % 4]
            : const ['CHASE', 'CMB', 'ZA', 'DB'][i % 4],
        currency: currency,
        balance: balance(),
      );
      // 保留转分类之前的现金快照和相同资产标识。
      final original = CashAccount(
        id: current.id,
        name: name('cash', i + 5, currency),
        currency: currency,
        balance: current.balance,
        createdAt: ago(26 - i),
      );
      change(null, original, original.createdAt!);
      current.createdAt = original.createdAt;
      current.sortOrder = assets.length;
      change(original, current, ago(2 + 4 * i));
      assets.add(current);

      add(
        WealthProduct(
          id: 'wealth-$i',
          name: name('wealthProduct', i, currency),
          institutionId: regional
              ? banks[i % 4]
              : const ['IBKR', 'ICBC', 'USMART', 'DB'][i],
          currency: currency,
          shares: balance(),
          nav: (8400 + random.nextInt(5100)) / 10000,
        ),
        ago(12 + i),
      );
      add(
        ProvidentFundAccount(
          id: 'fund-$i',
          name: name('providentFund', i, currency),
          institutionId: regional
              ? banks[i % 4]
              : const ['BOFA', 'CCB', 'HSBCHK', 'BNP'][i % 4],
          currency: currency,
          balance: balance(),
        ),
        ago(16 + i),
      );
    }
    add(
      CashAccount(
        id: 'cash-4',
        name: name('cash', 4, 'HKD'),
        institutionId: regional ? 'IBKR' : 'ALIPAYHK',
        currency: regional ? currencies.first : 'HKD',
        balance: balance(),
      ),
      ago(18),
    );
    for (final category in AssetCategory.globalTemplates) {
      for (var i = 0; i < 2; i++) {
        final currency = currencies[i];
        add(
          CashAccount(
            id: '${category.id}-$i',
            categoryId: category.id,
            name: name(category.labelKey, i, currency),
            currency: currency,
            balance: balance() * 3,
          ),
          ago(20 + i),
        );
      }
    }
    for (final (i, offset) in [-5, -10, 3, 6, 12, 23, 56, 90, 0, -1].indexed) {
      final maturity = ago(-offset);
      final autoRenew = i < 2;
      final months = autoRenew ? 3 : 6;
      final currency = currencies[i % currencies.length];
      final start = DateTime(
        maturity.year,
        maturity.month - months,
        min(
          maturity.day,
          DateTime(maturity.year, maturity.month - months + 1, 0).day,
        ),
      );
      final term = TimeDeposit(
        id: 'term-$i',
        name: name('timeDeposit', i, currency),
        institutionId: regional
            ? banks[i % 4]
            : const ['BOCUSA', 'CCB', 'CNCBI', 'BNP'][i % 4],
        currency: currency,
        principal: balance(),
        annualRate: (180 + random.nextInt(240)) / 100,
        startDate: start,
        durationMonths: months,
        autoRenew: autoRenew,
      );
      add(term, start);
      if (term.autoRenew) {
        final renewed = term.renewedThrough(now);
        change(term, renewed, renewed.startDate);
        activity.add(
          DepositTerm(term)
              .record(term.interest, term.endDate, true, term.endDate),
        );
        assets.last = renewed;
      }
    }
    // 已结束并移除的存款仍有历史实收，不改变演示资产余额。
    for (final (i, monthsAgo) in [2, 4, 4, 7, 10, 14, 19, 23, 26, 31].indexed) {
      final currency = currencies[i % currencies.length];
      final start = DateTime(now.year, now.month - monthsAgo - 6, 3 + i * 2);
      final past = TimeDeposit(
        id: 'past-term-$i',
        name: name('timeDeposit', i, currency),
        currency: currency,
        principal: balance(),
        annualRate: (180 + random.nextInt(240)) / 100,
        startDate: start,
        durationMonths: 6,
      )..createdAt = start;
      change(null, past, start);
      activity.add(
        DepositTerm(past)
            .record(past.interest, past.endDate, false, past.endDate),
      );
      change(past, null, past.endDate.add(const Duration(hours: 1)));
    }
    for (var i = 0; i < 2; i++) {
      final retired = CashAccount(
        id: 'archived-$i',
        name: name('cash', i + 9, 'USD'),
        currency: 'USD',
        balance: balance(),
        createdAt: ago(52 + i),
      );
      change(null, retired, retired.createdAt!);
      change(retired, null, ago(4 + i * 7));
    }
    activity.sort((a, b) => a.time.compareTo(b.time));
  }
}
