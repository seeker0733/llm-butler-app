/// 表格完成回执：由端侧工具判定「完成」，不依赖模型自述。
///
/// 回执包含：扫描行数、命中行数、返回行数、是否触达 2 万行 / 50 列上限、
/// 是否按 limit 截断、执行耗时（毫秒）。
library;

import 'table_limits.dart';

class TableReceipt {
  final String fileName;
  final String sheetName;
  final int scannedRows;
  final int matchedRows;
  final int resultRows;
  final bool rowLimitReached;
  final bool colLimitReached;
  final bool limitTruncated;
  final int elapsedMs;
  final DateTime at;

  const TableReceipt({
    required this.fileName,
    required this.sheetName,
    required this.scannedRows,
    required this.matchedRows,
    required this.resultRows,
    required this.rowLimitReached,
    required this.colLimitReached,
    required this.limitTruncated,
    required this.elapsedMs,
    required this.at,
  });

  /// 是否触达任一读取上限。
  bool get limitReached => rowLimitReached || colLimitReached;

  /// 一行中文回执摘要。
  String get summary {
    final b = StringBuffer(
        '已扫描 $scannedRows 行，命中 $matchedRows 行，返回 $resultRows 行，耗时 $elapsedMs ms');
    if (rowLimitReached) {
      b.write('；已达 2 万行上限，结果仅基于已读取的前 $kTableMaxRows 行');
    }
    if (colLimitReached) {
      b.write('；已达 50 列上限，仅分析前 $kTableMaxCols 列');
    }
    if (limitTruncated) {
      b.write('；结果已按计划上限截断');
    }
    return b.toString();
  }

  /// 上限标记（无触达时为空）。
  List<String> get limitBadges => [
        if (rowLimitReached) '触达 2 万行上限',
        if (colLimitReached) '触达 50 列上限',
        if (limitTruncated) '结果已截断',
      ];
}
