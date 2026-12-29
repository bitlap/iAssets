import 'package:assets/ai/storage/headline_translations.dart';
import 'package:assets/ai/models/model_calls.dart';
import 'package:assets/ai/core/research_agent.dart';
import 'package:assets/ai/research/research_desk.dart';
import 'package:assets/ai/models/research_models.dart';
import 'package:assets/ai/core/research_runtime.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final device = L10n.deviceLocale;
  final original = L10n.followSystem ? L10n.langSystem : L10n.currentLang;
  tearDown(() {
    L10n.deviceLocale = device;
    L10n.applyLanguage(original);
  });
  const profile = ModelProfile(service: ModelService.openAI, model: 'test');
  final evidence = <PublicEvidence>[
    (
      id: '1',
      version: 1,
      branch: ResearchBranch.macro,
      publishedAt: DateTime(2026, 12, 20),
      source: Uri.parse('https://example.org/news'),
      fact: 'Economic outlook',
    ),
  ];
  test(
    'system regional English and Hong Kong Chinese use the resolved app locale',
    () {
      for (final entry in {
        const Locale('en', 'GB'): 'en-GB',
        const Locale('en', 'AU'): 'en-AU',
        const Locale('zh', 'HK'): 'zh-Hant-HK',
        const Locale('zh', 'TW'): 'zh-Hant-TW',
      }.entries) {
        L10n.deviceLocale = entry.key;
        L10n.applyLanguage(L10n.langSystem);
        expect(BriefProvider(profile.service).language, entry.value);
      }
    },
  );

  test(
    'all app languages drive report instructions and separate cache entries',
    () {
      final keys = <String>{};
      L10n.deviceLocale = const Locale('en', 'US');
      for (final code in L10n.languages.keys) {
        L10n.applyLanguage(code);
        final tag = L10n.currentLocale.toLanguageTag();
        final provider = BriefProvider(ModelService.apple);
        expect(provider.language, tag);
        expect(
          BriefProvider.prompt(evidence, provider.language),
          contains('[$tag]'),
        );
        expect(
          L10n.translations[code]!['reportPeriods'],
          contains('{current}'),
        );
        expect(
          L10n.translations[code]!['reportPeriods'],
          contains('{previous}'),
        );
        expect(L10n.translations[code]!['reportCoverage'], contains('{dates}'));
        expect(L10n.translations[code]!['reportCoverage'], contains('{count}'));
        expect(
          keys.add(ModelRequest(profile, evidence, tag, null).fingerprint),
          isTrue,
          reason: tag,
        );
      }
      for (final tag in ['en-GB', 'en-CA', 'zh-Hant-HK']) {
        expect(
          keys.add(ModelRequest(profile, evidence, tag, null).fingerprint),
          isTrue,
        );
      }
    },
  );
  test('explicit app choice overrides device and differentiates scripts and regions', () {
    L10n.deviceLocale = const Locale('ja', 'JP');
    L10n.applyLanguage(L10n.langSystem);
    expect(BriefProvider(profile.service).language, 'ja');
    for (final pair in {
      'zh': 'Simplified Chinese',
      'zh_Hant': 'Taiwan terminology',
      'pt_BR': 'Brazilian Portuguese',
      'pt_PT': 'European Portuguese',
    }.entries) {
      L10n.applyLanguage(pair.key);
      expect(
        BriefProvider.prompt(evidence, BriefProvider(profile.service).language),
        contains(pair.value),
      );
    }
    expect(
      BriefProvider.prompt(evidence, 'zh-Hant-HK'),
      contains('Hong Kong terminology'),
    );
  });
  test('rendering uses local translation without changing saved claims or exposing notes and topics', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    L10n.applyLanguage('en');
    final report = ResearchReport(DateTime.now(), 'model', evidence, [
      (text: 'Outlook', evidenceIds: {'1'}),
    ], topic: 'private topic');
    L10n.applyLanguage('zh');
    final saved = ResearchReport.fromJson(report.toJson());
    expect(saved.locale, 'en-US');
    final seen = <dynamic>[];
    messenger.setMockMethodCallHandler(exploreChannel, (call) async {
      seen.add(call.arguments);
      return {'Economic outlook': '经济展望'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(exploreChannel, null));
    final translations = HeadlineTranslations(
      null,
      translate: HeadlineTranslations.translateOnDevice,
    );
    await translations.initialize();
    final target = L10n.currentLocale.toLanguageTag();
    expect(
      await Future.wait([
        translations.lookup(
          saved.events.single.fact,
          target,
          publicTitle: true,
        ),
        translations.lookup(saved.claims.single.text, target),
      ]),
      ['经济展望', null],
    );
    expect(seen.single, {
      'lines': ['Economic outlook', 'Outlook'],
      'target': 'zh-CN',
    });
    expect(saved.events.single.fact, 'Economic outlook');
    expect(saved.claims.single.text, 'Outlook');
    messenger.setMockMethodCallHandler(exploreChannel, null);
    expect(await translations.lookup(saved.claims.single.text, target), isNull);
  });
}
