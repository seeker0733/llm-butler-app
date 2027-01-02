import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/table/table_limits.dart';
import 'package:llm_butler_app/core/table/table_plan.dart';
import 'package:llm_butler_app/core/table/table_plan_generator.dart';
import 'package:llm_butler_app/core/table/table_sheet.dart';

const headers = ['部门', '姓名', '金额', '月份', '备注'];

Matcher throwsTable(String sub) => throwsA(
    isA<TableException>().having((e) => e.message, 'message', contains(sub)));

void main() {
  group('计划白名单校验：合法计划', () {
    test('完整计划：筛选/分组/聚合/排序/截断/说明', () {
      final plan = validateTablePlan({
        'filters': [
          {'column': '金额', 'op': '>', 'value': 1000},
          {'column': '备注', 'op': 'contains', 'value': 'VIP'},
        ],
        'group_by': ['部门'],
        'agg': {
          '金额': ['sum', 'avg'],
          '*': 'count',
        },
        'sort_by': '金额_sum',
        'desc': true,
        'limit': 20,
        'reason': '按部门汇总金额',
      }, headers);

      expect(plan.filters, hasLength(2));
      expect(plan.filters[0].column, '金额');
      expect(plan.filters[0].op, '>');
      expect(plan.filters[0].value, '1000');
      expect(plan.filters[1].op, 'contains');
      expect(plan.groupBy, ['部门']);
      expect(plan.aggs.map((a) => '${a.column}:${a.op}').toList(),
          ['金额:sum', '金额:avg', '*:count']);
      expect(plan.sortBy, '金额_sum');
      expect(plan.desc, isTrue);
      expect(plan.limit, 20);
      expect(plan.reason, '按部门汇总金额');
      expect(plan.isAggregate, isTrue);
    });

    test('默认值：无 limit 用 50，desc 为 false，无筛选', () {
      final plan = validateTablePlan({'columns': ['姓名', '金额']}, headers);
      expect(plan.limit, kTableDefaultLimit);
      expect(plan.desc, isFalse);
      expect(plan.filters, isEmpty);
      expect(plan.isAggregate, isFalse);
      expect(plan.summary, '输出列：姓名、金额；最多返回 50 行');
    });

    test('运算符别名归一：== / 包含 / 为空 / 非空', () {
      final plan = validateTablePlan({
        'filters': [
          {'column': '月份', 'op': '==', 'value': '1月'},
          {'column': '备注', 'op': '包含', 'value': 'vip'},
          {'column': '备注', 'op': '为空'},
          {'column': '备注', 'op': '非空'},
        ],
      }, headers);
      expect(plan.filters.map((f) => f.op).toList(),
          ['=', 'contains', 'empty', 'not_empty']);
      expect(plan.filters[2].label, '备注 为空');
      expect(plan.filters[1].label, '备注 包含 vip');
    });

    test('group_by 单个字符串与 agg 单个值可接受；中文摘要', () {
      final plan = validateTablePlan({
        'group_by': '部门',
        'agg': {'金额': 'sum'},
        'desc': false,
      }, headers);
      expect(plan.groupBy, ['部门']);
      expect(plan.aggs.single.op, 'sum');
      expect(plan.summary, '分组：部门；聚合：金额 求和；最多返回 50 行');
    });

    test('limit 为整数值的 double 可接受；上限 200', () {
      expect(validateTablePlan({'limit': 20.0}, headers).limit, 20);
      expect(validateTablePlan({'limit': 200}, headers).limit, 200);
    });
  });

  group('计划白名单校验：越界一律拒绝（中文原因）', () {
    test('顶层未知字段（如 formula / sql / code）', () {
      expect(() => validateTablePlan({'sql': 'DROP TABLE'}, headers),
          throwsTable('计划包含未允许的字段：sql'));
      expect(() => validateTablePlan({'formula': '=A1+B1'}, headers),
          throwsTable('未允许的字段'));
      expect(() => validateTablePlan(['not', 'map'], headers),
          throwsTable('计划必须是 JSON 对象'));
    });

    test('筛选条件：未知字段 / 未知列 / 未知运算符 / 非法值', () {
      expect(
          () => validateTablePlan({
                'filters': [
                  {'column': '金额', 'op': '>', 'value': 1, 'script': 'x'}
                ]
              }, headers),
          throwsTable('筛选条件包含未允许的字段：script'));
      expect(
          () => validateTablePlan({
                'filters': [
                  {'column': '不存在的列', 'op': '=', 'value': 1}
                ]
              }, headers),
          throwsTable('筛选列名不存在：不存在的列'));
      expect(
          () => validateTablePlan({
                'filters': [
                  {'column': '金额', 'op': 'like', 'value': 1}
                ]
              }, headers),
          throwsTable('不支持的筛选运算符：like'));
      expect(
          () => validateTablePlan({
                'filters': [
                  {'column': '金额', 'op': '=', 'value': {'a': 1}}
                ]
              }, headers),
          throwsTable('筛选条件的值必须是文本或数值'));
      expect(() => validateTablePlan({'filters': '金额>1'}, headers),
          throwsTable('filters 必须是条件数组'));
    });

    test('分组 / 聚合 / 输出列：未知列与非法方式', () {
      expect(() => validateTablePlan({'group_by': ['部门', '城市']}, headers),
          throwsTable('分组列名不存在：城市'));
      expect(() => validateTablePlan({'agg': '金额:sum'}, headers),
          throwsTable('agg 必须是对象'));
      expect(
          () => validateTablePlan({
                'agg': {'金额': 'median'}
              }, headers),
          throwsTable('不支持的聚合方式：median'));
      expect(
          () => validateTablePlan({
                'agg': {'不存在的列': 'sum'}
              }, headers),
          throwsTable('聚合列名不存在：不存在的列'));
      expect(
          () => validateTablePlan({
                'agg': {'*': 'sum'}
              }, headers),
          throwsTable('列 * 仅支持 count'));
      expect(() => validateTablePlan({'columns': ['部门', '城市']}, headers),
          throwsTable('输出列名不存在：城市'));
      expect(() => validateTablePlan({'columns': '部门'}, headers),
          throwsTable('columns 必须是列名数组'));
    });

    test('desc / limit 类型与范围', () {
      expect(() => validateTablePlan({'desc': 'yes'}, headers),
          throwsTable('desc 必须是 true 或 false'));
      expect(() => validateTablePlan({'limit': 0}, headers),
          throwsTable('limit 必须是 1~200 的整数'));
      expect(() => validateTablePlan({'limit': 201}, headers),
          throwsTable('limit 必须是 1~200 的整数'));
      expect(() => validateTablePlan({'limit': 1.5}, headers),
          throwsTable('limit 必须是 1~200 的整数'));
      expect(() => validateTablePlan({'limit': '10'}, headers),
          throwsTable('limit 必须是 1~200 的整数'));
    });
  });

  group('模型输出解析 extractTablePlanJson', () {
    test('剥离 Markdown 代码围栏与前后说明文字', () {
      final j = extractTablePlanJson(
          '好的，计划如下：\n```json\n{"group_by": ["部门"]}\n```\n请查收');
      expect(j, {'group_by': ['部门']});
    });

    test('剥离内联思考标签后解析', () {
      const open = '<' 'think' '>';
      const close = '<' '/' 'think' '>';
      final text = '$open先按部门分组再求和$close{"agg": {"金额": "sum"}}';
      expect(extractTablePlanJson(text), {'agg': {'金额': 'sum'}});
    });

    test('非法 JSON / 无 JSON → 中文错误', () {
      expect(() => extractTablePlanJson('我不确定'),
          throwsTable('不是合法 JSON'));
      expect(() => extractTablePlanJson('{bad json}'),
          throwsTable('不是合法 JSON'));
    });
  });

  test('构建用户提示：只包含表头、行数与需求（不含任何明细值）', () {
    const sheet = TableSheet(
      name: 'S',
      headers: ['部门', '金额'],
      rows: [
        ['销售', '1000'],
        ['技术', '2000'],
      ],
    );
    final p = buildTablePlanUserPrompt(sheet: sheet, need: '各部门金额合计');
    expect(p, contains('部门、金额'));
    expect(p, contains('数据行数：2'));
    expect(p, contains('各部门金额合计'));
    expect(p, isNot(contains('1000')));
    expect(p, isNot(contains('销售')));
  });
}
