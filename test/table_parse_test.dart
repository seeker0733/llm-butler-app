import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/table/csv_parser.dart';
import 'package:llm_butler_app/core/table/table_limits.dart';
import 'package:llm_butler_app/core/table/table_reader.dart';

import 'table_fixtures.dart';

void main() {
  group('CSV / TSV 解析', () {
    test('引号内逗号、换行、转义引号与 CRLF/BOM', () {
      const raw = '\uFEFF姓名,备注\r\n'
          '"张三","含逗号, 和""引号"""\r\n'
          '"李四","第一行\n第二行"\r\n';
      final rows = parseDelimited(raw);
      expect(rows, [
        ['姓名', '备注'],
        ['张三', '含逗号, 和"引号"'],
        ['李四', '第一行\n第二行'],
      ]);
    });

    test('maxRows 限制返回行数（含表头）', () {
      final rows = parseDelimited('a,b\n1,2\n3,4\n5,6\n', maxRows: 3);
      expect(rows, [
        ['a', 'b'],
        ['1', '2'],
        ['3', '4'],
      ]);
    });

    test('分隔符嗅探：分号 / 制表符', () {
      expect(sniffDelimiter('a;b;c\n1;2;3'), ';');
      expect(sniffDelimiter('a\tb\tc\n1\t2\t3'), '\t');
      expect(sniffDelimiter('a,b,c\n1,2,3'), ',');
    });

    test('CSV：表头去重、空列名补 列N、短行补齐、尾随空行裁掉', () {
      final res = readTableBytes(
        '清单.csv',
        utf8.encode('名称,金额,金额,\n苹果,3,4\n梨,,6,7,8\n\n\n'),
      );
      final s = res.first;
      expect(s.headers, ['名称', '金额', '金额_2', '列4', '列5']);
      expect(s.rows, [
        ['苹果', '3', '4', '', ''],
        ['梨', '', '6', '7', '8'],
      ]);
      expect(res.format, TableFormat.csv);
      expect(res.rowLimitReached, isFalse);
      expect(res.colLimitReached, isFalse);
    });

    test('TSV：制表符分隔 + 引号字段', () {
      final res = readTableBytes(
        'a.tsv',
        utf8.encode('列1\t列2\n"x\ty"\t2\n'),
      );
      expect(res.format, TableFormat.tsv);
      expect(res.first.headers, ['列1', '列2']);
      expect(res.first.rows, [
        ['x\ty', '2'],
      ]);
    });

    test('含 NUL 的二进制文件被拒绝', () {
      expect(
        () => readTableBytes('fake.csv', [0x61, 0x00, 0x62]),
        throwsA(isA<TableException>()
            .having((e) => e.message, 'message', '这是二进制文件，不是 CSV/TSV')),
      );
    });

    test('空文件 → 中文错误「表格为空（没有表头）」', () {
      expect(
        () => readTableBytes('empty.csv', utf8.encode('\n\n')),
        throwsA(isA<TableException>()
            .having((e) => e.message, 'message', '表格为空（没有表头）')),
      );
    });
  });

  group('格式识别与上限', () {
    test('.xls 明确不支持并提示另存', () {
      expect(
        () => detectTableFormat('旧表.xls'),
        throwsA(isA<TableException>().having(
            (e) => e.message, 'message', contains('旧版 .xls 格式暂不支持'))),
      );
    });

    test('未知扩展名给出支持列表', () {
      expect(
        () => detectTableFormat('a.txt'),
        throwsA(isA<TableException>()
            .having((e) => e.message, 'message', contains('CSV / TSV / XLSX / ODS'))),
      );
    });

    test('CSV 超过 2 万行：截断到 20000 行并标记 rowLimitReached', () {
      final sb = StringBuffer('序号,值\n');
      for (var i = 0; i < kTableMaxRows + 5; i++) {
        sb.write('$i,v$i\n');
      }
      final res = readTableBytes('big.csv', utf8.encode(sb.toString()));
      expect(res.first.rows.length, kTableMaxRows);
      expect(res.first.rows.last.first, '${kTableMaxRows - 1}');
      expect(res.rowLimitReached, isTrue);
      expect(res.colLimitReached, isFalse);
    });

    test('CSV 超过 50 列：截断到 50 列并标记 colLimitReached', () {
      final head = List.generate(60, (i) => 'c${i + 1}').join(',');
      final row = List.generate(60, (i) => '${i + 1}').join(',');
      final res = readTableBytes('wide.csv', utf8.encode('$head\n$row\n'));
      expect(res.first.width, kTableMaxCols);
      expect(res.first.headers.last, 'c50');
      expect(res.first.rows.single.last, '50');
      expect(res.colLimitReached, isTrue);
      expect(res.rowLimitReached, isFalse);
    });

    test('自定义 maxRows 上限生效', () {
      final res = readTableBytes(
          'a.csv', utf8.encode('a\n1\n2\n3\n'), maxRows: 2);
      expect(res.first.rows.length, 2);
      expect(res.rowLimitReached, isTrue);
    });
  });

  group('XLSX 解析', () {
    List<int> sampleXlsx() => makeXlsx(
          [
            (
              '明细',
              xlsxSheet([
                '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c>'
                    '<c r="C1" t="s"><v>2</v></c></row>',
                '<row r="2"><c r="A2" t="s"><v>3</v></c><c r="B2" t="s"><v>4</v></c>'
                    '<c r="C2"><v>1000</v></c></row>',
                '<row r="3"><c r="A3" t="inlineStr"><is><t>技术</t></is></c>'
                    '<c r="B3" t="s"><v>6</v></c>'
                    '<c r="C3"><f>1+1</f><v>2000</v></c></row>',
                '<row r="4"/>',
              ]),
            ),
            (
              '产品',
              xlsxSheet([
                '<row r="1"><c r="A1" t="inlineStr"><is><t>产品</t></is></c>'
                    '<c r="B1" t="inlineStr"><is><t>数量</t></is></c>'
                    '<c r="C1" t="inlineStr"><is><t>启用</t></is></c></row>',
                '<row r="2"><c r="A2" t="inlineStr"><is><t>苹果</t></is></c>'
                    '<c r="B2"><v>3</v></c><c r="C2" t="b"><v>1</v></c></row>',
              ]),
            ),
          ],
          sharedStrings: [
            '部门',
            '姓名',
            '金额',
            '销售',
            '张三',
            '未用',
            '李四',
            '<r><t>富</t></r><r><t>文本</t></r>',
          ],
        );

    test('多工作表：共享字符串 / 内联字符串 / 数值 / 公式缓存值 / 布尔 / 空行跳过', () {
      final res = readTableBytes('明细.xlsx', sampleXlsx());
      expect(res.format, TableFormat.xlsx);
      expect(res.sheets.map((s) => s.name).toList(), ['明细', '产品']);

      final s1 = res.sheets[0];
      expect(s1.headers, ['部门', '姓名', '金额']);
      expect(s1.rows, [
        ['销售', '张三', '1000'],
        ['技术', '李四', '2000'],
      ]);

      final s2 = res.sheets[1];
      expect(s2.headers, ['产品', '数量', '启用']);
      expect(s2.rows, [
        ['苹果', '3', 'TRUE'],
      ]);
      expect(res.rowLimitReached, isFalse);
      expect(res.colLimitReached, isFalse);
    });

    test('共享字符串富文本拼接与缺失单元格补空', () {
      final bytes = makeXlsx(
        [
          (
            'S',
            xlsxSheet([
              '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c></row>',
              '<row r="2"><c r="A2" t="s"><v>2</v></c></row>',
            ]),
          ),
        ],
        sharedStrings: ['名称', '<r><t>富</t></r><r><t>文本</t></r>', '值'],
      );
      final s = readTableBytes('rt.xlsx', bytes).first;
      expect(s.headers, ['名称', '列2', '富文本']);
      expect(s.rows, [
        ['值', '', ''],
      ]);
    });

    test('XLSX 列上限与行上限截断标记', () {
      final cols = List.generate(55, (i) => i).map((i) => '<c r="${_colName(i)}1"><v>$i</v></c>').join();
      final rows = [
        '<row r="1">$cols</row>',
        for (var r = 2; r <= 6; r++)
          '<row r="$r"><c r="A$r"><v>$r</v></c></row>',
      ];
      final bytes = makeXlsx([('S', xlsxSheet(rows))]);
      final res = readTableBytes('w.xlsx', bytes, maxRows: 2);
      expect(res.first.width, kTableMaxCols);
      expect(res.colLimitReached, isTrue);
      expect(res.first.rows.length, 2);
      expect(res.rowLimitReached, isTrue);
    });

    test('不是有效 xlsx：缺 workbook / 非 zip 均给出中文错误', () {
      expect(
        () => readTableBytes('a.xlsx', makeZip({'foo.txt': 'x'})),
        throwsA(isA<TableException>()
            .having((e) => e.message, 'message', contains('缺少 xl/workbook.xml'))),
      );
      expect(
        () => readTableBytes('b.xlsx', [1, 2, 3, 4]),
        throwsA(isA<TableException>()
            .having((e) => e.message, 'message', contains('不是有效的 .xlsx'))),
      );
    });
  });

  group('ODS 解析', () {
    test('重复行/列展开、数值原文、巨大空行折叠、多工作表', () {
      final bytes = makeOds([
        (
          '销售',
          '<table:table-row>'
              '<table:table-cell office:value-type="string"><text:p>部门</text:p></table:table-cell>'
              '<table:table-cell office:value-type="string"><text:p>金额</text:p></table:table-cell>'
              '<table:table-cell table:number-columns-repeated="3"><text:p></text:p></table:table-cell>'
              '</table:table-row>'
              '<table:table-row>'
              '<table:table-cell office:value-type="string"><text:p>销售</text:p></table:table-cell>'
              '<table:table-cell office:value-type="float" office:value="1234.5"><text:p>1,234.50</text:p></table:table-cell>'
              '</table:table-row>'
              '<table:table-row table:number-rows-repeated="2">'
              '<table:table-cell office:value-type="string"><text:p>技术</text:p></table:table-cell>'
              '<table:table-cell office:value-type="currency" office:value="2000"><text:p>¥2,000</text:p></table:table-cell>'
              '</table:table-row>'
              '<table:table-row table:number-rows-repeated="1048576">'
              '<table:table-cell table:number-columns-repeated="2"><text:p></text:p></table:table-cell>'
              '</table:table-row>',
        ),
        (
          '类型',
          '<table:table-row>'
              '<table:table-cell office:value-type="string"><text:p>文本</text:p></table:table-cell>'
              '<table:table-cell office:value-type="string"><text:p>占比</text:p></table:table-cell>'
              '<table:table-cell office:value-type="string"><text:p>启用</text:p></table:table-cell>'
              '<table:table-cell office:value-type="string"><text:p>日期</text:p></table:table-cell>'
              '<table:table-cell office:value-type="string"><text:p>备注</text:p></table:table-cell>'
              '</table:table-row>'
              '<table:table-row>'
              '<table:table-cell office:value-type="string" office:string-value="abc"/>'
              '<table:table-cell office:value-type="percentage" office:value="0.25"><text:p>25%</text:p></table:table-cell>'
              '<table:table-cell office:value-type="boolean" office:boolean-value="true"><text:p>是</text:p></table:table-cell>'
              '<table:table-cell office:value-type="date" office:date-value="2027-01-02"><text:p>2027/1/2</text:p></table:table-cell>'
              '<table:table-cell office:value-type="string"><text:p>第一行</text:p><text:p>第二行</text:p></table:table-cell>'
              '</table:table-row>',
        ),
      ]);

      final res = readTableBytes('报表.ods', bytes);
      expect(res.format, TableFormat.ods);
      expect(res.sheets.map((s) => s.name).toList(), ['销售', '类型']);

      final s1 = res.sheets[0];
      expect(s1.headers, ['部门', '金额']);
      expect(s1.rows, [
        ['销售', '1234.5'],
        ['技术', '2000'],
        ['技术', '2000'],
      ]);
      expect(res.rowLimitReached, isFalse);

      final s2 = res.sheets[1];
      expect(s2.headers, ['文本', '占比', '启用', '日期', '备注']);
      expect(s2.rows, [
        ['abc', '0.25', 'TRUE', '2027-01-02', '第一行 第二行'],
      ]);
    });

    test('ODS 重复列超过 50 列 → 截断并标记 colLimitReached', () {
      final bytes = makeOds([
        (
          '宽表',
          '<table:table-row>'
              '<table:table-cell table:number-columns-repeated="60" office:value-type="string"><text:p>列</text:p></table:table-cell>'
              '</table:table-row>'
              '<table:table-row>'
              '<table:table-cell table:number-columns-repeated="60" office:value-type="float" office:value="1"><text:p>1</text:p></table:table-cell>'
              '</table:table-row>',
        ),
      ]);
      final res = readTableBytes('wide.ods', bytes);
      expect(res.first.width, kTableMaxCols);
      expect(res.colLimitReached, isTrue);
    });

    test('ODS 缺 content.xml / 非 zip 给出中文错误', () {
      expect(
        () => readTableBytes('a.ods', makeZip({'foo.txt': 'x'})),
        throwsA(isA<TableException>()
            .having((e) => e.message, 'message', contains('缺少 content.xml'))),
      );
      expect(
        () => readTableBytes('b.ods', [1, 2, 3]),
        throwsA(isA<TableException>()
            .having((e) => e.message, 'message', contains('不是有效的 .ods'))),
      );
    });
  });
}

String _colName(int i) {
  var n = i + 1;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}
