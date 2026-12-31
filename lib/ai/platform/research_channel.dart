import 'package:flutter/services.dart';

const exploreChannel = MethodChannel('org.bitlap.assets/explore');

// Android's valuation plugin owns exploreChannel, including background engines.
const androidReportChannel = MethodChannel('org.bitlap.assets/report-progress');
