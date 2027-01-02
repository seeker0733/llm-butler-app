import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/admin/admin_api.dart';
import 'package:llm_butler_app/core/admin/admin_controller.dart';
import 'package:llm_butler_app/core/api/api_client.dart';
import 'package:llm_butler_app/core/api/device_identity.dart';
import 'package:llm_butler_app/core/models/endpoint.dart';
import 'package:llm_butler_app/core/network/endpoint_store.dart';
import 'package:llm_butler_app/core/network/prober.dart';
import 'package:llm_butler_app/core/secure/secure_store.dart';
import 'package:llm_butler_app/core/secure/token_vault.dart';
import 'package:llm_butler_app/core/status/host_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'prober_test.dart' show FakeTransport;

/// 假管理接口：记录调用、可预置结果与错误。
class FakeAdminApi implements AdminApi {
  @override
  ApiClient get api => throw UnimplementedError();
  @override
  String get baseUrl => 'http://192.168.1.5:8090';
  @override
  String get token => 'ADMIN-TK';

  List<AdminDevice> usersResult = [];
  List<AdminDevice> requestsResult = [];
  HostStatus? statusResult;
  CreatedRequest? createdResult;
  int kickedResult = 0;

  ApiException? error;
  String? errorMethod;

  final calls = <String>[];
  final args = <String, Object?>{};

  void _maybeThrow(String method) {
    if (error != null && (errorMethod == null || errorMethod == method)) {
      throw error!;
    }
  }

  @override
  Future<DeviceIdentity> me() async {
    calls.add('me');
    _maybeThrow('me');
    return DeviceIdentity.fromJson(const {
      'id': 'd-1',
      'role': 'admin',
      'status': 'active',
      'host_id': 'h-abc',
      'host_name': 'mbp',
    });
  }

  @override
  Future<List<AdminDevice>> users() async {
    calls.add('users');
    _maybeThrow('users');
    return usersResult;
  }

  @override
  Future<List<AdminDevice>> requests() async {
    calls.add('requests');
    _maybeThrow('requests');
    return requestsResult;
  }

  @override
  Future<CreatedRequest> createRequest(String label) async {
    calls.add('createRequest');
    args['label'] = label;
    _maybeThrow('createRequest');
    return createdResult ??
        const CreatedRequest(id: 'r-9', code: 'REQ-9', connect: 'llmbutler://connect?code=REQ-9');
  }

  @override
  Future<void> approve(String id) async {
    calls.add('approve');
    args['approve'] = id;
    _maybeThrow('approve');
  }

  @override
  Future<void> reject(String id) async {
    calls.add('reject');
    args['reject'] = id;
    _maybeThrow('reject');
  }

  @override
  Future<void> setEnabled(String id, bool enabled) async {
    calls.add('setEnabled');
    args['setEnabled'] = '$id:$enabled';
    _maybeThrow('setEnabled');
  }

  @override
  Future<void> setRole(String id, String role) async {
    calls.add('setRole');
    args['setRole'] = '$id:$role';
    _maybeThrow('setRole');
  }

  @override
  Future<void> revoke(String id) async {
    calls.add('revoke');
    args['revoke'] = id;
    _maybeThrow('revoke');
  }

  @override
  Future<int> kick({String? tokenId, String? requestId}) async {
    calls.add('kick');
    args['kick'] = '${tokenId ?? ''}|${requestId ?? ''}';
    _maybeThrow('kick');
    return kickedResult;
  }

  @override
  Future<HostStatus?> status() async {
    calls.add('status');
    _maybeThrow('status');
    return statusResult;
  }
}

AdminDevice dev(
  String id, {
  String label = '',
  bool enabled = true,
  String status = 'active',
  String role = 'device',
  bool applied = false,
  bool active = false,
  String platform = 'ios',
}) =>
    AdminDevice(
      id: id,
      label: label,
      enabled: enabled,
      status: status,
      role: role,
      platform: platform,
      applied: applied,
      created: '2027-01-02 10:00',
      lastSeen: '2027-01-02 10:05',
      active: active,
    );

Endpoint mkEp(String host, int port,
        {required String hostId,
        required String hostName,
        String instanceId = 'i-1',
        String name = ''}) =>
    Endpoint(
      key: '$host:$port',
      token: 'tk-$port',
      mode: 'token',
      hostId: hostId,
      hostName: hostName,
      instanceId: instanceId,
      name: name,
      addresses: [EndpointAddress.parse('http://$host:$port')!],
    );

