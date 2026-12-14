import 'package:timezone/data/latest.dart' as database;
import 'package:timezone/timezone.dart' as tz;

/// A company action changes share units, never buy/sell cash flows.
class CorporateAction {
  final String security, day, zone, source, sourceUrl;
  final double numerator, denominator;
  static bool _zonesReady = false;
  const CorporateAction({
    required this.security,
    required this.day,
    required this.zone,
    required this.numerator,
    required this.denominator,
    required this.source,
    required this.sourceUrl,
  });
  static tz.Location location(String name) {
    if (!_zonesReady) {
      database.initializeTimeZones();
      _zonesReady = true;
    }
    return tz.getLocation(name);
  }

  double get factor => numerator / denominator;
  bool get isReverse => factor < 1;
  String get id => 'corporate/$security/$day';
  DateTime get date => DateTime.parse(day);
  DateTime get effectiveAt =>
      tz.TZDateTime(location(zone), date.year, date.month, date.day).toUtc();
  bool isDue(DateTime now) => !now.toUtc().isBefore(effectiveAt);
  bool get isValid {
    try {
      final d = DateTime.parse(day);
      return security.split('/').length == 3 &&
          security.split('/').every((part) => part.isNotEmpty) &&
          RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day) &&
          d.toIso8601String().startsWith(day) &&
          numerator.isFinite &&
          denominator.isFinite &&
          numerator > 0 &&
          denominator > 0 &&
          factor.isFinite &&
          factor > 0 &&
          factor != 1 &&
          effectiveAt.year >= 1970 &&
          Uri.tryParse(sourceUrl)?.scheme == 'https' &&
          Uri.parse(sourceUrl).host.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> toJson() => {
    'security': security,
    'day': day,
    'zone': zone,
    'numerator': numerator,
    'denominator': denominator,
    'source': source,
    'sourceUrl': sourceUrl,
  };
  factory CorporateAction.fromJson(Map<String, dynamic> json) {
    final result = CorporateAction(
      security: json['security'] as String,
      day: json['day'] as String,
      zone: json['zone'] as String,
      numerator: (json['numerator'] as num).toDouble(),
      denominator: (json['denominator'] as num).toDouble(),
      source: json['source'] as String,
      sourceUrl: json['sourceUrl'] as String,
    );
    if (!result.isValid) {
      throw const FormatException('Invalid corporate action');
    }
    return result;
  }
}

/// Stored under the event's stable record ID, shared by apply and acknowledge.
class CorporateActionResolution {
  final CorporateAction event;
  final bool applied;
  const CorporateActionResolution(this.event, {required this.applied});
  Map<String, dynamic> toJson() => {
    'event': event.toJson(),
    'applied': applied,
  };
  factory CorporateActionResolution.fromJson(Map<String, dynamic> json) {
    if (json['applied'] is! bool) {
      throw const FormatException('Invalid resolution');
    }
    return CorporateActionResolution(
      CorporateAction.fromJson((json['event'] as Map).cast<String, dynamic>()),
      applied: json['applied'] as bool,
    );
  }
}
