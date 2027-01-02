import 'dart:convert';

import 'package:archive/archive.dart';

/// 把条目打成 zip 字节（用于构造 xlsx / ods 测试夹具）。
List<int> makeZip(Map<String, String> entries) {
  final a = Archive();
  for (final e in entries.entries) {
    a.addFile(ArchiveFile.bytes(e.key, utf8.encode(e.value)));
  }
  return ZipEncoder().encode(a);
}

String _xmlHeader(String root, String namespaces, String body) =>
    '<?xml version="1.0" encoding="UTF-8"?><$root $namespaces>$body</$root>';

/// 构造最小可用 .xlsx（多工作表 + 可选共享字符串）。
List<int> makeXlsx(
  List<(String name, String sheetXml)> sheets, {
  List<String>? sharedStrings,
}) {
  final sheetTags = [
    for (var i = 0; i < sheets.length; i++)
      '<sheet name="${sheets[i].$1}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
  ].join();
  final relTags = [
    for (var i = 0; i < sheets.length; i++)
      '<Relationship Id="rId${i + 1}" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
          'Target="worksheets/sheet${i + 1}.xml"/>',
  ].join();
  final entries = <String, String>{
    'xl/workbook.xml': _xmlHeader(
        'workbook',
        'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
            'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"',
        '<sheets>$sheetTags</sheets>'),
    'xl/_rels/workbook.xml.rels': _xmlHeader(
        'Relationships',
        'xmlns="http://schemas.openxmlformats.org/package/2006/relationships"',
        relTags),
    if (sharedStrings != null)
      'xl/sharedStrings.xml': _xmlHeader(
          'sst',
          'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"',
          sharedStrings
              .map((s) => s.startsWith('<') ? '<si>$s</si>' : '<si><t>$s</t></si>')
              .join()),
    for (var i = 0; i < sheets.length; i++)
      'xl/worksheets/sheet${i + 1}.xml': sheets[i].$2,
  };
  return makeZip(entries);
}

/// 构造最小 .xlsx 工作表 XML。
String xlsxSheet(List<String> rowsXml) => _xmlHeader(
      'worksheet',
      'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"',
      '<sheetData>${rowsXml.join()}</sheetData>',
    );

/// 构造 .ods content.xml。
List<int> makeOds(List<(String name, String rowsXml)> tables) {
  final xml = _xmlHeader(
    'office:document-content',
    'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
        'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
        'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"',
    '<office:body><office:spreadsheet>'
        '${tables.map((t) => '<table:table table:name="${t.$1}">${t.$2}</table:table>').join()}'
        '</office:spreadsheet></office:body>',
  );
  return makeZip({'content.xml': xml});
}
