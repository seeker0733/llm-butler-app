/// 管理接口客户端（owner/admin 设备令牌调用 `/admin/*`）。
///
/// 权限边界（服务端强约束）：
/// - 管理员（role=admin）可审批、启停、吊销、踢人、查看状态；
/// - 变更管理员角色仅 owner（管理口令）可做，管理员调用将得到 403
///   「只有所有者可变更管理员角色」。
library;

import '../api/api_client.dart';
import '../api/device_identity.dart';
import '../status/host_status.dart';

/// 设备 / 待批准申请条目（`/admin/users`、`/admin/requests` 的 items）。
class AdminDevice {
  final String id;
  final String label;
  final bool enabled;
  final String status; // active | pending | rejected
  final String role; // device | admin | pending
  final String platform;
  final bool applied; // 申请是否已被设备提交（pending 且已扫码）
  final String created;
  final String lastSeen;
  final int? expires;
  final bool active; // 是否有在途请求（占用中）

  const AdminDevice({
    required this.id,
    required this.label,
    required this.enabled,
    required this.status,
    required this.role,
    required this.platform,
    required this.applied,
    required this.created,
    required this.lastSeen,
    this.expires,
    required this.active,
  });

  bool get isPending => status == 'pending';
  bool get isAdmin => role == 'admin';

  factory AdminDevice.fromJson(Map<String, dynamic> j) => AdminDevice(
        id: j['id']?.toString() ?? '',
        label: j['label']?.toString() ?? '',
        enabled: j['enabled'] == true,
        status: j['status']?.toString() ?? 'active',
        role: j['role']?.toString() ?? 'device',
        platform: j['platform']?.toString() ?? '',
        applied: j['applied'] == true,
        created: j['created']?.toString() ?? '',
        lastSeen: j['last_seen']?.toString() ?? '',
        expires: j['expires'] is num ? (j['expires'] as num).toInt() : null,
        active: j['active'] == true,
      );
}

/// 新建申请码返回（`POST /admin/requests`）。
class CreatedRequest {
  final String id;
  final String code;
  final String connect;
  final int ttl;

  const CreatedRequest(
      {required this.id, required this.code, required this.connect, this.ttl = 600});

  factory CreatedRequest.fromJson(Map<String, dynamic> j) => CreatedRequest(
        id: j['id']?.toString() ?? '',
        code: j['code']?.toString() ?? '',
        connect: j['connect']?.toString() ?? '',
        ttl: j['ttl'] is num ? (j['ttl'] as num).toInt() : 600,
      );
}

class AdminApi {
  AdminApi(this.api, {required this.baseUrl, required this.token});

  final ApiClient api;
  final String baseUrl;
  final String token;

  String _u(String path) => '${baseUrl.replaceAll(RegExp(r'/+$'), '')}$path';

  Future<DeviceIdentity> me() async {
    final j = await api.getJson(_u('/v1/me'), bearer: token);
    return DeviceIdentity.fromJson(j);
  }

  Future<List<AdminDevice>> users() async {
    final j = await api.getJson(_u('/admin/users'), bearer: token);
    return _items(j);
  }

  Future<List<AdminDevice>> requests() async {
    final j = await api.getJson(_u('/admin/requests'), bearer: token);
    return _items(j);
  }

  List<AdminDevice> _items(Map<String, dynamic> j) =>
      (j['items'] as List<dynamic>? ?? [])
          .map((e) => AdminDevice.fromJson(e as Map<String, dynamic>))
          .toList();

  Future<CreatedRequest> createRequest(String label) async {
    final j = await api
        .postJson(_u('/admin/requests'), {'label': label}, bearer: token);
    return CreatedRequest.fromJson(j);
  }

  Future<void> approve(String id) async {
    try {
      await api.postJson(_u('/admin/requests/$id/approve'), const {}, bearer: token);
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        throw ApiException(404, '申请不存在或设备尚未扫码提交');
      }
      rethrow;
    }
  }

  Future<void> reject(String id) async {
    await api.postJson(_u('/admin/requests/$id/reject'), const {}, bearer: token);
  }

  Future<void> setEnabled(String id, bool enabled) async {
    await api.postJson(_u('/admin/users/$id'), {'enabled': enabled}, bearer: token);
  }

  Future<void> setRole(String id, String role) async {
    await api.postJson(_u('/admin/users/$id'), {'role': role}, bearer: token);
  }

  Future<void> revoke(String id) async {
    await api.delete(_u('/admin/users/$id'), bearer: token);
  }

  Future<int> kick({String? tokenId, String? requestId}) async {
    final j = await api.postJson(_u('/admin/kick'), {
      'token_id': ?tokenId,
      'request_id': ?requestId,
    }, bearer: token);
    final k = j['kicked'];
    return k is num ? k.toInt() : 0;
  }

  Future<HostStatus?> status() async {
    final j = await api.getJson(_u('/admin/status'), bearer: token);
    return HostStatus.tryParse(j);
  }
}
