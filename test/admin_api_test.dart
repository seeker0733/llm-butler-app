import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/admin/admin_api.dart';
import 'package:llm_butler_app/core/api/api_client.dart';

import 'api_client_test.dart' show ScriptedTransport;

AdminApi apiWith(ScriptedTransport t) => AdminApi(
      ApiClient(transport: t),
      baseUrl: 'http://192.168.1.5:8090/',
      token: 'ADMIN-TK',
    );

void main() {
  group('AdminApi：请求与鉴权', () {
    test('users：GET /admin/users，Bearer 令牌，解析 items', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(
            200,
            '{"items": [{"id": "d-1", "label": "张总的 iPhone", "enabled": true,'
                ' "status": "active", "role": "admin", "platform": "ios",'
                ' "created": "2027-01-02 10:00", "last_seen": "2027-01-02 10:05",'
                ' "active": true}]}'),
      ]);
      final list = await apiWith(t).users();
      expect(t.lastCall.method, 'GET');
      expect(t.lastCall.url, 'http://192.168.1.5:8090/admin/users');
      expect(t.lastCall.headers['Authorization'], 'Bearer ADMIN-TK');
      expect(list, hasLength(1));
      final d = list.single;
      expect(d.id, 'd-1');
      expect(d.label, '张总的 iPhone');
      expect(d.enabled, isTrue);
      expect(d.isAdmin, isTrue);
      expect(d.isPending, isFalse);
      expect(d.platform, 'ios');
      expect(d.active, isTrue);
      expect(d.lastSeen, '2027-01-02 10:05');
    });

    test('requests：解析 pending 申请（applied / expires / 缺省字段）', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(
            200,
            '{"items": [{"id": "r-1", "label": "", "status": "pending",'
                ' "applied": true, "expires": 600, "role": "pending"}]}'),
      ]);
      final list = await apiWith(t).requests();
      expect(t.lastCall.url, 'http://192.168.1.5:8090/admin/requests');
      final r = list.single;
      expect(r.id, 'r-1');
      expect(r.isPending, isTrue);
      expect(r.applied, isTrue);
      expect(r.expires, 600);
      expect(r.enabled, isFalse);
      expect(r.active, isFalse);
      expect(r.platform, '');
      expect(r.role, 'pending');
    });

    test('createRequest：POST /admin/requests 带 label，解析 code/connect/ttl', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(
            200,
            '{"id": "r-9", "code": "REQ-9", "connect": "llmbutler://connect?code=REQ-9",'
                ' "ttl": 600}'),
      ]);
      final r = await apiWith(t).createRequest('张总的 iPhone');
      expect(t.lastCall.method, 'POST');
      expect(t.lastCall.url, 'http://192.168.1.5:8090/admin/requests');
      expect((t.lastCall.body as Map)['label'], '张总的 iPhone');
      expect(r.id, 'r-9');
      expect(r.code, 'REQ-9');
      expect(r.connect, 'llmbutler://connect?code=REQ-9');
      expect(r.ttl, 600);
    });

    test('approve / reject：POST 到对应动作路径', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(200, '{"ok": true, "status": "active"}'),
        const ApiHttpResponse(200, '{"ok": true, "status": "rejected"}'),
      ]);
      final api = apiWith(t);
      await api.approve('r-1');
      expect(t.lastCall.method, 'POST');
      expect(t.lastCall.url, 'http://192.168.1.5:8090/admin/requests/r-1/approve');
      await api.reject('r-1');
      expect(t.lastCall.url, 'http://192.168.1.5:8090/admin/requests/r-1/reject');
    });

    test('approve 404 → 中文原因「申请不存在或设备尚未扫码提交」', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(404, '{"error": "not found"}'),
      ]);
      await expectLater(
        apiWith(t).approve('r-x'),
        throwsA(isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 404)
            .having((e) => e.message, 'message', '申请不存在或设备尚未扫码提交')),
      );
    });

    test('setEnabled / setRole：POST /admin/users/<id> 体区分字段', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(200, '{"ok": true}'),
        const ApiHttpResponse(200, '{"ok": true}'),
      ]);
      final api = apiWith(t);
      await api.setEnabled('d-1', false);
      expect(t.lastCall.method, 'POST');
      expect(t.lastCall.url, 'http://192.168.1.5:8090/admin/users/d-1');
      expect((t.lastCall.body as Map)['enabled'], isFalse);
      await api.setRole('d-1', 'admin');
      expect((t.lastCall.body as Map)['role'], 'admin');
      expect((t.lastCall.body as Map).containsKey('enabled'), isFalse);
    });

    test('setRole 403 → 透传服务端中文提示', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(403, '{"error": "只有所有者可变更管理员角色"}'),
      ]);
      await expectLater(
        apiWith(t).setRole('d-1', 'admin'),
        throwsA(isA<ApiException>().having(
            (e) => e.message, 'message', '只有所有者可变更管理员角色')),
      );
    });

    test('revoke：DELETE /admin/users/<id>', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(200, '{"ok": true}'),
      ]);
      await apiWith(t).revoke('d-1');
      expect(t.lastCall.method, 'DELETE');
      expect(t.lastCall.url, 'http://192.168.1.5:8090/admin/users/d-1');
      expect(t.lastCall.headers['Authorization'], 'Bearer ADMIN-TK');
    });

    test('kick：按 token_id / request_id 组装请求体并返回 kicked 数', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(200, '{"kicked": 2}'),
        const ApiHttpResponse(200, '{"kicked": 1}'),
      ]);
      final api = apiWith(t);
      expect(await api.kick(tokenId: 'd-1'), 2);
      expect(t.lastCall.url, 'http://192.168.1.5:8090/admin/kick');
      expect((t.lastCall.body as Map)['token_id'], 'd-1');
      expect((t.lastCall.body as Map).containsKey('request_id'), isFalse);
      expect(await api.kick(requestId: 'r-1'), 1);
      expect((t.lastCall.body as Map)['request_id'], 'r-1');
      expect((t.lastCall.body as Map).containsKey('token_id'), isFalse);
    });

    test('status：GET /admin/status 解析为 HostStatus', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(
            200,
            '{"summary": ["一切正常，可以随时使用"], "details": {"model_ready": true,'
                ' "model": "qwen3-32b", "vision": true, "slots": 2, "active": 1,'
                ' "tokens_per_sec": 12.5}, "queue_position": 0,'
                ' "host_id": "h-abc", "host_name": "mbp", "protocol_version": 1}'),
      ]);
      final s = await apiWith(t).status();
      expect(t.lastCall.url, 'http://192.168.1.5:8090/admin/status');
      expect(s, isNotNull);
      expect(s!.summary.first, '一切正常，可以随时使用');
      expect(s.details.modelReady, isTrue);
      expect(s.details.vision, isTrue);
      expect(s.hostId, 'h-abc');
      expect(s.protocolVersion, 1);
    });

    test('me：GET /v1/me 解析设备身份与角色', () async {
      final t = ScriptedTransport([
        const ApiHttpResponse(
            200,
            '{"id": "d-1", "label": "我的手机", "role": "admin", "status": "active",'
                ' "platform": "ios", "host_id": "h-abc", "host_name": "mbp",'
                ' "protocol_version": 1}'),
      ]);
      final me = await apiWith(t).me();
      expect(t.lastCall.url, 'http://192.168.1.5:8090/v1/me');
      expect(me.id, 'd-1');
      expect(me.role, 'admin');
      expect(me.isAdmin, isTrue);
    });
  });
}
