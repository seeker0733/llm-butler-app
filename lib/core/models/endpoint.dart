/// 移动端数据模型：端点与地址。
///
/// 对应服务端 `PROTOCOL.md` 定稿 v1 的身份模型：
/// host_id 稳定且不拿 IP 当身份主键；instance_id 为运行与管理单元；
/// name 为用户显式设置的用途名。
library;

import '../network/link_type.dart';

/// 端点的一个可达地址（局域网 / Tailscale / 备用）。
class EndpointAddress {
  final String url; // 如 http://192.168.1.5:8090
  final String? host;
  final int? port;
  final LinkType linkType;

  const EndpointAddress({
    required this.url,
    this.host,
    this.port,
    required this.linkType,
  });

  /// 从 "http://host:port" 解析并自动分类链路类型。
  static EndpointAddress? parse(String raw) {
    final u = raw.trim();
    final m = RegExp(r'^https?://([^/:]+):(\d+)/?$').firstMatch(u);
    if (m == null) return null;
    final host = m.group(1)!;
    final port = int.parse(m.group(2)!);
    return EndpointAddress(
      url: 'http://$host:$port',
      host: host,
      port: port,
      linkType: classifyLink(host),
    );
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        if (host != null) 'host': host,
        if (port != null) 'port': port,
        'linkType': linkType.name,
      };

  factory EndpointAddress.fromJson(Map<String, dynamic> j) => EndpointAddress(
        url: j['url'] as String,
        host: j['host'] as String?,
        port: j['port'] as int?,
        linkType: LinkType.values.byName(j['linkType'] as String? ?? 'other'),
      );

  @override
  bool operator ==(Object other) => other is EndpointAddress && other.url == url;

  @override
  int get hashCode => url.hashCode;

  @override
  String toString() => url;
}

/// 端点：一个已登记的主机实例入口。
class Endpoint {
  /// 稳定键：`host:port`（首个地址）。同一端点多地址共享此键。
  final String key;

  /// 接入层地址（申请码模式下为空，领取后写入）。
  final String token;

  /// 连接模式：token（直签）/ request（申请码，待批准）。
  final String mode;

  /// 申请码（request 模式下保存，供轮询与领取）。
  final String? code;

  final String hostId;
  final String hostName;
  final String instanceId;

  /// 用途名（如「财务」）；未命名为空，展示层回退「默认实例（未命名）」。
  final String name;

  final String? model;
  final List<EndpointAddress> addresses;

  const Endpoint({
    required this.key,
    required this.token,
    required this.mode,
    this.code,
    required this.hostId,
    required this.hostName,
    required this.instanceId,
    required this.name,
    this.model,
    required this.addresses,
  });

  /// 展示名：用途名优先，未命名回退「默认实例（未命名）」。
  String get displayName => name.isNotEmpty ? name : '默认实例（未命名）';

  /// 首选地址（列表首位）。
  EndpointAddress? get primary => addresses.isEmpty ? null : addresses.first;

  Endpoint copyWith({
    String? token,
    String? mode,
    Object? code = _unset,
    String? name,
    String? model,
    List<EndpointAddress>? addresses,
  }) =>
      Endpoint(
        key: key,
        token: token ?? this.token,
        mode: mode ?? this.mode,
        code: code == _unset ? this.code : code as String?,
        hostId: hostId,
        hostName: hostName,
        instanceId: instanceId,
        name: name ?? this.name,
        model: model ?? this.model,
        addresses: addresses ?? this.addresses,
      );

  static const _unset = Object();

  Map<String, dynamic> toJson() => {
        'key': key,
        'token': token,
        'mode': mode,
        if (code != null) 'code': code,
        'hostId': hostId,
        'hostName': hostName,
        'instanceId': instanceId,
        'name': name,
        if (model != null) 'model': model,
        'addresses': addresses.map((a) => a.toJson()).toList(),
      };

  factory Endpoint.fromJson(Map<String, dynamic> j) => Endpoint(
        key: j['key'] as String,
        token: j['token'] as String? ?? '',
        mode: j['mode'] as String? ?? 'token',
        code: j['code'] as String?,
        hostId: j['hostId'] as String? ?? '',
        hostName: j['hostName'] as String? ?? '',
        instanceId: j['instanceId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        model: j['model'] as String?,
        addresses: (j['addresses'] as List<dynamic>? ?? [])
            .map((a) => EndpointAddress.fromJson(a as Map<String, dynamic>))
            .toList(),
      );
}
