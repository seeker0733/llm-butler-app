/// 主机技术指标明细块：首页与顶栏状态面板共用。
library;

import 'package:material_ui/material_ui.dart';

import '../../core/network/link_type.dart';
import '../../core/status/connection_controller.dart';

class DetailsBlock extends StatelessWidget {
  const DetailsBlock({super.key, required this.controller});

  final ConnectionController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final link = c.link;
    final ep = c.endpoint;
    final h = c.host;
    final d = h?.details;

    final rows = <(String, String)>[
      if (h != null && (h.hostName.isNotEmpty || h.hostId.isNotEmpty))
        ('主机', '${h.hostName.isEmpty ? '未命名' : h.hostName}（${h.hostId}）'),
      if (ep != null && ep.instanceId.isNotEmpty)
        ('实例', '${ep.displayName}（${ep.instanceId}）'),
      if (link.activeAddress != null || (ep != null && ep.primary != null))
        ('地址', link.activeAddress ?? ep!.primary!.url),
      if (link.linkType != null) ('链路', linkTypeLabel(link.linkType!)),
      if (link.rttMs != null) ('延迟', '${link.rttMs!.round()} ms'),
      if (d != null) ('模型', h!.model ?? ep?.model ?? '—'),
      if (d != null) ('模型就绪', d.modelReady ? '是' : '否'),
      if (d != null)
        ('视觉',
            d.vision == null ? '未知' : (d.vision! ? '已启用' : '未启用')),
      if (d?.context != null) ('上下文', '${d!.context}'),
      if (d?.slots != null) ('槽位', '${d!.active}/${d.slots}'),
      if (h != null) ('排队位次', '${h.queuePosition}'),
      if (d?.tokensPerSec != null)
        ('生成速度', '${d!.tokensPerSec!.toStringAsFixed(1)} tok/s'),
      if (h?.protocolVersion != null) ('协议版本', 'v${h!.protocolVersion}'),
      if (link.lastOkAt != null)
        (
          '上次正常',
          '${link.lastOkAt!.hour.toString().padLeft(2, '0')}:${link.lastOkAt!.minute.toString().padLeft(2, '0')}:${link.lastOkAt!.second.toString().padLeft(2, '0')}'
        ),
      if (link.lastError != null) ('最近错误', link.lastError!),
    ];

    return Container(
      key: const Key('details-block'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rows.isEmpty)
            Text('暂无技术指标（尚未连通主机）',
                style: Theme.of(context).textTheme.bodySmall),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 76,
                    child: Text(r.$1,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(
                                color: Theme.of(context).colorScheme.outline)),
                  ),
                  Expanded(
                    child: Text(r.$2,
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
