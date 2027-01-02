/// XLSX 读取：纯 Dart（archive 解压 + xml 解析），不依赖原生库。
///
/// 覆盖：多工作表、共享字符串、内联字符串、布尔、数值、公式缓存值；
/// 读取上限 2 万行 × 50 列，超出即截断并标记触达。
library;

import 'dart:convert';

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

int _colIndex(String letters) {
  var n = 0;
  for (final c in letters.toUpperCase().codeUnits) {
    n = n * 26 + (c - 64);
  }
  return n - 1;
}

String _utf8(List<int>? bytes) {
  if (bytes == null) return '';
  return utf8.decode(bytes, allowMalformed: true);
}

/// 读 .xlsx 字节；失败抛中文 [TableException]。
TableReadResult readXlsx(
  String fileName,
  List<int> bytes, {
  int maxRows = kTableMaxRows,
  int maxCols = kTableMaxCols,
}) {
  Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw TableException('不是有效的 .xlsx 文件（无法解压）');
  }
  final files = <String, ArchiveFile>{};
  for (final f in archive.files) {
    final n = f.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
    files[n] = f;
  }
  final wbFile = files['xl/workbook.xml'];
  if (wbFile == null) {
    throw TableException('不是有效的 .xlsx（缺少 xl/workbook.xml）');
  }

  // 共享字符串表
  final shared = <String>[];
  final ssFile = files['xl/sharedStrings.xml'];
  if (ssFile != null) {
    try {
      final doc = XmlDocument.parse(_utf8(ssFile.readBytes()));
      for (final si in doc.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'si')) {
        shared.add(si.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 't')
            .map((e) => e.innerText)
            .join());
      }
    } catch (_) {/* 共享字符串损坏时按空处理 */}
  }

  // 关系表：rId → 目标路径
  final rels = <String, String>{};
  final relFile = files['xl/_rels/workbook.xml.rels'];
  if (relFile != null) {
    try {
      final doc = XmlDocument.parse(_utf8(relFile.readBytes()));
      for (final rel in doc.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'Relationship')) {
        final id = _attrLocal(rel, 'Id');
        final target = _attrLocal(rel, 'Target');
        if (id != null && target != null) rels[id] = target;
      }
    } catch (_) {/* 关系缺失时下方按路径缺失报错 */}
  }

  final XmlDocument wbDoc;
  try {
    wbDoc = XmlDocument.parse(_utf8(wbFile.readBytes()));
  } catch (_) {
    throw TableException('不是有效的 .xlsx（工作簿描述损坏）');
  }
  final refs = <(String, String)>[];
  for (final sh in wbDoc.descendants
      .whereType<XmlElement>()
      .where((e) => e.name.local == 'sheet')) {
    final name = _attrLocal(sh, 'name') ?? 'Sheet${refs.length + 1}';
    final rid = _attrLocal(sh, 'id');
    final target = rid == null ? '' : (rels[rid] ?? '');
    final String path;
    if (target.startsWith('/')) {
      path = target.substring(1);
    } else if (target.isNotEmpty) {
      path = 'xl/$target';
    } else {
      path = '';
    }
    refs.add((name, path));
  }
  if (refs.isEmpty) {
    throw TableException('文件里没有工作表');
  }

  var anyRowLimit = false;
  var anyColLimit = false;
  final sheets = <TableSheet>[];
  for (final (name, path) in refs) {
    final f = files[path];
    if (f == null) {
      throw TableException('无法定位工作表 $name 的数据：$path');
    }
    final parsed = _parseSheet(name, _utf8(f.readBytes()), shared,
        maxRows: maxRows, maxCols: maxCols);
    sheets.add(parsed.sheet);
    anyRowLimit = anyRowLimit || parsed.rowLimitReached;
    anyColLimit = anyColLimit || parsed.colLimitReached;
  }
  return TableReadResult(
    fileName: fileName,
    format: TableFormat.xlsx,
    sheets: sheets,
    rowLimitReached: anyRowLimit,
    colLimitReached: anyColLimit,
  );
}

SheetBuildResult _parseSheet(
  String name,
  String xml,
  List<String> shared, {
  required int maxRows,
  required int maxCols,
}) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml);
  } catch (_) {
    throw TableException('工作表 $name 的内容损坏，无法解析');
  }
  final grid = <List<String>>[];
  final rowCap = maxRows + 2; // 表头 + 上限行 + 1 行用于判断截断
  var sawBeyondCols = false;

  for (final row in doc.descendants
      .whereType<XmlElement>()
      .where((e) => e.name.local == 'row')) {
    if (grid.length >= rowCap) break;
    final cells = <int, String>{};
    var col = 0;
    for (final c in row.childElements.where((e) => e.name.local == 'c')) {
      final ref = _attrLocal(c, 'r') ?? '';
      final m = RegExp(r'^([A-Za-z]+)').firstMatch(ref);
      if (m != null) col = _colIndex(m.group(1)!);
      if (col >= maxCols) {
        final v = _cellValue(c, shared);
        if (v.isNotEmpty) sawBeyondCols = true;
        col++;
        continue;
      }
      final val = _cellValue(c, shared);
      cells[col] = val.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');
      col++;
    }
    if (cells.isEmpty) continue; // 跳过完全空行（Excel 常见占位）
    final maxIdx = cells.keys.reduce((a, b) => a > b ? a : b);
    grid.add([for (var i = 0; i <= maxIdx; i++) cells[i] ?? '']);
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

String _cellValue(XmlElement c, List<String> shared) {
  final t = _attrLocal(c, 't');
  final vEl = c.childElements.where((e) => e.name.local == 'v').firstOrNull;
  final v = vEl?.innerText ?? '';
  if (t == 's') {
    final i = int.tryParse(v.trim());
    return (i != null && i >= 0 && i < shared.length) ? shared[i] : '';
  }
  if (t == 'inlineStr') {
    return c
        .descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 't')
        .map((e) => e.innerText)
        .join();
  }
  if (t == 'b') {
    return v.trim() == '1' ? 'TRUE' : 'FALSE';
  }
  return v;
}
