import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/network/backoff.dart';
import 'package:llm_butler_app/core/network/link_monitor.dart';
import 'package:llm_butler_app/core/network/link_type.dart';
import 'package:llm_butler_app/core/network/prober.dart';

import 'prober_test.dart' show FakeTransport, ep;

void main() {
  final okAt = ProbeResult(
      outcome: ProbeOutcome.ok, statusCode: 200, rttMs: 23.0,
      address: 'http://192.168.1.5:8090', payload: {'summary': '主机正常'});
  final downResult = ProbeResult(
      outcome: ProbeOutcome.unreachable, address: 'http://192.168.1.5:8090',
      error: '网络不可达');
  final deniedResult = ProbeResult(
      outcome: ProbeOutcome.denied, statusCode: 403, rttMs: 9.0,
      address: 'http://192.168.1.5:8090', error: '等待主机所有者批准，批准后再试');

  group('链路监视器：状态流转与结论层', () {
    test('成功 → ok，携带 RTT / 链路类型 / payload', () {
      fakeAsync((async) {
        final mon = LinkMonitor(
            prober: Prober(transport: FakeTransport([okAt])),
            heartbeatInterval: const Duration(seconds: 5));
        mon.start(ep(['http://192.168.1.5:8090']));
        async.flushMicrotasks();
        final s = mon.status.value;
        expect(s.state, LinkState.ok);
        expect(s.rttMs, 23.0);
        expect(s.linkType, LinkType.lan);
        expect(s.activeAddress, 'http://192.168.1.5:8090');
        expect(s.summary, contains('已连接'));
        expect(s.summary, contains('局域网'));
        expect(s.summary, contains('23ms'));
        mon.dispose();
      });
    });

    test('403 → denied（网络通、等批准），按正常心跳间隔轮询', () {
      fakeAsync((async) {
        final mon = LinkMonitor(
            prober: Prober(transport: FakeTransport([deniedResult])),
            heartbeatInterval: const Duration(seconds: 5));
        mon.start(ep(['http://192.168.1.5:8090']));
        async.flushMicrotasks();
        final s = mon.status.value;
        expect(s.state, LinkState.denied);
        expect(s.summary, contains('等待主机所有者批准'));
        // denied 属主机可达：下一次心跳按 5s，不走退避
        expect(async.pendingTimers.single.duration, const Duration(seconds: 5));
        mon.dispose();
      });
    });

    test('断线 → down，保留上次正常时间；恢复后 lastOkAt 仍在', () {
      fakeAsync((async) {
        final mon = LinkMonitor(
            prober: Prober(transport: FakeTransport([okAt, downResult])),
            heartbeatInterval: const Duration(seconds: 5));
        mon.start(ep(['http://192.168.1.5:8090']));
        async.flushMicrotasks();
        expect(mon.status.value.state, LinkState.ok);
        final lastOk = mon.status.value.lastOkAt;
        async.elapse(const Duration(seconds: 5)); // 心跳失败 → down（退避 1s）
        final s = mon.status.value;
        expect(s.state, LinkState.down);
        expect(s.lastOkAt, lastOk);
        expect(s.summary, contains('上次正常'));
        expect(s.summary, contains('正在自动重试'));
        mon.dispose();
      });
    });
  });

  group('链路监视器：退避与立即重探', () {
    test('连续失败按 1→2→4→8→16→30 退避并封顶 30s', () {
      fakeAsync((async) {
        // 前 6 次失败、之后一直失败
        final mon = LinkMonitor(
            prober: Prober(transport: FakeTransport(
                [downResult, downResult, downResult, downResult, downResult, downResult])),
            heartbeatInterval: const Duration(seconds: 5));
        mon.start(ep(['http://192.168.1.5:8090']));
        async.flushMicrotasks();
        expect(async.pendingTimers.single.duration, const Duration(seconds: 1));
        async.elapse(const Duration(seconds: 1));
        expect(async.pendingTimers.single.duration, const Duration(seconds: 2));
        async.elapse(const Duration(seconds: 2));
        expect(async.pendingTimers.single.duration, const Duration(seconds: 4));
        async.elapse(const Duration(seconds: 4));
        expect(async.pendingTimers.single.duration, const Duration(seconds: 8));
        async.elapse(const Duration(seconds: 8));
        expect(async.pendingTimers.single.duration, const Duration(seconds: 16));
        async.elapse(const Duration(seconds: 16));
        expect(async.pendingTimers.single.duration, const Duration(seconds: 30));
        async.elapse(const Duration(seconds: 30));
        expect(async.pendingTimers.single.duration, const Duration(seconds: 30),
            reason: '封顶后保持 30s');
        expect(mon.status.value.state, LinkState.down);
      });
    });

    test('失败后恢复 → backoff 重置，回到 5s 心跳', () {
      fakeAsync((async) {
        final mon = LinkMonitor(
            prober: Prober(transport: FakeTransport([downResult, okAt])),
            heartbeatInterval: const Duration(seconds: 5));
        mon.start(ep(['http://192.168.1.5:8090']));
        async.flushMicrotasks();
        expect(mon.status.value.state, LinkState.down);
        async.elapse(const Duration(seconds: 1)); // 重探成功
        expect(mon.status.value.state, LinkState.ok);
        expect(async.pendingTimers.single.duration, const Duration(seconds: 5),
            reason: '成功后回到正常心跳间隔');
        mon.dispose();
      });
    });

    test('网络切换 → probeNow 立即重探并重置计时', () {
      fakeAsync((async) {
        final mon = LinkMonitor(
            prober: Prober(transport: FakeTransport([okAt])),
            heartbeatInterval: const Duration(seconds: 5));
        mon.start(ep(['http://192.168.1.5:8090']));
        async.flushMicrotasks();
        expect(mon.status.value.state, LinkState.ok);
        async.elapse(const Duration(seconds: 3)); // 心跳计时中（还剩 2s）
        mon.probeNow(); // 网络切换立即重探（不等计时器）
        async.flushMicrotasks();
        expect(mon.status.value.state, LinkState.ok);
        // 重探后心跳计时重新从 5s 起，且只有一个计时器
        expect(async.pendingTimers.length, 1);
        expect(async.pendingTimers.single.duration, const Duration(seconds: 5));
        mon.dispose();
      });
    });
  });

  group('链路监视器：手动切换地址', () {
    test('switchAddress 移到队首并按新地址重探成功', () {
      fakeAsync((async) {
        // 首次探测：两个地址都不可达（down, down）；切换后 Tailscale 成功
        final tailscaleOk = ProbeResult(
            outcome: ProbeOutcome.ok, statusCode: 200, rttMs: 31.0,
            address: 'http://100.107.4.120:8090', payload: {'summary': '主机正常'});
        final mon = LinkMonitor(
            prober: Prober(transport:
                FakeTransport([downResult, downResult, tailscaleOk])),
            heartbeatInterval: const Duration(seconds: 5));
        mon.start(ep(['http://192.168.1.5:8090', 'http://100.107.4.120:8090']));
        async.flushMicrotasks();
        expect(mon.status.value.state, LinkState.down);
        // 手动切到 Tailscale 地址
        mon.switchAddress('http://100.107.4.120:8090');
        async.flushMicrotasks();
        final s = mon.status.value;
        expect(s.state, LinkState.ok);
        expect(s.linkType, LinkType.tailscale);
        expect(mon.endpoint!.addresses.first.url, 'http://100.107.4.120:8090');
        mon.dispose();
      });
    });
  });

  group('链路监视器：生命周期', () {
    test('stop → unknown；dispose 后不再调度', () {
      fakeAsync((async) {
        final mon = LinkMonitor(
            prober: Prober(transport: FakeTransport([okAt])),
            heartbeatInterval: const Duration(seconds: 5));
        mon.start(ep(['http://192.168.1.5:8090']));
        async.flushMicrotasks();
        expect(mon.status.value.state, LinkState.ok);
        mon.stop();
        expect(mon.status.value.state, LinkState.unknown);
        expect(async.pendingTimers, isEmpty);
        mon.dispose();
      });
    });
  });

  group('退避策略', () {
    test('next 序列 1→2→4→…→30 封顶，reset 回 1', () {
      final b = Backoff();
      expect(b.next(), const Duration(seconds: 1));
      expect(b.next(), const Duration(seconds: 2));
      expect(b.next(), const Duration(seconds: 4));
      expect(b.next(), const Duration(seconds: 8));
      expect(b.next(), const Duration(seconds: 16));
      expect(b.next(), const Duration(seconds: 30));
      expect(b.next(), const Duration(seconds: 30), reason: '封顶');
      b.reset();
      expect(b.next(), const Duration(seconds: 1));
    });
  });
}
