/// 表格数据模型：一张二维表（表头 + 字符串化的行）。
library;

import 'table_limits.dart';

class TableSheet {
  final String name;
  final List<String> headers;
  final List<List<String>> rows;

  const TableSheet({
    required this.name,
    required this.headers,
    required this.rows,
  });

  int get width => headers.length;
  int get height => rows.length;

  Map<String, int> index() {
    final m = <String, int>{};
    for (var i = 0; i < headers.length; i++) {
      m.putIfAbsent(headers[i], () => i);
    }
    return m;
  }

  /// 按列名取一列的值（列不存在返回空列表）。
  List<String> column(String name) {
    final i = headers.indexOf(name);
    if (i < 0) return const [];
    return [for (final r in rows) i < r.length ? r[i] : ''];
  }
}

/// 表格读取结果（含上限触达标记，供回执使用）。
class TableReadResult {
  final String fileName;
  final TableFormat format;
  final List<TableSheet> sheets;

  /// 是否因触达 2 万行上限而截断（任一工作表）。
  final bool rowLimitReached;

  /// 是否因触达 50 列上限而截断（任一工作表）。
  final bool colLimitReached;

  const TableReadResult({
    required this.fileName,
    required this.format,
    required this.sheets,
    this.rowLimitReached = false,
    this.colLimitReached = false,
  });

  TableSheet get first => sheets.first;
}
