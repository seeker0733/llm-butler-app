/// iOS 原生网络传输：通过 URLSession 访问自有主机。
///
/// `dart:io` 在 iOS 上直接使用 BSD socket，本地网络隐私（Local Network Privacy）
/// 授权异常时会以 errno 65 / No route to host 失败，即便 Safari 能访问同一地址；
/// URLSession 与 Safari 共用系统网络栈，并会把原生错误域与错误码透出便于定位。
/// Android 与单元测试继续使用 dart:io 实现，接口完全不变。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, SocketException;

import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../chat/chat_transport.dart';
import 'prober.dart';

const MethodChannel _methodChannel = MethodChannel('dev.llmbutler/net');
const EventChannel _eventChannel = EventChannel('dev.llmbutler/net/sse');

class NativeHttp {
  static bool get isSupported => Platform.isIOS || Platform.isMacOS;

  static Future<ApiHttpResponse> request(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Duration? timeout,
  }) async {
    final args = <String, Object?>{
      'method': method,
      'url': uri.toString(),
      if (headers != null && headers.isNotEmpty) 'headers': headers,
      if (body != null) 'body': body is String ? body : jsonEncode(body),
      'timeoutMs': (timeout ?? const Duration(seconds: 15)).inMilliseconds,
    };
    Map? res;
    try {
      res = await _methodChannel.invokeMethod<Map>('request', args);
    } on PlatformException catch (e) {
      throw SocketException(e.message ?? '原生网络请求失败');
    }
    if (res == null) throw const SocketException('原生网络层无响应');
    final code = (res['statusCode'] as num?)?.toInt() ?? 0;
    return ApiHttpResponse(code, (res['body'] as String?) ?? '');
  }
}

class NativeProbeTransport implements ProbeTransport {
  @override
  Future<ProbeResult> request(
      String baseUrl, String token, Duration timeout) async {
    final url = '${baseUrl.replaceAll(RegExp(r'/+$'), '')}/v1/status';
    final sw = Stopwatch()..start();
    try {
      final r = await NativeHttp.request(
        'GET',
        Uri.parse(url),
        headers: token.isEmpty ? null : {'Authorization': 'Bearer $token'},
        timeout: timeout,
      );
      sw.stop();
      final rtt = sw.elapsedMicroseconds / 1000.0;
      if (r.statusCode == 200) {
        Map<String, dynamic>? payload;
        try {
          final v = jsonDecode(r.body);
          if (v is Map<String, dynamic>) payload = v;
        } catch (_) {/* 非 JSON 响应 */}
        return ProbeResult(
          outcome: ProbeOutcome.ok,
          statusCode: r.statusCode,
          rttMs: rtt,
          address: baseUrl,
          payload: payload,
        );
      }
      return ProbeResult(
        outcome: ProbeOutcome.denied,
        statusCode: r.statusCode,
        rttMs: rtt,
        address: baseUrl,
        error: switch (r.statusCode) {
          401 => '令牌无效，请在管理页重新签发',
          403 => '等待主机所有者批准，批准后再试',
          _ => '主机返回 ${r.statusCode}',
        },
      );
    } on TimeoutException {
      return ProbeResult(
          outcome: ProbeOutcome.unreachable, address: baseUrl, error: '连接超时');
    } on SocketException catch (e) {
      return ProbeResult(
        outcome: ProbeOutcome.unreachable,
        address: baseUrl,
        error: '网络不可达（${e.message}）',
      );
    } catch (e) {
      return ProbeResult(
          outcome: ProbeOutcome.unreachable,
          address: baseUrl,
          error: '连接失败：$e');
    }
  }
}

class NativeApiTransport implements ApiTransport {
  @override
  Future<ApiHttpResponse> send(String method, Uri uri,
      {Map<String, String>? headers, Object? body, Duration? timeout}) {
    return NativeHttp.request(method, uri,
        headers: headers, body: body, timeout: timeout);
  }
}

class NativeChatTransport implements ChatTransport {
  @override
  Stream<ChatEvent> chat({
    required String baseUrl,
    required String token,
    required Map<String, dynamic> body,
    required String requestId,
  }) async* {
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final args = <String, Object?>{
      'method': 'POST',
      'url': '$base/v1/chat/completions',
      'headers': <String, String>{
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        'X-Request-Id': requestId,
      },
      'body': jsonEncode(body),
      'timeoutMs': 15000,
    };
    try {
      await for (final e in _eventChannel.receiveBroadcastStream(args)) {
        if (e is! Map) continue;
        switch (e['type']) {
          case 'status':
            final rid = e['gatewayRid'] as String?;
            if (rid != null && rid.isNotEmpty) {
              yield ChatEvent.meta(gatewayRid: rid);
            }
          case 'data':
            final line = e['line'] as String?;
            if (line == null) continue;
            for (final ev in parseSseDataLine(line)) {
              yield ev;
            }
          case 'error':
            yield ChatEvent.error(
              (e['message'] as String?) ?? '连接中断',
              statusCode: (e['statusCode'] as num?)?.toInt(),
            );
            return;
          case 'end':
            return;
        }
      }
    } catch (e) {
      yield ChatEvent.error('连接中断（$e）');
    }
  }
}

/// 按平台装配传输层：iOS 走 URLSession，其余走 dart:io。
class AppTransports {
  static bool get useNative => NativeHttp.isSupported;
  static ProbeTransport get prober =>
      useNative ? NativeProbeTransport() : IOProbeTransport();
  static ApiTransport get api =>
      useNative ? NativeApiTransport() : IOApiTransport();
  static ChatTransport get chat =>
      useNative ? NativeChatTransport() : IOChatTransport();
}
