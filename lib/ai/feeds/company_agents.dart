import 'dart:convert';

import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import '../core/research_agent.dart';
import '../core/research_plan.dart';
import 'company_sources.dart';

/// Local snapshot only. Resolve subscriptions for the chosen company on demand.
class CompanyAgent {
  const CompanyAgent(this.stock, this.sector, this.alias, this.focus);
  final ResearchStock stock;
  final ResearchBranch sector;
  final String alias, focus;

  static List<CompanyAgent>? _cached;
  static Future<List<CompanyAgent>> load() async {
    if (_cached case final cached?) return cached;
    final index = await CompanySources.load();
    final rows = jsonDecode(
      await rootBundle.loadString('assets/explore/us_agents.json'),
    ) as List;
    return _cached = List.unmodifiable(
      rows.cast<Json>().map((row) {
        final id = row['id'] as String;
        final code = id.substring(id.indexOf('.') + 1);
        final name = index.companyName('US:$code');
        return CompanyAgent(
          ResearchStock(id, code, name),
          ResearchBranch.values.byName(row['sector']),
          row['zh'],
          row['focus'],
        );
      }),
    );
  }

  ResearchAgent build(CompanySources index, FeedLibrary library) {
    final matches = index.suggest([stock], library);
    final feeds = [
      for (final match in matches)
        if (match.kind != MatchKind.market) match.feed,
    ];
    final topic = '${stock.name} (${stock.code}) · $focus';
    return ResearchAgent(
      id: 'us.${stock.code}',
      name: stock.name,
      webResearch: true,
      prompts: AgentPrompts(template: 'us.${stock.code}', focus: topic),
      plan: ResearchPlan(
        stocks: [stock],
        subscriptions: feeds,
        description: '$topic\n${L10n.t("researchCompanyDesc")}',
      ),
    );
  }
}
