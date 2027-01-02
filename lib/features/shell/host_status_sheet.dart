/// 顶栏状态点弹出的「主机状态」面板：按需查看结论与技术指标。
///
/// 主机信息不再是首屏主体；未绑定时只给一个清晰的绑定入口。
library;

import 'package:material_ui/material_ui.dart';

import '../../core/network/link_monitor.dart';
import '../../core/network/link_type.dart';
import '../../core/status/connection_controller.dart';
import '../../core/theme/theme_controller.dart';
import '../bind/bind_dialog.dart';
import '../home/details_block.dart';
import '../theme/theme_page.dart';

Color statusDotColor(BuildContext context, ConnectionController c) {
  final cs = Theme.of(context).colorScheme;
  return switch (c.link.state) {
    LinkState.ok => cs.primary,
    LinkState.denied => cs.error,
    LinkState.down || LinkState.unknown => cs.outline,
  };
}

Future<void> showHostStatusSheet(
  BuildContext context, {
  required ConnectionController controller,
  ThemeController? themeController,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => HostStatusSheet(
      controller: controller,
      themeController: themeController,
    ),
  );
}

class HostStatusSheet extends StatelessWidget {
  const HostStatusSheet({
    super.key,
    required this.controller,
    this.themeController,
  });

  final ConnectionController controller;
  final ThemeController? themeController;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = controller;
    final ep = c.endpoint;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('主机状态',
                      style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  IconButton(
                    key: const Key('status-close-btn'),
                    tooltip: '关闭',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (ep == null) ...[
                Text('尚未绑定主机',
                    style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: 4),
                Text('绑定后可在本机与手机之间私有访问',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        key: const Key('status-bind-btn'),
                        onPressed: () {
                          Navigator.of(context).maybePop();
                          showDialog<void>(
                            context: context,
                            builder: (_) => BindDialog(controller: c),
                          );
                        },
                        child: const Text('绑定主机'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: const Key('status-theme-btn'),
                      onPressed: () => _openTheme(context),
                      child: const Text('外观与主题'),
                    ),
                  ],
                ),
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      margin: const EdgeInsets.only(top: 7),
                      decoration: BoxDecoration(
                        color: statusDotColor(context, c),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.conclusionTitle,
                              key: const Key('status-conclusion'),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyLarge
                                  ?.copyWith(fontWeight: FontWeight.w600)),
                          if (c.conclusionDetail != null) ...[
                            const SizedBox(height: 3),
                            Text(c.conclusionDetail!,
                                style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(left: 18),
                  child: Text(
                    [
                      ep.displayName,
                      if (c.link.linkType != null)
                        linkTypeLabel(c.link.linkType!),
                      if (c.link.rttMs != null)
                        '${c.link.rttMs!.round()} ms',
                    ].join(' · '),
                    style: TextStyle(fontSize: 11.5, color: cs.outline),
                  ),
                ),
                const SizedBox(height: 12),
                _ExpandableDetails(controller: c),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('status-refresh-btn'),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('刷新'),
                      onPressed: () => c.refresh(),
                    ),
                    OutlinedButton.icon(
                      key: const Key('status-rebind-btn'),
                      icon: const Icon(Icons.swap_horiz, size: 16),
                      label: const Text('重新绑定'),
                      onPressed: () {
                        Navigator.of(context).maybePop();
                        showDialog<void>(
                          context: context,
                          builder: (_) => BindDialog(controller: c),
                        );
                      },
                    ),
                    OutlinedButton.icon(
                      key: const Key('status-theme-btn'),
                      icon: const Icon(Icons.palette_outlined, size: 16),
                      label: const Text('外观与主题'),
                      onPressed: () => _openTheme(context),
                    ),
                    TextButton(
                      key: const Key('status-unbind-btn'),
                      onPressed: () {
                        c.unbind();
                        Navigator.of(context).maybePop();
                      },
                      child: Text('解绑',
                          style: TextStyle(fontSize: 12, color: cs.outline)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _openTheme(BuildContext context) {
    Navigator.of(context).maybePop();
    final tc = themeController ?? (ThemeController()..init());
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ThemePage(controller: tc)),
    );
  }
}

class _ExpandableDetails extends StatefulWidget {
  const _ExpandableDetails({required this.controller});

  final ConnectionController controller;

  @override
  State<_ExpandableDetails> createState() => _ExpandableDetailsState();
}

class _ExpandableDetailsState extends State<_ExpandableDetails> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          key: const Key('status-details-toggle'),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18, color: cs.primary),
                const SizedBox(width: 4),
                Text(_expanded ? '收起技术指标' : '展开技术指标',
                    style: TextStyle(fontSize: 12, color: cs.primary)),
              ],
            ),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 6),
          DetailsBlock(controller: widget.controller),
        ],
      ],
    );
  }
}
