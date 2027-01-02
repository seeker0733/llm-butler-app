import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/chat/chat_transport.dart';
import 'package:llm_butler_app/core/share/share_service.dart';
import 'package:llm_butler_app/core/table/table_controller.dart';
import 'package:llm_butler_app/features/table/table_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'share_service_test.dart' show FakeSharePlatform;
import 'table_fixtures.dart';
import 'table_plan_generator_test.dart' show FakeChatTransport;

TableController makeCtrl(FakeChatTransport t) => TableController(
      baseUrl: 'http://192.168.1.5:8090',
      token: 'tk',
      model: 'qwen3-32b',
      transport: t,
      idFactory: () => 'rid-1',
    );

Future<void> pumpTable(
  WidgetTester tester,
  TableController c, {
  TableFilePick? picker,
  ShareService? share,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: TablePage(controller: c, filePicker: picker, shareService: share),
  ));
  await tester.pump();
}

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
}

/// 滚动外层列表直到目标可见（ListView 懒构建，屏外条目需先滚动）。
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 160,
      scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

final csv = utf8.encode('部门,金额\n销售,100\n技术,200\n销售,300\n');

TableFilePick pickerOf(String name, List<int> bytes) =>
    () async => TablePickedFile(name, bytes);

void main() {
  testWidgets('初始状态：选文件前明示支持格式、2 万行 / 50 列上限与 .xls 不支持', (tester) async {
    final c = makeCtrl(FakeChatTransport([]));
    await pumpTable(tester, c);

    expect(find.byKey(const Key('table-notice')), findsOneWidget);
    expect(find.textContaining('CSV / TSV / XLSX / ODS'), findsWidgets);
    expect(find.textContaining('20000 行 × 50 列'), findsOneWidget);
    expect(find.textContaining('不支持旧版 .xls'), findsOneWidget);
    expect(find.byKey(const Key('table-pick-btn')), findsOneWidget);
    expect(find.byKey(const Key('table-file-card')), findsNothing);
    expect(find.byKey(const Key('table-need-input')), findsNothing);
    await unmount(tester);
  });

  testWidgets('选 CSV → 概览与列概况 → 输入需求 → 计划、结果与完成回执', (tester) async {
    final t = FakeChatTransport([
      const ChatEvent.contentDelta(
          '{"group_by": ["部门"], "agg": {"金额": "sum"}, "sort_by": "金额_sum", "desc": true, "reason": "按部门汇总金额"}'),
      const ChatEvent.done(),
    ]);
    final c = makeCtrl(t);
    final picker = pickerOf('销售.csv', csv);
    await pumpTable(tester, c, picker: picker);

    await tester.tap(find.byKey(const Key('table-pick-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('table-file-card')), findsOneWidget);
    expect(find.textContaining('CSV · 工作表 销售.csv · 3 行 × 2 列'), findsOneWidget);
    expect(find.byKey(const Key('table-headers')), findsOneWidget);
    expect(find.byKey(const Key('table-preview')), findsOneWidget);
    expect(find.byKey(const Key('table-limit-warning')), findsNothing);

    // 列概况默认收起，点击展开
    expect(find.byKey(const Key('table-stats')), findsNothing);
    await scrollTo(tester, find.byKey(const Key('stats-toggle')));
    await tester.tap(find.byKey(const Key('stats-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('table-stats')), findsOneWidget);
    expect(find.textContaining('金额：数值列 · 空 0 · 唯一 3'), findsOneWidget);
    expect(find.textContaining('部门：文本列 · 空 0 · 唯一 2'), findsOneWidget);

    // 输入需求并分析
    await scrollTo(tester, find.byKey(const Key('table-need-input')));
    await tester.enterText(find.byKey(const Key('table-need-input')), '各部门金额合计');
    await scrollTo(tester, find.byKey(const Key('table-analyze-btn')));
    await tester.tap(find.byKey(const Key('table-analyze-btn')));
    await tester.pumpAndSettle();

    expect(t.calls.single['requestId'], 'rid-1');
    expect(find.byKey(const Key('table-plan-card')), findsOneWidget);
    expect(find.textContaining('分组：部门；聚合：金额 求和'), findsOneWidget);
    expect(find.textContaining('模型说明：按部门汇总金额'), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('table-result')));
    expect(find.byKey(const Key('table-result')), findsOneWidget);
    expect(find.text('金额_sum'), findsOneWidget);
    expect(find.text('400'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('table-receipt')));
    expect(find.byKey(const Key('table-receipt')), findsOneWidget);
    expect(find.textContaining('已扫描 3 行，命中 3 行，返回 2 行'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('上限触达：显示上限提示条，回执带标记', (tester) async {
    final head = List.generate(51, (i) => 'c${i + 1}').join(',');
    final row = List.generate(51, (i) => '${i + 1}').join(',');
    final wide = utf8.encode('$head\n$row\n');
    final t = FakeChatTransport([
      const ChatEvent.contentDelta('{"columns": ["c1", "c2"]}'),
      const ChatEvent.done(),
    ]);
    final c = makeCtrl(t);
    final picker = pickerOf('wide.csv', wide);
    await pumpTable(tester, c, picker: picker);

    await tester.tap(find.byKey(const Key('table-pick-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('table-limit-warning')), findsOneWidget);
    expect(find.textContaining('已达 50 列上限'), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('table-need-input')));
    await tester.enterText(find.byKey(const Key('table-need-input')), '看前两列');
    await scrollTo(tester, find.byKey(const Key('table-analyze-btn')));
    await tester.tap(find.byKey(const Key('table-analyze-btn')));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('table-receipt')));
    expect(find.textContaining('已达 50 列上限，仅分析前 50 列'), findsOneWidget);
    expect(find.text('触达 50 列上限'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('.xls 文件：错误卡提示另存为 .xlsx 或 .csv，不进入概览', (tester) async {
    final c = makeCtrl(FakeChatTransport([]));
    final picker = pickerOf('旧表.xls', [1, 2, 3]);
    await pumpTable(tester, c, picker: picker);

    await tester.tap(find.byKey(const Key('table-pick-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('table-error')), findsOneWidget);
    expect(find.textContaining('旧版 .xls 格式暂不支持'), findsOneWidget);
    expect(find.byKey(const Key('table-file-card')), findsNothing);
    await unmount(tester);
  });

  testWidgets('分析失败：错误卡透传中文原因，文件仍保留可重试', (tester) async {
    final t = FakeChatTransport([const ChatEvent.error('主机忙，请稍后再试')]);
    final c = makeCtrl(t);
    final picker = pickerOf('销售.csv', csv);
    await pumpTable(tester, c, picker: picker);

    await tester.tap(find.byKey(const Key('table-pick-btn')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('table-need-input')));
    await tester.enterText(find.byKey(const Key('table-need-input')), '各部门金额合计');
    await scrollTo(tester, find.byKey(const Key('table-analyze-btn')));
    await tester.tap(find.byKey(const Key('table-analyze-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('table-error')), findsOneWidget);
    expect(find.text('主机忙，请稍后再试'), findsOneWidget);
    expect(find.byKey(const Key('table-file-card')), findsOneWidget);
    expect(find.byKey(const Key('table-plan-card')), findsNothing);
    expect(find.byKey(const Key('table-receipt')), findsNothing);
    await unmount(tester);
  });

  testWidgets('无命中：结果区显示「没有符合筛选条件的行」，回执命中 0 行', (tester) async {
    final t = FakeChatTransport([
      const ChatEvent.contentDelta(
          '{"filters": [{"column": "金额", "op": ">", "value": 99999}]}'),
      const ChatEvent.done(),
    ]);
    final c = makeCtrl(t);
    final picker = pickerOf('销售.csv', csv);
    await pumpTable(tester, c, picker: picker);

    await tester.tap(find.byKey(const Key('table-pick-btn')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('table-need-input')));
    await tester.enterText(find.byKey(const Key('table-need-input')), '金额大于99999');
    await scrollTo(tester, find.byKey(const Key('table-analyze-btn')));
    await tester.tap(find.byKey(const Key('table-analyze-btn')));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('table-empty-result')));
    expect(find.text('没有符合筛选条件的行'), findsOneWidget);
    expect(find.textContaining('没有符合筛选条件的行'), findsWidgets); // 结果区 + 说明
    await scrollTo(tester, find.byKey(const Key('table-receipt')));
    expect(find.textContaining('命中 0 行，返回 0 行'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('多工作表：切换工作表后表头与概览跟随更新', (tester) async {
    final bytes = makeXlsx([
      (
        '一表',
        xlsxSheet([
          '<row r="1"><c r="A1" t="inlineStr"><is><t>名称</t></is></c></row>',
          '<row r="2"><c r="A2" t="inlineStr"><is><t>苹果</t></is></c></row>',
        ]),
      ),
      (
        '二表',
        xlsxSheet([
          '<row r="1"><c r="A1" t="inlineStr"><is><t>城市</t></is></c></row>',
          '<row r="2"><c r="A2" t="inlineStr"><is><t>北京</t></is></c></row>',
        ]),
      ),
    ]);
    final c = makeCtrl(FakeChatTransport([]));
    final picker = pickerOf('多表.xlsx', bytes);
    await pumpTable(tester, c, picker: picker);

    await tester.tap(find.byKey(const Key('table-pick-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sheet-0')), findsOneWidget);
    expect(find.byKey(const Key('sheet-1')), findsOneWidget);
    expect(find.text('名称'), findsWidgets);
    expect(find.text('城市'), findsNothing);

    await tester.tap(find.byKey(const Key('sheet-1')));
    await tester.pumpAndSettle();
    expect(find.text('城市'), findsWidgets);
    expect(find.textContaining('XLSX · 工作表 二表 · 1 行 × 1 列'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('清空：回到初始状态，仅保留须知与选择按钮', (tester) async {
    final c = makeCtrl(FakeChatTransport([]));
    final picker = pickerOf('销售.csv', csv);
    await pumpTable(tester, c, picker: picker);

    await tester.tap(find.byKey(const Key('table-pick-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('table-file-card')), findsOneWidget);

    await tester.tap(find.byKey(const Key('table-reset-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('table-file-card')), findsNothing);
    expect(find.byKey(const Key('table-notice')), findsOneWidget);
    expect(find.byKey(const Key('table-reset-btn')), findsNothing);
    await unmount(tester);
  });

  testWidgets('分享结果：首次中文轻提示后调用系统分享，文本含 Markdown 表格与回执', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final t = FakeChatTransport([
      const ChatEvent.contentDelta(
          '{"group_by": ["部门"], "agg": {"金额": "sum"}, "sort_by": "金额_sum", "desc": true}'),
      const ChatEvent.done(),
    ]);
    final c = makeCtrl(t);
    final sp = FakeSharePlatform();
    final share = ShareService(platform: sp);
    final picker = pickerOf('销售.csv', csv);
    await pumpTable(tester, c, picker: picker, share: share);

    await tester.tap(find.byKey(const Key('table-pick-btn')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('table-need-input')));
    await tester.enterText(find.byKey(const Key('table-need-input')), '各部门金额合计');
    await scrollTo(tester, find.byKey(const Key('table-analyze-btn')));
    await tester.tap(find.byKey(const Key('table-analyze-btn')));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('table-share-btn')));
    await tester.tap(find.byKey(const Key('table-share-btn')));
    await tester.pumpAndSettle();
    expect(find.text('分享说明'), findsOneWidget);
    expect(sp.calls, isEmpty, reason: '提示确认前不调用系统分享');

    await tester.tap(find.byKey(const Key('share-notice-confirm')));
    await tester.pumpAndSettle();
    expect(sp.calls, hasLength(1));
    final text = sp.calls.single.$1;
    expect(text, contains('【表格统计结果】销售.csv · 工作表 销售.csv'));
    expect(text, contains('| 部门 | 金额_sum |'));
    expect(text, contains('| --- | --- |'));
    expect(text, contains('| 销售 | 400 |'));
    expect(text, contains('| 技术 | 200 |'));
    expect(text, contains('回执：已扫描 3 行，命中 3 行，返回 2 行'));
    expect(sp.calls.single.$2, '表格统计结果');

    // 再次分享不再弹提示
    await scrollTo(tester, find.byKey(const Key('table-share-btn')));
    await tester.tap(find.byKey(const Key('table-share-btn')));
    await tester.pumpAndSettle();
    expect(find.text('分享说明'), findsNothing);
    expect(sp.calls, hasLength(2));
    await unmount(tester);
  });
}
