/// `/v1/me` 响应解析：设备自查询角色与所在实例。
///
/// App 以 role 判断管理入口显隐（owner/admin 才显示管理面板），
/// 以身份块刷新端点的用途名与主机信息。
library;

import 'dart:convert';

class DeviceIdentity {
  final String id;
  final String label;
  final String role; // device | admin | pending
  final String status;
  final String platform;
  final String hostId;
  final String hostName;
  final String instanceId;
  final String name; // 用途名
  final String? model;
  final int? protocolVersion;

  const DeviceIdentity({
    required this.id,
    required this.label,
    required this.role,
    required this.status,
    required this.platform,
    required this.hostId,
    required this.hostName,
    required this.instanceId,
    required this.name,
    this.model,
    this.protocolVersion,
  });

  bool get isAdmin => role == 'admin';
  bool get isPending => role == 'pending';

  factory DeviceIdentity.fromJson(Map<String, dynamic> j) => DeviceIdentity(
        id: j['id']?.toString() ?? '',
        label: j['label']?.toString() ?? '',
        role: j['role']?.toString() ?? '',
        status: j['status']?.toString() ?? '',
        platform: j['platform']?.toString() ?? '',
        hostId: j['host_id']?.toString() ?? '',
        hostName: j['host_name']?.toString() ?? '',
        instanceId: j['instance_id']?.toString() ?? '',
        name: j['name']?.toString() ?? '',
        model: j['model']?.toString(),
        protocolVersion: j['protocol_version'] is int
            ? j['protocol_version'] as int
            : int.tryParse('${j['protocol_version']}'),
      );

  /// 从 JSON 字符串解析（服务端 200 响应体）。
  static DeviceIdentity parse(String body) {
    final j = jsonDecode(body);
    if (j is! Map<String, dynamic>) {
      throw FormatException('/v1/me 响应格式异常');
    }
    return DeviceIdentity.fromJson(j);
  }
}
