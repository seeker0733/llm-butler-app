/// ODS 读取：纯 Dart（archive 解压 content.xml + xml 解析）。
///
/// 覆盖：多工作表、重复行/列展开、数值原文（float/percentage/currency）、
/// 布尔、日期、字符串与段落文本；上限 2 万行 × 50 列。
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'sheet_builder.dart';
import 'table_limits.dart';
import 'table_sheet.dart';

String? _attrLocal(XmlElement e, String local) {
  for (final a in e.attributes) {
    if (a.name.local == local) return a.value;
  }
  return null;
}

int _repeat(XmlElement el, String local) {
  final raw = _attrLocal(el, local);
  final n = int.tryParse(raw ?? '1');
  return n == null || n < 1 ? 1 : n;
}

String _collapse(String s) =>
    s.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).join(' ');

String _cellStr(XmlElement cell) {
  final vtype = _attrLocal(cell, 'value-type');
  if (vtype == 'float' || vtype == 'percentage' || vtype == 'currency') {
    final v = _attrLocal(cell, 'value');
    if (v != null) return _collapse(v);
  } else if (vtype == 'boolean') {
    final v = _attrLocal(cell, 'boolean-value');
    if (v != null) return (v == 'true' || v == '1') ? 'TRUE' : 'FALSE';
  } else if (vtype == 'date') {
    final v = _attrLocal(cell, 'date-value');
    if (v != null && v.isNotEmpty) return _collapse(v);
  } else if (vtype == 'string') {
    final v = _attrLocal(cell, 'string-value');
    if (v != null) return _collapse(v);
  }
  return _collapse(cell.childElements
      .where((e) => e.name.local == 'p')
      .map((p) => p.innerText)
      .join('\n'));
}

TableReadResult readOds(
  String fileName,
  List<int> bytes, {
  int maxRows = kTableMaxRows,
  int maxCols = kTableMaxCols,
}) {
  Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw TableException('不是有效的 .ods 文件（无法解压）');
  }
  ArchiveFile? content;
  for (final f in archive.files) {
    final n = f.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
    if (n == 'content.xml') content = f;
  }
  if (content == null) {
    throw TableException('不是有效的 .ods（缺少 content.xml）');
  }
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(
        utf8.decode(content.readBytes() ?? const [], allowMalformed: true));
  } catch (_) {
    throw TableException('不是有效的 .ods（content.xml 损坏）');
  }
  final tables = doc.descendants
      .whereType<XmlElement>()
      .where((e) => e.name.local == 'table')
      .toList();
  if (tables.isEmpty) {
    throw TableException('文件里没有工作表');
  }

  var anyRowLimit = false;
  var anyColLimit = false;
  final sheets = <TableSheet>[];
  for (var ti = 0; ti < tables.length; ti++) {
    final tbl = tables[ti];
    final name = _attrLocal(tbl, 'name') ?? 'Sheet${ti + 1}';
    final parsed = _parseTable(name, tbl, maxRows: maxRows, maxCols: maxCols);
    sheets.add(parsed.sheet);
    anyRowLimit = anyRowLimit || parsed.rowLimitReached;
    anyColLimit = anyColLimit || parsed.colLimitReached;
  }
  return TableReadResult(
    fileName: fileName,
    format: TableFormat.ods,
    sheets: sheets,
    rowLimitReached: anyRowLimit,
    colLimitReached: anyColLimit,
  );
}

SheetBuildResult _parseTable(
  String name,
  XmlElement tbl, {
  required int maxRows,
  required int maxCols,
}) {
  final grid = <List<String>>[];
  final rowCap = maxRows + 2;
  var sawBeyondCols = false;

  for (final row in tbl.childElements.where((e) => e.name.local == 'table-row')) {
    if (grid.length >= rowCap) break;
    var rep = _repeat(row, 'number-rows-repeated');
    final cells = <String>[];
    for (final c in row.childElements) {
      final isCell = c.name.local == 'table-cell';
      final isCovered = c.name.local == 'covered-table-cell';
      if (!isCell && !isCovered) continue;
      final crep = _repeat(c, 'number-columns-repeated');
      final val = isCell ? _cellStr(c) : '';
      if (cells.length >= maxCols) {
        if (val.isNotEmpty) sawBeyondCols = true;
        continue;
      }
      final take = math.min(crep, maxCols - cells.length);
      for (var k = 0; k < take; k++) {
        cells.add(val);
      }
      if (crep > take && val.isNotEmpty) sawBeyondCols = true;
    }
    while (cells.isNotEmpty && cells.last.isEmpty) {
      cells.removeLast();
    }
    if (cells.isEmpty) {
      rep = 1; // ODS 常用巨大重复空行占位，折叠为 1 行避免拖慢与虚增行数
    }
    for (var k = 0; k < rep; k++) {
      grid.add(List<String>.of(cells));
      if (grid.length >= rowCap) break;
    }
    if (grid.length >= rowCap) break;
  }
  if (grid.isEmpty) {
    throw TableException('工作表 $name 为空');
  }
  final built = buildSheet(name, grid, maxRows: maxRows, maxCols: maxCols);
  return SheetBuildResult(
    sheet: built.sheet,
    rowLimitReached: built.rowLimitReached,
    colLimitReached: built.colLimitReached || sawBeyondCols,
  );
}
