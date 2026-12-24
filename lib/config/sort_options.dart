import 'app_config.dart';

List<Map<String, String>> get sortOptions => [
  {'key': 'holdings', 'label': SettingsConfig.sortByHoldings},
  {'key': 'name', 'label': SettingsConfig.sortByName},
];
