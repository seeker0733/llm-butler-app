/// API 客户端：接入层 HTTP 接口的统一封装（可注入传输层，测试假实现）。
///
/// 覆盖审批三接口与 `/v1/me`；业务面对话与 SSE 在 T6 单独扩展。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ApiHttpResponse {
  final int statusCode;
  final String body;
  const ApiHttpResponse(this.statusCode, this.body);
}

/// 传输抽象（测试注入脚本响应）。
abstract class ApiTransport {
  Future<ApiHttpResponse> send(String method, Uri uri,
      {Map<String, String>? headers, Object? body, Duration? timeout});
}

/// dart:io 实现。
class IOApiTransport implements ApiTransport {
  @override
  Future<ApiHttpResponse> send(String method, Uri uri,
      {Map<String, String>? headers, Object? body, Duration? timeout}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.openUrl(method, uri).timeout(
            timeout ?? const Duration(seconds: 10),
            onTimeout: () => throw TimeoutException('连接超时'),
          );
      headers?.forEach(req.headers.set);
      if (body != null) {
        req.headers.set('Content-Type', 'application/json');
        final bytes = utf8.encode(jsonEncode(body));
        // 必须显式给出 Content-Length：否则 dart:io 以 chunked 发送，
        // 而接入层按 Content-Length 读取请求体，会当成空体（400）。
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final resp = await req.close().timeout(
            timeout ?? const Duration(seconds: 10),
            onTimeout: () => throw TimeoutException('响应超时'),
          );
      final text = await resp.transform(const Utf8Decoder()).fold<String>('', (a, b) => a + b);
      return ApiHttpResponse(resp.statusCode, text);
    } finally {
      client.close(force: true);
    }
  }
}

/// API 异常：携带状态码与中文原因（服务端 error/message 优先）。
class ApiException implements Exception {
  final int? statusCode;
  final String message;
  ApiException(this.statusCode, this.message);

  /// 网络层失败（连不上/超时）。
  factory ApiException.network(String cause) =>
      ApiException(null, '网络不可达（$cause）');

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({required this.transport, this.timeout = const Duration(seconds: 10)});

  final ApiTransport transport;
  final Duration timeout;

  Future<Map<String, dynamic>> postJson(String url, Map<String, dynamic> body,
      {String? bearer}) async {
    final h = <String, String>{
      if (bearer != null && bearer.isNotEmpty) 'Authorization': 'Bearer $bearer',
    };
    final r = await _send('POST', url, h, body);
    return _decode(r);
  }

  Future<Map<String, dynamic>> getJson(String url, {String? bearer}) async {
    final h = <String, String>{
      if (bearer != null && bearer.isNotEmpty) 'Authorization': 'Bearer $bearer',
    };
    final r = await _send('GET', url, h, null);
    return _decode(r);
  }

  Future<Map<String, dynamic>> delete(String url, {String? bearer}) async {
    final h = <String, String>{
      if (bearer != null && bearer.isNotEmpty) 'Authorization': 'Bearer $bearer',
    };
    final r = await _send('DELETE', url, h, null);
    return _decode(r);
  }

  Future<ApiHttpResponse> _send(
      String method, String url, Map<String, String> headers, Object? body) async {
    ApiHttpResponse r;
    try {
      r = await transport.send(method, Uri.parse(url),
          headers: headers, body: body, timeout: timeout);
    } on ApiException {
      rethrow;
    } catch (e) {
      // 连不上 / 超时等网络层失败：statusCode 为 null，调用方据此区分
      throw ApiException.network('$e');
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return r;
    // 服务端错误优先用其返回的中文 error / message
    String? serverMsg;
    try {
      final j = jsonDecode(r.body);
      if (j is Map) {
        serverMsg = (j['error'] ?? j['message'])?.toString();
      }
    } catch (_) {/* 非 JSON 体 */}
    throw ApiException(r.statusCode, serverMsg ?? '主机返回 ${r.statusCode}');
  }

  Map<String, dynamic> _decode(ApiHttpResponse r) {
    if (r.body.isEmpty) return {};
    final j = jsonDecode(r.body);
    if (j is Map<String, dynamic>) return j;
    throw ApiException(r.statusCode, '响应格式异常');
  }
}
