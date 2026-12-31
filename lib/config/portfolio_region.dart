import '../l10n/l10n.dart';

/// Presentation defaults only. Never infer a user's tax residence or change a
/// saved currency from the interface language.
abstract final class PortfolioRegion {
  static String get code => L10n.deviceLocale.countryCode ?? '';
  static String get currency => switch (code) {
    'GB' => 'GBP',
    'CA' => 'CAD',
    'AU' => 'AUD',
    'DE' ||
    'FR' ||
    'NL' ||
    'IE' ||
    'AT' ||
    'ES' ||
    'IT' ||
    'BE' ||
    'PT' ||
    'FI' ||
    'LU' ||
    'GR' ||
    'CY' ||
    'EE' ||
    'LV' ||
    'LT' ||
    'MT' ||
    'SK' ||
    'SI' ||
    'HR' ||
    'BG' => 'EUR',
    _ => 'USD',
  };
  static bool get regionalDemo => code == 'US' || currency != 'USD';
}
