import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/api/api_client.dart';

/// 脚本化传输：按预置响应逐个返回（只留一个时重复返回），记录全部调用。
class ScriptedTransport implements ApiTransport {
  final List<ApiHttpResponse> responses;
  final calls = <CallInfo>[];

  ScriptedTransport(this.responses);

  @override
  Future<ApiHttpResponse> send(String method, Uri uri,
      {Map<String, String>? headers, Object? body, Duration? timeout}) async {
    calls.add(CallInfo(method, uri.toString(),
        headers == null ? const {} : Map.from(headers), body));
    if (responses.isEmpty) throw StateError('脚本响应耗尽');
    return responses.length > 1 ? responses.removeAt(0) : responses.first;
  }

  CallInfo get lastCall => calls.last;
}

class CallInfo {
  final String method;
  final String url;
  final Map<String, String> headers;
  final Object? body;
  CallInfo(this.method, this.url, this.headers, this.body);
}

void main() {
  group('ApiClient：请求与鉴权', () {
    test('postJson：URL、Bearer 头、JSON 体、Content-Type', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(200, '{"id": "d-1", "status": "pending"}'),
      ]);
      final c = ApiClient(transport: t);
      final r = await c.postJson('http://192.168.1.5:8090/v1/requests',
          {'code': 'REQ1', 'nonce': 'n1', 'label': '手机'},
          bearer: 'REQ1');
      expect(r['id'], 'd-1');
      expect(t.lastCall.method, 'POST');
      expect(t.lastCall.url, 'http://192.168.1.5:8090/v1/requests');
      expect(t.lastCall.headers['Authorization'], 'Bearer REQ1');
      expect((t.lastCall.body as Map)['code'], 'REQ1');
      expect((t.lastCall.body as Map)['nonce'], 'n1');
    });

    test('getJson：Bearer 头透传', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(200, '{"status": "pending"}'),
      ]);
      await ApiClient(transport: t)
          .getJson('http://h:1/v1/requests/d-1', bearer: 'CODE');
      expect(t.lastCall.method, 'GET');
      expect(t.lastCall.headers['Authorization'], 'Bearer CODE');
    });

    test('空 bearer 不带 Authorization 头', () async {
      final t = ScriptedTransport([const ApiHttpResponse(200, '{}')]);
      await ApiClient(transport: t).getJson('http://h:1/v1/status', bearer: '');
      expect(t.lastCall.headers.containsKey('Authorization'), isFalse);
    });
  });

  group('ApiClient：错误映射', () {
    test('403 + 服务端 error → 透传中文原因', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(403, '{"error": "申请码无效、已过期或已被使用"}'),
      ]);
      final c = ApiClient(transport: t);
      expect(
        () => c.postJson('http://h:1/v1/requests', {'code': 'x'}),
        throwsA(isA<ApiException>()
            .having((e) => e.statusCode, 'code', 403)
            .having((e) => e.message, 'msg', contains('申请码无效'))),
      );
    });

    test('403 + message 字段也识别', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(403, '{"message": "等待主机所有者批准"}'),
      ]);
      expect(
        () => ApiClient(transport: t).getJson('http://h:1/x', bearer: 'b'),
        throwsA(isA<ApiException>().having((e) => e.message, 'msg', contains('等待主机所有者批准'))),
      );
    });

    test('非 JSON 错误体 → 默认「主机返回 NNN」', () async {
      final t = ScriptedTransport([const ApiHttpResponse(500, 'oops')]);
      expect(
        () => ApiClient(transport: t).getJson('http://h:1/x'),
        throwsA(isA<ApiException>()
            .having((e) => e.statusCode, 'code', 500)
            .having((e) => e.message, 'msg', '主机返回 500')),
      );
    });

    test('传输层异常 → ApiException.network（statusCode null）', () async {
      final t = _ThrowingTransport();
      try {
        await ApiClient(transport: t).getJson('http://h:1/x');
        fail('应当抛出');
      } on ApiException catch (e) {
        expect(e.statusCode, isNull);
        expect(e.message, contains('网络不可达'));
      }
    });
  });
}

class _ThrowingTransport implements ApiTransport {
  @override
  Future<ApiHttpResponse> send(String method, Uri uri,
          {Map<String, String>? headers, Object? body, Duration? timeout}) =>
      Future.error(const SocketException('conn refused'));
}
