/// 管理页（仅 owner/admin 可见入口）：概览（主机状态 + 多主机聚合）、
/// 待审批（批准/拒绝/生成申请码）、设备（启停/角色/吊销/踢出）。
///
/// 权限边界由服务端强制：角色变更仅 owner 可做，管理员调用将收到 403
/// 「只有所有者可变更管理员角色」，页面原样提示。
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/admin/admin_api.dart';
import '../../core/admin/admin_controller.dart';
import '../../core/models/endpoint.dart';
import '../../core/status/host_status.dart';

class AdminPage extends StatefulWidget {
  const AdminPage({
    super.key,
    required this.controller,
    required this.currentKey,
    this.onSwitchEndpoint,
  });

  final AdminController controller;

  /// 当前已绑定的端点 key（聚合视图中标出「当前」并隐藏切换）。
  final String currentKey;
  final Future<void> Function(Endpoint ep)? onSwitchEndpoint;

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.load());
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('管理'),
          actions: [
            IconButton(
              key: const Key('admin-refresh'),
              tooltip: '刷新',
              icon: const Icon(Icons.refresh),
              onPressed: () => unawaited(widget.controller.load()),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(key: Key('tab-overview'), text: '概览'),
              Tab(key: Key('tab-requests'), text: '待审批'),
              Tab(key: Key('tab-devices'), text: '设备'),
            ],
          ),
        ),
        body: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final c = widget.controller;
            return Column(
              children: [
                if (c.error != null)
                  Container(
                    key: const Key('admin-error'),
                    width: double.infinity,
                    color: Theme.of(context).colorScheme.errorContainer,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(c.error!,
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onErrorContainer)),
                        ),
                        IconButton(
                          key: const Key('admin-error-close'),
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: c.clearError,
                        ),
                      ],
                    ),
                  ),
                if (c.loading && !c.loaded)
                  const Expanded(
                      child: Center(child: CircularProgressIndicator()))
                else
                  Expanded(
                    child: TabBarView(
                      children: [
                        _OverviewTab(controller: c, page: widget),
                        _RequestsTab(controller: c),
                        _DevicesTab(controller: c),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 概览：主机状态详情 + 多主机聚合（按主机分组、组内列实例）
// ---------------------------------------------------------------------------

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({required this.controller, required this.page});

  final AdminController controller;
  final AdminPage page;

  @override
  Widget build(BuildContext context) {
    final hs = controller.hostStatus;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (hs != null) _HostStatusCard(status: hs),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Text('全部主机与实例',
              style: Theme.of(context).textTheme.titleSmall),
        ),
        if (controller.overview.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('尚未绑定其他主机实例',
                style: Theme.of(context).textTheme.bodySmall),
          ),
        for (final g in controller.overview)
          Card(
            key: Key('host-group-${g.hostId}'),
            margin: const EdgeInsets.symmetric(vertical: 6),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.dns_outlined,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('${g.hostName}（${g.hostId}）',
                            style: Theme.of(context).textTheme.titleSmall),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (final inst in g.instances)
                    _InstanceRow(inst: inst, page: page),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _HostStatusCard extends StatelessWidget {
  const _HostStatusCard({required this.status});

  final HostStatus status;

  @override
  Widget build(BuildContext context) {
    final d = status.details;
    final rows = <(String, String)>[
      ('模型', status.model ?? '—'),
      ('模型就绪', d.modelReady ? '是' : '否'),
      ('视觉', d.vision == null ? '未知' : (d.vision! ? '已启用' : '未启用')),
      if (d.context != null) ('上下文', '${d.context}'),
      if (d.slots != null) ('槽位', '${d.active}/${d.slots}'),
      ('排队位次', '${status.queuePosition}'),
      if (d.tokensPerSec != null)
        ('生成速度', '${d.tokensPerSec!.toStringAsFixed(1)} tok/s'),
      if (status.protocolVersion != null) ('协议版本', 'v${status.protocolVersion}'),
    ];
    return Card(
      key: const Key('host-status-card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('主机状态详情',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            for (final s in status.summary)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Text('· $s',
                    style: Theme.of(context).textTheme.bodyMedium),
              ),
            const Divider(height: 16),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Row(
                  children: [
                    SizedBox(
                      width: 76,
                      child: Text(r.$1,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outline)),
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
      ),
    );
  }
}

class _InstanceRow extends StatelessWidget {
  const _InstanceRow({required this.inst, required this.page});

  final InstanceOverview inst;
  final AdminPage page;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final v = inst.vision;
    final (capLabel, capBg) = switch (v) {
      true => ('支持发图', cs.primaryContainer),
      false => ('仅文字', cs.surfaceContainerHighest),
      null => ('能力未知', cs.surfaceContainerHighest),
    };
    final stateText = !inst.online
        ? '离线'
        : (inst.modelReady ? '在线' : '模型未就绪');
    final isCurrent = inst.endpoint.key == page.currentKey;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(inst.displayName,
                          style: Theme.of(context).textTheme.bodyMedium,
                          overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                          color: capBg,
                          borderRadius: BorderRadius.circular(8)),
                      child: Text(capLabel,
                          style: const TextStyle(fontSize: 11)),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: 6),
                      Text('当前',
                          style: TextStyle(
                              fontSize: 11, color: cs.primary)),
                    ],
                  ],
                ),
                Text(
                  inst.online
                      ? '$stateText · ${inst.endpoint.primary?.url ?? ''}'
                      : stateText,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.outline),
                ),
              ],
            ),
          ),
          if (!isCurrent && inst.online && page.onSwitchEndpoint != null)
            TextButton(
              key: Key('switch-${inst.endpoint.key}'),
              onPressed: () => page.onSwitchEndpoint!(inst.endpoint),
              child: const Text('切换'),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 待审批：生成申请码、批准/拒绝
// ---------------------------------------------------------------------------

class _RequestsTab extends StatelessWidget {
  const _RequestsTab({required this.controller});

  final AdminController controller;

  Future<void> _createRequest(BuildContext context) async {
    final input = TextEditingController();
    final label = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('生成申请码'),
        content: TextField(
          key: const Key('req-label-input'),
          controller: input,
          decoration: const InputDecoration(
            labelText: '备注（如：张总的 iPhone）',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消')),
          FilledButton(
            key: const Key('req-create-confirm'),
            onPressed: () => Navigator.of(ctx).pop(input.text.trim()),
            child: const Text('生成'),
          ),
        ],
      ),
    );
    if (label == null) return;
    final created = await controller.createRequest(label.isEmpty ? '待批准设备' : label);
    if (created == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('申请码已生成'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('10 分钟内有效，设备扫码提交后需在此批准。连接串：',
                style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 8),
            SelectableText(created.connect,
                key: const Key('created-connect'),
                style: const TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('created-copy'),
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: created.connect)));
              ScaffoldMessenger.of(ctx)
                  .showSnackBar(const SnackBar(content: Text('已复制连接串')));
            },
            child: const Text('复制'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('完成'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            FilledButton.icon(
              key: const Key('create-request-btn'),
              onPressed: () => _createRequest(context),
              icon: const Icon(Icons.qr_code_2),
              label: const Text('生成申请码'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (controller.requests.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('暂无待批准申请',
                style: Theme.of(context).textTheme.bodySmall),
          ),
        for (final r in controller.requests)
          Card(
            key: Key('request-${r.id}'),
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.label.isEmpty ? '未命名设备' : r.label,
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    r.applied
                        ? '设备已扫码提交，等待批准${r.platform.isEmpty ? '' : '（${r.platform}）'}'
                        : '等待设备扫码提交',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        key: Key('reject-${r.id}'),
                        onPressed: () => unawaited(controller.reject(r.id)),
                        child: const Text('拒绝'),
                      ),
                      const SizedBox(width: 4),
                      FilledButton(
                        key: Key('approve-${r.id}'),
                        onPressed: r.applied
                            ? () => unawaited(controller.approve(r.id))
                            : null,
                        child: const Text('批准'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 设备：启停、角色、吊销、踢出
// ---------------------------------------------------------------------------

class _DevicesTab extends StatelessWidget {
  const _DevicesTab({required this.controller});

  final AdminController controller;

  Future<void> _confirmRevoke(BuildContext context, AdminDevice d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('吊销设备'),
        content: Text('确认吊销「${d.label.isEmpty ? d.id : d.label}」？吊销后该设备需重新绑定。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          FilledButton(
            key: const Key('revoke-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('吊销'),
          ),
        ],
      ),
    );
    if (ok == true) {
      unawaited(controller.revoke(d.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = controller.devices.where((d) => !d.isPending).toList();
    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text('暂无已批准设备',
            style: Theme.of(context).textTheme.bodySmall),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: list.length,
      itemBuilder: (context, i) {
        final d = list[i];
        final cs = Theme.of(context).colorScheme;
        return Card(
          key: Key('device-${d.id}'),
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(d.label.isEmpty ? d.id : d.label,
                          style: Theme.of(context).textTheme.titleSmall,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (d.isAdmin)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Text('管理员',
                            style: TextStyle(fontSize: 11, color: cs.primary)),
                      ),
                    if (d.active)
                      Text('使用中',
                          key: Key('inflight-${d.id}'),
                          style: TextStyle(fontSize: 11, color: cs.tertiary)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${d.enabled ? '已启用' : '已停用'}'
                  '${d.platform.isEmpty ? '' : ' · ${d.platform}'}'
                  '${d.lastSeen.isEmpty ? '' : ' · 最近 ${d.lastSeen}'}',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.outline),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 2,
                  children: [
                    TextButton(
                      key: Key('toggle-${d.id}'),
                      onPressed: () => unawaited(
                          controller.setEnabled(d.id, !d.enabled)),
                      child: Text(d.enabled ? '停用' : '启用'),
                    ),
                    if (d.active)
                      TextButton(
                        key: Key('kick-${d.id}'),
                        onPressed: () => unawaited(controller.kick(d.id)),
                        child: const Text('踢出'),
                      ),
                    TextButton(
                      key: Key('role-${d.id}'),
                      onPressed: () => unawaited(
                          controller.setRole(d.id, d.isAdmin ? 'device' : 'admin')),
                      child: Text(d.isAdmin ? '撤销管理员' : '设为管理员'),
                    ),
                    TextButton(
                      key: Key('revoke-${d.id}'),
                      onPressed: () => _confirmRevoke(context, d),
                      child: const Text('吊销'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
