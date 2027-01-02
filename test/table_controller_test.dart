import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/chat/chat_transport.dart';
import 'package:llm_butler_app/core/table/table_controller.dart';
import 'package:llm_butler_app/core/table/table_limits.dart';

import 'table_fixtures.dart';
import 'table_plan_generator_test.dart' show FakeChatTransport;

TableController makeController(FakeChatTransport t) => TableController(
      baseUrl: 'http://192.168.1.5:8090',
      token: 'tk',
      model: 'qwen3-32b',
      transport: t,
      idFactory: () => 'rid-1',
    );

final csv = utf8.encode('部门,金额\n销售,100\n技术,200\n销售,300\n');

List<ChatEvent> planEvents(String json) => [
      ChatEvent.contentDelta(json),
      const ChatEvent.done(),
    ];

void main() {
  test('loadBytes：解析 CSV 进入 parsed，概览可用', () {
    final c = makeController(FakeChatTransport([]));
    c.loadBytes('销售.csv', csv);
    expect(c.phase, TablePhase.parsed);
    expect(c.error, isNull);
    expect(c.data!.fileName, '销售.csv');
    expect(c.sheet!.headers, ['部门', '金额']);
    expect(c.sheet!.rows, hasLength(3));
    expect(c.overview!.sizeLabel, '3 行 × 2 列');
    expect(c.overview!.fileName, '销售.csv');
  });

  test('loadBytes：.xls 不支持 → failed 且给出中文原因', () {
    final c = makeController(FakeChatTransport([]));
    c.loadBytes('旧表.xls', [1, 2, 3]);
    expect(c.phase, TablePhase.failed);
    expect(c.data, isNull);
    expect(c.error, contains('旧版 .xls 格式暂不支持'));
  });

  test('analyze：空需求不调用模型并提示', () async {
    final t = FakeChatTransport(planEvents('{}'));
    final c = makeController(t);
    c.loadBytes('a.csv', csv);
    await c.analyze('   ');
    expect(c.phase, TablePhase.failed);
    expect(c.error, '请先输入统计需求（例如：各部门的金额合计）');
    expect(t.calls, isEmpty);
  });

  test('analyze：生成计划 → 校验 → 执行 → 结果与完成回执', () async {
    final t = FakeChatTransport(planEvents(
        '{"group_by": ["部门"], "agg": {"金额": "sum"}, "sort_by": "金额_sum", "desc": true}'));
    final c = makeController(t);
    c.loadBytes('销售.csv', csv);

    final phases = <TablePhase>[];
    c.addListener(() => phases.add(c.phase));
    final f = c.analyze('各部门金额合计');
    expect(c.phase, TablePhase.planning);
    expect(c.planning, isTrue);
    await f;

    expect(c.phase, TablePhase.done);
    expect(c.plan!.groupBy, ['部门']);
    expect(c.result!.headers, ['部门', '金额_sum']);
    expect(c.result!.rows, [
      ['销售', '400'],
      ['技术', '200'],
    ]);
    expect(c.receipt, isNotNull);
    final r = c.receipt!;
    expect(r.fileName, '销售.csv');
    expect(r.sheetName, '销售.csv');
    expect(r.scannedRows, 3);
    expect(r.matchedRows, 3);
    expect(r.resultRows, 2);
    expect(r.elapsedMs, greaterThanOrEqualTo(0));
    expect(r.limitReached, isFalse);
    expect(r.limitBadges, isEmpty);
    expect(r.summary, contains('已扫描 3 行，命中 3 行，返回 2 行'));
    expect(phases, contains(TablePhase.planning));
    expect(phases.last, TablePhase.done);
    expect(t.calls.single['requestId'], 'rid-1');
  });

  test('analyze：模型/网络失败 → failed 保留已解析数据，可重试', () async {
    final t = FakeChatTransport([const ChatEvent.error('主机忙，请稍后再试')]);
    final c = makeController(t);
    c.loadBytes('销售.csv', csv);
    await c.analyze('各部门金额合计');
    expect(c.phase, TablePhase.failed);
    expect(c.error, '主机忙，请稍后再试');
    expect(c.plan, isNull);
    expect(c.result, isNull);
    expect(c.receipt, isNull);
    expect(c.sheet, isNotNull, reason: '失败后可继续用同一份表重试');
  });

  test('analyze：计划越界（编造列名）→ 中文错误', () async {
    final t = FakeChatTransport(planEvents('{"group_by": ["城市"]}'));
    final c = makeController(t);
    c.loadBytes('销售.csv', csv);
    await c.analyze('按城市汇总');
    expect(c.phase, TablePhase.failed);
    expect(c.error, contains('分组列名不存在：城市'));
  });

  test('上限触达：50 列截断写入回执与标记', () async {
    final head = List.generate(60, (i) => 'c${i + 1}').join(',');
    final row = List.generate(60, (i) => '${i + 1}').join(',');
    final wide = utf8.encode('$head\n$row\n');
    final t = FakeChatTransport(planEvents('{"columns": ["c1", "c2"]}'));
    final c = makeController(t);
    c.loadBytes('wide.csv', wide);
    expect(c.data!.colLimitReached, isTrue);
    await c.analyze('看前两列');
    final r = c.receipt!;
    expect(r.colLimitReached, isTrue);
    expect(r.rowLimitReached, isFalse);
    expect(r.limitBadges, contains('触达 50 列上限'));
    expect(r.summary, contains('已达 50 列上限'));
    expect(c.result!.rows, [
      ['1', '2']
    ]);
  });

  test('selectSheet：切换工作表并清空上次分析结果', () async {
    final bytes = makeXlsx([
      (
        '一表',
        xlsxSheet([
          '<row r="1"><c r="A1" t="inlineStr"><is><t>名称</t></is></c>'
              '<c r="B1" t="inlineStr"><is><t>数量</t></is></c></row>',
          '<row r="2"><c r="A2" t="inlineStr"><is><t>苹果</t></is></c>'
              '<c r="B2"><v>3</v></c></row>',
        ]),
      ),
      (
        '二表',
        xlsxSheet([
          '<row r="1"><c r="A1" t="inlineStr"><is><t>城市</t></is></c></row>',
          '<row r="2"><c r="A2" t="inlineStr"><is><t>北京</t></is></c></row>',
        ]),
      ),
    ]);
    final t = FakeChatTransport(planEvents('{"columns": ["名称"]}'));
    final c = makeController(t);
    c.loadBytes('多表.xlsx', bytes);
    expect(c.data!.sheets, hasLength(2));
    expect(c.sheet!.name, '一表');

    await c.analyze('看名称');
    expect(c.phase, TablePhase.done);

    c.selectSheet(1);
    expect(c.sheet!.name, '二表');
    expect(c.sheet!.headers, ['城市']);
    expect(c.phase, TablePhase.parsed);
    expect(c.plan, isNull);
    expect(c.result, isNull);
    expect(c.receipt, isNull);

    c.selectSheet(9); // 越界忽略
    expect(c.sheet!.name, '二表');
  });

  test('reset：清空文件与结果回到初始状态', () async {
    final t = FakeChatTransport(planEvents('{"columns": ["部门"]}'));
    final c = makeController(t);
    c.loadBytes('销售.csv', csv);
    await c.analyze('看部门');
    expect(c.phase, TablePhase.done);
    c.reset();
    expect(c.phase, TablePhase.idle);
    expect(c.data, isNull);
    expect(c.sheet, isNull);
    expect(c.overview, isNull);
    expect(c.plan, isNull);
    expect(c.result, isNull);
    expect(c.receipt, isNull);
    expect(c.error, isNull);
  });

  test('未加载文件时 analyze 无操作', () async {
    final t = FakeChatTransport(planEvents('{}'));
    final c = makeController(t);
    await c.analyze('任意');
    expect(c.phase, TablePhase.idle);
    expect(t.calls, isEmpty);
    expect(kTableMaxRows, 20000);
  });
}
