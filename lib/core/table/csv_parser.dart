/// 分隔符文本（CSV / TSV）解析：纯 Dart，处理引号、转义引号、CRLF/LF/CR。
library;

/// 解析分隔符文本为行列表。支持 RFC 4180 引号规则（引号内可含分隔符与换行，
/// `""` 表示字面引号）。[maxRows] 非空时最多返回该数量的行（含表头），
/// 用于在大文件上限制内存占用。
List<List<String>> parseDelimited(
  String text, {
  String delimiter = ',',
  int? maxRows,
}) {
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  final rows = <List<String>>[];
  final delim = delimiter.codeUnitAt(0);
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var fieldStarted = false;
  var i = 0;
  final n = text.length;

  void endRow() {
    row.add(field.toString());
    field.clear();
    rows.add(row);
    row = <String>[];
    fieldStarted = false;
  }

  while (i < n) {
    final c = text.codeUnitAt(i);
    if (inQuotes) {
      if (c == 0x22) {
        if (i + 1 < n && text.codeUnitAt(i + 1) == 0x22) {
          field.writeCharCode(0x22);
          i += 2;
          continue;
        }
        inQuotes = false;
        i++;
        continue;
      }
      field.writeCharCode(c);
      i++;
      continue;
    }
    if (c == 0x22 && field.isEmpty) {
      inQuotes = true;
      fieldStarted = true;
      i++;
      continue;
    }
    if (c == delim) {
      row.add(field.toString());
      field.clear();
      fieldStarted = true;
      i++;
      continue;
    }
    if (c == 0x0D || c == 0x0A) {
      if (c == 0x0D && i + 1 < n && text.codeUnitAt(i + 1) == 0x0A) i++;
      endRow();
      i++;
      if (maxRows != null && rows.length >= maxRows) return rows;
      continue;
    }
    field.writeCharCode(c);
    fieldStarted = true;
    i++;
  }
  if (fieldStarted || field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

/// 按首行猜测分隔符：逗号 / 制表符 / 分号中取出现次数最多者（引号外），默认逗号。
String sniffDelimiter(String text) {
  var s = text;
  if (s.startsWith('\uFEFF')) s = s.substring(1);
  // 取首个非空行（只看前 4KB 防止超长行）
  final head = s.length > 4096 ? s.substring(0, 4096) : s;
  final nl = head.indexOf(RegExp(r'\r|\n'));
  final line = nl >= 0 ? head.substring(0, nl) : head;
  var comma = 0, tab = 0, semi = 0, inQ = false;
  for (var i = 0; i < line.length; i++) {
    final c = line.codeUnitAt(i);
    if (c == 0x22) {
      inQ = !inQ;
      continue;
    }
    if (inQ) continue;
    if (c == 0x2C) comma++;
    if (c == 0x09) tab++;
    if (c == 0x3B) semi++;
  }
  if (tab > comma && tab >= semi) return '\t';
  if (semi > comma && semi > tab) return ';';
  return ',';
}
