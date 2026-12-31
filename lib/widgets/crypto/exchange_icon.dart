import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/crypto/crypto_models.dart';

/// Local identity marks, no network requests when opening the menu.
/// SVGs: https://github.com/simple-icons/simple-icons/tree/develop/icons
/// Bybit: https://github.com/bybit-exchange.png?size=96
class ExchangeIcon extends StatelessWidget {
  const ExchangeIcon(this.exchange, {super.key});
  final CryptoExchange exchange;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4.6),
    child: SizedBox.square(
      dimension: 20,
      child: switch (exchange) {
        CryptoExchange.bybit => Image.asset(
          'assets/exchanges/bybit.jpg',
          excludeFromSemantics: true,
        ),
        CryptoExchange.binance || CryptoExchange.okx => ColoredBox(
          color: const Color(0xff17191e),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: SvgPicture.asset(
              'assets/exchanges/${exchange.name}.svg',
              excludeFromSemantics: true,
              colorFilter: ColorFilter.mode(
                exchange == CryptoExchange.binance
                    ? const Color(0xfff0b90b)
                    : Colors.white,
                BlendMode.srcIn,
              ),
            ),
          ),
        ),
      },
    ),
  );
}
