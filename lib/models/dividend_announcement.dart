/// 同一期内无法确定为完整派息的各笔原币金额，只供核对。
typedef DividendComponent = ({double amount, String currency});

/// 数据商公开的派息信息，不代表用户已到账，也不直接参与资产计算。
class DividendAnnouncement {
  final String symbol, source, sourceUrl;
  final DateTime? exDate, paymentDate, declaredDate;

  /// 用于跨来源核对或股票卡片的末级日期提示，不能当成除息日。
  final DateTime? recordDate;
  final Map<String, String> additionalSources;
  Map<String, String> get sources => {source: sourceUrl, ...additionalSources};
  String get sourceLabel => sources.keys.join(' · ');
  final double? amount;
  final List<DividendComponent> components;
  bool get hasMultipleAmounts => components.length > 1;

  /// 发行人暂估值或数据商提供的近似金额，可预填登记草稿，不用于自动匹配到账或预计收益统计。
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
    this.recordDate,
    this.additionalSources = const {},
    this.components = const [],
    this.paymentDate,
    this.declaredDate,
    this.amount,
    this.estimatedAmount,
    this.currency,
    this.description,
  });

  // 派息日调整仍属同一期；有除息日时不把派息日纳入标识。
  String get id {
    if (exDate != null) return '$symbol/ex:${exDate!.toIso8601String()}';
    if (paymentId != null) return paymentId!;
    if (declaredDate != null) {
      return '$symbol/declared:${declaredDate!.toIso8601String()}';
    }
    return '$symbol/record:${recordDate?.toIso8601String()}';
  }

  // 旧公告可能只有派息日。补齐除息日后仍能识别原登记和估算设置。
  String? get paymentId => paymentDate == null
      ? null
      : '$symbol/pay:${paymentDate!.toIso8601String()}';
  // 公告来自同一证券，手动校正的股数、税率和每股金额按持仓分开。
  String estimateKey(String? positionId) =>
      positionId == null ? id : '$positionId/$id';
  String? previousEstimateKey(String? positionId) =>
      positionId == null || paymentId == null
      ? paymentId
      : '$positionId/$paymentId';
  DividendEstimateOverride? estimateIn(
    Map<String, DividendEstimateOverride> values, {
    String? positionId,
  }) =>
      values[estimateKey(positionId)] ??
      values[previousEstimateKey(positionId)];
  DateTime? get calendarDate => paymentDate ?? exDate;
  // 公告和登记仅用于股票提醒，不能作为收益日历中的到账日或除息日。
  DateTime? get noticeDate => calendarDate ?? declaredDate ?? recordDate;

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
    if (recordDate != null) 'recordDate': recordDate!.toIso8601String(),
    if (additionalSources.isNotEmpty) 'additionalSources': additionalSources,
    'fetchedAt': fetchedAt.toIso8601String(),
    'exDate': exDate?.toIso8601String(),
    'paymentDate': paymentDate?.toIso8601String(),
    'declaredDate': declaredDate?.toIso8601String(),
    if (hasMultipleAmounts)
      'components': [
        for (final c in components)
          {'amount': c.amount, 'currency': c.currency},
      ],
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
        recordDate: DateTime.tryParse(json['recordDate'] as String? ?? ''),
        additionalSources:
            (json['additionalSources'] as Map?)?.cast<String, String>() ??
            const {},
        fetchedAt: DateTime.parse(json['fetchedAt'] as String),
        exDate: DateTime.tryParse(json['exDate'] as String? ?? ''),
        paymentDate: DateTime.tryParse(json['paymentDate'] as String? ?? ''),
        declaredDate: DateTime.tryParse(json['declaredDate'] as String? ?? ''),
        components: [
          for (final c in json['components'] as List? ?? const [])
            (
              amount: (c['amount'] as num).toDouble(),
              currency: c['currency'] as String,
            ),
        ],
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

/// 只存用户改过的字段，未改的单价和股数继续跟随数据源和交易历史。
/// 旧版只保存 shares 和 taxRate。手动单价与当时的原币一起保存。
class DividendEstimateOverride {
  final double? shares, taxRate, amount;
  final String? currency;
  const DividendEstimateOverride({
    this.shares,
    this.taxRate,
    this.amount,
    this.currency,
  });
  bool get isEmpty => shares == null && taxRate == null && amount == null;
  bool get isValid =>
      (shares == null || (shares!.isFinite && shares! >= 0)) &&
      (taxRate == null ||
          (taxRate!.isFinite && taxRate! >= 0 && taxRate! <= 1)) &&
      (amount == null
          ? currency == null
          : amount!.isFinite &&
                amount! > 0 &&
                currency != null &&
                RegExp(r'^[A-Z]{3}$').hasMatch(currency!));
  Map<String, dynamic> toJson() => {
    if (shares != null) 'shares': shares,
    if (taxRate != null) 'taxRate': taxRate,
    if (amount != null) 'amount': amount,
    if (currency != null) 'currency': currency,
  };
  factory DividendEstimateOverride.fromJson(Map<String, dynamic> json) {
    final result = DividendEstimateOverride(
      shares: (json['shares'] as num?)?.toDouble(),
      taxRate: (json['taxRate'] as num?)?.toDouble(),
      amount: (json['amount'] as num?)?.toDouble(),
      currency: json['currency'] as String?,
    );
    if (result.isEmpty || !result.isValid) {
      throw const FormatException('Invalid dividend estimate');
    }
    return result;
  }
}
