import 'dart:io' show HttpDate, HttpException;

String? retryAfterHeader(Map<String, String> headers) => headers.entries
    .where((entry) => entry.key.toLowerCase() == 'retry-after')
    .firstOrNull
    ?.value;

/// Retry-After 可以是秒数或 HTTP 日期。缺失、无效或过期由调用方选择冷却时间。
DateTime? retryAfterDate(String? header, DateTime now) {
  final value = header?.trim() ?? '';
  if (value.isEmpty) return null;
  // 限制异常超长的秒数，避免转换为微秒时溢出。
  final seconds = value.length <= 10 ? int.tryParse(value, radix: 10) : null;
  if (seconds != null) {
    return seconds >= 0 ? now.add(Duration(seconds: seconds)) : null;
  }
  try {
    final date = HttpDate.parse(value);
    return date.isBefore(now) ? null : date;
  } on HttpException {
    return null;
  }
}
