import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/share/share_service.dart';
import 'package:llm_butler_app/features/share/share_notice.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'share_service_test.dart' show FakeSharePlatform;

Future<void> pumpHost(
  WidgetTester tester,
  ShareService service, {
  String text = '模型回答正文',
  String? subject = 'llm-butler 回答',
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (ctx) => Center(
          child: FilledButton(
            key: const Key('go'),
            onPressed: () =>
                unawaited(shareWithNotice(ctx, service, text, subject: subject)),
            child: const Text('分享'),
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('首次分享：弹出中文轻提示；取消不分享也不记住；确认后分享并记住', (tester) async {
    final p = FakeSharePlatform();
    final s = ShareService(platform: p);
    await pumpHost(tester, s);

    // 第一次：取消
    await tester.tap(find.byKey(const Key('go')));
    await tester.pumpAndSettle();
    expect(find.text('分享说明'), findsOneWidget);
    expect(find.textContaining('系统分享面板'), findsOneWidget);
    expect(find.textContaining('不经过 llm-butler 主机'), findsOneWidget);
    expect(p.calls, isEmpty);
    await tester.tap(find.byKey(const Key('share-notice-cancel')));
    await tester.pumpAndSettle();
    expect(p.calls, isEmpty);
    expect(await s.noticeShown, isFalse, reason: '取消后下次仍应提示');

    // 第二次：确认
    await tester.tap(find.byKey(const Key('go')));
    await tester.pumpAndSettle();
    expect(find.text('分享说明'), findsOneWidget);
    await tester.tap(find.byKey(const Key('share-notice-confirm')));
    await tester.pumpAndSettle();
    expect(p.calls, hasLength(1));
    expect(p.calls.single.$1, '模型回答正文');
    expect(p.calls.single.$2, 'llm-butler 回答');
    expect(p.calls.single.$3, isNotNull, reason: '传入来源矩形供 iPad 锚定');
    expect(await s.noticeShown, isTrue);

    // 第三次：不再弹提示，直接分享
    await tester.tap(find.byKey(const Key('go')));
    await tester.pumpAndSettle();
    expect(find.text('分享说明'), findsNothing);
    expect(p.calls, hasLength(2));
  });

  testWidgets('已提示过：直接调起系统分享，不弹对话框', (tester) async {
    final p = FakeSharePlatform();
    final s = ShareService(platform: p);
    await s.markNoticeShown();
    await pumpHost(tester, s, text: '已处理结果', subject: '表格统计结果');

    await tester.tap(find.byKey(const Key('go')));
    await tester.pumpAndSettle();
    expect(find.text('分享说明'), findsNothing);
    expect(p.calls.single.$1, '已处理结果');
    expect(p.calls.single.$2, '表格统计结果');
  });

  testWidgets('空内容：提示没有可分享的内容，不弹说明也不调用分享', (tester) async {
    final p = FakeSharePlatform();
    final s = ShareService(platform: p);
    await pumpHost(tester, s, text: '   ');

    await tester.tap(find.byKey(const Key('go')));
    await tester.pumpAndSettle();
    expect(find.text('没有可分享的内容'), findsOneWidget);
    expect(find.text('分享说明'), findsNothing);
    expect(p.calls, isEmpty);
  });

  testWidgets('系统分享失败：给出中文提示，不崩溃', (tester) async {
    final p = FakeSharePlatform()..error = StateError('平台不可用');
    final s = ShareService(platform: p);
    await s.markNoticeShown();
    await pumpHost(tester, s);

    await tester.tap(find.byKey(const Key('go')));
    await tester.pumpAndSettle();
    expect(find.textContaining('无法调起系统分享'), findsOneWidget);
  });
}
