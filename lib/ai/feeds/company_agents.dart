import 'dart:convert';

import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import '../../utils/stock_name.dart';
import '../core/research_agent.dart';
import '../core/research_plan.dart';
import 'company_sources.dart';

/// Local snapshot only. Resolve subscriptions for the chosen company on demand.
class CompanyAgent {
  const CompanyAgent(this.stock, this.sector, this.alias, this.focus);
  final ResearchStock stock;
  final AgentCategory sector;
  final String alias, focus;

  String get displayName => localizedStockName(alias, stock.name);

  // Only generated names and topics follow the catalog. Never rename an
  // agent just because it holds a single stock.
  ResearchAgent _localize(ResearchAgent agent) {
    final old = agent.prompts;
    final name = agent.name;
    final base = name.replaceFirst(RegExp(r'( [0-9]+)+$'), '');
    final localizedName = base == stock.name || base == alias
        ? '$displayName${name.substring(base.length)}'
        : name;
    final marker = ' (${stock.code}) · ';
    final split = old.focus.indexOf(marker);
    final topic = split < 0
        ? old.focus
        : '$displayName${old.focus.substring(split)}';
    if (topic == old.focus && name == localizedName) return agent;
    final description = agent.plan.description;
    final defaultText = '${old.focus}\n${L10n.t("researchCompanyDesc")}';
    return agent.copyWith(
      name: localizedName,
      prompts: AgentPrompts(
        template: old.template,
        focus: topic,
        overrides: old.overrides,
      ),
      plan: description == defaultText
          ? agent.plan.copyWith(
              description: '$topic\n${L10n.t("researchCompanyDesc")}',
            )
          : agent.plan,
    );
  }

  static List<CompanyAgent>? _cached;
  static Iterable<String> presetTopics(String template) sync* {
    if (!template.startsWith('us.')) return;
    for (final company in _cached ?? const <CompanyAgent>[]) {
      if (template != 'us.${company.stock.code}') continue;
      for (final name in {company.alias, company.stock.name}) {
        yield '$name (${company.stock.code}) · ${company.focus}';
      }
      return;
    }
  }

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
          AgentCategory.values.byName(row['sector']),
          row['zh'],
          row['focus'],
        );
      }),
    );
  }

  /// Prefer a dedicated agent, then the current agent, then the saved order.
  static int linkedIndex(
    List<ResearchAgent> agents,
    ResearchStock stock,
    int current,
  ) {
    final listing = CompanySources.listing(stock);
    var best = -1;
    var bestRank = -1;
    for (final (i, agent) in agents.indexed) {
      final stocks = agent.plan.stocks;
      if (!stocks.any(
        (s) =>
            (stock.id.isNotEmpty && s.id == stock.id) ||
            (listing != null && CompanySources.listing(s) == listing),
      )) {
        continue;
      }
      final rank = (stocks.length == 1 ? 2 : 0) + (i == current ? 1 : 0);
      if (rank > bestRank) {
        bestRank = rank;
        best = i;
      }
    }
    return best;
  }

  /// Resolve by market-qualified security ID. A ticker can occur on several exchanges.
  static Future<ResearchAgent> forStock(
    ResearchStock stock,
    String name,
    FeedLibrary library,
  ) async {
    final index = await CompanySources.load();
    final listing = CompanySources.listing(stock);
    final preset = (await load())
        .where((p) => CompanySources.listing(p.stock) == listing)
        .firstOrNull;
    if (preset != null) {
      return preset.build(index, library, holding: stock);
    }
    final matches = index.suggest([stock], library);
    return ResearchAgent(
      id: AgentPreset.company.id,
      name: name,
      webResearch: true,
      plan: ResearchPlan(
        stocks: [stock],
        description: L10n.t(AgentPreset.company.descriptionKey),
        subscriptions: ResearchPlan.pickSources([
          for (final match in matches)
            if (match.kind != MatchKind.market) match.feed,
        ]),
      ),
    );
  }

  ResearchAgent build(
    CompanySources index,
    FeedLibrary library, {
    ResearchStock? holding,
  }) {
    final matches = index.suggest([stock], library);
    final feeds = [
      for (final match in matches)
        if (match.kind != MatchKind.market &&
            !CompanySources.broadSearch(match.feed.address))
          match.feed,
    ];
    final topic = '$displayName (${stock.code}) · $focus';
    return ResearchAgent(
      id: 'us.${stock.code}',
      name: displayName,
      webResearch: true,
      prompts: AgentPrompts(template: 'us.${stock.code}', focus: topic),
      plan: ResearchPlan(
        stocks: [holding ?? stock],
        subscriptions: ResearchPlan.pickSources(feeds),
        description: '$topic\n${L10n.t("researchCompanyDesc")}',
      ),
    );
  }
}

extension CompanyAgentIndex on Map<String, CompanyAgent> {
  ResearchAgent localizeAgent(ResearchAgent agent) {
    final id = agent.prompts.template;
    if (!id.startsWith('us.')) return agent;
    return this['US:${id.substring(3)}']?._localize(agent) ?? agent;
  }
}
