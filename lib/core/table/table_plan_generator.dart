/// 受限计划生成：只把「表头 + 用户自然语言需求」发给主机模型，
/// 取回 JSON 计划后在端侧做白名单校验。明细数据不出手机。
library;

import 'dart:convert';

import '../chat/chat_transport.dart';
import 'table_limits.dart';
import 'table_plan.dart';
import 'table_sheet.dart';

class TablePlanGeneration {
  final TablePlan plan;
  final String rawText;

  const TablePlanGeneration({required this.plan, required this.rawText});
}

/// 系统提示：限定模型只输出白名单字段的 JSON。
const String kTablePlanSystemPrompt = '''
你是表格统计计划生成器。根据给定表头与用户需求，只输出一个 JSON 对象，不要输出任何解释、Markdown 代码块或多余文字。
JSON 只允许以下字段：
- "filters": 条件数组，每项 {"column": "列名", "op": 运算符, "value": 值}；op 只能是 = != > >= < <= contains empty not_empty
- "group_by": 分组列名数组
- "agg": 聚合对象，如 {"金额": "sum"} 或 {"金额": ["sum", "avg"]}；方式只能是 sum count avg min max；列名 "*" 只能配 count（统计行数）
- "columns": 明细模式下要输出的列名数组（不聚合时使用）
- "sort_by": 排序列名（必须是结果列之一；聚合结果的列名是「源列_聚合方式」，如 "金额_sum"）
- "desc": true 降序 / false 升序
- "limit": 返回行数上限（1~200，默认 50）
- "reason": 一句话中文说明（可选）
规则：
1. 只能使用给出的表头列名，不得编造列名或使用未列出的运算符；
2. 禁止输出公式、代码、SQL、脚本或任何未列出的字段；
3. 用户要统计（求和/平均/计数/最大/最小/分组）时使用 group_by 与 agg；只要明细时使用 filters 与 columns；
4. 数值比较用 > >= < <=；文本模糊匹配用 contains；判断空值用 empty / not_empty。
''';

String buildTablePlanUserPrompt({required TableSheet sheet, required String need}) {
  return '表头（共 ${sheet.width} 列）：${sheet.headers.join('、')}\n'
      '数据行数：${sheet.height}\n'
      '用户需求：$need';
}

/// 从模型输出中提取 JSON 计划对象（去掉 Markdown 代码围栏与思考标签）。
Object? extractTablePlanJson(String text) {
  var s = text;
  // 去掉内联思考块（部分模型把思考内容直接写在正文里）
  final open = '<' 'think' '>';
  final close = '<' '/' 'think' '>';
  while (true) {
    final a = s.indexOf(open);
    if (a < 0) break;
    final b = s.indexOf(close, a + open.length);
    if (b < 0) {
      s = s.substring(0, a);
      break;
    }
    s = s.substring(0, a) + s.substring(b + close.length);
  }
  s = s.trim();
  // 去掉 ```json ... ``` 围栏
  final fence = RegExp(r'^```[a-zA-Z0-9_-]*\s*');
  s = s.replaceFirst(fence, '');
  if (s.endsWith('```')) s = s.substring(0, s.length - 3).trim();
  final start = s.indexOf('{');
  final end = s.lastIndexOf('}');
  if (start < 0 || end < start) {
    throw TableException('模型返回的计划不是合法 JSON，请重试');
  }
  final candidate = s.substring(start, end + 1);
  try {
    return jsonDecode(candidate);
  } catch (_) {
    throw TableException('模型返回的计划不是合法 JSON，请重试');
  }
}

class TablePlanGenerator {
  TablePlanGenerator({
    required this.transport,
    required this.baseUrl,
    required this.token,
    required this.model,
    String Function()? idFactory,
  }) : idFactory = idFactory ?? _defaultRequestId;

  final ChatTransport transport;
  final String baseUrl;
  final String token;
  final String model;
  final String Function() idFactory;

  static int _seq = 0;
  static String _defaultRequestId() =>
      'table-plan-${DateTime.now().microsecondsSinceEpoch}-${_seq++}';

  /// 发请求生成受限计划；网络错误、非终止帧空回复、非法 JSON、白名单失败
  /// 均以中文 [TableException] 抛出。
  Future<TablePlanGeneration> generate({
    required TableSheet sheet,
    required String need,
    String? requestId,
  }) async {
    final body = <String, dynamic>{
      'model': model,
      'stream': true,
      'messages': [
        {'role': 'system', 'content': kTablePlanSystemPrompt},
        {
          'role': 'user',
          'content': buildTablePlanUserPrompt(sheet: sheet, need: need),
        },
      ],
    };
    final buf = StringBuffer();
    String? error;
    var terminated = false;
    await for (final ev in transport.chat(
      baseUrl: baseUrl,
      token: token,
      body: body,
      requestId: requestId ?? idFactory(),
    )) {
      switch (ev.kind) {
        case ChatEventKind.contentDelta:
          buf.write(ev.text ?? '');
          break;
        case ChatEventKind.finishReason:
        case ChatEventKind.done:
          terminated = true;
          break;
        case ChatEventKind.error:
          error = ev.error ?? '生成统计计划失败';
          break;
        case ChatEventKind.meta:
        case ChatEventKind.reasoningDelta:
          break;
      }
      if (error != null) break;
    }
    if (error != null) throw TableException(error);
    final text = buf.toString();
    if (!terminated) {
      // SSE 未收到终止帧：按协议不得当成成功
      throw TableException('主机未返回完整计划（连接中断），请重试');
    }
    if (text.trim().isEmpty) {
      throw TableException('主机返回了空的统计计划，请重试');
    }
    final raw = extractTablePlanJson(text);
    final plan = validateTablePlan(raw, sheet.headers);
    return TablePlanGeneration(plan: plan, rawText: text);
  }
}
