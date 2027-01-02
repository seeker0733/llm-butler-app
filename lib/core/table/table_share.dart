/// 表格结果分享文本：Markdown 表格 + 说明 + 完成回执（纯文本，便于粘贴到
/// 微信 / 邮件 / 备忘录）。
library;

String _cell(String v) => v.replaceAll('|', '\\|').replaceAll('\n', ' ').trim();

/// 生成分享文本：
/// ```
/// 【表格统计结果】文件名 · 工作表 名称
///
/// | 列1 | 列2 |
/// | --- | --- |
/// | a | 1 |
///
/// · 说明
///
/// 回执：已扫描 N 行，命中 M 行，返回 K 行，耗时 T ms
/// ```
String buildTableShareText({
  required String fileName,
  required String sheetName,
  required List<String> headers,
  required List<List<String>> rows,
  List<String> notes = const [],
  String? receiptSummary,
}) {
  final b = StringBuffer();
  b.writeln('【表格统计结果】$fileName · 工作表 $sheetName');
  b.writeln();
  if (headers.isEmpty) {
    b.writeln('（无结果列）');
  } else if (rows.isEmpty) {
    b.writeln('（没有符合筛选条件的行）');
  } else {
    b.writeln('| ${headers.map(_cell).join(' | ')} |');
    b.writeln('| ${headers.map((_) => '---').join(' | ')} |');
    for (final r in rows) {
      b.writeln('| ${[
        for (var i = 0; i < headers.length; i++)
          _cell(i < r.length ? r[i] : '')
      ].join(' | ')} |');
    }
  }
  if (notes.isNotEmpty) {
    b.writeln();
    for (final n in notes) {
      b.writeln('· $n');
    }
  }
  if (receiptSummary != null && receiptSummary.trim().isNotEmpty) {
    b.writeln();
    b.writeln('回执：${receiptSummary.trim()}');
  }
  return b.toString().trimRight();
}
