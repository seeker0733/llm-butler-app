/// 首页：状态卡片（双层渐进披露）+ 视觉门禁的拍照/相册入口。
///
/// 结论层常显（一句话中文结论 + 副句），技术指标默认收起、点击展开。
/// 视觉能力未就绪时拍照/相册入口灰化并说明原因。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/admin/admin_api.dart';
import '../../core/admin/admin_controller.dart';
import '../../core/chat/chat_controller.dart';
import '../../core/network/link_monitor.dart';
import '../../core/network/native_http.dart';
import '../../core/network/link_type.dart';
import '../../core/secure/secure_store.dart';
import '../../core/status/connection_controller.dart';
import '../../core/store/session_store.dart';
import '../../core/table/table_controller.dart';
import '../../core/theme/theme_controller.dart';
import '../admin/admin_page.dart';
import '../bind/bind_dialog.dart';
import '../chat/chat_page.dart';
import '../table/table_page.dart';
import '../theme/theme_page.dart';

typedef ChatPageBuilder = Widget Function(
    BuildContext context, ConnectionController controller);

typedef AdminPageBuilder = Widget Function(
    BuildContext context, ConnectionController controller);

typedef TablePageBuilder = Widget Function(
    BuildContext context, ConnectionController controller);

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.controller,
    this.chatPageBuilder,
    this.adminPageBuilder,
    this.tablePageBuilder,
    this.themeController,
  });

  final ConnectionController controller;

  /// 测试注入用：自定义对话页构造；默认装配真实传输与加密会话存储。
  final ChatPageBuilder? chatPageBuilder;

  /// 测试注入用：自定义管理页构造；默认装配真实管理接口。
  final AdminPageBuilder? adminPageBuilder;

  /// 测试注入用：自定义表格页构造；默认装配真实表格控制器。
  final TablePageBuilder? tablePageBuilder;

  /// 主题控制器；为空时按需创建一个（用于独立测试）。
  final ThemeController? themeController;

  void _openChat(BuildContext context) {
    final ep = controller.endpoint;
    if (ep == null) return;
    final page = chatPageBuilder?.call(context, controller) ??
        ChatPage(
          title: '对话 · ${ep.displayName}',
          controller: ChatController(
            transport: AppTransports.chat,
            sessionStore: SessionStore(secure: FlutterSecureStore()),
            baseUrl: ep.primary!.url,
            token: ep.token,
            model: controller.host?.model ?? ep.model ?? 'local',
            endpointKey: ep.key,
          ),
        );
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _openAdmin(BuildContext context) {
    final ep = controller.endpoint;
    if (ep == null) return;
    final page = adminPageBuilder?.call(context, controller) ??
        AdminPage(
          currentKey: ep.key,
          controller: AdminController(
            api: AdminApi(controller.api,
                baseUrl: ep.primary!.url, token: ep.token),
            store: controller.store,
            prober: controller.prober,
          ),
          onSwitchEndpoint: (e) async {
            await controller.switchEndpoint(e);
            if (context.mounted) Navigator.of(context).maybePop();
          },
        );
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _openTable(BuildContext context) {
    final ep = controller.endpoint;
    if (ep == null) return;
    final page = tablePageBuilder?.call(context, controller) ??
        TablePage(
          controller: TableController(
            baseUrl: ep.primary!.url,
            token: ep.token,
            model: controller.host?.model ?? ep.model ?? 'local',
          ),
        );
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _openBind(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => BindDialog(controller: controller),
    );
  }

  void _openTheme(BuildContext context) {
    final tc = themeController ?? (ThemeController()..init());
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ThemePage(controller: tc)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final ep = controller.endpoint;
        return Scaffold(
          appBar: AppBar(
            title: const Text('llm-butler'),
            actions: [
              PopupMenuButton<String>(
                key: const Key('home-more-btn'),
                tooltip: '更多',
                onSelected: (v) {
                  if (v == 'rebind') _openBind(context);
                  if (v == 'unbind') unawaited(controller.unbind());
                  if (v == 'theme') _openTheme(context);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem<String>(
                    key: Key('theme-menu-btn'),
                    value: 'theme',
                    child: Text('外观与主题'),
                  ),
                  if (ep != null) ...const [
                    PopupMenuItem<String>(
                      key: Key('rebind-menu-btn'),
                      value: 'rebind',
                      child: Text('重新绑定主机'),
                    ),
                    PopupMenuItem<String>(
                      key: Key('unbind-menu-btn'),
                      value: 'unbind',
                      child: Text('解绑当前主机'),
                    ),
                  ],
                ],
              ),
              if (ep != null && controller.isAdmin)
                IconButton(
                  key: const Key('admin-open-btn'),
                  tooltip: '管理',
                  icon: const Icon(Icons.admin_panel_settings_outlined),
                  onPressed: () => _openAdmin(context),
                ),
              if (ep != null)
                IconButton(
                  key: const Key('table-open-btn'),
                  tooltip: '表格',
                  icon: const Icon(Icons.table_chart_outlined),
                  onPressed: () => _openTable(context),
                ),
              if (ep != null)
                IconButton(
                  key: const Key('chat-open-btn'),
                  tooltip: '对话',
                  icon: const Icon(Icons.chat_bubble_outline),
                  onPressed: () => _openChat(context),
                ),
            ],
          ),
          body: SafeArea(
            child: ep == null
                ? _UnboundView(controller: controller)
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      StatusCard(
                        controller: controller,
                        onRebind: () => _openBind(context),
                      ),
                      const SizedBox(height: 16),
                      VisionBar(controller: controller),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

class _UnboundView extends StatelessWidget {
  const _UnboundView({required this.controller});

  final ConnectionController controller;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.link_off,
                size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text('尚未绑定主机', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text('绑定部署在自有主机上的 llm-butler 服务后，即可对话与查看状态',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('bind-open-btn'),
              icon: const Icon(Icons.add_link),
              label: const Text('绑定主机'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => BindDialog(controller: controller),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 状态卡片：结论层常显，技术指标点击展开。
class StatusCard extends StatefulWidget {
  const StatusCard({super.key, required this.controller, this.onRebind});

  final ConnectionController controller;
  final VoidCallback? onRebind;

  @override
  State<StatusCard> createState() => _StatusCardState();
}

class _StatusCardState extends State<StatusCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final link = c.link;
    final ep = c.endpoint!;
    final cs = Theme.of(context).colorScheme;

    final dotColor = switch (link.state) {
      LinkState.ok => Colors.green.shade600,
      LinkState.denied => Colors.orange.shade700,
      LinkState.down => cs.error,
      LinkState.unknown => cs.outline,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 头部：主机/实例 + 刷新
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${ep.hostName.isEmpty ? '主机' : ep.hostName} · ${ep.displayName}',
                    style: Theme.of(context).textTheme.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  key: const Key('refresh-btn'),
                  tooltip: '刷新',
                  icon: const Icon(Icons.refresh),
                  onPressed: () => c.refresh(),
                ),
              ],
            ),
            const SizedBox(height: 4),
            // 结论层（第一层）
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Icon(Icons.circle, size: 10, color: dotColor),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.conclusionTitle,
                        key: const Key('conclusion-title'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (c.conclusionDetail != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          c.conclusionDetail!,
                          key: const Key('conclusion-detail'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if ((link.state == LinkState.down || link.state == LinkState.denied) &&
                widget.onRebind != null) ...[
              const SizedBox(height: 2),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('status-rebind-btn'),
                  icon: const Icon(Icons.add_link, size: 18),
                  label: const Text('重新绑定主机'),
                  onPressed: widget.onRebind,
                ),
              ),
            ],
            const SizedBox(height: 8),
            // 视觉能力标记
            _VisionChip(controller: c),
            const SizedBox(height: 4),
            // 技术指标开关（第二层）
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('details-toggle'),
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                label: Text(_expanded ? '收起技术指标' : '展开技术指标'),
              ),
            ),
            if (_expanded) _DetailsBlock(controller: c),
          ],
        ),
      ),
    );
  }
}

