/// 应用主框架（对话优先）：一进即对话页，☰ 侧边抽屉承载主要功能，
/// 顶栏状态点按需展开主机状态面板。
///
/// 参照现代 AI 助手（Grok / Claude / Gemini）的信息架构：
/// 主机状态不占据首屏，只在用户主动关注时出现。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/admin/admin_api.dart';
import '../../core/admin/admin_controller.dart';
import '../../core/chat/chat_controller.dart';
import '../../core/models/chat_message.dart';
import '../../core/models/endpoint.dart';
import '../../core/network/link_type.dart';
import '../../core/network/native_http.dart';
import '../../core/secure/secure_store.dart';
import '../../core/share/share_service.dart';
import '../../core/status/connection_controller.dart';
import '../../core/store/session_store.dart';
import '../../core/table/table_controller.dart';
import '../../core/theme/theme_controller.dart';
import '../admin/admin_page.dart';
import '../bind/bind_dialog.dart';
import '../chat/chat_page.dart';
import '../table/table_page.dart';
import '../theme/theme_page.dart';
import 'brand_mark.dart';
import 'host_status_sheet.dart';

typedef ShellPageBuilder = Widget Function(
  BuildContext context,
  ConnectionController controller,
);

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.controller,
    required this.themeController,
    this.chatController,
    this.shareService,
    this.tablePageBuilder,
    this.adminPageBuilder,
  });

  final ConnectionController controller;
  final ThemeController themeController;

  /// 测试注入用：自定义对话控制器。
  final ChatController? chatController;

  /// 测试注入用：自定义分享服务。
  final ShareService? shareService;

  /// 测试注入用：自定义表格/管理页构造。
  final ShellPageBuilder? tablePageBuilder;
  final ShellPageBuilder? adminPageBuilder;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _scaffold = GlobalKey<ScaffoldState>();
  ChatController? _chat;
  List<ChatSession> _sessions = [];
  String _title = '新对话';

  ChatController get chat => _chat!;

  @override
  void initState() {
    super.initState();
    _chat = widget.chatController ?? _makeChat(widget.controller.endpoint);
    _chat!.addListener(_onChatChanged);
    widget.controller.addListener(_onConnectionChanged);
    unawaited(_loadSessions());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onConnectionChanged);
    _chat?.removeListener(_onChatChanged);
    if (widget.chatController == null) _chat?.dispose();
    super.dispose();
  }

  ChatController _makeChat(Endpoint? ep) {
    return ChatController(
      transport: AppTransports.chat,
      sessionStore: SessionStore(secure: FlutterSecureStore()),
      baseUrl: ep == null ? '' : ep.primary!.url,
      token: ep == null ? '' : ep.token,
      model: ep == null
          ? 'local'
          : (widget.controller.host?.model ?? ep.model ?? 'local'),
      endpointKey: ep == null ? '' : ep.key,
    );
  }

  void _onChatChanged() {
    final first = chat.messages.where((m) => m.isUser).isEmpty
        ? null
        : chat.messages.firstWhere((m) => m.isUser);
    final next = first == null
        ? '新对话'
        : (first.content.length > 24
              ? '${first.content.substring(0, 24)}…'
              : first.content);
    if (next != _title) {
      setState(() => _title = next);
    }
    if (!chat.streaming) unawaited(_loadSessions());
  }

  void _onConnectionChanged() {
    final ep = widget.controller.endpoint;
    final cur = _chat;
    if (cur == null || widget.chatController != null) return;
    if (ep == null && cur.endpointKey.isNotEmpty) {
      cur.removeListener(_onChatChanged);
      cur.dispose();
      _chat = _makeChat(null);
      _chat!.addListener(_onChatChanged);
      setState(() => _title = '新对话');
    } else if (ep != null && cur.endpointKey != ep.key) {
      cur.removeListener(_onChatChanged);
      cur.dispose();
      _chat = _makeChat(ep);
      _chat!.addListener(_onChatChanged);
      unawaited(_chat!.restore());
      setState(() => _title = '新对话');
    }
  }

  Future<void> _loadSessions() async {
    final list = await chat.sessionStore.list();
    if (!mounted) return;
    setState(() => _sessions = list);
  }

  void _closeDrawer() => _scaffold.currentState?.closeDrawer();

  void _newChat() {
    _closeDrawer();
    unawaited(chat.newSession());
    setState(() => _title = '新对话');
  }

  void _openStatus() {
    _closeDrawer();
    showHostStatusSheet(
      context,
      controller: widget.controller,
      themeController: widget.themeController,
    );
  }

  void _openBind() {
    _closeDrawer();
    showDialog<void>(
      context: context,
      builder: (_) => BindDialog(controller: widget.controller),
    );
  }

  void _openTheme() {
    _closeDrawer();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ThemePage(controller: widget.themeController),
      ),
    );
  }

  void _openTable() {
    final ep = widget.controller.endpoint;
    if (ep == null) return;
    _closeDrawer();
    final page =
        widget.tablePageBuilder?.call(context, widget.controller) ??
        TablePage(
          controller: TableController(
            baseUrl: ep.primary!.url,
            token: ep.token,
            model: widget.controller.host?.model ?? ep.model ?? 'local',
          ),
          shareService: widget.shareService,
        );
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _openAdmin() {
    final ep = widget.controller.endpoint;
    if (ep == null || !widget.controller.isAdmin) return;
    _closeDrawer();
    final page =
        widget.adminPageBuilder?.call(context, widget.controller) ??
        AdminPage(
          currentKey: ep.key,
          controller: AdminController(
            api: AdminApi(
              widget.controller.api,
              baseUrl: ep.primary!.url,
              token: ep.token,
            ),
            store: widget.controller.store,
            prober: widget.controller.prober,
          ),
          onSwitchEndpoint: (e) async {
            await widget.controller.switchEndpoint(e);
            if (mounted && context.mounted) Navigator.of(context).maybePop();
          },
        );
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final ep = c.endpoint;
        return Scaffold(
          key: _scaffold,
          drawer: _buildDrawer(context, c, ep, cs),
          appBar: AppBar(
            leadingWidth: 96,
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(width: 8),
                const BrandMark(size: 28),
                const SizedBox(width: 4),
                IconButton(
                  key: const Key('shell-menu-btn'),
                  tooltip: '打开菜单',
                  icon: const Icon(Icons.menu),
                  onPressed: () => _scaffold.currentState?.openDrawer(),
                ),
              ],
            ),
            title: Text(_title, key: const Key('shell-title')),
            titleSpacing: 4,
            actions: [
              Tooltip(
                message: '主机状态',
                child: InkWell(
                  key: const Key('shell-status-btn'),
                  onTap: _openStatus,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: cs.outline, width: 1),
                      ),
                      child: Center(
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: statusDotColor(context, c),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: ChatPage(
            controller: chat,
            title: _title,
            shareService: widget.shareService,
            embedded: true,
          ),
        );
      },
    );
  }

  Widget _buildDrawer(
    BuildContext context,
    ConnectionController c,
    Endpoint? ep,
    ColorScheme cs,
  ) {
    return Drawer(
      width: 278,
      backgroundColor: cs.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
              child: Row(
                children: [
                  const BrandMark(size: 28),
                  const SizedBox(width: 10),
                  Text(
                    'llm-butler',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  IconButton(
                    key: const Key('drawer-close-btn'),
                    icon: const Icon(Icons.close, size: 19),
                    onPressed: _closeDrawer,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: OutlinedButton.icon(
                key: const Key('drawer-new-chat'),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新对话'),
                onPressed: chat.streaming ? null : _newChat,
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  minimumSize: const Size(0, 42),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            _section('最近对话'),
            if (_sessions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 6,
                ),
                child: Text(
                  '暂无历史会话',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              for (final s in _sessions.take(6))
                _nav(
                  key: Key('drawer-session-${s.id}'),
                  glyph: Icons.chat_bubble_outline,
                  label: s.title,
                  subtitle: null,
                  onTap: () {
                    _closeDrawer();
                    unawaited(chat.restoreSession(s.id));
                  },
                ),
            _section('主要功能'),
            _nav(
              key: const Key('drawer-table-btn'),
              glyph: Icons.table_chart_outlined,
              label: '表格分析',
              enabled: ep != null,
              onTap: _openTable,
            ),
            if (c.isAdmin)
              _nav(
                key: const Key('drawer-admin-btn'),
                glyph: Icons.admin_panel_settings_outlined,
                label: '管理面板',
                enabled: ep != null,
                onTap: _openAdmin,
              ),
            _section('主机与外观'),
            _nav(
              key: const Key('drawer-status-btn'),
              glyph: Icons.circle_outlined,
              label: '主机状态',
              onTap: _openStatus,
            ),
            _nav(
              key: const Key('drawer-rebind-btn'),
              glyph: Icons.swap_horiz,
              label: ep == null ? '绑定主机' : '重新绑定主机',
              onTap: _openBind,
            ),
            _nav(
              key: const Key('drawer-theme-btn'),
              glyph: Icons.palette_outlined,
              label: '外观与主题',
              onTap: _openTheme,
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: cs.outline, width: 0.8)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: statusDotColor(context, c),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ep == null
                          ? '未绑定主机'
                          : '${ep.displayName} · ${c.link.linkType == null ? '连接中' : linkTypeLabel(c.link.linkType!)}',
                      style: TextStyle(fontSize: 11, color: cs.outline),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
    child: Text(title, style: Theme.of(context).textTheme.labelSmall),
  );

  Widget _nav({
    required Key key,
    required IconData glyph,
    required String label,
    String? subtitle,
    bool enabled = true,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: InkWell(
        key: key,
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: Icon(glyph, size: 17, color: cs.outline),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(fontSize: 12.5, color: cs.onSurface),
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 10.5, color: cs.outline),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
