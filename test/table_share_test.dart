import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/table/table_share.dart';

void main() {
  test('生成 Markdown 表格 + 说明 + 回执', () {
    final text = buildTableShareText(
      fileName: '销售.csv',
      sheetName: '销售',
      headers: ['部门', '金额_sum'],
      rows: [
        ['销售', '400'],
        ['技术', '200'],
      ],
      notes: ['仅显示前 2 / 3 行；可加大 limit 或加筛选条件'],
      receiptSummary: '已扫描 3 行，命中 3 行，返回 2 行，耗时 1 ms',
    );
    expect(text, '''
【表格统计结果】销售.csv · 工作表 销售

| 部门 | 金额_sum |
| --- | --- |
| 销售 | 400 |
| 技术 | 200 |

· 仅显示前 2 / 3 行；可加大 limit 或加筛选条件

回执：已扫描 3 行，命中 3 行，返回 2 行，耗时 1 ms''');
  });

  test('单元格转义：竖线转义、换行折叠为空格；缺列补空', () {
    final text = buildTableShareText(
      fileName: 'a.xlsx',
      sheetName: 'S',
      headers: ['备注', '值'],
      rows: [
        ['含|竖线\n换行'],
      ],
    );
    expect(text, contains('| 含\\|竖线 换行 |  |'));
    expect(text, isNot(contains('回执：')));
  });

  test('空结果 / 空表头', () {
    final empty = buildTableShareText(
      fileName: 'a.csv',
      sheetName: 'a.csv',
      headers: ['部门', '金额'],
      rows: const [],
      receiptSummary: '已扫描 3 行，命中 0 行，返回 0 行，耗时 0 ms',
    );
    expect(empty, contains('（没有符合筛选条件的行）'));
    expect(empty, contains('回执：已扫描 3 行，命中 0 行，返回 0 行，耗时 0 ms'));
    expect(empty, isNot(contains('| --- |')));

    final noHeaders = buildTableShareText(
      fileName: 'a.csv',
      sheetName: 'a.csv',
      headers: const [],
      rows: const [],
    );
    expect(noHeaders, contains('（无结果列）'));
  });
}
