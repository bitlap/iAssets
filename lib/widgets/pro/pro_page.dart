import '../common/app_glass_transition.dart';
import '../common/app_press_motion.dart';
import '../common/scroll_edges.dart';
import '../../services/platform/platform_services.dart';
import '../../utils/center_toast.dart';
import '../common/operation_feedback_anchor.dart';
import '../common/app_borders.dart';
import '../common/app_button_style.dart';
import '../common/app_action_button.dart';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';
import '../../services/pro_service.dart';
import '../../utils/date_time_util.dart';
import '../../utils/currency_util.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';

enum ProReason {
  general,
  forecast,
  explore,
  stockLimit,
  assetTypeLimit,
  assetRecordLimit,
  crypto,
  backup,
  customStock,
}

String _reasonKey(ProReason reason) => switch (reason) {
  ProReason.stockLimit => 'proReasonStocks',
  ProReason.assetTypeLimit => 'proReasonAssetTypes',
  ProReason.assetRecordLimit => 'proReasonAssetRecords',
  ProReason.crypto => 'proReasonCrypto',
  ProReason.backup => 'proReasonBackup',
  ProReason.customStock => 'proReasonCustom',
  ProReason.explore => 'proReasonExplore',
  ProReason.forecast => 'forecastDetail',
  ProReason.general => 'proFeatures',
};

Future<void> showProPage(
  BuildContext context, {
  ProReason reason = ProReason.general,
}) =>
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => ProPage(reason: reason)));

Future<bool> ensurePro(
  BuildContext context, {
  bool Function()? isActive,
  ProReason reason = ProReason.general,
}) async {
  final service = ProService.instance;
  if (service.isPro) return true;
  await service.resolveAccess();
  if (!context.mounted ||
      ModalRoute.of(context)?.isCurrent == false ||
      isActive?.call() == false) {
    return false;
  }
  if (service.isPro) return true;
  await showProPage(context, reason: reason);
  return service.isPro;
}

const _gold = Color(0xFFE5C286);
const _navy = Color(0xFF142B43);

class ProBenefitsButton extends StatelessWidget {
  const ProBenefitsButton({super.key, required this.reason});
  final ProReason reason;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: AppColors.primaryButton,
      foregroundColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
    ),
    onPressed: () => showProPage(context, reason: reason),
    icon: const Icon(Icons.auto_awesome, size: 18),
    label: Text(L10n.t('proView')),
  );
}

class PortfolioPreview extends InheritedWidget {
  const PortfolioPreview({super.key, required super.child, required this.open});
  final void Function(ProReason) open;
  @override
  bool updateShouldNotify(PortfolioPreview oldWidget) => oldWidget.open != open;
}

class ProGate extends StatelessWidget {
  const ProGate.explore({super.key})
    : reason = ProReason.explore,
      viewportHeight = null;

  const ProGate.crypto({super.key})
    : reason = ProReason.crypto,
      viewportHeight = null;

  const ProGate.forecast({super.key, required this.viewportHeight})
    : reason = ProReason.forecast;

  final ProReason reason;
  final double? viewportHeight;

  // Reserve the taller translation on both pages, including large text.
  // Only the selected text is painted and exposed to accessibility.
  Widget _copy({
    required String explore,
    required String crypto,
    required String forecast,
    required TextStyle style,
  }) => reason == ProReason.explore
      ? Text(L10n.t(explore), style: style, textAlign: TextAlign.center)
      : IndexedStack(
          alignment: Alignment.center,
          index: reason == ProReason.crypto ? 0 : 1,
          children: [
            for (final key in [crypto, forecast])
              Text(L10n.t(key), style: style, textAlign: TextAlign.center),
          ],
        );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      // Center relative to the home page, including any tabs above this pane.
      final header = viewportHeight == null
          ? 0.0
          : (viewportHeight! - bounds.maxHeight).clamp(0.0, bounds.maxHeight);
      return Center(
        child: SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.fromLTRB(24, 24, 24, 90 + header),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: _gold.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: const Icon(
                    Icons.workspace_premium_outlined,
                    size: 36,
                    color: Color(0xFFB18A49),
                  ),
                ),
                const SizedBox(height: 24),
                _copy(
                  explore: 'exploreTitle',
                  crypto: 'proCryptoTitle',
                  forecast: 'assetForecast',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: _copy(
                    explore: 'proBenefitExploreDetail',
                    crypto: 'proCryptoDescription',
                    forecast: 'forecastDetail',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.7,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                ProBenefitsButton(reason: reason),
                if (context
                        .dependOnInheritedWidgetOfExactType<PortfolioPreview>()
                    case final preview?)
                  TextButton.icon(
                    onPressed: () => preview.open(reason),
                    icon: const Icon(Icons.layers_outlined),
                    label: Text(L10n.t('demoTitle')),
                  ),
                const SizedBox(height: 14),
                Text(
                  L10n.t('proLegacyHint'),
                  style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ).withScrollEdges(),
      );
    },
  );
}