Map<String, dynamic> payload({
  required String hostId,
  required String hostName,
  bool vision = true,
  bool modelReady = true,
}) =>
    {
      'summary': [modelReady ? '一切正常，可以随时使用' : '主机模型未就绪'],
      'details': {
        'model_ready': modelReady,
        'model': 'qwen3-32b',
        'vision': modelReady ? vision : null,
      },
      'host_id': hostId,
      'host_name': hostName,
      'protocol_version': 1,
    };

ProbeResult okRes(Map<String, dynamic> p, String addr) => ProbeResult(
      outcome: ProbeOutcome.ok,
      statusCode: 200,
      rttMs: 20.0,
      address: addr,
      payload: p,
    );

Future<EndpointStore> storeWith(List<Endpoint> eps) async {
  SharedPreferences.setMockInitialValues({});
  final store = EndpointStore(vault: TokenVault(MemorySecureStore()));
  for (final e in eps) {
    await store.put(e);
  }
  return store;
}

void main() {
  group('AdminController：load 与多主机聚合', () {
    test('加载设备/待审批/主机状态，并按 hostId 分组、组内列实例', () async {
      final e1 = mkEp('192.168.1.5', 8090,
          hostId: 'h1', hostName: 'mbp', instanceId: 'i-1', name: '财务');
      final e2 = mkEp('192.168.1.5', 8091,
          hostId: 'h1', hostName: 'mbp', instanceId: 'i-2', name: '代码');
      final e3 = mkEp('10.0.0.8', 8090, hostId: 'h2', hostName: '办公室');
      final store = await storeWith([e1, e2, e3]);

      final api = FakeAdminApi()
        ..usersResult = [
          dev('d-1', label: '张总的 iPhone', role: 'admin', active: true),
        ]
        ..requestsResult = [
          dev('r-1', label: '待批准设备', status: 'pending', applied: true, role: 'pending'),
        ]
        ..statusResult = HostStatus.tryParse(payload(hostId: 'h1', hostName: 'mbp'));

      final prober = Prober(
        transport: FakeTransport([
          okRes(payload(hostId: 'h1', hostName: 'mbp', vision: true),
              'http://192.168.1.5:8090'),
          okRes(payload(hostId: 'h1', hostName: 'mbp', vision: false),
              'http://192.168.1.5:8091'),
          const ProbeResult(outcome: ProbeOutcome.unreachable, error: '连接超时'),
        ]),
      );

      final c = AdminController(api: api, store: store, prober: prober);
      await c.load();

      expect(c.loaded, isTrue);
      expect(c.loading, isFalse);
      expect(c.error, isNull);
      expect(c.devices, hasLength(1));
      expect(c.requests, hasLength(1));
      expect(c.hostStatus!.details.vision, isTrue);
      expect(api.calls, ['users', 'requests', 'status']);

      expect(c.overview, hasLength(2));
      final g1 = c.overview.firstWhere((g) => g.hostId == 'h1');
      expect(g1.hostName, 'mbp');
      expect(g1.instances, hasLength(2));
      expect(g1.instances.map((i) => i.displayName).toSet(), {'财务', '代码'});
      final fin = g1.instances.firstWhere((i) => i.displayName == '财务');
      expect(fin.online, isTrue);
      expect(fin.vision, isTrue);
      expect(fin.modelReady, isTrue);
      final code = g1.instances.firstWhere((i) => i.displayName == '代码');
      expect(code.vision, isFalse);

      final g2 = c.overview.firstWhere((g) => g.hostId == 'h2');
      expect(g2.hostName, '办公室');
      final unnamed = g2.instances.single;
      expect(unnamed.displayName, '默认实例（未命名）');
      expect(unnamed.online, isFalse);
      expect(unnamed.vision, isNull);
      expect(unnamed.modelReady, isFalse);
    });

    test('load 失败：保留中文错误、loaded 保持 false', () async {
      final store = await storeWith([]);
      final api = FakeAdminApi()
        ..error = ApiException(403, '仅管理员可访问')
        ..errorMethod = 'users';
      final c = AdminController(
        api: api,
        store: store,
        prober: Prober(transport: FakeTransport([const ProbeResult(outcome: ProbeOutcome.unreachable)])),
      );
      await c.load();
      expect(c.error, '仅管理员可访问');
      expect(c.loaded, isFalse);
      expect(c.loading, isFalse);
    });

    test('端点无 hostId 时回退以 hostName 分组', () async {
      final e = mkEp('192.168.1.9', 8090, hostId: '', hostName: '备用机', name: '测试');
      final store = await storeWith([e]);
      final api = FakeAdminApi();
      final c = AdminController(
        api: api,
        store: store,
        prober: Prober(
            transport: FakeTransport([
          okRes(payload(hostId: '', hostName: '备用机'), 'http://192.168.1.9:8090'),
        ])),
      );
      await c.load();
      expect(c.overview.single.hostId, 'host-备用机');
      expect(c.overview.single.hostName, '备用机');
    });
  });

  group('AdminController：操作后重载与错误处理', () {
    test('approve / reject：调用接口并重载', () async {
      final store = await storeWith([]);
      final api = FakeAdminApi();
      final c = AdminController(
        api: api,
        store: store,
        prober: Prober(transport: FakeTransport([const ProbeResult(outcome: ProbeOutcome.unreachable)])),
      );
      expect(await c.approve('r-1'), isTrue);
      expect(api.args['approve'], 'r-1');
      expect(api.calls.where((m) => m == 'users').length, 1);
      expect(await c.reject('r-2'), isTrue);
      expect(api.args['reject'], 'r-2');
      expect(api.calls.where((m) => m == 'users').length, 2);
    });

    test('setEnabled / kick 参数正确传递', () async {
      final store = await storeWith([]);
      final api = FakeAdminApi()..kickedResult = 1;
      final c = AdminController(
        api: api,
        store: store,
        prober: Prober(transport: FakeTransport([const ProbeResult(outcome: ProbeOutcome.unreachable)])),
      );
      expect(await c.setEnabled('d-1', false), isTrue);
      expect(api.args['setEnabled'], 'd-1:false');
      expect(await c.kick('d-1'), isTrue);
      expect(api.args['kick'], 'd-1|');
    });

    test('setRole 403：返回 false、保留服务端中文提示', () async {
      final store = await storeWith([]);
      final api = FakeAdminApi()
        ..error = ApiException(403, '只有所有者可变更管理员角色')
        ..errorMethod = 'setRole';
      final c = AdminController(
        api: api,
        store: store,
        prober: Prober(transport: FakeTransport([const ProbeResult(outcome: ProbeOutcome.unreachable)])),
      );
      expect(await c.setRole('d-1', 'admin'), isFalse);
      expect(c.error, '只有所有者可变更管理员角色');
      expect(c.loading, isFalse);
    });

    test('revoke：成功返回 true 并重载', () async {
      final store = await storeWith([]);
      final api = FakeAdminApi();
      final c = AdminController(
        api: api,
        store: store,
        prober: Prober(transport: FakeTransport([const ProbeResult(outcome: ProbeOutcome.unreachable)])),
      );
      expect(await c.revoke('d-1'), isTrue);
      expect(api.args['revoke'], 'd-1');
      expect(api.calls.where((m) => m == 'users').length, 1);
    });

    test('createRequest：成功返回申请码并重载；失败返回 null 并给出错误', () async {
      final store = await storeWith([]);
      final api = FakeAdminApi();
      final c = AdminController(
        api: api,
        store: store,
        prober: Prober(transport: FakeTransport([const ProbeResult(outcome: ProbeOutcome.unreachable)])),
      );
      final r = await c.createRequest('张总的 iPhone');
      expect(r, isNotNull);
      expect(r!.code, 'REQ-9');
      expect(api.args['label'], '张总的 iPhone');
      expect(api.calls.where((m) => m == 'users').length, 1);

      api
        ..error = ApiException(500, '生成失败')
        ..errorMethod = 'createRequest';
      final failed = await c.createRequest('x');
      expect(failed, isNull);
      expect(c.error, '生成失败');
    });

    test('clearError：清空错误并通知监听者', () async {
      final store = await storeWith([]);
      final api = FakeAdminApi()
        ..error = ApiException(403, '仅管理员可访问')
        ..errorMethod = 'users';
      final c = AdminController(
        api: api,
        store: store,
        prober: Prober(transport: FakeTransport([const ProbeResult(outcome: ProbeOutcome.unreachable)])),
      );
      await c.load();
      expect(c.error, isNotNull);
      var notified = 0;
      c.addListener(() => notified++);
      c.clearError();
      expect(c.error, isNull);
      expect(notified, 1);
      c.clearError();
      expect(notified, 1);
    });
  });
}
