import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/chat/chat_transport.dart';
import 'package:llm_butler_app/core/table/table_limits.dart';
import 'package:llm_butler_app/core/table/table_plan_generator.dart';
import 'package:llm_butler_app/core/table/table_sheet.dart';

/// 假对话传输：按脚本发出事件并记录请求。
class FakeChatTransport implements ChatTransport {
  final List<ChatEvent> events;
  final calls = <Map<String, Object?>>[];

  FakeChatTransport(this.events);

  @override
  Stream<ChatEvent> chat({
    required String baseUrl,
    required String token,
    required Map<String, dynamic> body,
    required String requestId,
  }) async* {
    calls.add({
      'baseUrl': baseUrl,
      'token': token,
      'body': body,
      'requestId': requestId,
    });
    for (final e in events) {
      yield e;
    }
  }
}

const sheet = TableSheet(
  name: '明细',
  headers: ['部门', '金额'],
  rows: [
    ['销售', '100'],
    ['技术', '200'],
  ],
);

TablePlanGenerator gen(FakeChatTransport t) => TablePlanGenerator(
      transport: t,
      baseUrl: 'http://192.168.1.5:8090',
      token: 'tk',
      model: 'qwen3-32b',
      idFactory: () => 'rid-default',
    );

Matcher throwsTable(String sub) => throwsA(
    isA<TableException>().having((e) => e.message, 'message', contains(sub)));

void main() {
  test('成功：只发表头+需求，收集增量并白名单校验计划', () async {
    final t = FakeChatTransport([
      const ChatEvent.contentDelta('{"group_by":'),
      const ChatEvent.contentDelta(' ["部门"], "agg": {"金额": "sum"}, "limit": 10}'),
      const ChatEvent.finishReason('stop'),
      const ChatEvent.done(),
    ]);
    final g = await gen(t).generate(sheet: sheet, need: '各部门金额合计', requestId: 'rid-1');

    expect(g.plan.groupBy, ['部门']);
    expect(g.plan.aggs.single.column, '金额');
    expect(g.plan.aggs.single.op, 'sum');
    expect(g.plan.limit, 10);

    final req = t.calls.single;
    expect(req['baseUrl'], 'http://192.168.1.5:8090');
    expect(req['token'], 'tk');
    expect(req['requestId'], 'rid-1');
    final body = req['body'] as Map<String, dynamic>;
    expect(body['model'], 'qwen3-32b');
    expect(body['stream'], isTrue);
    final msgs = body['messages'] as List;
    expect(msgs, hasLength(2));
    expect((msgs[0] as Map)['role'], 'system');
    expect((msgs[0] as Map)['content'], contains('group_by'));
    expect((msgs[1] as Map)['role'], 'user');
    final userMsg = (msgs[1] as Map)['content'] as String;
    expect(userMsg, contains('部门、金额'));
    expect(userMsg, contains('各部门金额合计'));
    // 明细数据不出手机：请求体不含任何单元格值
    expect(userMsg, isNot(contains('销售')));
    expect(userMsg, isNot(contains('100')));
  });

  test('缺省 requestId 由 idFactory 生成；思考增量被忽略', () async {
    final t = FakeChatTransport([
      const ChatEvent.reasoningDelta('先看表头……'),
      const ChatEvent.contentDelta('{"columns": ["部门"]}'),
      const ChatEvent.done(),
    ]);
    final g = await gen(t).generate(sheet: sheet, need: '只看部门列');
    expect(t.calls.single['requestId'], 'rid-default');
    expect(g.plan.columns, ['部门']);
  });

  test('模型输出带代码围栏与思考标签也能解析', () async {
    const open = '<' 'think' '>';
    const close = '<' '/' 'think' '>';
    final t = FakeChatTransport([
      const ChatEvent.contentDelta(
          '$open想一想$close```json\n{"filters": [{"column": "金额", "op": ">", "value": 100}]}\n```'),
      const ChatEvent.done(),
    ]);
    final g = await gen(t).generate(sheet: sheet, need: '金额大于100');
    expect(g.plan.filters.single.column, '金额');
    expect(g.plan.filters.single.op, '>');
    expect(g.plan.filters.single.value, '100');
  });

  test('error 事件 → 透传中文原因', () async {
    final t = FakeChatTransport([
      const ChatEvent.error('主机忙，请稍后再试', statusCode: 503),
    ]);
    await expectLater(
      gen(t).generate(sheet: sheet, need: 'x'),
      throwsTable('主机忙，请稍后再试'),
    );
  });

  test('未收到终止帧 → 不当作成功', () async {
    final t = FakeChatTransport([
      const ChatEvent.contentDelta('{"group_by": ["部门"]}'),
    ]);
    await expectLater(
      gen(t).generate(sheet: sheet, need: 'x'),
      throwsTable('主机未返回完整计划'),
    );
  });

  test('空回复 → 中文错误', () async {
    final t = FakeChatTransport([
      const ChatEvent.finishReason('stop'),
      const ChatEvent.done(),
    ]);
    await expectLater(
      gen(t).generate(sheet: sheet, need: 'x'),
      throwsTable('主机返回了空的统计计划'),
    );
  });

  test('非 JSON 回复 → 中文错误', () async {
    final t = FakeChatTransport([
      const ChatEvent.contentDelta('我觉得应该按部门汇总'),
      const ChatEvent.done(),
    ]);
    await expectLater(
      gen(t).generate(sheet: sheet, need: 'x'),
      throwsTable('不是合法 JSON'),
    );
  });

  test('模型输出越界字段 → 白名单校验拒绝', () async {
    final t = FakeChatTransport([
      const ChatEvent.contentDelta('{"sql": "SELECT * FROM t"}'),
      const ChatEvent.done(),
    ]);
    await expectLater(
      gen(t).generate(sheet: sheet, need: 'x'),
      throwsTable('计划包含未允许的字段：sql'),
    );
  });

  test('模型编造列名 → 白名单校验拒绝', () async {
    final t = FakeChatTransport([
      const ChatEvent.contentDelta('{"group_by": ["城市"]}'),
      const ChatEvent.done(),
    ]);
    await expectLater(
      gen(t).generate(sheet: sheet, need: 'x'),
      throwsTable('分组列名不存在：城市'),
    );
  });

  test('默认常量与上限：默认 limit 50', () {
    expect(kTableDefaultLimit, 50);
    expect(kTableMaxRows, 20000);
    expect(kTableMaxCols, 50);
  });
}