class ProPage extends StatefulWidget {
  const ProPage({super.key, this.reason = ProReason.general, this.service});
  final ProReason reason;
  final ProService? service;
  @override
  State<ProPage> createState() => _ProPageState();
}

class _ProPageState extends State<ProPage> {
  late final ProService service = widget.service ?? ProService.instance;
  String? _selected;
  bool _upgradeLifetime = false;
  bool get _testAccess => service.isInternal || service.isSimulatorPro;
  bool get _permanent =>
      _testAccess || service.kind == 'legacy' || service.kind == 'lifetime';
  bool get _showPlans => !_permanent && (!service.isPro || _upgradeLifetime);
  String get _selectedId => _upgradeLifetime
      ? ProService.lifetime
      : _selected ??
            (!service.isPro && service.products.any((p) => p.hasMonthlyTrial)
                ? ProService.monthly
                : ProService.yearly);
  ProProduct? get _product =>
      service.products.where((p) => p.id == _selectedId).firstOrNull;

  @override
  void initState() {
    super.initState();
    service.refresh();
  }

  Future<void> _restore() async {
    await service.restore();
    if (!mounted) return;
    _message(
      service.error ??
          (service.isPro
              ? 'proPurchaseSuccess'
              : service.isStoreTesting
              ? 'proNoPurchasesTesting'
              : 'proNoPurchases'),
    );
  }

  void _message(String key) {
    if (key == 'proPurchaseSuccess') {
      CenterToast.success(context, L10n.t(key));
      if (widget.reason != ProReason.general &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.maybePop(context);
      }
    } else if (key == 'proPending' ||
        key == 'proNoPurchases' ||
        key == 'proNoPurchasesTesting') {
      CenterToast.info(context, L10n.t(key));
    } else {
      CenterToast.error(context, L10n.t(key));
    }
  }

