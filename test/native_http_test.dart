import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/chat/chat_transport.dart';
import 'package:llm_butler_app/core/network/native_http.dart';
import 'package:llm_butler_app/core/network/prober.dart';

const _method = MethodChannel('dev.llmbutler/net');
const _event = EventChannel('dev.llmbutler/net/sse');
const _codec = StandardMethodCodec();

void _pushEvent(Map<String, Object?> event) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
    _event.name,
    _codec.encodeSuccessEnvelope(event),
    (_) {},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    messenger.setMockMethodCallHandler(_method, null);
    messenger.setMockMessageHandler(_event.name, null);
  });

  test('parseSseDataLine：正文、思考、终止帧与错误帧', () {
    expect(parseSseDataLine('data: {"choices":[{"delta":{"content":"你好"}}]}')
        .single,
        isA<ChatEvent>().having((e) => e.text, 'text', '你好'));
    final multi = parseSseDataLine(
        'data: {"choices":[{"delta":{"reasoning_content":"想一想","content":"答"},"finish_reason":"stop"}]}');
    expect(multi.map((e) => e.kind).toList(), [
      ChatEventKind.reasoningDelta,
      ChatEventKind.contentDelta,
      ChatEventKind.finishReason,
    ]);
    expect(parseSseDataLine('data: [DONE]').single.kind, ChatEventKind.done);
    expect(parseSseDataLine('data: {"error":{"message":"模型繁忙"}}').single
        .error, '模型繁忙');
    expect(parseSseDataLine(': keep-alive'), isEmpty);
    expect(parseSseDataLine('data: {坏JSON'), isEmpty);
    expect(sseErrorMessage(400, '{"error":"请求体为空"}'), '请求体为空');
    expect(sseErrorMessage(502, '<html>'), '主机返回 502');
  });

  test('NativeProbeTransport：200 返回中文结论载荷，401 判定为 denied', () async {
    messenger.setMockMethodCallHandler(_method, (call) async {
      expect(call.method, 'request');
      final args = call.arguments as Map<dynamic, dynamic>;
      expect(args['url'], 'http://192.168.5.17:8090/v1/status');
      expect(args['method'], 'GET');
      return <String, Object?>{
        'statusCode': 401,
        'body': '{"error":"令牌无效或已停用"}',
      };
    });
    final r = await NativeProbeTransport()
        .request('http://192.168.5.17:8090', 'tk', const Duration(seconds: 5));
    expect(r.outcome, ProbeOutcome.denied);
    expect(r.statusCode, 401);
    expect(r.address, 'http://192.168.5.17:8090');
    expect(r.error, contains('令牌无效'));
  });

  test('NativeProbeTransport：原生 errno 65 转为中文不可达原因', () async {
    messenger.setMockMethodCallHandler(_method, (call) async {
      throw PlatformException(
          code: 'NET_ERR',
          message: 'No route to host（NSPOSIXErrorDomain 65）');
    });
    final r = await NativeProbeTransport()
        .request('http://192.168.5.17:8090', 'tk', const Duration(seconds: 5));
    expect(r.outcome, ProbeOutcome.unreachable);
    expect(r.error, contains('No route to host'));
  });

  test('NativeApiTransport：透传请求体与状态码', () async {
    messenger.setMockMethodCallHandler(_method, (call) async {
      final args = call.arguments as Map<dynamic, dynamic>;
      expect(args['method'], 'POST');
      expect(args['body'], '{"a":1}');
      expect(args['headers'], {'Authorization': 'Bearer tk'});
      return <String, Object?>{'statusCode': 200, 'body': '{"ok":true}'};
    });
    final r = await NativeApiTransport().send('POST',
        Uri.parse('http://192.168.5.17:8090/v1/me'),
        headers: {'Authorization': 'Bearer tk'},
        body: {'a': 1});
    expect(r.statusCode, 200);
    expect(r.body, '{"ok":true}');
  });

  test('NativeChatTransport：原生 SSE 事件转换为 ChatEvent', () async {
    messenger.setMockMessageHandler(_event.name, (ByteData? message) async {
      final call = _codec.decodeMethodCall(message);
      if (call.method == 'listen') {
        expect(call.arguments, isA<Map<dynamic, dynamic>>());
        return _codec.encodeSuccessEnvelope(null);
      }
      if (call.method == 'cancel') {
        return _codec.encodeSuccessEnvelope(null);
      }
      return null;
    });

    final events = <ChatEvent>[];
    final sub = NativeChatTransport()
        .chat(
          baseUrl: 'http://192.168.5.17:8090',
          token: 'tk',
          body: {'model': 'local'},
          requestId: 'rid-1',
        )
        .listen(events.add);

    // 等待 listen 注册完成再推送事件。
    await Future<void>.delayed(Duration.zero);
    _pushEvent({'type': 'status', 'statusCode': 200, 'gatewayRid': 'gw-1'});
    _pushEvent({
      'type': 'data',
      'line': 'data: {"choices":[{"delta":{"content":"你好"}}]}',
    });
    _pushEvent({'type': 'data', 'line': 'data: [DONE]'});
    _pushEvent({'type': 'end'});
    await sub.asFuture<void>();

    expect(events.map((e) => e.kind).toList(), [
      ChatEventKind.meta,
      ChatEventKind.contentDelta,
      ChatEventKind.done,
    ]);
    expect(events[0].gatewayRid, 'gw-1');
    expect(events[1].text, '你好');
  });
}
