import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/api/api_client.dart';
import 'package:llm_butler_app/core/binding/binding_flow.dart';
import 'package:llm_butler_app/core/models/endpoint.dart';
import 'package:llm_butler_app/core/network/endpoint_store.dart';
import 'package:llm_butler_app/core/network/link_monitor.dart';
import 'package:llm_butler_app/core/network/prober.dart';
import 'package:llm_butler_app/core/protocol/connect_string.dart';
import 'package:llm_butler_app/core/secure/secure_store.dart';
import 'package:llm_butler_app/core/secure/token_vault.dart';
import 'package:llm_butler_app/core/status/connection_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show ScriptedTransport;
import 'home_page_test.dart' show okPayload;
import 'prober_test.dart' show FakeTransport, ep;

ProbeResult okResult({bool vision = true, bool modelReady = true}) => ProbeResult(
      outcome: ProbeOutcome.ok,
      statusCode: 200,
      rttMs: 23.0,
      address: 'http://192.168.1.5:8090',
      payload: okPayload(vision: vision, modelReady: modelReady),
    );

ConnectionController makeController(ProbeTransport t) => ConnectionController(
      store: EndpointStore(vault: TokenVault(MemorySecureStore())),
      api: ApiClient(transport: ScriptedTransport([const ApiHttpResponse(200, '{}')])),
      prober: Prober(transport: t),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('未绑定：端点为空、结论「尚未连接主机」、视觉不可用', () {
    fakeAsync((async) {
      final c = makeController(FakeTransport([okResult()]));
      unawaited(c.init());
      async.flushMicrotasks();
      expect(c.endpoint, isNull);
      expect(c.conclusionTitle, '尚未连接主机');
      expect(c.vision, isNull);
      expect(c.visionReady, isFalse);
      expect(c.visionBlockReason, '尚未连接主机');
      c.dispose();
    });
  });

  test('已绑定 + 探测成功 + 视觉启用：结论/副句/技术指标就绪', () {
    fakeAsync((async) {
      final store = EndpointStore(vault: TokenVault(MemorySecureStore()));
      final e = ep(['http://192.168.1.5:8090']);
      unawaited(store.put(e).then((_) => store.setCurrent(e.key)));
      async.flushMicrotasks();

      final c = makeController(FakeTransport([okResult()]));
      c.store.resetCache(); // 重新加载持久化端点
      unawaited(c.init());
      async.flushMicrotasks();

      expect(c.endpoint!.key, e.key);
      expect(c.link.state, LinkState.ok);
      expect(c.host!.details.modelReady, isTrue);
      expect(c.vision, isTrue);
      expect(c.visionReady, isTrue);
      expect(c.visionBlockReason, isNull);
      expect(c.conclusionTitle, '一切正常，可以随时使用');
      expect(c.conclusionDetail, '支持拍照/图片提问');
      c.dispose();
    });
  });

  test('视觉未启用 → 灰化原因「当前模型未启用视觉」', () {
    fakeAsync((async) {
      final c = makeController(FakeTransport([okResult(vision: false)]));
      _bindAndInit(c, async);
      expect(c.vision, isFalse);
      expect(c.visionReady, isFalse);
      expect(c.visionBlockReason, '当前模型未启用视觉，暂不能发图');
      expect(c.conclusionDetail, '视觉未启用，暂不能发图');
      c.dispose();
    });
  });

  test('模型未就绪 → 结论为模型未就绪，视觉原因指向模型', () {
    fakeAsync((async) {
      final c = makeController(FakeTransport([okResult(modelReady: false)]));
      _bindAndInit(c, async);
      expect(c.conclusionTitle, '主机模型未就绪，请检查 llama-server 是否已启动');
      expect(c.vision, isNull);
      expect(c.visionBlockReason, '主机模型未就绪，无法探测视觉能力');
      c.dispose();
    });
  });

  test('网络连不上 → 结论「暂时连不上主机」，与模型未就绪区分', () {
    fakeAsync((async) {
      final c = makeController(FakeTransport([
        const ProbeResult(
            outcome: ProbeOutcome.unreachable, error: '连接超时'),
      ]));
      _bindAndInit(c, async);
      expect(c.link.state, LinkState.down);
      expect(c.conclusionTitle, '暂时连不上主机');
      expect(c.conclusionDetail, contains('正在自动重试'));
      expect(c.conclusionDetail, contains('连接超时'));
      expect(c.visionBlockReason, '未连接主机，暂不能发图');
      c.dispose();
    });
  });

  test('403 pending → 结论等待批准，视觉原因提示批准', () {
    fakeAsync((async) {
      final c = makeController(FakeTransport([
        const ProbeResult(
            outcome: ProbeOutcome.denied,
            statusCode: 403,
            error: '等待主机所有者批准，批准后再试'),
      ]));
      _bindAndInit(c, async);
      expect(c.link.state, LinkState.denied);
      expect(c.conclusionTitle, '主机已连通，但尚未获准访问');
      expect(c.conclusionDetail, contains('等待主机所有者批准'));
      expect(c.visionBlockReason, '等待主机所有者批准，暂不能发图');
      c.dispose();
    });
  });

  test('解绑：端点清空、注册表清空、回到未绑定状态', () {
    fakeAsync((async) {
      final c = makeController(FakeTransport([okResult()]));
      _bindAndInit(c, async);
      expect(c.endpoint, isNotNull);
      unawaited(c.unbind());
      async.flushMicrotasks();
      expect(c.endpoint, isNull);
      expect(c.conclusionTitle, '尚未连接主机');
      expect(c.link.state, LinkState.unknown);
      unawaited(c.store.list().then((l) => expect(l, isEmpty)));
      async.flushMicrotasks();
      c.dispose();
    });
  });

  test('bindFromString：非法连接串抛中文异常', () {
    fakeAsync((async) {
      final c = makeController(FakeTransport([okResult()]));
      Object? err;
      c.bindFromString('not-a-connect-string').catchError((e) {
        err = e;
        return null;
      });
      async.flushMicrotasks();
      expect(err, isA<ConnectStringException>());
      expect(c.endpoint, isNull);
      c.dispose();
    });
  });

  test('bindFromString：直签令牌模式立即绑定并开始探测', () {
    fakeAsync((async) {
      final c = makeController(FakeTransport([okResult()]));
      BindingFlow? result;
      c
          .bindFromString('llmbutler://connect?host=192.168.1.5&port=8090'
              '&token=SECRET-TK&host_id=h-1&host_name=mbp&instance_id=i-1'
              '&name=%E8%B4%A2%E5%8A%A1')
          .then((f) => result = f);
      async.flushMicrotasks();
      expect(result, isNull, reason: '直签模式无需等待审批');
      expect(c.endpoint!.key, '192.168.1.5:8090');
      expect(c.endpoint!.token, 'SECRET-TK');
      expect(c.link.state, LinkState.ok);
      expect(c.visionReady, isTrue);
      c.dispose();
    });
  });

  group('角色识别（/v1/me）与端点切换', () {
    test('连接成功且 /v1/me 为 admin → isAdmin 为 true', () {
      fakeAsync((async) {
        final c = _controllerWithMe(
          async,
          '{"id": "d-1", "role": "admin", "status": "active", "host_id": "h-1"}',
        );
        expect(c.link.state, LinkState.ok);
        expect(c.identity, isNotNull);
        expect(c.identity!.role, 'admin');
        expect(c.isAdmin, isTrue);
        c.dispose();
      });
    });

    test('普通设备角色 → isAdmin 为 false', () {
      fakeAsync((async) {
        final c = _controllerWithMe(
          async,
          '{"id": "d-2", "role": "device", "status": "active"}',
        );
        expect(c.identity!.role, 'device');
        expect(c.isAdmin, isFalse);
        c.dispose();
      });
    });

    test('/v1/me 失败（401）→ 身份未知、不显示管理入口、不影响连接', () {
      fakeAsync((async) {
        final c = _controllerWithMe(async, '{"error": "未授权"}', status: 401);
        expect(c.link.state, LinkState.ok);
        expect(c.identity, isNull);
        expect(c.isAdmin, isFalse);
        c.dispose();
      });
    });

    test('refresh 会重新拉取自身角色', () {
      fakeAsync((async) {
        final c = _controllerWithMe(
          async,
          '{"id": "d-1", "role": "admin", "status": "active"}',
        );
        final t = c.api.transport as ScriptedTransport;
        final before = t.calls.length;
        expect(c.isAdmin, isTrue);
        unawaited(c.refresh());
        async.flushMicrotasks();
        expect(c.isAdmin, isTrue);
        expect(t.calls.length, greaterThan(before), reason: 'refresh 后重新调用 /v1/me');
        c.dispose();
      });
    });

    test('switchEndpoint：切换当前端点、更新注册表当前键并重新探测', () {
      fakeAsync((async) {
        final store = EndpointStore(vault: TokenVault(MemorySecureStore()));
        final e1 = ep(['http://192.168.1.5:8090']);
        final e2 = Endpoint(
          key: '192.168.1.5:8091',
          token: 'tk2',
          mode: 'token',
          hostId: 'h',
          hostName: 'mbp',
          instanceId: 'i-2',
          name: '代码',
          addresses: [EndpointAddress.parse('http://192.168.1.5:8091')!],
        );
        unawaited(store.put(e1).then((_) => store.put(e2)));
        unawaited(store.setCurrent(e1.key));
        async.flushMicrotasks();

        final c = ConnectionController(
          store: store,
          api: ApiClient(
              transport: ScriptedTransport([const ApiHttpResponse(200, '{}')])),
          prober: Prober(transport: FakeTransport([okResult()])),
        );
        unawaited(c.init());
        async.flushMicrotasks();
        expect(c.endpoint!.key, e1.key);

        unawaited(c.switchEndpoint(e2));
        async.flushMicrotasks();
        expect(c.endpoint!.key, e2.key);
        expect(c.endpoint!.name, '代码');
        expect(c.link.state, LinkState.ok);
        String? cur;
        unawaited(store.currentKey().then((k) => cur = k));
        async.flushMicrotasks();
        expect(cur, e2.key);

        // 解绑后回到未绑定状态，身份清空
        unawaited(c.unbind());
        async.flushMicrotasks();
        expect(c.endpoint, isNull);
        expect(c.identity, isNull);
        expect(c.isAdmin, isFalse);
        c.dispose();
      });
    });
  });
}

/// 预置已绑定端点 + 可脚本化 `/v1/me` 响应的控制器。
ConnectionController _controllerWithMe(FakeAsync async, String meBody,
    {int status = 200}) {
  final store = EndpointStore(vault: TokenVault(MemorySecureStore()));
  final e = ep(['http://192.168.1.5:8090']);
  unawaited(store.put(e).then((_) => store.setCurrent(e.key)));
  async.flushMicrotasks();
  final c = ConnectionController(
    store: store,
    api: ApiClient(
        transport: ScriptedTransport([ApiHttpResponse(status, meBody)])),
    prober: Prober(transport: FakeTransport([okResult()])),
  );
  unawaited(c.init());
  async.flushMicrotasks();
  return c;
}

/// 预置已绑定端点并初始化控制器。
void _bindAndInit(ConnectionController c, FakeAsync async) {
  final e = ep(['http://192.168.1.5:8090']);
  unawaited(c.store.put(e).then((_) => c.store.setCurrent(e.key)).then((_) {
    c.store.resetCache();
    return c.init();
  }));
  async.flushMicrotasks();
}