  Future<void> _purchase() async {
    final id = _selectedId;
    if (id == ProService.lifetime && service.hasSubscription) {
      final confirmed = await showAppDialog<bool>(
        context: context,
        builder: (context) => dialogFrame(
          context: context,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Text(
                  L10n.t('proLifetimeName'),
                  style: TextStyles.dialogTitle,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                L10n.t('proLifetimeWarning'),
                style: TextStyles.body13.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              actionButtonRow(
                onCancel: () => Navigator.pop(context, false),
                onConfirm: () => Navigator.pop(context, true),
                cancelText: L10n.t('btnCancel'),
                confirmText: L10n.t('proContinue'),
                confirmBgColor: AppColors.primaryButton,
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return;
    }
    final result = await service.purchase(id);
    if (!mounted || result == 'cancelled') return;
    if (result == 'success' || result == 'owned') {
      setState(() => _upgradeLifetime = false);
    }
    _message(switch (result) {
      'success' || 'owned' => 'proPurchaseSuccess',
      'pending' => 'proPending',
      _ => service.error ?? 'proPurchaseError',
    });
  }

  Future<void> _open(String url) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (mounted) _message('proLinkError');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (context, _) => Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: Text('iAssets Pro', style: TextStyles.appBarTitle),
        actions: _testAccess
            ? null
            : [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .45,
                  ),
                  child: Tooltip(
                    message: L10n.t('proRestoreShort'),
                    child: TextButton(
                      onPressed: service.busy ? null : _restore,
                      child: Text(
                        L10n.t('proRestoreShort'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
      ),
      bottomNavigationBar: OperationFeedbackAnchor(child: _bottomBar()),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          _hero(),
          const SizedBox(height: 16),
          if (service.isPro) ...[
            _notice(
              _membershipStatus(),
              service.kind == 'legacy'
                  ? Icons.card_giftcard
                  : Icons.verified_outlined,
            ),
            const SizedBox(height: 24),
          ],
          if (_showPlans) ...[
            Text(
              L10n.t('proChoosePlan'),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _highlights,
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            for (final id in ProService.productIds)
              if (!_upgradeLifetime || id == ProService.lifetime) _plan(id),
            if (!service.configured || service.privacyPolicyUrl.isEmpty)
              _statusText('proNotConfigured'),
            if (!PlatformServices.isAndroid &&
                service.configured &&
                !service.legacyVerified &&
                !service.loading)
              _statusText('proLegacyUnverified'),
            if (service.configured && service.error != null)
              _statusText(service.error!),
            if (service.hasSubscription) _statusText('proLifetimeWarning'),
            const SizedBox(height: 12),
            Text(
              L10n.t('proRenewalTerms'),
              style: TextStyle(
                fontSize: 11,
                height: 1.6,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 28),
          Text(
            L10n.t('proBenefitsHeading'),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          _benefits(),
          const SizedBox(height: 16),
          Text(
            L10n.t('proFreeLimits'),
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: AppColors.textSecondary,
            ),
          ),
          if (service.kind == 'subscription') ...[
            TextButton(
              onPressed: () => _open(PlatformServices.subscriptionUrl),
              child: Text(L10n.t('proManage')),
            ),
            if (!_upgradeLifetime)
              TextButton(
                onPressed: () => setState(() => _upgradeLifetime = true),
                child: Text(L10n.t('proUpgradeLifetime')),
              ),
          ],
          const SizedBox(height: 12),
          if (!_permanent && !PlatformServices.isAndroid)
            Text(
              L10n.t(
                service.isStoreTesting
                    ? 'proLegacyTestingHint'
                    : 'proLegacyHint',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.6,
                color: AppColors.textSecondary,
              ),
            ),
          const SizedBox(height: 16),
          _privacyNotes(),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              if (!_testAccess)
                TextButton(
                  onPressed: service.busy ? null : _restore,
                  child: Text(L10n.t('proRestoreShort')),
                ),
              if (!_testAccess)
                TextButton(
                  onPressed: () => _open(PlatformServices.termsUrl),
                  child: Text(L10n.t('proTerms')),
                ),
              if (service.privacyPolicyUrl.isNotEmpty)
                TextButton(
                  onPressed: () => _open(service.privacyPolicyUrl),
                  child: Text(L10n.t('proPrivacy')),
                ),
            ],
          ),
        ],
      ).withScrollEdges(),
    ),
  );

  String get _headline => service.isPro
      ? 'proHeroTitle'
      : switch (widget.reason) {
          ProReason.stockLimit => 'proBenefitUnlimited',
          ProReason.assetTypeLimit => 'proBenefitCategories',
          ProReason.assetRecordLimit => 'proBenefitRecords',
          ProReason.crypto => 'proCryptoTitle',
          ProReason.forecast => 'assetForecast',
          ProReason.explore => 'exploreTitle',
          ProReason.customStock => 'proBenefitCustom',
          ProReason.backup => 'proBenefitBackup',
          _ => 'proHeroTitle',
        };

  String get _highlights {
    final keys = switch (widget.reason) {
      ProReason.stockLimit || ProReason.customStock => [
        'proBenefitCustom',
        'assetForecast',
        'proBenefitBackup',
      ],
      ProReason.forecast => [
        'forecastReview',
        'proBenefitUnlimited',
        'proBenefitBackup',
      ],
      ProReason.assetTypeLimit || ProReason.assetRecordLimit => [
        'proBenefitCategories',
        'proBenefitRecords',
        'proBenefitBackup',
      ],
      ProReason.crypto => [
        'proBenefitCrypto',
        'proBenefitUnlimited',
        'assetForecast',
      ],
      ProReason.explore => ['proExploreCatalog'],
      _ => ['proBenefitUnlimited', 'proBenefitBackup', 'assetForecast'],
    };
    return keys.map(L10n.t).join('  ·  ');
  }

  Widget _hero() => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF142B43), Color(0xFF244C65)],
      ),
    ),
    child: Stack(
      children: [
        Positioned(
          right: -40,
          top: -60,
          child: Container(
            width: 190,
            height: 190,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: _gold.withValues(alpha: .13),
                width: 30,
              ),
            ),
          ),
        ),
        Positioned(
          right: 14,
          bottom: -60,
          child: Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: .04),
                width: 22,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Icon(Icons.auto_awesome, size: 22, color: _gold),
                  const Text(
                    'iAssets',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: _gold,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'PRO',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w800,
                        color: _navy,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                L10n.t(_headline),
                style: const TextStyle(
                  fontSize: 27,
                  height: 1.35,
                  letterSpacing: -.6,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                L10n.t(
                  service.isPro || widget.reason == ProReason.general
                      ? 'proHeroSubtitle'
                      : _reasonKey(widget.reason),
                ),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.7,
                  color: Colors.white.withValues(alpha: .72),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _notice(String text, IconData icon) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _gold.withValues(alpha: AppColors.isDark ? .12 : .16),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(width: 2),
        Icon(
          icon,
          size: 19,
          color: AppColors.isDark ? _gold : const Color(0xFF8A682C),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _benefits() {
    Widget item(IconData icon, Color color, String title, String detail) =>
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 21),
              ),
              const SizedBox(height: 12),
              Text(
                L10n.t(title),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 5),
              if (detail == 'proBenefitExploreDetail' &&
                  !(_showPlans && widget.reason == ProReason.explore)) ...[
                Text(
                  L10n.t('proExploreCatalog'),
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              for (final key in [
                detail,
                if (detail == 'proBenefitExploreDetail' &&
                    (service.isPro || widget.reason != ProReason.explore))
                  'proReasonExplore',
              ])
                Text(
                  L10n.t(key),
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),
        );
    final benefits = [
      (
        Icons.show_chart,
        const Color(0xFF537EAB),
        'proBenefitUnlimited',
        'proBenefitUnlimitedDetail',
      ),
      (
        Icons.category_outlined,
        const Color(0xFF648D83),
        'proBenefitCategories',
        'proBenefitCategoriesDetail',
      ),
      (
        Icons.all_inclusive,
        const Color(0xFF6586A3),
        'proBenefitRecords',
        'proBenefitRecordsDetail',
      ),
      (
        Icons.currency_bitcoin,
        const Color(0xFFB38A43),
        'proBenefitCrypto',
        'proBenefitCryptoDetail',
      ),
      (
        Icons.import_export_rounded,
        const Color(0xFF4C8D79),
        'proBenefitBackup',
        'proBenefitBackupDetail',
      ),
      (
        Icons.edit_note_rounded,
        const Color(0xFF8A6AA6),
        'proBenefitCustom',
        'proBenefitCustomDetail',
      ),
      (
        Icons.show_chart,
        const Color(0xFF427FBD),
        'assetForecast',
        'forecastDetail',
      ),
      (
        Icons.compare_arrows,
        const Color(0xFF478E87),
        'forecastReview',
        'forecastCompareDetail',
      ),
      (
        Icons.auto_awesome,
        const Color(0xFF7961CB),
        'exploreTitle',
        'proBenefitExploreDetail',
      ),
    ];
    return Column(
      children: [
        for (var row = 0; row < benefits.length; row += 2) ...[
          if (row > 0) const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (
                  var column = 0;
                  column < 2 && row + column < benefits.length;
                  column++
                ) ...[
                  if (column > 0) const SizedBox(width: 10),
                  Expanded(
                    child: item(
                      benefits[row + column].$1,
                      benefits[row + column].$2,
                      benefits[row + column].$3,
                      benefits[row + column].$4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _privacyNotes() => Wrap(
    alignment: WrapAlignment.center,
    spacing: 16,
    runSpacing: 8,
    children: [
      for (final note in [
        (Icons.verified_user_outlined, 'proNoAds'),
        (
          Icons.cloud_outlined,
          service.isInternal ? 'internalLocalOnly' : 'proDataStorage',
        ),
      ])
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(note.$1, size: 15, color: AppColors.textTertiary),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                L10n.t(note.$2),
                style: TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  color: AppColors.textTertiary,
                ),
              ),
            ),
          ],
        ),
    ],
  );

  String _membershipStatus() {
    final title = L10n.t(switch (service.kind) {
      'internal' => 'internalPro',
      'simulator' => 'proActive',
      'legacy' => 'proLegacy',
      'lifetime' => 'proLifetimeActive',
      _ => 'proSubscriptionActive',
    });
    final expiry = service.expiresAt;
    if (service.kind != 'subscription' || expiry == null) return title;
    final date = L10n.t(
      service.willAutoRenew == true ? 'proRenewsAt' : 'proAccessUntil',
    ).replaceAll('{date}', AppDateTime.timestamp(expiry));
    return '$title\n$date';
  }

  String? _comparison(ProProduct? product) {
    final savings = product?.savingsAgainst(
      service.products.where((p) => p.id == ProService.monthly).firstOrNull,
    );
    if (savings == null || product == null) return null;
    final formatted = NumberFormat.simpleCurrency(
      locale: CurrencyUtil.numberLocale,
      name: product.currency,
    ).format(product.amount! / 12);
    return '${L10n.t("proMonthlyName")} ≈ $formatted · −${NumberFormat.percentPattern(L10n.intlLocale).format(savings / 100)}';
  }

  Widget _plan(String id) {
    final selected = _selectedId == id;
    final product = service.products.where((p) => p.id == id).firstOrNull;
    final price = product?.hasMonthlyTrial == true
        ? product!.trialPrice
        : product?.price;
    final (name, detail) = switch (id) {
      ProService.monthly => ('proMonthlyName', 'proMonthlyDetail'),
      ProService.yearly => ('proYearlyName', 'proYearlyDetail'),
      _ => ('proLifetimeName', 'proLifetimeDetail'),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected
              ? _gold.withValues(alpha: AppColors.isDark ? .10 : .13)
              : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: selected ? const Color(0xFFC39A57) : AppColors.border,
              width: AppBorders.width,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: appPressTile(
            key: ValueKey('pro-plan-$id'),
            onTap: service.busy ? null : () => setState(() => _selected = id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Row(
                children: [
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 21,
                    color: selected
                        ? const Color(0xFFB18A49)
                        : AppColors.iconMuted,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              L10n.t(name),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            if (id == ProService.yearly ||
                                product?.hasMonthlyTrial == true)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _gold.withValues(alpha: .25),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  L10n.t(
                                    product?.hasMonthlyTrial == true
                                        ? 'proFreeTrialMonth'
                                        : 'proRecommended',
                                  ),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.isDark
                                        ? _gold
                                        : const Color(0xFF82632D),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        if (product?.hasMonthlyTrial != true)
                          Text(
                            L10n.t(detail),
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.4,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        if (_comparison(product) case final comparison?)
                          Text(comparison, style: TextStyles.body13Grey),
                        if (product?.hasMonthlyTrial == true) ...[
                          const SizedBox(height: 4),
                          Text(
                            L10n.t('proTrialBilling')
                                .replaceAll('{price}', product!.price),
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                        if (price != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            price,
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.4,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ] else
                          Text(
                            L10n.t('proUnavailable'),
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textTertiary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusText(String key) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      L10n.t(key),
      style: TextStyle(
        fontSize: 12,
        height: 1.6,
        color: AppColors.textSecondary,
      ),
    ),
  );

  Widget _bottomBar() {
    final continuePro = service.isPro && !_upgradeLifetime;
    final canBuy = service.canPurchase && _product != null;
    final billingKey = switch (_selectedId) {
      ProService.monthly => 'proMonthlyBilling',
      ProService.yearly => 'proYearlyBilling',
      _ => 'proLifetimeBilling',
    };
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: AppDivider.side),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('pro-purchase'),
                  style: AppButtonStyle.filled().copyWith(
                    backgroundColor: service.busy || service.loading
                        ? const WidgetStatePropertyAll(AppColors.primaryButton)
                        : null,
                    foregroundColor: service.busy || service.loading
                        ? const WidgetStatePropertyAll(AppColors.onAccent)
                        : null,
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                  onPressed: service.busy || service.loading
                      ? null
                      : continuePro
                      ? () => Navigator.pop(context)
                      : canBuy
                      ? _purchase
                      : null,
                  child: AppButtonLabel(
                    loading: service.busy || service.loading,
                    text: L10n.t(
                      continuePro
                          ? 'proContinue'
                          : _product?.hasMonthlyTrial == true
                          ? 'proStartTrial'
                          : _selectedId == ProService.lifetime
                          ? 'proUnlockLifetime'
                          : 'proSubscribe',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                continuePro
                    ? L10n.t('proAllUnlocked')
                    : _product == null
                    ? L10n.t('proUnavailable')
                    : L10n.t(
                        _product!.hasMonthlyTrial
                            ? 'proTrialBilling'
                            : billingKey,
                      ).replaceAll('{price}', _product!.price),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
