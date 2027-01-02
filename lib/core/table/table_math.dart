/// 表格数值解析与格式化（与服务端 table.py 的 `_num` / `_fmt_num` 语义一致）。
library;

/// 把单元格转成数值；非数值返回 null。
///
/// 规则：空串与以 `=`、`+`、`@` 开头的公式样文本不算数值；去掉千分位逗号、
/// 货币符号与百分号后再解析。
double? parseNumber(String? v) {
  var s = (v ?? '').trim();
  if (s.isEmpty) return null;
  if (s.startsWith('=') || s.startsWith('+') || s.startsWith('@')) return null;
  s = s
      .replaceAll(',', '')
      .replaceAll('¥', '')
      .replaceAll('￥', '')
      .replaceAll('%', '');
  final n = double.tryParse(s);
  if (n == null || n.isNaN || n.isInfinite) return null;
  return n;
}

/// 数值格式化：整数不带小数点，小数最多保留 6 位并去掉尾随 0。
String formatNumber(double n) {
  if ((n - n.roundToDouble()).abs() < 1e-9) {
    return n.round().toString();
  }
  var s = n.toStringAsFixed(6);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  return s;
}
