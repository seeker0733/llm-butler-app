/// 探测器：对端点地址按优先级探测，采样 RTT，区分「连不上」与「主机拒绝」。
///
/// 探测目标是 `GET /v1/status`（控制面，模型未就绪仍返回 200 中文结论），
/// 与业务面故障域隔离：网络层探测不受模型可用性影响。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/endpoint.dart';

/// 探测结论。
enum ProbeOutcome {
  ok, // 200，链路与令牌均正常
  denied, // 401/403：主机可达但令牌无效或等待批准
  unreachable, // 超时/连接失败/网络不可达
}

class ProbeResult {
  final ProbeOutcome outcome;
  final int? statusCode;
  final double? rttMs; // 毫秒
  final String? address; // 实际探测的地址
  final Map<String, dynamic>? payload; // 200 时的 /v1/status JSON
  final String? error; // unreachable 时的中文原因

  const ProbeResult({
    required this.outcome,
    this.statusCode,
    this.rttMs,
    this.address,
    this.payload,
    this.error,
  });

  bool get isReachable => outcome != ProbeOutcome.unreachable;
}

/// HTTP 传输抽象（测试注入假实现）。
abstract class ProbeTransport {
  Future<ProbeResult> request(
      String baseUrl, String token, Duration timeout);
}

/// dart:io 实现。
class IOProbeTransport implements ProbeTransport {
  @override
  Future<ProbeResult> request(
      String baseUrl, String token, Duration timeout) async {
    final url = '${baseUrl.replaceAll(RegExp(r'/+$'), '')}/v1/status';
    final sw = Stopwatch()..start();
    try {
      final client = HttpClient()..connectionTimeout = timeout;
      try {
        final req = await client
            .getUrl(Uri.parse(url))
            .timeout(timeout, onTimeout: () => throw TimeoutException('连接超时'));
        if (token.isNotEmpty) {
          req.headers.set('Authorization', 'Bearer $token');
        }
        final resp =
            await req.close().timeout(timeout, onTimeout: () => throw TimeoutException('响应超时'));
        final body = await resp
            .transform(const Utf8Decoder())
            .fold<String>('', (a, b) => a + b)
            .timeout(timeout, onTimeout: () => throw TimeoutException('读取超时'));
        sw.stop();
        final code = resp.statusCode;
        if (code == 200) {
          Map<String, dynamic>? payload;
          try {
            payload = _jsonDecode(body);
          } catch (_) {
            payload = null;
          }
          return ProbeResult(
            outcome: ProbeOutcome.ok,
            statusCode: code,
            rttMs: sw.elapsedMicroseconds / 1000.0,
            address: baseUrl,
            payload: payload,
          );
        }
        return ProbeResult(
          outcome: ProbeOutcome.denied,
          statusCode: code,
          rttMs: sw.elapsedMicroseconds / 1000.0,
          address: baseUrl,
          error: switch (code) {
            401 => '令牌无效，请在管理页重新签发',
            403 => '等待主机所有者批准，批准后再试',
            _ => '主机返回 $code',
          },
        );
      } finally {
        client.close(force: true);
      }
    } on TimeoutException {
      return ProbeResult(outcome: ProbeOutcome.unreachable, address: baseUrl, error: '连接超时');
    } on SocketException catch (e) {
      return ProbeResult(
          outcome: ProbeOutcome.unreachable,
          address: baseUrl,
          error: '网络不可达（${e.osError?.message ?? e.message}）');
    } on HttpException catch (e) {
      return ProbeResult(outcome: ProbeOutcome.unreachable, address: baseUrl, error: e.message);
    } catch (e) {
      return ProbeResult(
          outcome: ProbeOutcome.unreachable, address: baseUrl, error: '连接失败：$e');
    }
  }
}

Map<String, dynamic>? _jsonDecode(String body) {
  final v = const JsonCodec().decode(body);
  return v is Map<String, dynamic> ? v : null;
}

/// 探测器：按地址优先级逐个尝试，首个非 unreachable 结果即返回；
/// 全部不可达时返回最后一个失败结果（带中文原因）。
class Prober {
  final ProbeTransport transport;
  final Duration timeout;

  Prober({required this.transport, this.timeout = const Duration(seconds: 5)});

  Future<ProbeResult> probe(Endpoint ep) async {
    ProbeResult last = const ProbeResult(
        outcome: ProbeOutcome.unreachable, error: '端点没有可用地址');
    for (final addr in ep.addresses) {
      final r = await transport.request(addr.url, ep.token, timeout);
      last = r;
      if (r.isReachable) return r;
    }
    return last;
  }
}
