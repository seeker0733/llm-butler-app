import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/chat/chat_controller.dart';
import 'package:llm_butler_app/core/chat/chat_transport.dart';
import 'package:llm_butler_app/core/secure/secure_store.dart';
import 'package:llm_butler_app/core/share/share_service.dart';
import 'package:llm_butler_app/core/store/session_store.dart';
import 'package:llm_butler_app/features/chat/chat_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_controller_test.dart' show FakeChatTransport;
import 'share_service_test.dart' show FakeSharePlatform;

Future<ChatController> makeChatController(FakeChatTransport t) async {
  SharedPreferences.setMockInitialValues({});
  var n = 0;
  return ChatController(
    transport: t,
    sessionStore: SessionStore(secure: MemorySecureStore()),
    baseUrl: 'http://192.168.1.5:8090',
    token: 'tk',
    model: 'qwen3-32b',
    idFactory: () => 'id-${++n}',
  );
}

Future<void> pumpChat(WidgetTester tester, ChatController c,
    {ShareService? share}) async {
  await tester.pumpWidget(MaterialApp(
      home: ChatPage(controller: c, shareService: share)));
  await tester.pump();
  await tester.pump();
}

Future<void> disposeChat(WidgetTester tester, ChatController c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
}

void main() {
  testWidgets('发送 → 流式渲染 → 思考折叠 → 完成元数据', (tester) async {
    final t = FakeChatTransport();
    final c = await makeChatController(t);
    await pumpChat(tester, c);
    expect(find.text('输入问题开始对话'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('chat-input')), '你好');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    expect(find.text('你好'), findsOneWidget); // 用户气泡
    expect(find.text('正在思考…'), findsOneWidget);
    expect(find.byKey(const Key('chat-stop')), findsOneWidget); // 生成中显示停止

    t.emit(const ChatEvent.meta(gatewayRid: 'gw-abc12345'));
    t.emit(const ChatEvent.reasoningDelta('先想想'));
    t.emit(const ChatEvent.contentDelta('你好！'));
    await tester.pump();
    expect(find.text('你好！'), findsOneWidget);
    expect(find.text('思考过程（3 字）'), findsOneWidget);
    expect(find.byKey(const Key('reasoning-text')), findsNothing,
        reason: '思考默认收起');
    await tester.tap(find.byKey(const Key('reasoning-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('reasoning-text')), findsOneWidget);
    expect(find.text('先想想'), findsOneWidget);

    t.emit(const ChatEvent.finishReason('stop'));
    t.emit(const ChatEvent.done());
    await t.close();
    await tester.pump();
    await tester.pump();
    expect(find.text('完成'), findsOneWidget);
    expect(find.textContaining('rid gw-abc12'), findsOneWidget);
    expect(find.byKey(const Key('msg-retry')), findsNothing);
    expect(find.byKey(const Key('chat-send')), findsOneWidget);
    expect(find.byKey(const Key('msg-copy')), findsOneWidget);
    expect(find.byKey(const Key('msg-delete')), findsOneWidget);
    await disposeChat(tester, c);
  });

  testWidgets('流式中停止 → 已停止（未完成），出现重试按钮', (tester) async {
    final t = FakeChatTransport();
    final c = await makeChatController(t);
    await pumpChat(tester, c);

    await tester.enterText(find.byKey(const Key('chat-input')), '写长文');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    t.emit(const ChatEvent.contentDelta('部分内容'));
    await tester.pump();
    expect(find.text('部分内容'), findsOneWidget);

    await tester.tap(find.byKey(const Key('chat-stop')));
    await tester.pump();
    await tester.pump();
    expect(find.text('已停止'), findsOneWidget);
    expect(find.text('已停止（未完成）'), findsOneWidget);
    expect(find.byKey(const Key('msg-retry')), findsOneWidget);
    expect(find.byKey(const Key('chat-send')), findsOneWidget);
    await disposeChat(tester, c);
  });

  testWidgets('未收到终止帧 → 未完成 + 重试重发（同 request_id）后完成', (tester) async {
    final t = FakeChatTransport();
    final c = await makeChatController(t);
    await pumpChat(tester, c);

    await tester.enterText(find.byKey(const Key('chat-input')), '问题');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    t.emit(const ChatEvent.contentDelta('半截回答'));
    await tester.pump();
    await t.close();
    await tester.pump();
    await tester.pump();

    expect(find.text('未完成'), findsOneWidget);
    expect(find.textContaining('未完成，已收到部分'), findsOneWidget);
    expect(find.byKey(const Key('msg-retry')), findsOneWidget);

    await tester.tap(find.byKey(const Key('msg-retry')));
    await tester.pump();
    expect(t.requests.length, 2);
    expect(t.requests[1].requestId, t.requests[0].requestId,
        reason: '重试复用同一 request_id');

    t.emit(const ChatEvent.contentDelta('完整回答'));
    t.emit(const ChatEvent.finishReason('stop'));
    await t.close();
    await tester.pump();
    await tester.pump();
    expect(find.text('完整回答'), findsOneWidget);
    expect(find.text('半截回答'), findsNothing);
    expect(find.text('完成'), findsOneWidget);
    await disposeChat(tester, c);
  });

  testWidgets('主机忙 503 → 失败与中文原因；删除消息', (tester) async {
    final t = FakeChatTransport();
    final c = await makeChatController(t);
    await pumpChat(tester, c);

    await tester.enterText(find.byKey(const Key('chat-input')), '问题');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    t.emit(const ChatEvent.error('主机正忙，排队超时', statusCode: 503));
    await t.close();
    await tester.pump();
    await tester.pump();

    expect(find.text('失败'), findsOneWidget);
    expect(find.text('主机正忙，排队超时'), findsOneWidget);
    expect(find.byKey(const Key('msg-retry')), findsOneWidget);

    await tester.tap(find.byKey(const Key('msg-delete')));
    await tester.pump();
    expect(find.text('问题'), findsOneWidget, reason: '用户消息保留');
    expect(find.text('失败'), findsNothing);
    await disposeChat(tester, c);
  });

  testWidgets('助手消息可分享：首次弹出分享说明，确认后仅分享正文（不含思考）', (tester) async {
    final t = FakeChatTransport();
    final c = await makeChatController(t);
    final p = FakeSharePlatform();
    final share = ShareService(platform: p);
    await pumpChat(tester, c, share: share);

    await tester.enterText(find.byKey(const Key('chat-input')), '你好');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    t.emit(const ChatEvent.reasoningDelta('内部思考内容'));
    t.emit(const ChatEvent.contentDelta('这是回答正文'));
    t.emit(const ChatEvent.finishReason('stop'));
    t.emit(const ChatEvent.done());
    await t.close();
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('msg-share')), findsOneWidget);

    // 首次：弹中文轻提示
    await tester.tap(find.byKey(const Key('msg-share')));
    await tester.pumpAndSettle();
    expect(find.text('分享说明'), findsOneWidget);
    await tester.tap(find.byKey(const Key('share-notice-confirm')));
    await tester.pumpAndSettle();

    expect(p.calls, hasLength(1));
    expect(p.calls.single.$1, '这是回答正文');
    expect(p.calls.single.$1, isNot(contains('内部思考内容')));
    expect(p.calls.single.$2, 'llm-butler 回答');
    expect(await share.noticeShown, isTrue);

    // 再次分享：不再弹提示
    await tester.tap(find.byKey(const Key('msg-share')));
    await tester.pumpAndSettle();
    expect(find.text('分享说明'), findsNothing);
    expect(p.calls, hasLength(2));
    await disposeChat(tester, c);
  });

  testWidgets('点击消息区收起软键盘', (tester) async {
    final t = FakeChatTransport();
    final c = await makeChatController(t);
    await pumpChat(tester, c);

    await tester.enterText(find.byKey(const Key('chat-input')), '你好');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    t.emit(const ChatEvent.contentDelta('回答正文'));
    await tester.pump();

    // 重新聚焦输入框（点击发送按钮后焦点可能已转移）。
    await tester.showKeyboard(find.byKey(const Key('chat-input')));
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.hasFocus, isTrue);

    final inputFocus = FocusManager.instance.primaryFocus;
    expect(inputFocus, isNotNull);
    await tester.tap(find.byType(ListView));
    await tester.pump();
    // 输入框 FocusNode 失去焦点（Flutter 会把焦点交还最近的 FocusScope，键盘随之收起）。
    expect(inputFocus!.hasFocus, isFalse);
    await disposeChat(tester, c);
  });

  testWidgets('流式增量按帧合并通知，输入框不随逐字更新重建', (tester) async {
    final t = FakeChatTransport();
    final c = await makeChatController(t);
    var uiNotifies = 0;
    final streamingChanges = <bool>[];
    c.addListener(() => uiNotifies++);
    c.streamingListenable.addListener(() => streamingChanges.add(c.streaming));
    await pumpChat(tester, c);

    await tester.enterText(find.byKey(const Key('chat-input')), '写长文');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    final inputElement = tester.element(find.byKey(const Key('chat-input')));
    final before = uiNotifies;

    // 同一帧内连发 20 个 delta：每次通知合并为一次重建。
    for (var i = 0; i < 20; i++) {
      t.emit(ChatEvent.contentDelta('字'));
    }
    await tester.pump();
    expect(uiNotifies - before, 1);
    expect(tester.element(find.byKey(const Key('chat-input'))), same(inputElement));
    expect(c.messages.last.content, '字' * 20);

    t.emit(const ChatEvent.finishReason('stop'));
    t.emit(const ChatEvent.done());
    await t.close();
    await tester.pump();
    expect(streamingChanges, [true, false]);
    expect(tester.element(find.byKey(const Key('chat-input'))), same(inputElement));
    await disposeChat(tester, c);
  });
}