class _VisionChip extends StatelessWidget {
  const _VisionChip({required this.controller});

  final ConnectionController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final v = controller.vision;
    final (label, bg, fg) = switch (v) {
      true => ('支持拍照/图片提问', cs.primaryContainer, cs.onPrimaryContainer),
      false => ('仅文字（未启用视觉）', cs.surfaceContainerHighest, cs.onSurfaceVariant),
      null => ('视觉能力检测中', cs.surfaceContainerHighest, cs.onSurfaceVariant),
    };
    return Container(
      key: const Key('vision-chip'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(label,
          style: TextStyle(fontSize: 12, color: fg)),
    );
  }
}

/// 技术指标（第二层，展开后可见）。
class _DetailsBlock extends StatelessWidget {
  const _DetailsBlock({required this.controller});

  final ConnectionController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final link = c.link;
    final ep = c.endpoint!;
    final h = c.host;
    final d = h?.details;

    final rows = <(String, String)>[
      if (h != null && (h.hostName.isNotEmpty || h.hostId.isNotEmpty))
        ('主机', '${h.hostName.isEmpty ? '未命名' : h.hostName}（${h.hostId}）'),
      if (ep.instanceId.isNotEmpty) ('实例', '${ep.displayName}（${ep.instanceId}）'),
      if (link.activeAddress != null || ep.primary != null)
        ('地址', link.activeAddress ?? ep.primary!.url),
      if (link.linkType != null) ('链路', linkTypeLabel(link.linkType!)),
      if (link.rttMs != null) ('延迟', '${link.rttMs!.round()} ms'),
      if (d != null) ('模型', h!.model ?? ep.model ?? '—'),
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
                            ?.copyWith(color: Theme.of(context).colorScheme.outline)),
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

/// 拍照 / 相册入口：视觉能力未就绪时灰化并说明原因。
class VisionBar extends StatelessWidget {
  const VisionBar({super.key, required this.controller});

  final ConnectionController controller;

  @override
  Widget build(BuildContext context) {
    final enabled = controller.visionReady;
    final reason = controller.visionBlockReason;

    void notYet() {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('图片提问将在对话功能接入后开放')),
      );
    }

    // 未连通主机时不展示两个硕大的灰化按钮，只留一行轻提示。
    if (controller.link.state != LinkState.ok) {
      return Text(
        reason ?? '未连接主机，暂不能发图',
        key: const Key('vision-reason'),
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.outline),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('camera-btn'),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('拍照'),
                onPressed: enabled ? notYet : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('album-btn'),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('相册'),
                onPressed: enabled ? notYet : null,
              ),
            ),
          ],
        ),
        if (!enabled && reason != null) ...[
          const SizedBox(height: 8),
          Text(
            reason,
            key: const Key('vision-reason'),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.outline),
          ),
        ],
      ],
    );
  }
}
