import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/chat/chat_controller.dart';
import 'package:llm_butler_app/core/chat/chat_transport.dart';
import 'package:llm_butler_app/core/models/chat_message.dart';
import 'package:llm_butler_app/core/secure/secure_store.dart';
import 'package:llm_butler_app/core/store/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可控假传输：每次 chat() 建一个新流，由测试逐事件驱动。
class FakeChatTransport implements ChatTransport {
  StreamController<ChatEvent>? _ctrl;
  final requests = <({Map<String, dynamic> body, String requestId})>[];

  @override
  Stream<ChatEvent> chat({
    required String baseUrl,
    required String token,
    required Map<String, dynamic> body,
    required String requestId,
  }) {
    requests.add((body: body, requestId: requestId));
    _ctrl = StreamController<ChatEvent>();
    return _ctrl!.stream;
  }

  void emit(ChatEvent e) => _ctrl!.add(e);
  Future<void> close() async => _ctrl!.close();
}

/// 等待流事件/微任务处理完成。
Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 5));

ChatController makeController(FakeChatTransport t, {SessionStore? store}) {
  SharedPreferences.setMockInitialValues({});
  var n = 0;
  return ChatController(
    transport: t,
    sessionStore: store ?? SessionStore(secure: MemorySecureStore()),
    baseUrl: 'http://192.168.1.5:8090',
    token: 'tk',
    model: 'qwen3-32b',
    endpointKey: '192.168.1.5:8090',
    idFactory: () => 'id-${++n}',
  );
}

