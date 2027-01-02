/// 由原始行构建受上限约束的 [TableSheet]：表头去重、补齐、裁掉尾随空行。
library;

import 'table_limits.dart';
import 'table_sheet.dart';

class SheetBuildResult {
  final TableSheet sheet;

  /// 数据行超过 [kTableMaxRows] 被截断。
  final bool rowLimitReached;

  /// 列数超过 [kTableMaxCols] 被截断。
  final bool colLimitReached;

  const SheetBuildResult({
    required this.sheet,
    required this.rowLimitReached,
    required this.colLimitReached,
  });
}

/// 把首行整理成非空、不重复的表头（空列名 → `列N`，重名 → `名_2`）。
List<String> uniqueHeaders(List<String> raw) {
  final seen = <String, int>{};
  final out = <String>[];
  for (var i = 0; i < raw.length; i++) {
    var name = raw[i].split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');
    if (name.isEmpty) name = '列${i + 1}';
    final n = seen[name];
    if (n != null) {
      seen[name] = n + 1;
      name = '${name}_${n + 1}';
    } else {
      seen[name] = 1;
    }
    out.add(name);
  }
  return out;
}

/// 构建工作表：去掉开头/末尾整行空白、表头规范化、按上限截断并给出触达标记。
SheetBuildResult buildSheet(
  String name,
  List<List<String>> raw, {
  int maxRows = kTableMaxRows,
  int maxCols = kTableMaxCols,
}) {
  final rows = [
    for (final r in raw) [for (final c in r) c.trim()]
  ];
  var start = 0;
  while (start < rows.length && rows[start].every((c) => c.isEmpty)) {
    start++;
  }
  if (start >= rows.length) {
    throw TableException('表格为空（没有表头）');
  }
  final body = rows.sublist(start);

  var width = 0;
  for (final r in body) {
    if (r.length > width) width = r.length;
  }
  var colLimit = false;
  if (width > maxCols) {
    width = maxCols;
    colLimit = true;
  }

  final headerRaw = List<String>.generate(
      width, (i) => i < body[0].length ? body[0][i] : '');
  final headers = uniqueHeaders(headerRaw);

  final data = body.skip(1).toList();
  while (data.isNotEmpty && data.last.every((c) => c.isEmpty)) {
    data.removeLast();
  }
  var rowLimit = false;
  if (data.length > maxRows) {
    rowLimit = true;
    data.removeRange(maxRows, data.length);
  }
  final outRows = [
    for (final r in data)
      List<String>.generate(width, (i) => i < r.length ? r[i] : ''),
  ];
  return SheetBuildResult(
    sheet: TableSheet(name: name, headers: headers, rows: outRows),
    rowLimitReached: rowLimit,
    colLimitReached: colLimit,
  );
}
