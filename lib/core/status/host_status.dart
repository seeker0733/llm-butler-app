/// `/v1/status` 响应解析：中文结论层 + 技术指标层 + 身份块。
///
/// 服务端 `host_status()` 返回：
/// `{summary: [中文结论...], details: {model_ready, vision, model, context, ...},
///   queue_position, host_id, host_name, instance_id, name, protocol_version}`
library;

class HostDetails {
  final bool modelReady;

  /// true=支持视觉 / false=未启用 / null=未知（模型未就绪时无法探测）
  final bool? vision;
  final String? model;
  final int? context;
  final int? slots;
  final int active;
  final int queued;
  final double? tokensPerSec;
  final double? cacheGb;
  final String? upstream;

  const HostDetails({
    required this.modelReady,
    this.vision,
    this.model,
    this.context,
    this.slots,
    this.active = 0,
    this.queued = 0,
    this.tokensPerSec,
    this.cacheGb,
    this.upstream,
  });

  factory HostDetails.fromJson(Map<String, dynamic> d) => HostDetails(
        modelReady: d['model_ready'] == true,
        vision: d['vision'] is bool ? d['vision'] as bool : null,
        model: d['model']?.toString(),
        context: d['context'] is num ? (d['context'] as num).toInt() : null,
        slots: d['slots'] is num ? (d['slots'] as num).toInt() : null,
        active: d['active'] is num ? (d['active'] as num).toInt() : 0,
        queued: d['queued'] is num ? (d['queued'] as num).toInt() : 0,
        tokensPerSec:
            d['tokens_per_sec'] is num ? (d['tokens_per_sec'] as num).toDouble() : null,
        cacheGb: d['cache_gb'] is num ? (d['cache_gb'] as num).toDouble() : null,
        upstream: d['upstream']?.toString(),
      );
}

class HostStatus {
  final List<String> summary; // 中文结论数组（第 1 条为主结论）
  final HostDetails details;
  final int queuePosition;
  final String hostId;
  final String hostName;
  final String instanceId;
  final String name;
  final String? model;
  final int? protocolVersion;

  const HostStatus({
    required this.summary,
    required this.details,
    this.queuePosition = 0,
    this.hostId = '',
    this.hostName = '',
    this.instanceId = '',
    this.name = '',
    this.model,
    this.protocolVersion,
  });

  /// 解析 `/v1/status` 载荷；载荷为空或结构不符返回 null（不抛异常）。
  static HostStatus? tryParse(Map<String, dynamic>? p) {
    if (p == null) return null;
    final rawSummary = p['summary'];
    final summary = <String>[];
    if (rawSummary is List) {
      for (final s in rawSummary) {
        summary.add('$s');
      }
    } else if (rawSummary is String && rawSummary.isNotEmpty) {
      summary.add(rawSummary);
    }
    final d = p['details'];
    final details = d is Map<String, dynamic>
        ? HostDetails.fromJson(d)
        : const HostDetails(modelReady: false);
    return HostStatus(
      summary: summary,
      details: details,
      queuePosition:
          p['queue_position'] is num ? (p['queue_position'] as num).toInt() : 0,
      hostId: p['host_id']?.toString() ?? '',
      hostName: p['host_name']?.toString() ?? '',
      instanceId: p['instance_id']?.toString() ?? '',
      name: p['name']?.toString() ?? '',
      model: details.model ?? p['model']?.toString(),
      protocolVersion: p['protocol_version'] is num
          ? (p['protocol_version'] as num).toInt()
          : null,
    );
  }
}
