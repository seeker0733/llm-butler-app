/// 链路类型：按主机地址特征自动分类。
///
/// - [tailscale]：100.64.0.0/10（Tailscale 保留网段）
/// - [lan]：RFC1918 私网（10/8、172.16/12、192.168/16）
/// - [other]：公网地址、域名或无法识别
enum LinkType { lan, tailscale, other }

LinkType classifyLink(String host) {
  final h = host.trim();
  // IPv4 粗解析
  final parts = h.split('.');
  if (parts.length == 4 && parts.every((p) => int.tryParse(p) != null)) {
    final o = parts.map(int.parse).toList();
    if (o[0] == 100 && o[1] >= 64 && o[1] <= 127) return LinkType.tailscale;
    if (o[0] == 10) return LinkType.lan;
    if (o[0] == 192 && o[1] == 168) return LinkType.lan;
    if (o[0] == 172 && o[1] >= 16 && o[1] <= 31) return LinkType.lan;
    if (o[0] == 127) return LinkType.lan; // 本机回环按局域网语义
    return LinkType.other;
  }
  // localhost 视为本机直连（局域网语义）
  if (h == 'localhost' || h == '127.0.0.1') return LinkType.lan;
  return LinkType.other;
}

/// 链路的中文标签（结论层展示用）。
String linkTypeLabel(LinkType t) => switch (t) {
      LinkType.lan => '局域网',
      LinkType.tailscale => 'Tailscale',
      LinkType.other => '备用链路',
    };
