import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../config/institution.dart';
import '../../services/privacy_service.dart';
import '../../l10n/l10n.dart';
import '../../models/asset_account.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/app_tap_surface.dart';
import '../common/sensitive_text.dart';
import 'wallet_row.dart';
import 'institution_picker.dart';

enum WalletGroup {
  brokerage('walletBrokerage'),
  banks('walletBanks'),
  other('assetCategoryOther');

  const WalletGroup(this.label);
  final String label;

  static WalletGroup of(AssetBase asset) {
    final institution = Institution.find(asset.institutionId);
    if (institution == null || institution.isWallet) return other;
    return institution.isBrokerage ? brokerage : banks;
  }
}

enum WalletFace {
  ocean(0xff102967, 0xff2568bb),
  jade(0xff004a46, 0xff008875),
  ruby(0xff5c031f, 0xffbd1a30),
  silver(0xffeef1f5, 0xffb5bfcd),
  graphite(0xff161e30, 0xff485c7a),
  amber(0xff793214, 0xffad500d);

  const WalletFace(this.start, this.end);
  final int start, end;
  static WalletFace forId(String? id) => switch (id) {
    'CMB' || 'ICBC' || 'BOC' || 'IBKR' || 'BOFA' => ruby,
    'HSBCHK' || 'HSBC' => silver,
    'ZA' || 'WECHATPAY' || 'ABC' || 'N26' => jade,
    'FUTU' => amber,
    'USMART' => ocean,
    null => graphite,
    _ => ocean,
  };
}

// Keep names readable when currency values would squeeze the title.
bool _stackAmount(BuildContext context, BoxConstraints box) =>
    box.maxWidth < 282 || MediaQuery.textScalerOf(context).scale(14) > 18;

class WalletCard extends StatelessWidget {
  static const motionDuration = Duration(milliseconds: 440);
  const WalletCard({
    super.key,
    required this.asset,
    required this.name,
    required this.amount,
    required this.categoryLabel,
    this.lastFour = '',
    required this.onTap,
    required this.face,
    this.currency,
    required this.assetCountLabel,
    this.previous,
    this.list = false,
    this.last = true,
    this.roundBottom = false,
    this.selected = false,
  });
  final String? currency;
  final String assetCountLabel;
  final AssetBase asset;
  final String name, amount, categoryLabel, lastFour;
  String get _suffix => '\u2066•••• $lastFour\u2069';
  final VoidCallback? onTap;
  final WalletFace face;
  final WalletFace? previous;
  final bool list, last, roundBottom, selected;

