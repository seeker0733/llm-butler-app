import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/api/api_client.dart';
import 'package:llm_butler_app/core/binding/binding_flow.dart';
import 'package:llm_butler_app/core/models/endpoint.dart';
import 'package:llm_butler_app/core/network/endpoint_store.dart';
import 'package:llm_butler_app/core/network/link_type.dart' show LinkType;
import 'package:llm_butler_app/core/protocol/connect_string.dart';
import 'package:llm_butler_app/core/secure/secure_store.dart';
import 'package:llm_butler_app/core/secure/token_vault.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show CallInfo;

/// 行为序列传输：ApiHttpResponse 正常返回、Exception 抛出；末项重复。
class FlakyTransport implements ApiTransport {
  final List<Object> behavior;
  final calls = <CallInfo>[];
  FlakyTransport(this.behavior);

  @override
  Future<ApiHttpResponse> send(String method, Uri uri,
      {Map<String, String>? headers, Object? body, Duration? timeout}) {
    calls.add(CallInfo(method, uri.toString(),
        headers == null ? const {} : Map.from(headers), body));
    final b = behavior[calls.length - 1 < behavior.length
        ? calls.length - 1
        : behavior.length - 1];
    if (b is ApiHttpResponse) return Future.value(b);
    return Future.error(b as Exception);
  }

  CallInfo call(int i) => calls[i - 1];
}

Endpoint requestEndpoint() => parseConnectString(
        'llmbutler://connect?host=192.168.1.5&port=8090&mode=request&code=REQ1'
        '&name=%E8%B4%A2%E5%8A%A1')
    .toEndpoint();

BindingFlow makeFlow(ApiTransport t) => BindingFlow(
      api: ApiClient(transport: t),
      store: EndpointStore(vault: TokenVault(MemorySecureStore())),
      nonceFactory: () => 'FIXED-NONCE',
      platform: 'ios',
      deviceLabel: '我的手机',
    );

const submitOk = ApiHttpResponse(200, '{"id": "d-1", "status": "pending"}');
const pollPending =
    ApiHttpResponse(200, '{"status": "pending", "message": "等待主机所有者批准"}');
const pollActive =
    ApiHttpResponse(200, '{"status": "active", "message": "已批准，请领取设备令牌"}');
