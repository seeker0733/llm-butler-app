import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/chat/chat_controller.dart';
import 'package:llm_butler_app/core/models/chat_message.dart';
import 'package:llm_butler_app/core/secure/secure_store.dart';
import 'package:llm_butler_app/core/store/session_store.dart';
import 'package:llm_butler_app/core/status/connection_controller.dart';
import 'package:llm_butler_app/core/theme/app_theme.dart';
import 'package:llm_butler_app/core/theme/theme_controller.dart';
import 'package:llm_butler_app/features/shell/app_shell.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_controller_test.dart' show FakeChatTransport;
import 'home_page_test.dart' show makeController;

Future<void> pumpShell(
  WidgetTester tester, {
  required ConnectionController c,
  required ThemeController theme,
  ChatController? chat,
}) async {
  await tester.pumpWidget(AnimatedBuilder(
    animation: theme,
    builder: (context, _) => MaterialApp(
      theme: theme.theme,
      home: AppShell(
        controller: c,
        themeController: theme,
        chatController: chat,
      ),
    ),
  ));
  await tester.pump();
  await tester.pump();
}

FakeChatTransport _fake() => FakeChatTransport();

ChatController _chat(FakeChatTransport t, {SessionStore? store}) => ChatController(
      transport: t,
      sessionStore: store ?? SessionStore(secure: MemorySecureStore()),
      baseUrl: 'http://192.168.1.5:8090',
      token: 'tk',
      model: 'qwen3-32b',
      endpointKey: '192.168.1.5:8090',
    );

void main() {
  testWidgets('一进即对话页：无首页状态大卡，顶栏仅有菜单与状态点', (tester) async {
    final c = await makeController();
    final theme = ThemeController();
    await theme.init();
    final t = _fake();
    final chat = _chat(t);
    await pumpShell(tester, c: c, theme: theme, chat: chat);

    expect(find.byKey(const Key('brand-mark')), findsOneWidget);
    expect(find.byKey(const Key('shell-menu-btn')), findsOneWidget);
    expect(find.byKey(const Key('shell-status-btn')), findsOneWidget);
    expect(find.text('llm-butler'), findsNothing);
    expect(find.text('新对话'), findsOneWidget);
    expect(find.text('今天想聊点什么？'), findsOneWidget);
    expect(find.byKey(const Key('chat-input')), findsOneWidget);
    // 旧首页状态卡不再是主体
    expect(find.textContaining('主机 · 默认实例'), findsNothing);
    expect(find.byKey(const Key('details-toggle')), findsNothing);

    c.dispose();
    theme.dispose();
    chat.dispose();
  });

  testWidgets('点顶栏状态点：按需展开主机状态面板与技术指标', (tester) async {
    final c = await makeController();
    final theme = ThemeController();
    await theme.init();
    final chat = _chat(_fake());
    await pumpShell(tester, c: c, theme: theme, chat: chat);

    await tester.tap(find.byKey(const Key('shell-status-btn')));
    await tester.pumpAndSettle();
    expect(find.text('主机状态'), findsOneWidget);
    expect(find.byKey(const Key('status-conclusion')), findsOneWidget);
    expect(find.text('一切正常，可以随时使用'), findsOneWidget);
    expect(find.byKey(const Key('status-refresh-btn')), findsOneWidget);
    expect(find.byKey(const Key('status-rebind-btn')), findsOneWidget);
    expect(find.byKey(const Key('status-theme-btn')), findsOneWidget);
    // 技术指标默认收起
    expect(find.byKey(const Key('details-block')), findsNothing);
    await tester.tap(find.byKey(const Key('status-details-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('details-block')), findsOneWidget);

    c.dispose();
    theme.dispose();
    chat.dispose();
  });

  testWidgets('☰ 抽屉：主要功能与主题入口齐全，普通设备无管理入口', (tester) async {
    final c = await makeController();
    final theme = ThemeController();
    await theme.init();
    final chat = _chat(_fake());
    await pumpShell(tester, c: c, theme: theme, chat: chat);

    await tester.tap(find.byKey(const Key('shell-menu-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drawer-new-chat')), findsOneWidget);
    expect(find.byKey(const Key('drawer-table-btn')), findsOneWidget);
    expect(find.byKey(const Key('drawer-status-btn')), findsOneWidget);
    expect(find.byKey(const Key('drawer-rebind-btn')), findsOneWidget);
    expect(find.byKey(const Key('drawer-theme-btn')), findsOneWidget);
    expect(find.byKey(const Key('drawer-admin-btn')), findsNothing);

    await tester.tap(find.byKey(const Key('drawer-theme-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('theme-option-dark')), findsOneWidget);
    await tester.tap(find.byKey(const Key('theme-option-dark')));
    await tester.pumpAndSettle();
    expect(theme.mode, AppThemeMode.dark);

    c.dispose();
    theme.dispose();
    chat.dispose();
  });

  testWidgets('管理员抽屉显示管理入口；历史会话可点选恢复', (tester) async {
    final c = await makeController(me: {
      'id': 'd-1',
      'label': '我的 iPhone',
      'role': 'admin',
      'status': 'active',
    });
    final store = SessionStore(secure: MemorySecureStore());
    await store.save(ChatSession(
      id: 'sess-1',
      title: '季度费用口径核对',
      endpointKey: '192.168.1.5:8090',
      model: 'qwen3-32b',
      messages: [
        ChatMessage(
            id: 'm1', role: 'user', content: '季度费用口径核对',
            status: MessageStatus.complete,
            createdAt: DateTime.now()),
        ChatMessage(
            id: 'm2', role: 'assistant', content: '按部门汇总',
            status: MessageStatus.complete,
            createdAt: DateTime.now()),
      ],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));
    final theme = ThemeController();
    await theme.init();
    final chat = _chat(_fake(), store: store);
    await pumpShell(tester, c: c, theme: theme, chat: chat);
    await tester.pump();

    await tester.tap(find.byKey(const Key('shell-menu-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drawer-admin-btn')), findsOneWidget);
    expect(find.descendant(of: find.byType(Drawer),
        matching: find.text('季度费用口径核对')), findsOneWidget);

    await tester.tap(find.byKey(const Key('drawer-session-sess-1')));
    await tester.pumpAndSettle();
    expect(find.text('按部门汇总'), findsOneWidget);

    c.dispose();
    theme.dispose();
    chat.dispose();
  });
}