  Widget _record(Institution? institution) => ValueListenableBuilder<bool>(
    valueListenable: PrivacyService.instance.hideAmounts,
    builder: (_, hidden, _) => WalletRow(
      title: name,
      amount: amount,
      subtitle: hidden || lastFour.isEmpty
          ? assetCountLabel
          : '$assetCountLabel · $_suffix',
      trailing: currency ?? asset.currency,
      institution: institution,
      selected: selected,
      onTap: onTap,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final institution = Institution.find(asset.institutionId);
    if (list) return _record(institution);
    final full = last;
    final ink = face == WalletFace.silver
        ? const Color(0xff18202e)
        : Colors.white;
    final muted = ink.withValues(alpha: .88);
    const round = Radius.circular(AppLayout.cardRadius);
    final radius = BorderRadius.vertical(
      top: round,
      bottom: last || roundBottom ? round : Radius.zero,
    );
    final top = LayoutBuilder(
      builder: (context, box) {
        final stacked = !full && _stackAmount(context, box);
        final balance = SensitiveText(
          amount,
          textAlign: stacked ? TextAlign.start : TextAlign.end,
          fitWidth: true,
          style: TextStyles.bodyMedium.copyWith(color: ink),
        );
        return Row(
          children: [
            ClipOval(
              child: institution != null
                  ? InstitutionIcon(institution, size: 38)
                  : Container(
                      width: 38,
                      height: 38,
                      color: AppColors.surfaceMuted,
                      child: Icon(
                        Icons.account_balance_wallet_outlined,
                        color: AppColors.accent,
                        size: 21,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppLayout.listItemGap,
                children: [
                  Text(name, style: TextStyles.bodyMedium.copyWith(color: ink)),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          assetCountLabel,
                          style: TextStyles.bodySmall.copyWith(color: muted),
                        ),
                      ),
                      if (!full && lastFour.isNotEmpty)
                        Flexible(
                          child: SensitiveText(
                            '  $_suffix',
                            fitWidth: true,
                            style: TextStyles.bodySmall.copyWith(color: muted),
                          ),
                        ),
                    ],
                  ),
                  if (stacked) balance,
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (full)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: ink.withValues(alpha: .15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .25),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        currency ?? asset.currency,
                        style: TextStyles.body13Bold.copyWith(color: ink),
                      ),
                    ),
                  ),
                ),
              )
            else if (!stacked)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .40),
                child: balance,
              ),
          ],
        );
      },
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: top),
        if (full) ...[
          const SizedBox(height: 16),
          Text(
            L10n.t('assetCategoryValueBalance'),
            style: TextStyles.bodySmall.copyWith(color: muted),
          ),
          const SizedBox(height: AppLayout.listItemGap),
          SensitiveText(
            amount,
            fitWidth: true,
            style: TextStyles.amountLarge.copyWith(color: ink, fontSize: 28),
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, box) {
              final style = TextStyles.bodySmall.copyWith(color: muted);
              final categories = Text(categoryLabel, style: style);
              if (lastFour.isEmpty) return categories;
              final suffix = ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 112),
                child: SensitiveText(
                  _suffix,
                  maxLines: 1,
                  fitWidth: true,
                  style: style,
                ),
              );
              if (_stackAmount(context, box)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppLayout.listItemGap,
                  children: [
                    categories,
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: suffix,
                    ),
                  ],
                );
              }
              return Row(
                spacing: 8,
                children: [
                  Expanded(child: categories),
                  suffix,
                ],
              );
            },
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
    final card = ClipRRect(
      borderRadius: radius,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _FacePainter(
                  face,
                  Directionality.of(context) == TextDirection.rtl,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AnimatedSize(
              alignment: Alignment.topCenter,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : motionDuration,
              curve: Curves.easeOutCubic,
              child: content,
            ),
          ),
        ],
      ),
    );
    return Stack(
      children: [
        if (previous != null)
          PositionedDirectional(
            start: 0,
            end: 0,
            top: 0,
            height: 21,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(previous!.start), Color(previous!.end)],
                ),
              ),
            ),
          ),
        AppTapSurface(
          onTap: onTap,
          borderRadius: radius,
          effect: AppPress.row,
          child: card,
        ),
        if (selected)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.accent, width: 2),
                  borderRadius: radius,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FacePainter extends CustomPainter {
  const _FacePainter(this.face, this.rtl);
  final bool rtl;
  final WalletFace face;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final rect = Offset.zero & size;
    canvas.save();
    if (rtl) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    _paintFace(canvas, size, rect);
    canvas.restore();
  }

  void _paintFace(Canvas canvas, Size size, Rect rect) {
    final w = size.width, h = size.height;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.topRight,
          colors: [Color(face.start), Color(face.end)],
        ).createShader(rect),
    );
    if (face == WalletFace.silver) {
      for (var i = 0; i < 6; i++) {
        canvas.drawPath(
          Path()
            ..moveTo(w * .78, h * .56)
            ..lineTo(w * (.3 + i * .17), 0)
            ..lineTo(w * (.47 + i * .17), 0)
            ..close(),
          Paint()..color = i.isEven ? Colors.white24 : Colors.black12,
        );
      }
      return;
    }
    final sunset = face == WalletFace.ruby || face == WalletFace.amber;
    if (sunset && h > 125) {
      final sun = Offset(w * .78, h * .46);
      canvas.drawCircle(sun, 29, Paint()..color = const Color(0xffffd399));
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white12;
      for (double r = 35; r < 85; r += 5) {
        canvas.drawCircle(sun, r, ring);
      }
      for (var i = 0; i < 4; i++) {
        final ridge = Path()..moveTo(0, h);
        for (var x = 0.0; x <= w + 4; x += 4) {
          ridge.lineTo(
            x,
            h * (.83 - .44 * x / w + .103 * i) +
                7 * math.sin(.048 * x + i) +
                2 * math.cos(.25 * x),
          );
        }
        canvas.drawPath(
          ridge
            ..lineTo(w, h)
            ..close(),
          Paint()
            ..color = [
              const Color(0x88ffb968),
              const Color(0x99df532c),
              const Color(0xb0a41728),
              Color(face.start),
            ][i],
        );
      }
    }
    if (face == WalletFace.ruby && h > 125) {
      _paintPagoda(canvas, size);
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65
      ..color = Colors.white.withValues(alpha: .23);
    for (var i = 0; i < 30; i++) {
      final y = h * (sunset ? 0.82 : .18);
      canvas.drawPath(
        Path()
          ..moveTo(0, y + i * 4)
          ..cubicTo(
            w * .35,
            y - 75 + i * 5,
            w * .48,
            h * 1.4 + i * 1.4,
            w,
            h * (sunset ? 0.57 : .18) + i * 2.8,
          ),
        line,
      );
    }
    if (sunset && h > 125) {
      final shade = Color(face.start);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            colors: [
              shade.withValues(alpha: .75),
              shade.withValues(alpha: .5),
              shade.withValues(alpha: 0),
            ],
            stops: const [0, .42, .75],
          ).createShader(rect),
      );
    }
  }

  void _paintPagoda(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width * .8, size.height * .67);
    final scale = math.min(size.width / 340, size.height / 185);
    canvas.scale(scale);
    final ink = Paint()..color = const Color(0xff630c20);
    canvas.drawRect(const Rect.fromLTWH(-.7, -54, 1.4, 18), ink);
    for (var i = 0; i < 5; i++) {
      final y = -40.0 + 9 * i;
      final width = 8.0 + 2.6 * i;
      canvas.drawRect(Rect.fromLTWH(-width * .53, y, width * 1.06, 8), ink);
      canvas.drawPath(
        Path()
          ..moveTo(0, y - 8)
          ..quadraticBezierTo(width * .7, y + 1, width, y - 2)
          ..lineTo(width * .78, y + 2)
          ..lineTo(-width * .78, y + 2)
          ..lineTo(-width, y - 2)
          ..quadraticBezierTo(-width * .7, y + 1, 0, y - 8),
        ink,
      );
    }
    final light = Paint()..color = const Color(0xffffcf91);
    for (var i = -2; i <= 2; i++) {
      canvas.drawRect(Rect.fromLTWH(i * 3.5, -1, 1.5, 4), light);
    }
    light
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < 3; i++) {
      final x = -76.0 + i * 12, y = -34.0 - i * 6;
      canvas.drawPath(
        Path()
          ..moveTo(x - 4, y)
          ..quadraticBezierTo(x - 2, y, x, y + 2)
          ..quadraticBezierTo(x + 2, y - 1, x + 5, y - 1),
        light,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FacePainter oldDelegate) =>
      oldDelegate.face != face || oldDelegate.rtl != rtl;
}
