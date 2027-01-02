/// 端侧表格：上限、格式识别与异常。
///
/// 上限（2 万行 / 50 列）须在选文件前向用户清晰告知；旧版 `.xls` 明确不支持。
library;

/// 单表最多读取的数据行（不含表头）。
const int kTableMaxRows = 20000;

/// 单表最多读取的列数。
const int kTableMaxCols = 50;

/// 概览预览行数。
const int kTablePreviewRows = 5;

/// 计划默认返回行数上限。
const int kTableDefaultLimit = 50;

/// 计划允许的最大返回行数。
const int kTableMaxLimit = 200;

enum TableFormat { csv, tsv, xlsx, ods }

extension TableFormatLabel on TableFormat {
  String get label => switch (this) {
        TableFormat.csv => 'CSV',
        TableFormat.tsv => 'TSV',
        TableFormat.xlsx => 'XLSX',
        TableFormat.ods => 'ODS',
      };
}

/// 表格读取 / 格式 / 计划校验失败（消息为可直接展示的中文）。
class TableException implements Exception {
  final String message;
  TableException(this.message);

  @override
  String toString() => message;
}

/// 按文件名识别格式；`.xls` 与未知类型抛出中文异常。
TableFormat detectTableFormat(String fileName) {
  final lower = fileName.toLowerCase().trim();
  if (lower.endsWith('.csv')) return TableFormat.csv;
  if (lower.endsWith('.tsv')) return TableFormat.tsv;
  if (lower.endsWith('.xlsx') || lower.endsWith('.xlsm')) {
    return TableFormat.xlsx;
  }
  if (lower.endsWith('.ods')) return TableFormat.ods;
  if (lower.endsWith('.xls')) {
    throw TableException('旧版 .xls 格式暂不支持，请在电脑上另存为 .xlsx 或 .csv 后再试');
  }
  throw TableException('不支持的文件类型，仅支持 CSV / TSV / XLSX / ODS');
}