void main() {
  test('完整流：终止帧 → complete，元数据与历史请求正确', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('你好');
    await tick();

    expect(c.messages.length, 2);
    expect(c.messages[0].role, 'user');
    expect(c.messages[1].status, MessageStatus.streaming);
    expect(c.streaming, isTrue);

    // 请求体：stream、model、历史只带用户消息
    final req = t.requests.single;
    expect(req.body['stream'], isTrue);
    expect(req.body['model'], 'qwen3-32b');
    expect(req.body['messages'], [
      {'role': 'user', 'content': '你好'}
    ]);
    expect(req.requestId, isNotEmpty);

    t.emit(const ChatEvent.meta(gatewayRid: 'gw-1234567890'));
    t.emit(const ChatEvent.contentDelta('你'));
    t.emit(const ChatEvent.contentDelta('好'));
    t.emit(const ChatEvent.finishReason('stop'));
    t.emit(const ChatEvent.done());
    await t.close();
    await tick();

    final m = c.messages.last;
    expect(m.status, MessageStatus.complete);
    expect(m.content, '你好');
    expect(m.gatewayRid, 'gw-1234567890');
    expect(m.finishReason, 'stop');
    expect(m.elapsedMs, isNotNull);
    expect(m.ttftMs, isNotNull);
    expect(m.error, isNull);
    expect(c.streaming, isFalse);
    c.dispose();
  });

  test('reasoning_content 字段：思考与正文分离', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('问题');
    await tick();
    t.emit(const ChatEvent.reasoningDelta('先想一下'));
    t.emit(const ChatEvent.contentDelta('答案'));
    t.emit(const ChatEvent.finishReason('stop'));
    await t.close();
    await tick();
    final m = c.messages.last;
    expect(m.reasoning, '先想一下');
    expect(m.content, '答案');
    expect(m.status, MessageStatus.complete);
    c.dispose();
  });

  test('正文内思考标签：自动拆为思考与正文', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('问题');
    await tick();
    t.emit(const ChatEvent.contentDelta('<thi'));
    t.emit(const ChatEvent.contentDelta('nk>思考中'));
    t.emit(const ChatEvent.contentDelta('</thi'));
    t.emit(const ChatEvent.contentDelta('nk>结束后正文'));
    t.emit(const ChatEvent.finishReason('stop'));
    await t.close();
    await tick();
    final m = c.messages.last;
    expect(m.reasoning, '思考中');
    expect(m.content, '结束后正文');
    c.dispose();
  });

  test('用户停止：stopped「已停止（未完成）」，保留已收到部分', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('写长文');
    await tick();
    t.emit(const ChatEvent.contentDelta('部分内容'));
    await tick();
    await c.stop();
    await tick();
    final m = c.messages.last;
    expect(m.status, MessageStatus.stopped);
    expect(m.content, '部分内容');
    expect(m.error, '已停止（未完成）');
    expect(m.canRetry, isTrue);
    expect(c.streaming, isFalse);
    c.dispose();
  });

  test('流结束但未收到终止帧：incomplete「未完成，已收到部分」', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('问题');
    await tick();
    t.emit(const ChatEvent.contentDelta('半截回答'));
    await t.close();
    await tick();
    final m = c.messages.last;
    expect(m.status, MessageStatus.incomplete);
    expect(m.content, '半截回答');
    expect(m.error, contains('未完成，已收到部分'));
    c.dispose();
  });

  test('流结束且无任何内容：failed', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('问题');
    await tick();
    await t.close();
    await tick();
    final m = c.messages.last;
    expect(m.status, MessageStatus.failed);
    expect(m.error, '未收到任何回复内容');
    c.dispose();
  });

  test('error 事件（主机忙 503）：failed 且透传中文原因', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('问题');
    await tick();
    t.emit(const ChatEvent.error('主机正忙，排队超时', statusCode: 503));
    await t.close();
    await tick();
    final m = c.messages.last;
    expect(m.status, MessageStatus.failed);
    expect(m.error, '主机正忙，排队超时');
    c.dispose();
  });

  test('中途中断（已有部分 + error 事件）→ incomplete 带原因', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('问题');
    await tick();
    t.emit(const ChatEvent.contentDelta('部分'));
    t.emit(const ChatEvent.error('连接中断（Connection reset）'));
    await t.close();
    await tick();
    final m = c.messages.last;
    expect(m.status, MessageStatus.incomplete);
    expect(m.error, contains('未完成，已收到部分'));
    expect(m.error, contains('连接中断'));
    c.dispose();
  });

  test('重试：整条重发、复用同一 request_id，成功后历史只保留完整答案', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('问题');
    await tick();
    t.emit(const ChatEvent.contentDelta('半截'));
    await t.close();
    await tick();
    expect(c.messages.last.status, MessageStatus.incomplete);
    final rid = t.requests.single.requestId;

    await c.retry(c.messages.last);
    await tick();
    expect(t.requests.length, 2);
    expect(t.requests[1].requestId, rid, reason: '重试复用 request_id 供服务端去重');
    expect(c.messages.length, 2, reason: '旧的未完成消息被替换');

    t.emit(const ChatEvent.contentDelta('完整回答'));
    t.emit(const ChatEvent.finishReason('stop'));
    await t.close();
    await tick();
    expect(c.messages.last.status, MessageStatus.complete);
    expect(c.messages.last.content, '完整回答');
    c.dispose();
  });

  test('多轮：第二轮请求历史含上一轮完整助手消息', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('第一问');
    await tick();
    t.emit(const ChatEvent.contentDelta('第一答'));
    t.emit(const ChatEvent.finishReason('stop'));
    await t.close();
    await tick();

    await c.send('第二问');
    await tick();
    expect(t.requests[1].body['messages'], [
      {'role': 'user', 'content': '第一问'},
      {'role': 'assistant', 'content': '第一答'},
      {'role': 'user', 'content': '第二问'},
    ]);
    c.dispose();
  });

  test('删除消息', () async {
    final t = FakeChatTransport();
    final c = makeController(t);
    await c.send('问题');
    await tick();
    t.emit(const ChatEvent.contentDelta('答'));
    t.emit(const ChatEvent.finishReason('stop'));
    await t.close();
    await tick();
    final id = c.messages.last.id;
    c.deleteMessage(id);
    expect(c.messages.length, 1);
    expect(c.messages.single.role, 'user');
    c.dispose();
  });

  test('会话加密持久化：明文不落盘，restore 恢复消息', () async {
    final t = FakeChatTransport();
    final store = SessionStore(secure: MemorySecureStore());
    final c = makeController(t, store: store);
    await c.send('机密问题');
    await tick();
    t.emit(const ChatEvent.contentDelta('机密回答'));
    t.emit(const ChatEvent.finishReason('stop'));
    await t.close();
    await tick();
    await Future<void>.delayed(const Duration(milliseconds: 30)); // 等异步加密落盘

    // 落盘密文不含明文
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('llmbutler.sessions')!;
    expect(raw, isNotEmpty);
    expect(raw, isNot(contains('机密问题')));
    expect(raw, isNot(contains('机密回答')));

    // 新控制器 restore 恢复
    final c2 = ChatController(
      transport: FakeChatTransport(),
      sessionStore: store,
      baseUrl: 'http://h:1',
      token: 'tk',
      model: 'm',
    );
    await c2.restore();
    expect(c2.messages.length, 2);
    expect(c2.messages[0].content, '机密问题');
    expect(c2.messages[1].content, '机密回答');
    expect(c2.messages[1].status, MessageStatus.complete);
    c.dispose();
    c2.dispose();
  });
}
