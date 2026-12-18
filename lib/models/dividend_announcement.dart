/// 数据商公开的派息信息，不代表用户已到账，也不直接参与资产计算。
class DividendAnnouncement {
  final String symbol, source, sourceUrl;
  final DateTime? exDate, paymentDate, declaredDate;
  final double? amount;

  /// 发行人暂估值或数据商提供的近似金额，仅供展示，不用于登记预填、到账匹配或收入统计。
  final double? estimatedAmount;
  final String? currency;
  final DateTime fetchedAt;
  final String? description;

  const DividendAnnouncement({
    required this.symbol,
    required this.source,
    required this.sourceUrl,
    required this.fetchedAt,
    this.exDate,
    this.paymentDate,
    this.declaredDate,
    this.amount,
    this.estimatedAmount,
    this.currency,
    this.description,
  });

  // 派息日调整仍属同一期；有除息日时不把派息日纳入标识。
  String get id =>
      '$symbol/${exDate != null ? 'ex:${exDate!.toIso8601String()}' : 'pay:${paymentDate?.toIso8601String()}'}';
  DateTime? get calendarDate => paymentDate ?? exDate;
  bool get announcementConfirmed =>
      !isEstimate && declaredDate != null && !declaredDate!.isAfter(fetchedAt);
  bool get hasCashAmount =>
      amount != null && amount!.isFinite && amount! > 0 && currency != null;

  bool get isEstimate =>
      !hasCashAmount &&
      currency != null &&
      estimatedAmount != null &&
      estimatedAmount!.isFinite &&
      estimatedAmount! > 0;
  double? get displayAmount => hasCashAmount
      ? amount
      : isEstimate
      ? estimatedAmount
      : null;

  Map<String, dynamic> toJson() => {
    'symbol': symbol,
    'source': source,
    'sourceUrl': sourceUrl,
    'fetchedAt': fetchedAt.toIso8601String(),
    'exDate': exDate?.toIso8601String(),
    'paymentDate': paymentDate?.toIso8601String(),
    'declaredDate': declaredDate?.toIso8601String(),
    'amount': amount,
    if (estimatedAmount != null) 'estimatedAmount': estimatedAmount,
    'currency': currency,
    'description': description,
  };

  factory DividendAnnouncement.fromJson(Map<String, dynamic> json) =>
      DividendAnnouncement(
        symbol: json['symbol'] as String,
        source: json['source'] as String,
        sourceUrl: json['sourceUrl'] as String,
        fetchedAt: DateTime.parse(json['fetchedAt'] as String),
        exDate: DateTime.tryParse(json['exDate'] as String? ?? ''),
        paymentDate: DateTime.tryParse(json['paymentDate'] as String? ?? ''),
        declaredDate: DateTime.tryParse(json['declaredDate'] as String? ?? ''),
        amount: (json['amount'] as num?)?.toDouble(),
        estimatedAmount: (json['estimatedAmount'] as num?)?.toDouble(),
        currency: json['currency'] as String?,
        description: json['description'] as String?,
      );
}

enum DividendSourceStatus { available, empty, unsupported, failed, cached }

class DividendAnnouncementResult {
  final List<DividendAnnouncement> announcements;
  final DividendSourceStatus status;

  /// 本批数据实际发起接口请求的时间；缓存命中及失败回退保留原时间。
  final DateTime? requestedAt;
  const DividendAnnouncementResult(
    this.announcements,
    this.status, {
    this.requestedAt,
  });
}

/// 用户只校正估算股数及税率，不改写供应商公告。实际到账复用股息表单。
class DividendEstimateOverride {
  final double shares, taxRate;
  const DividendEstimateOverride({required this.shares, required this.taxRate});
  bool get isValid =>
      shares.isFinite &&
      shares >= 0 &&
      taxRate.isFinite &&
      taxRate >= 0 &&
      taxRate <= 1;
  Map<String, dynamic> toJson() => {'shares': shares, 'taxRate': taxRate};
  factory DividendEstimateOverride.fromJson(Map<String, dynamic> json) {
    final result = DividendEstimateOverride(
      shares: (json['shares'] as num).toDouble(),
      taxRate: (json['taxRate'] as num).toDouble(),
    );
    if (!result.isValid) {
      throw const FormatException('Invalid dividend estimate');
    }
    return result;
  }
}
