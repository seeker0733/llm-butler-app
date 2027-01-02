/// 连接串解析：`llmbutler://connect?...`
///
/// 两种模式（PROTOCOL.md 定稿 v1）：
/// - 直签令牌模式：`token` 字段携带可用令牌（owner 直签，跳过审批）；
/// - 申请码模式：`mode=request&code=...`，约 10 分钟一次性申请码，
///   设备提交申请后须等待主机所有者批准，批准后一次性领取令牌。
library;

import '../models/endpoint.dart';

class ConnectInfo {
  final String host;
  final int port;
  final String mode; // token | request
  final String token; // 直签模式非空
  final String? code; // 申请码模式非空
  final String hostId;
  final String hostName;
  final String instanceId;
  final String name;
  final String? model;

  const ConnectInfo({
    required this.host,
    required this.port,
    required this.mode,
    required this.token,
    this.code,
    required this.hostId,
    required this.hostName,
    required this.instanceId,
    required this.name,
    this.model,
  });

  String get baseUrl => 'http://$host:$port';

  /// 转为端点（request 模式 token 为空）。
  Endpoint toEndpoint() {
    final addr = EndpointAddress.parse(baseUrl)!;
    return Endpoint(
      key: '$host:$port',
      token: mode == 'token' ? token : '',
      mode: mode,
      code: code,
      hostId: hostId,
      hostName: hostName,
      instanceId: instanceId,
      name: name,
      model: model,
      addresses: [addr],
    );
  }
}

class ConnectStringException implements Exception {
  final String message; // 中文原因，直接面向用户
  ConnectStringException(this.message);
  @override
  String toString() => message;
}

/// 解析连接串。失败抛 [ConnectStringException]，message 为中文。
ConnectInfo parseConnectString(String raw) {
  final s = raw.trim();
  const prefix = 'llmbutler://connect?';
  if (!s.startsWith(prefix)) {
    throw ConnectStringException('不是有效的连接串（应以 llmbutler://connect? 开头）');
  }
  Map<String, String> q;
  try {
    q = Uri.splitQueryString(s.substring(prefix.length));
  } on FormatException {
    throw ConnectStringException('连接串参数无法解析');
  }

  final host = q['host']?.trim() ?? '';
  final portStr = q['port']?.trim() ?? '';
  final port = int.tryParse(portStr);
  if (host.isEmpty || port == null || port <= 0 || port > 65535) {
    throw ConnectStringException('连接串缺少主机地址或端口无效');
  }

  final mode = (q['mode'] ?? 'token').trim();
  if (mode != 'token' && mode != 'request') {
    throw ConnectStringException('不支持的连接模式：$mode');
  }

  final token = q['token']?.trim() ?? '';
  final code = q['code']?.trim();
  if (mode == 'token' && token.isEmpty) {
    throw ConnectStringException('直签连接串缺少令牌');
  }
  if (mode == 'request' && (code == null || code.isEmpty)) {
    throw ConnectStringException('申请码连接串缺少申请码');
  }

  String? field(String k) => q[k]?.trim();
  return ConnectInfo(
    host: host,
    port: port,
    mode: mode,
    token: mode == 'token' ? token : '',
    code: mode == 'request' ? code : null,
    hostId: field('host_id') ?? '',
    hostName: field('host_name') ?? '',
    instanceId: field('instance_id') ?? '',
    name: field('name') ?? '',
    model: field('model'),
  );
}
