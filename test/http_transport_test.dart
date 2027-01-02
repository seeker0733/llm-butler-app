// 真实 HTTP 传输层回归测试：用本机回环 HttpServer 验证请求体按 Content-Length
// 发送（而不是 chunked）。接入层按 Content-Length 读体，chunked 会被当成空体，
// 曾导致真机上所有 POST（绑定申请、对话、表格计划、管理操作）返回 400。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/api/api_client.dart';
import 'package:llm_butler_app/core/chat/chat_transport.dart';

void main() {
  late HttpServer server;
  late String base;
  final seen = <Map<String, Object?>>[];

  setUpAll(() async {
    // flutter_test 默认拦截 HTTP；本文件需要真实回环请求。
    HttpOverrides.global = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    unawaited(server.forEach((req) async {
      final body = await utf8.decoder.bind(req).join();
      seen.add({
        'path': req.uri.path,
        'contentLength': req.contentLength,
        'transferEncoding': req.headers.value('transfer-encoding'),
        'body': body,
      });
      if (req.uri.path == '/v1/chat/completions') {
        req.response.headers.set('content-type', 'text/event-stream; charset=utf-8');
        req.response.add(utf8.encode(
            'data: {"choices":[{"delta":{"content":"你好"},"finish_reason":null}]}\n\n'));
        req.response.add(utf8.encode(
            'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\n'));
        req.response.add(utf8.encode('data: [DONE]\n\n'));
      } else {
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'ok': true, 'echo': body}));
      }
      await req.response.close();
    }));
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  setUp(seen.clear);

  test('IOApiTransport 以 Content-Length 发送 JSON 请求体（非 chunked）', () async {
    final api = ApiClient(transport: IOApiTransport());
    final j = await api.postJson('$base/v1/requests', {
      'code': 'abc',
      'nonce': 'n1',
      'label': '测试',
    });

    expect(j['ok'], true);
    expect(seen, hasLength(1));
    final req = seen.single;
    expect(req['transferEncoding'], isNull);
    expect(req['contentLength'] as int, greaterThan(0));
    final sent = jsonDecode(req['body'] as String) as Map<String, dynamic>;
    expect(sent['code'], 'abc');
    expect(sent['label'], '测试');
    expect(jsonDecode(j['echo'] as String)['nonce'], 'n1');
  });

  test('IOApiTransport GET 不带请求体且可解析响应', () async {
    final api = ApiClient(transport: IOApiTransport());
    final j = await api.getJson('$base/v1/status', bearer: 't');
    expect(j['ok'], true);
    expect(seen.single['body'], '');
  });

  test('IOChatTransport 以 Content-Length 发送对话请求体并解析 SSE', () async {
    final transport = IOChatTransport();
    final events = await transport
        .chat(
          baseUrl: base,
          token: 't',
          requestId: 'rid-1',
          body: {
            'model': 'local',
            'stream': true,
            'messages': [
              {'role': 'user', 'content': '你好'},
            ],
          },
        )
        .toList();

    final req = seen.single;
    expect(req['path'], '/v1/chat/completions');
    expect(req['transferEncoding'], isNull);
    expect(req['contentLength'] as int, greaterThan(0));
    final sent = jsonDecode(req['body'] as String) as Map<String, dynamic>;
    expect((sent['messages'] as List).first['content'], '你好');

    final text = events
        .where((e) => e.kind == ChatEventKind.contentDelta)
        .map((e) => e.text)
        .join();
    expect(text, '你好');
    expect(events.any((e) => e.kind == ChatEventKind.finishReason), true);
    expect(events.any((e) => e.kind == ChatEventKind.done), true);
    expect(events.any((e) => e.kind == ChatEventKind.error), false);
  });
}
