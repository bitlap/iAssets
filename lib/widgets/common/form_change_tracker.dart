/// 比较表单的业务值而非显示文本；改回初始值后恢复为未修改状态。
/// 调用方须在初始化完成后记录初始快照，数字先解析、名称先去首尾空白、日期按日比较。
class FormChangeTracker {
  final List<Object?> _initial;
  FormChangeTracker(List<Object?> values)
    : _initial = List.unmodifiable(values);

  bool hasChanges(List<Object?> values) {
    if (values.length != _initial.length) return true;
    for (var i = 0; i < values.length; i++) {
      if (values[i] != _initial[i]) return true;
    }
    return false;
  }
}
