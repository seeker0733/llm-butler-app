/// 表格概览：规模、表头、预览行与每列空值/唯一值/数值列统计。
library;

import 'table_limits.dart';
import 'table_math.dart';
import 'table_sheet.dart';

class ColumnStat {
  final String name;
  final int empty;
  final int unique;
  final bool numeric;

  const ColumnStat({
    required this.name,
    required this.empty,
    required this.unique,
    required this.numeric,
  });

  String get label =>
      '${numeric ? '数值列' : '文本列'} · 空 $empty · 唯一 $unique';
}

class TableOverview {
  final String fileName;
  final String sheetName;
  final int rows;
  final int cols;
  final List<String> headers;
  final List<List<String>> previewRows;
  final List<ColumnStat> columns;
  final bool rowLimitReached;
  final bool colLimitReached;

  const TableOverview({
    required this.fileName,
    required this.sheetName,
    required this.rows,
    required this.cols,
    required this.headers,
    required this.previewRows,
    required this.columns,
    required this.rowLimitReached,
    required this.colLimitReached,
  });

  String get sizeLabel => '$rows 行 × $cols 列';

  factory TableOverview.fromSheet(
    TableSheet sheet, {
    String fileName = '',
    bool rowLimitReached = false,
    bool colLimitReached = false,
    int previewCount = kTablePreviewRows,
  }) {
    final columns = <ColumnStat>[];
    for (var c = 0; c < sheet.width; c++) {
      var empty = 0;
      var numeric = 0;
      final seen = <String>{};
      for (final r in sheet.rows) {
        final v = c < r.length ? r[c] : '';
        if (v.trim().isEmpty) {
          empty++;
          continue;
        }
        seen.add(v);
        if (parseNumber(v) != null) numeric++;
      }
      final nonEmpty = sheet.height - empty;
      final isNumeric = nonEmpty > 0 && numeric >= nonEmpty * 0.7;
      columns.add(ColumnStat(
        name: sheet.headers[c],
        empty: empty,
        unique: seen.length,
        numeric: isNumeric,
      ));
    }
    return TableOverview(
      fileName: fileName,
      sheetName: sheet.name,
      rows: sheet.height,
      cols: sheet.width,
      headers: sheet.headers,
      previewRows: sheet.rows.take(previewCount).toList(),
      columns: columns,
      rowLimitReached: rowLimitReached,
      colLimitReached: colLimitReached,
    );
  }
}
