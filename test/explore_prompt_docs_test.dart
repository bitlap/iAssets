import 'dart:io';

import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/core/research_limits.dart';
import 'package:assets/ai/core/research_plan.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/ai/models/model_capabilities.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/models/web_research.dart';
import 'package:assets/ai/research/research_journal.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

const _marker = '<!-- generated-prompts -->';
const _update =
    'flutter test --dart-define=UPDATE_PROMPT_DOCS=true test/explore_prompt_docs_test.dart';

void main() {
  test('AI research prompt documentation matches the app', () async {
    final file = File('docs/ai-explore/prompts.md');
    final parts = file.readAsStringSync().split(_marker);
    expect(parts, hasLength(2));
    final previous = L10n.currentLang;
    addTearDown(() => L10n.applyLanguage(previous));
    L10n.applyLanguage('zh');
    final generated = await _render();
    if (const bool.fromEnvironment('UPDATE_PROMPT_DOCS')) {
      file.writeAsStringSync('${parts.first}$_marker$generated');
    } else if (parts.last != generated) {
      fail('模型提示词清单已过期。请运行 $_update 并复核生成的差异。');
    }
  });
}

Future<String> _render() async {
  final doc = StringBuffer('\n\n## 可编辑提示词原文\n\n');
  String cell(String value) =>
      value.replaceAll('|', r'\|').replaceAll('\n', '<br>');
  for (final kind in PromptKind.values) {
    doc.writeln('- **${L10n.t(kind.label)}**　${L10n.t(kind.preset)}');
  }
  doc.writeln(
    '\n<details>\n<summary>全部 ${L10n.languages.length} 种语言的默认值</summary>\n',
  );
  doc.writeln(
    '| 语言 | ${PromptKind.values.map((k) => L10n.t(k.label)).join(" | ")} |',
  );
  doc.writeln('|---|${'---|' * PromptKind.values.length}');
  for (final entry in L10n.languages.entries) {
    final values = L10n.translations[entry.key]!;
    doc.writeln(
      '| ${entry.value.name} (${entry.key}) | ${PromptKind.values.map((k) => cell(values[k.preset]!)).join(" | ")} |',
    );
  }
  doc.writeln('\n</details>\n\n## 预置角色补充内容\n');
  for (final preset in AgentPreset.values) {
    doc.writeln('- **${L10n.t(preset.nameKey)}**　${preset.describe(L10n.t)}');
  }
  doc.writeln(
    '- **公司模板**　${L10n.t("researchCompanyDesc")} 具体公司与研究重点见[公司模板](companies.md)。',
  );
  doc.writeln('\n## 实际指令与输入示例');
  void example(String title, String text) {
    // Only presentation changes. Keep the serialized example data intact.
    final readable = text.replaceAll(RegExp(r'(?<=\.) (?=[A-Z])'), '\n');
    doc.writeln(
      '\n<details>\n<summary>$title</summary>\n\n```text\n$readable\n```\n\n</details>',
    );
  }

  final date = DateTime.utc(2026, 9, 1);
  PublicEvidence item(int i, {String? host}) => (
    id: 'sample-$i',
    version: 1,
    branch: ResearchBranch.company,
    publishedAt: date.subtract(Duration(days: i * 100)),
    source: Uri.https(host ?? 'news$i.example.org', '/results'),
    fact: 'Example Co reports results for quarter ${4 - i % 4}',
  );
  final events = [item(0), item(1, host: 'news0.example.org')];
  const stocks = [ResearchStock('local', 'EXM', 'Example Co')];
  final agent = ResearchAgent(
    id: 'sample',
    name: 'local-name',
    plan: const ResearchPlan(description: '跟踪经营现金流变化。', stocks: stocks),
  );
  example('连接测试', BriefProvider.probeText);
  example(
    '投研通用系统指令，含角色和研究目标',
    BriefProvider.instructions(agent.analysisPrompts),
  );
  example(
    '资讯筛选，含关联股票与已有摘要',
    BriefProvider.screeningPrompt(
      events,
      stocks,
      summaries: {
        events.first.id: 'Operating cash flow rose as customers paid earlier.',
      },
    ),
  );
  example(
    '深度研究返回全部相关编号的筛选模板，示例省略其余标题',
    BriefProvider.screeningPrompt(
      events,
      [],
      limit: ResearchLimits.screeningBatch,
    ),
  );
  example(
    'GOV.UK 来源的授权署名和标题筛选',
    BriefProvider.screeningPrompt([item(0, host: 'www.gov.uk')], []),
  );
  for (final search in [true, false]) {
    final profile = ModelProfile.presets.firstWhere(
      (m) => m.webTools && m.nativeSearch == search,
    );
    example(search ? '原厂搜索' : '原厂网址读取', WebResearch.toolInstructions(profile));
  }
  example('两类工具共用的输入', WebResearch.input({1: events.first}));
  final memory = ReportMemory(
    notes: [ResearchNote('下季度跟踪应收账款周转天数。', date, id: 'local-note', origin: 1)],
    feedback: const [
      {'priorFinding': '回款有所改善。', 'stars': 4, 'comment': '没区分回款和收入增长。'},
    ],
  );
  example(
    '资讯报告，含原文节选、订阅摘要和共享记忆',
    BriefProvider.prompt(
      events,
      'zh-CN',
      stocks: stocks,
      memory: memory,
      articles: const {
        1: (kind: ArticleKind.excerpt, text: 'Operating cash flow rose.'),
        2: (kind: ArticleKind.summary, text: 'Receivables fell.'),
      },
    ),
  );
  example(
    '趋势报告，分期对比',
    BriefProvider.prompt(
      events,
      'zh-CN',
      trend: true,
      stocks: stocks,
      memory: memory,
      trendDays: ResearchLimits.defaultTrendDays,
      boundary: date.subtract(
        const Duration(days: ResearchLimits.defaultTrendDays),
      ),
    ),
  );
  example(
    '趋势报告，全部时间',
    BriefProvider.prompt(events, 'zh-CN', trend: true, trendDays: 0),
  );
  final sources = [
    for (var i = 0; i <= ResearchLimits.synthesisBatch; i++)
      ResearchReport(
        date.add(Duration(seconds: i)),
        'sample',
        [item(i)],
        [
          (text: '示例结论 ${i + 1}', evidenceIds: {item(i).id}),
        ],
        sourceId: 'source-$i',
      ),
  ];
  final combined = await ReportSynthesis.reduce(
    sources,
    notes: memory.notes,
    feedback: memory.feedback,
    summarize: (batch, level, index, total) async {
      example(
        '综合报告，中间汇总',
        BriefProvider.prompt(batch.events, 'zh-CN', synthesis: batch),
      );
      return [
        (text: '示例汇总', evidenceIds: {batch.events.first.id}),
      ];
    },
  );
  example(
    '综合报告，最终分析',
    BriefProvider.prompt(
      combined!.events,
      'zh-CN',
      stocks: stocks,
      synthesis: combined,
    ),
  );
  return doc.toString();
}
