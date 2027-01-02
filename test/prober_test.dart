import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/models/endpoint.dart';
import 'package:llm_butler_app/core/network/prober.dart';

/// 假传输：按预置结果逐个返回（只留一个时重复返回）。
class FakeTransport implements ProbeTransport {
  final List<ProbeResult> results;
  int calls = 0;
  final List<String> seenUrls = [];

  FakeTransport(this.results);

  @override
  Future<ProbeResult> request(String baseUrl, String token, Duration timeout) async {
    calls++;
    seenUrls.add('$baseUrl|${token.isEmpty ? '-' : 'tok'}');
    final r = results.length > 1 ? results.removeAt(0) : results.first;
    return r;
  }
}

Endpoint ep(List<String> urls, {String token = 'tk'}) => Endpoint(
      key: 'h:1',
      token: token,
      mode: 'token',
      hostId: 'h',
      hostName: 'mbp',
      instanceId: 'i',
      name: '财务',
      addresses: urls.map((u) => EndpointAddress.parse(u)!).toList(),
    );

void main() {
  final okPayload = <String, dynamic>{'summary': '主机正常', 'instance_id': 'i'};

  group('探测器：地址优先级', () {
    test('首选成功 → 立即返回，不再探测后续地址', () async {
      final t = FakeTransport([
        ProbeResult(
            outcome: ProbeOutcome.ok,
            statusCode: 200,
            rttMs: 12.0,
            address: 'http://192.168.1.5:8090',
            payload: okPayload),
      ]);
      final p = Prober(transport: t);
      final r = await p.probe(ep(['http://192.168.1.5:8090', 'http://100.107.4.120:8090']));
      expect(r.outcome, ProbeOutcome.ok);
      expect(t.calls, 1);
      expect(r.payload!['summary'], '主机正常');
    });

    test('首选不可达 → 回退第二地址', () async {
      final t = FakeTransport([
        ProbeResult(outcome: ProbeOutcome.unreachable, address: 'http://192.168.1.5:8090', error: '网络不可达'),
        ProbeResult(
            outcome: ProbeOutcome.ok, statusCode: 200, rttMs: 30.0,
            address: 'http://100.107.4.120:8090', payload: okPayload),
      ]);
      final p = Prober(transport: t);
      final r = await p.probe(ep(['http://192.168.1.5:8090', 'http://100.107.4.120:8090']));
      expect(r.outcome, ProbeOutcome.ok);
      expect(r.address, 'http://100.107.4.120:8090');
      expect(t.calls, 2);
    });

    test('全部不可达 → 返回最后一个失败与中文原因', () async {
      final t = FakeTransport([
        ProbeResult(outcome: ProbeOutcome.unreachable, address: 'http://192.168.1.5:8090', error: '网络不可达'),
        ProbeResult(outcome: ProbeOutcome.unreachable, address: 'http://100.107.4.120:8090', error: '连接超时'),
      ]);
      final p = Prober(transport: t);
      final r = await p.probe(ep(['http://192.168.1.5:8090', 'http://100.107.4.120:8090']));
      expect(r.outcome, ProbeOutcome.unreachable);
      expect(r.error, '连接超时');
    });

    test('令牌随请求透传', () async {
      final t = FakeTransport([
        ProbeResult(outcome: ProbeOutcome.ok, statusCode: 200, rttMs: 5.0, address: 'http://10.0.0.2:8090'),
      ]);
      await Prober(transport: t).probe(ep(['http://10.0.0.2:8090']));
      expect(t.seenUrls.single, 'http://10.0.0.2:8090|tok');
    });
  });

  group('探测器：主机可达但被拒（网络通 ≠ 授权通过）', () {
    test('401 → denied 与中文原因', () async {
      final t = FakeTransport([
        ProbeResult(outcome: ProbeOutcome.denied, statusCode: 401, rttMs: 8.0,
            address: 'http://192.168.1.5:8090', error: '令牌无效，请在管理页重新签发'),
      ]);
      final r = await Prober(transport: t).probe(ep(['http://192.168.1.5:8090']));
      expect(r.outcome, ProbeOutcome.denied);
      expect(r.isReachable, isTrue);
    });

    test('403 pending → denied 与等待批准提示', () async {
      final t = FakeTransport([
        ProbeResult(outcome: ProbeOutcome.denied, statusCode: 403, rttMs: 9.0,
            address: 'http://192.168.1.5:8090', error: '等待主机所有者批准，批准后再试'),
      ]);
      final r = await Prober(transport: t).probe(ep(['http://192.168.1.5:8090']));
      expect(r.error, contains('等待主机所有者批准'));
    });
  });
}
