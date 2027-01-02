/// 表格读取入口：按扩展名分派到 CSV/TSV/XLSX/ODS 解析器。
library;

import 'dart:convert';

import 'csv_parser.dart';
import 'ods_reader.dart';
import 'sheet_builder.dart';
import 'table_limits.dart';
import 'table_sheet.dart';
import 'xlsx_reader.dart';

/// 读取表格字节数据。失败抛中文 [TableException]。
///
/// `.xls` 不支持（见 [detectTableFormat]）；CSV/TSV 按 UTF-8 解码，
/// 含 NUL 字节的二进制文件会被拒绝。
TableReadResult readTableBytes(
  String fileName,
  List<int> bytes, {
  int maxRows = kTableMaxRows,
  int maxCols = kTableMaxCols,
}) {
  final format = detectTableFormat(fileName);
  switch (format) {
    case TableFormat.csv:
    case TableFormat.tsv:
      final head = bytes.length < 8192 ? bytes.length : 8192;
      for (var i = 0; i < head; i++) {
        if (bytes[i] == 0) {
          throw TableException('这是二进制文件，不是 CSV/TSV');
        }
      }
      var text = utf8.decode(bytes, allowMalformed: true);
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      final delim = format == TableFormat.tsv ? '\t' : sniffDelimiter(text);
      final raw = parseDelimited(text, delimiter: delim, maxRows: maxRows + 2);
      final built = buildSheet(fileName, raw, maxRows: maxRows, maxCols: maxCols);
      return TableReadResult(
        fileName: fileName,
        format: format,
        sheets: [built.sheet],
        rowLimitReached: built.rowLimitReached,
        colLimitReached: built.colLimitReached,
      );
    case TableFormat.xlsx:
      return readXlsx(fileName, bytes, maxRows: maxRows, maxCols: maxCols);
    case TableFormat.ods:
      return readOds(fileName, bytes, maxRows: maxRows, maxCols: maxCols);
  }
}