const claimOk = ApiHttpResponse(200,
    '{"status": "active", "token": "SECRET-TK", "connect": "llmbutler://connect?host=192.168.1.5&port=8090&token=SECRET-TK"}');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('绑定流：完整审批闭环', () {
    test('提交 → pending 轮询 → active → claim 领取 → bound', () {
      fakeAsync((async) {
        final t = FlakyTransport(
            [submitOk, pollPending, pollActive, claimOk]);
        final flow = makeFlow(t);
        unawaited(flow.start(requestEndpoint(), label: '我的手机'));
        async.flushMicrotasks();

        // 提交：URL / 体 / 无 Bearer（申请码模式提交不带鉴权头）
        final submit = t.call(1);
        expect(submit.url, 'http://192.168.1.5:8090/v1/requests');
        expect((submit.body as Map)['code'], 'REQ1');
        expect((submit.body as Map)['nonce'], 'FIXED-NONCE');
        expect((submit.body as Map)['label'], '我的手机');
        expect((submit.body as Map)['platform'], 'ios');
        expect(submit.headers.containsKey('Authorization'), isFalse);
        expect(flow.status.value.phase, BindingPhase.pending);
        expect(flow.status.value.requestId, 'd-1');
        expect(flow.status.value.message, contains('等待主机所有者批准'));

        // 第一次心跳轮询：pending 保持
        async.elapse(const Duration(seconds: 5));
        expect(t.call(2).url, 'http://192.168.1.5:8090/v1/requests/d-1');
        expect(t.call(2).headers['Authorization'], 'Bearer REQ1');
        expect(flow.status.value.phase, BindingPhase.pending);

        // 第二次轮询：active → 自动 claim（Bearer 申请码 + 同一 nonce）
        async.elapse(const Duration(seconds: 5));
        final claim = t.call(4);
        expect(claim.url, 'http://192.168.1.5:8090/v1/requests/d-1/claim');
        expect(claim.headers['Authorization'], 'Bearer REQ1');
        expect((claim.body as Map)['nonce'], 'FIXED-NONCE');

        // 绑定完成：端点更新令牌、注册表 + 保险库落库
        final s = flow.status.value;
        expect(s.phase, BindingPhase.bound);
        expect(s.endpoint!.token, 'SECRET-TK');
        expect(s.endpoint!.mode, 'token');
        expect(s.endpoint!.code, isNull);
        expect(s.endpoint!.name, '财务');
        expect(s.endpoint!.displayName, '财务');
        expect(async.pendingTimers, isEmpty, reason: '绑定完成后停止轮询');

        // 端点持久化（含保险库）
        async.flushMicrotasks();
        expect(flow.endpoint!.primary!.linkType, LinkType.lan);
        flow.dispose();
      });
    });
  });

  group('绑定流：异常路径', () {
    test('提交 403 申请码无效 → expired，中文原因透传', () {
      fakeAsync((async) {
        final t = FlakyTransport([
          const ApiHttpResponse(403, '{"error": "申请码无效、已过期或已被使用"}'),
        ]);
        final flow = makeFlow(t);
        unawaited(flow.start(requestEndpoint()));
        async.flushMicrotasks();
        expect(flow.status.value.phase, BindingPhase.expired);
        expect(flow.status.value.message, contains('申请码无效'));
        flow.dispose();
      });
    });

    test('轮询 expired → expired 并停止轮询', () {
      fakeAsync((async) {
        final t = FlakyTransport([
          submitOk,
          const ApiHttpResponse(200,
              '{"status": "expired", "message": "申请码无效或已过期，请重新扫码"}'),
        ]);
        final flow = makeFlow(t);
        unawaited(flow.start(requestEndpoint()));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 5));
        expect(flow.status.value.phase, BindingPhase.expired);
        expect(flow.status.value.message, contains('请重新扫码'));
        expect(async.pendingTimers, isEmpty);
        flow.dispose();
      });
    });

    test('claim 403（凭证不匹配）→ failed', () {
      fakeAsync((async) {
        final t = FlakyTransport([
          submitOk,
          pollActive,
          const ApiHttpResponse(403, '{"error": "尚未批准或领取凭证不匹配"}'),
        ]);
        final flow = makeFlow(t);
        unawaited(flow.start(requestEndpoint()));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 5));
        expect(flow.status.value.phase, BindingPhase.failed);
        expect(flow.status.value.message, contains('尚未批准或领取凭证不匹配'));
        flow.dispose();
      });
    });

    test('claim 网络中断 → 退回 pending 自动重试，恢复后绑定成功', () {
      fakeAsync((async) {
        final t = FlakyTransport([
          submitOk, pollActive,
          const SocketException('claim 中断'),
          pollActive,
          const SocketException('claim 中断'),
          pollActive,
          claimOk,
        ]);
        final flow = makeFlow(t);
        unawaited(flow.start(requestEndpoint()));
        async.flushMicrotasks();

        async.elapse(const Duration(seconds: 5)); // poll → claim 中断
        expect(flow.status.value.phase, BindingPhase.pending);
        expect(flow.status.value.message, contains('领取中断'));

        async.elapse(const Duration(seconds: 5)); // 重试仍中断
        expect(flow.status.value.phase, BindingPhase.pending);

        async.elapse(const Duration(seconds: 5)); // 第三次成功
        expect(flow.status.value.phase, BindingPhase.bound);
        expect(flow.status.value.endpoint!.token, 'SECRET-TK');
        flow.dispose();
      });
    });

    test('claim 连续网络中断超上限 → failed 提示重新扫码', () {
      fakeAsync((async) {
        // 每轮：poll(active) → claim 抛网络异常
        final t = FlakyTransport([
          submitOk, pollActive,
          const SocketException('中断'), pollActive,
          const SocketException('中断'), pollActive,
          const SocketException('中断'),
        ]);
        final flow = makeFlow(t);
        unawaited(flow.start(requestEndpoint()));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 5)); // 第 1 次 claim 中断
        expect(flow.status.value.phase, BindingPhase.pending);
        async.elapse(const Duration(seconds: 5)); // 第 2 次
        expect(flow.status.value.phase, BindingPhase.pending);
        async.elapse(const Duration(seconds: 5)); // 第 3 次达上限 → failed
        expect(flow.status.value.phase, BindingPhase.failed);
        expect(flow.status.value.message, contains('重新扫码'));
        expect(async.pendingTimers, isEmpty);
        flow.dispose();
      });
    });

    test('轮询网络波动 → 保持 pending，不清流程', () {
      fakeAsync((async) {
        final t = FlakyTransport([
          submitOk,
          const SocketException('波动'),
        ]);
        final flow = makeFlow(t);
        unawaited(flow.start(requestEndpoint()));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 5)); // 网络波动
        expect(flow.status.value.phase, BindingPhase.pending);
        expect(flow.status.value.message, contains('网络波动'));
        expect(async.pendingTimers, isNotEmpty, reason: '继续轮询');
        flow.dispose();
      });
    });
  });
}
