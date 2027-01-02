import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/table/table_executor.dart';
import 'package:llm_butler_app/core/table/table_limits.dart';
import 'package:llm_butler_app/core/table/table_math.dart';
import 'package:llm_butler_app/core/table/table_plan.dart';
import 'package:llm_butler_app/core/table/table_sheet.dart';

const sheet = TableSheet(
  name: '明细',
  headers: ['部门', '姓名', '金额', '月份', '备注'],
  rows: [
    ['销售', '张三', '1200', '1月', 'VIP'],
    ['销售', '李四', '800', '1月', ''],
    ['技术', '王五', '2500', '2月', 'vip'],
    ['技术', '赵六', 'n/a', '2月', ''],
    ['财务', '钱七', '¥1,500', '1月', '内部'],
  ],
);

TableExecutionResult run(Map<String, dynamic> planJson,
        {TableSheet s = sheet}) =>
    const TableExecutor().execute(s, validateTablePlan(planJson, s.headers));

void main() {
  group('数值解析与格式化', () {
    test('parseNumber：千分位/货币/百分号；公式样文本不算数值', () {
      expect(parseNumber('1234'), 1234);
      expect(parseNumber('1,234.5'), 1234.5);
      expect(parseNumber('¥1,500'), 1500);
      expect(parseNumber('￥88'), 88);
      expect(parseNumber('12%'), 12);
      expect(parseNumber(' 3.14 '), 3.14);
      expect(parseNumber(''), isNull);
      expect(parseNumber('=SUM(A1)'), isNull);
      expect(parseNumber('+1'), isNull);
      expect(parseNumber('@x'), isNull);
      expect(parseNumber('n/a'), isNull);
    });

    test('formatNumber：整数无小数点，小数去尾随 0（最多 6 位）', () {
      expect(formatNumber(3.0), '3');
      expect(formatNumber(1234.5), '1234.5');
      expect(formatNumber(1 / 3), '0.333333');
      expect(formatNumber(2.50), '2.5');
      expect(formatNumber(-0.0), '0');
    });
  });

  group('筛选', () {
    test('数值比较 > 仅对两侧都是数值的行成立', () {
      final r = run({
        'filters': [
          {'column': '金额', 'op': '>', 'value': 1000}
        ]
      });
      expect(r.matchedRows, 3); // 1200 / 2500 / ¥1,500（n/a 被排除）
      expect(r.rows.map((x) => x[1]).toList(), ['张三', '王五', '钱七']);
      expect(r.scannedRows, 5);
      expect(r.rows.first, ['销售', '张三', '1200', '1月', 'VIP']);
    });

    test('= 数值按数值比较（1,500 == 1500）；文本大小写不敏感', () {
      final numEq = run({
        'filters': [
          {'column': '金额', 'op': '=', 'value': 1500}
        ]
      });
      expect(numEq.rows.map((x) => x[1]).toList(), ['钱七']);

      final txt = run({
        'filters': [
          {'column': '备注', 'op': '=', 'value': 'vip'}
        ]
      });
      expect(txt.rows.map((x) => x[1]).toList(), ['张三', '王五']);
    });

    test('contains / empty / not_empty / != 组合（AND）', () {
      final r = run({
        'filters': [
          {'column': '备注', 'op': 'contains', 'value': 'VIP'},
          {'column': '部门', 'op': '=', 'value': '技术'}
        ]
      });
      expect(r.rows.map((x) => x[1]).toList(), ['王五']);

      final empty = run({
        'filters': [
          {'column': '备注', 'op': 'empty'}
        ]
      });
      expect(empty.rows.map((x) => x[1]).toList(), ['李四', '赵六']);

      final notEmpty = run({
        'filters': [
          {'column': '备注', 'op': 'not_empty'},
          {'column': '月份', 'op': '!=', 'value': '1月'}
        ]
      });
      expect(notEmpty.rows.map((x) => x[1]).toList(), ['王五']);
    });

    test('无命中：返回说明「没有符合筛选条件的行」与 0 命中', () {
      final r = run({
        'filters': [
          {'column': '金额', 'op': '>', 'value': 999999}
        ]
      });
      expect(r.rows, isEmpty);
      expect(r.matchedRows, 0);
      expect(r.totalRows, 0);
      expect(r.notes, ['没有符合筛选条件的行']);
      expect(r.headers, sheet.headers);
    });
  });

  group('分组与聚合', () {
    test('按部门分组求和/计数/平均/最大/最小，分桶按首次出现顺序', () {
      final r = run({
        'group_by': ['部门'],
        'agg': {
          '金额': ['sum', 'count', 'avg', 'max', 'min'],
          '*': 'count',
        },
      });
      expect(r.headers,
          ['部门', '金额_sum', '金额_count', '金额_avg', '金额_max', '金额_min', '行数']);
      // 技术组金额含 n/a → 2 个数值参与聚合，1 个非数值被忽略
      expect(r.rows, [
        ['销售', '2000', '2', '1000', '1200', '800', '2'],
        ['技术', '2500', '2', '2500', '2500', '2500', '2'],
        ['财务', '1500', '1', '1500', '1500', '1500', '1'],
      ]);
      // 技术组的 n/a 在 4 个数值聚合（sum/avg/max/min）中各计 1 次
      expect(r.notes, contains('聚合时有 4 个非数值单元格被忽略'));
      expect(r.matchedRows, 5);
    });

    test('只有 group_by 未给 agg → 默认统计行数', () {
      final r = run({'group_by': '部门'});
      expect(r.headers, ['部门', '行数']);
      expect(r.rows, [
        ['销售', '2'],
        ['技术', '2'],
        ['财务', '1'],
      ]);
    });

    test('只有 agg 未给 group_by → 整体汇总并给出说明', () {
      final r = run({
        'agg': {'金额': 'sum'}
      });
      expect(r.headers, ['金额_sum']);
      expect(r.rows, [
        ['6000']
      ]);
      expect(r.notes, contains('未指定 group_by，已对全部命中行做整体汇总'));
      expect(r.notes, contains('聚合时有 1 个非数值单元格被忽略'));
    });

    test('count 指定列只统计非空单元格', () {
      final r = run({
        'group_by': ['部门'],
        'agg': {'备注': 'count'},
      });
      expect(r.headers, ['部门', '备注_count']);
      expect(r.rows, [
        ['销售', '1'],
        ['技术', '1'],
        ['财务', '1'],
      ]);
    });

    test('分组列非数值时聚合忽略文本单元格', () {
      final r = run({
        'group_by': ['部门'],
        'agg': {'姓名': 'sum'},
      });
      expect(r.rows, [
        ['销售', ''],
        ['技术', ''],
        ['财务', ''],
      ]);
      expect(r.notes, contains('聚合时有 5 个非数值单元格被忽略'));
    });
  });

  group('排序、投影与截断', () {
    test('明细模式：选列 + 数值降序（数值在文本前，文本保持升序）', () {
      final r = run({
        'columns': ['姓名', '金额'],
        'sort_by': '金额',
        'desc': true,
        'limit': 10,
      });
      expect(r.headers, ['姓名', '金额']);
      // 数值降序：2500,1500,1200,800；文本 n/a 排在数值之后
      expect(r.rows.map((x) => x[0]).toList(), ['王五', '钱七', '张三', '李四', '赵六']);
      expect(r.totalRows, 5);
      expect(r.truncatedByLimit, isFalse);
    });

    test('数值升序：文本仍在数值之后', () {
      final r = run({
        'columns': ['姓名', '金额'],
        'sort_by': '金额',
      });
      expect(r.rows.map((x) => x[0]).toList(), ['李四', '张三', '钱七', '王五', '赵六']);
    });

    test('聚合结果排序（按 金额_sum 降序）与 limit 截断说明', () {
      final r = run({
        'group_by': ['部门'],
        'agg': {'金额': 'sum'},
        'sort_by': '金额_sum',
        'desc': true,
        'limit': 2,
      });
      expect(r.rows, [
        ['技术', '2500'],
        ['销售', '2000'],
      ]);
      expect(r.totalRows, 3);
      expect(r.truncatedByLimit, isTrue);
      expect(r.notes, contains('仅显示前 2 / 3 行；可加大 limit 或加筛选条件'));
    });

    test('聚合排序写成源列名（金额）且仅一个聚合列时，按对应结果列（金额_sum）排序', () {
      final r = run({
        'group_by': ['部门'],
        'agg': {'金额': 'sum'},
        'sort_by': '金额',
        'desc': true,
      });
      expect(r.rows, [
        ['技术', '2500'],
        ['销售', '2000'],
        ['财务', '1500'],
      ]);
    });

    test('排序列无法对应结果列 → 中文错误（源列对应多个聚合列时不猜）', () {
      expect(
        () => run({
          'group_by': ['部门'],
          'agg': {'金额': ['sum', 'avg']},
          'sort_by': '金额', // 对应 金额_sum 与 金额_avg，有歧义
        }),
        throwsA(isA<TableException>().having(
            (e) => e.message, 'message', contains('排序列不存在于结果中：金额'))),
      );
      expect(
        () => run({
          'group_by': ['部门'],
          'agg': {'金额': 'sum'},
          'sort_by': '不存在的列',
        }),
        throwsA(isA<TableException>().having((e) => e.message, 'message',
            contains('排序列不存在于结果中：不存在的列'))),
      );
    });

    test('limit 大于结果数不截断；limit 缺省用 50', () {
      final r = run({
        'columns': ['姓名'],
        'limit': 100,
      });
      expect(r.rows, hasLength(5));
      expect(r.truncatedByLimit, isFalse);
      expect(validateTablePlan({}, sheet.headers).limit, kTableDefaultLimit);
    });
  });
}
