/// 流式对话传输：SSE 事件定义与传输抽象（dart:io 实现 + 测试假实现可注入）。
///
/// 服务端网关转发 llama-server 的原始 SSE（`data: {...}` / `data: [DONE]`），
/// 响应头 `X-Gateway-Request-Id` 与接入层日志可对照。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum ChatEventKind {
  meta, // 响应头信息（gatewayRid）
  contentDelta, // 正文增量
  reasoningDelta, // 思考增量（reasoning_content 字段）
  finishReason, // 终止帧之一：finish_reason
  done, // 终止帧之一：[DONE]
  error, // 失败/中断（中文原因）
}

class ChatEvent {
  final ChatEventKind kind;
  final String? text;
  final String? finishReason;
  final String? error;
  final int? statusCode;
  final String? gatewayRid;

  const ChatEvent._(this.kind,
      {this.text, this.finishReason, this.error, this.statusCode, this.gatewayRid});

  const ChatEvent.meta({String? gatewayRid})
      : this._(ChatEventKind.meta, gatewayRid: gatewayRid);
  const ChatEvent.contentDelta(String text)
      : this._(ChatEventKind.contentDelta, text: text);
  const ChatEvent.reasoningDelta(String text)
      : this._(ChatEventKind.reasoningDelta, text: text);
  const ChatEvent.finishReason(String reason)
      : this._(ChatEventKind.finishReason, finishReason: reason);
  const ChatEvent.done() : this._(ChatEventKind.done);
  const ChatEvent.error(String message, {int? statusCode})
      : this._(ChatEventKind.error, error: message, statusCode: statusCode);
}

abstract class ChatTransport {
  /// 发起流式对话请求。HTTP 错误与网络错误以 [ChatEventKind.error] 事件表达，
  /// 不向调用方抛异常；流自然结束（无终止帧）时不额外发事件，由上层判定。
  Stream<ChatEvent> chat({
    required String baseUrl,
    required String token,
    required Map<String, dynamic> body,
    required String requestId,
  });
}

/// dart:io 实现：POST /v1/chat/completions，逐行解析 SSE。
class IOChatTransport implements ChatTransport {
  @override
  Stream<ChatEvent> chat({
    required String baseUrl,
    required String token,
    required Map<String, dynamic> body,
    required String requestId,
  }) async* {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
      final req = await client
          .postUrl(Uri.parse('$base/v1/chat/completions'))
          .timeout(const Duration(seconds: 10));
      req.headers.set('Authorization', 'Bearer $token');
      req.headers.set('Content-Type', 'application/json');
      req.headers.set('Accept', 'text/event-stream');
      req.headers.set('X-Request-Id', requestId);
      final bytes = utf8.encode(jsonEncode(body));
      // 必须显式给出 Content-Length：否则 dart:io 以 chunked 发送，
      // 接入层按 Content-Length 读取请求体，模型会收到空体（400）。
      req.contentLength = bytes.length;
      req.add(bytes);
      final resp = await req.close().timeout(const Duration(seconds: 15));

      if (resp.statusCode != 200) {
        final text =
            await resp.transform(const Utf8Decoder()).fold<String>('', (a, b) => a + b);
        yield ChatEvent.error(sseErrorMessage(resp.statusCode, text),
            statusCode: resp.statusCode);
        return;
      }

      final rid = resp.headers.value('x-gateway-request-id');
      if (rid != null && rid.isNotEmpty) {
        yield ChatEvent.meta(gatewayRid: rid);
      }

      final lines = resp.transform(const Utf8Decoder()).transform(const LineSplitter());
      await for (final line in lines) {
        for (final ev in parseSseDataLine(line)) {
          yield ev;
        }
      }
    } on TimeoutException {
      yield const ChatEvent.error('连接超时');
    } on SocketException catch (e) {
      yield ChatEvent.error('连接中断（${e.osError?.message ?? e.message}）');
    } on HttpException catch (e) {
      yield ChatEvent.error('连接中断（${e.message}）');
    } catch (e) {
      yield ChatEvent.error('连接中断（$e）');
    } finally {
      client.close(force: true);
    }
  }
}

/// 解析一条 SSE `data:` 行；非数据行或非法片段返回空列表。
/// dart:io 与 iOS 原生 URLSession 传输共用，保证两种链路语义一致。
List<ChatEvent> parseSseDataLine(String rawLine) {
  final l = rawLine.trim();
  if (l.isEmpty || !l.startsWith('data:')) return const [];
  final payload = l.substring(5).trim();
  if (payload == '[DONE]') return const [ChatEvent.done()];
  Map<String, dynamic> j;
  try {
    final v = jsonDecode(payload);
    if (v is! Map<String, dynamic>) return const [];
    j = v;
  } catch (_) {
    return const []; // 非法片段跳过
  }
  final err = j['error'];
  if (err != null) {
    final msg = err is Map ? (err['message'] ?? '$err').toString() : '$err';
    return [ChatEvent.error(msg)];
  }
  final out = <ChatEvent>[];
  final choices = j['choices'];
  if (choices is List && choices.isNotEmpty && choices.first is Map) {
    final c0 = choices.first as Map;
    final delta = c0['delta'];
    if (delta is Map) {
      final rc = delta['reasoning_content'];
      if (rc is String && rc.isNotEmpty) {
        out.add(ChatEvent.reasoningDelta(rc));
      }
      final ct = delta['content'];
      if (ct is String && ct.isNotEmpty) {
        out.add(ChatEvent.contentDelta(ct));
      }
    }
    final fr = c0['finish_reason'];
    if (fr is String && fr.isNotEmpty) {
      out.add(ChatEvent.finishReason(fr));
    }
  }
  return out;
}

/// 从 HTTP 错误响应体提取面向用户的中文原因。
String sseErrorMessage(int code, String body) {
  try {
    final j = jsonDecode(body);
    if (j is Map) {
      final m = j['error'] ?? j['message'];
      if (m != null) return '$m';
    }
  } catch (_) {/* 非 JSON 错误体 */}
  return '主机返回 $code';
}
