import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/table/table_overview.dart';
import 'package:llm_butler_app/core/table/table_sheet.dart';

void main() {
  TableSheet sheet(int dataRows) => TableSheet(
        name: '明细',
        headers: const ['部门', '姓名', '金额', '备注'],
        rows: [
          for (var i = 0; i < dataRows; i++)
            [
              i.isEven ? '销售' : '技术',
              '员工$i',
              '${(i + 1) * 100}',
              i % 3 == 0 ? '' : '备注$i',
            ],
        ],
      );

  test('概览：规模、表头、预览行最多 5 行', () {
    final o = TableOverview.fromSheet(sheet(8), fileName: 'a.csv');
    expect(o.fileName, 'a.csv');
    expect(o.sheetName, '明细');
    expect(o.rows, 8);
    expect(o.cols, 4);
    expect(o.sizeLabel, '8 行 × 4 列');
    expect(o.headers, ['部门', '姓名', '金额', '备注']);
    expect(o.previewRows, hasLength(5));
    expect(o.previewRows.first.first, '销售');
    expect(o.rowLimitReached, isFalse);
    expect(o.colLimitReached, isFalse);
  });

  test('列概况：空值、唯一值、数值列判定（≥70% 非空值为数值）', () {
    final o = TableOverview.fromSheet(sheet(8));
    final dept = o.columns[0];
    expect(dept.name, '部门');
    expect(dept.empty, 0);
    expect(dept.unique, 2);
    expect(dept.numeric, isFalse);

    final amount = o.columns[2];
    expect(amount.numeric, isTrue);
    expect(amount.unique, 8);
    expect(amount.empty, 0);

    final note = o.columns[3];
    expect(note.empty, 3); // i=0,3,6
    expect(note.numeric, isFalse);
    expect(note.label, contains('文本列'));
    expect(note.label, contains('空 3'));
  });

  test('全空列视为文本列；上限标记透传', () {
    final s = TableSheet(
      name: 'S',
      headers: const ['a', 'b'],
      rows: const [
        ['1', ''],
        ['2', ''],
      ],
    );
    final o = TableOverview.fromSheet(s,
        rowLimitReached: true, colLimitReached: true);
    expect(o.columns[0].numeric, isTrue);
    expect(o.columns[1].numeric, isFalse);
    expect(o.columns[1].empty, 2);
    expect(o.rowLimitReached, isTrue);
    expect(o.colLimitReached, isTrue);
  });
}
