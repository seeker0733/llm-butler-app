import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/api/api_client.dart';
import 'package:llm_butler_app/core/network/endpoint_store.dart';
import 'package:llm_butler_app/core/network/prober.dart';
import 'package:llm_butler_app/core/secure/secure_store.dart';
import 'package:llm_butler_app/core/secure/token_vault.dart';
import 'package:llm_butler_app/core/status/connection_controller.dart';
import 'package:llm_butler_app/features/home/home_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show ScriptedTransport;
import 'prober_test.dart' show FakeTransport, ep;

/// 构造 /v1/status 载荷（与真实服务端 host_status 同构）。
Map<String, dynamic> okPayload({bool vision = true, bool modelReady = true}) => {
      'summary': [
        modelReady ? '一切正常，可以随时使用' : '主机模型未就绪，请检查 llama-server 是否已启动',
        if (modelReady && vision) '支持拍照/图片提问',
        if (modelReady && !vision) '视觉未启用，暂不能发图',
      ],
      'details': {
        'model_ready': modelReady,
        'model': 'qwen3-32b',
        'vision': modelReady ? vision : null,
        'context': 32768,
        'slots': 2,
        'active': 1,
        'queued': 0,
        'tokens_per_sec': 12.5,
        'cache_gb': 0.42,
        'upstream': 'http://127.0.0.1:8080',
      },
      'queue_position': 0,
      'host_id': 'h-abc',
      'host_name': 'mbp',
      'instance_id': 'i-1',
      'name': '财务',
      'model': 'qwen3-32b',
      'protocol_version': 1,
    };

Future<ConnectionController> makeController({
  ProbeResult? result,
  bool bound = true,
  Map<String, dynamic>? me,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = EndpointStore(vault: TokenVault(MemorySecureStore()));
  if (bound) {
    final e = ep(['http://192.168.1.5:8090']);
    await store.put(e);
    await store.setCurrent(e.key);
  }
  final r = result ??
      ProbeResult(
        outcome: ProbeOutcome.ok,
        statusCode: 200,
        rttMs: 23.0,
        address: 'http://192.168.1.5:8090',
        payload: okPayload(),
      );
  final c = ConnectionController(
    store: store,
    api: ApiClient(
        transport: ScriptedTransport([
      ApiHttpResponse(200, me == null ? '{}' : jsonEncode(me)),
    ])),
    prober: Prober(transport: FakeTransport([r])),
  );
  await c.init();
  return c;
}

Future<void> pumpHome(WidgetTester tester, ConnectionController c) async {
  await tester.pumpWidget(MaterialApp(home: HomePage(controller: c)));
  await tester.pump(); // 让探测的微任务完成
  await tester.pump();
}

Future<void> tearDownController(WidgetTester tester, ConnectionController c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
}

bool buttonEnabled(WidgetTester tester, String key) {
  final b = tester.widget<OutlinedButton>(find.byKey(Key(key)));
  return b.onPressed != null;
}

void main() {
  testWidgets('未绑定：显示引导与绑定入口', (tester) async {
    final c = await makeController(bound: false);
    await pumpHome(tester, c);
    expect(find.text('尚未绑定主机'), findsOneWidget);
    expect(find.byKey(const Key('bind-open-btn')), findsOneWidget);
    expect(find.byKey(const Key('conclusion-title')), findsNothing);
    expect(find.byKey(const Key('chat-open-btn')), findsNothing);
    expect(find.byKey(const Key('table-open-btn')), findsNothing);
    await tearDownController(tester, c);
  });

  testWidgets('已绑定：表格入口可打开表格页', (tester) async {
    final c = await makeController();
    await tester.pumpWidget(MaterialApp(
      home: HomePage(
        controller: c,
        tablePageBuilder: (context, ctrl) =>
            const Scaffold(body: Center(child: Text('表格页占位'))),
      ),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('table-open-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('table-open-btn')));
    await tester.pumpAndSettle();
    expect(find.text('表格页占位'), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('已绑定：对话入口可打开对话页', (tester) async {
    final c = await makeController();
    await tester.pumpWidget(MaterialApp(
      home: HomePage(
        controller: c,
        chatPageBuilder: (context, ctrl) =>
            const Scaffold(body: Center(child: Text('对话页占位'))),
      ),
    ));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-open-btn')));
    await tester.pumpAndSettle();
    expect(find.text('对话页占位'), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('已连接 + 视觉启用：结论层、能力标记、按钮可用、技术指标默认收起', (tester) async {
    final c = await makeController();
    await pumpHome(tester, c);

    expect(find.text('mbp · 财务'), findsOneWidget);
    expect(find.text('一切正常，可以随时使用'), findsOneWidget);
    expect(find.text('支持拍照/图片提问'), findsNWidgets(2)); // 副句 + 能力标记
    expect(buttonEnabled(tester, 'camera-btn'), isTrue);
    expect(buttonEnabled(tester, 'album-btn'), isTrue);
    expect(find.byKey(const Key('vision-reason')), findsNothing);

    // 第二层默认收起
    expect(find.byKey(const Key('details-block')), findsNothing);
    await tester.tap(find.byKey(const Key('details-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('details-block')), findsOneWidget);
    expect(find.textContaining('qwen3-32b'), findsWidgets);
    expect(find.text('32768'), findsOneWidget);
    expect(find.text('23 ms'), findsOneWidget);
    expect(find.textContaining('mbp（h-abc）'), findsOneWidget);
    expect(find.text('局域网'), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('视觉未启用：拍照/相册灰化并说明原因', (tester) async {
    final c = await makeController(
      result: ProbeResult(
        outcome: ProbeOutcome.ok,
        statusCode: 200,
        rttMs: 20.0,
        address: 'http://192.168.1.5:8090',
        payload: okPayload(vision: false),
      ),
    );
    await pumpHome(tester, c);

    expect(find.text('一切正常，可以随时使用'), findsOneWidget);
    expect(find.text('仅文字（未启用视觉）'), findsOneWidget);
    expect(buttonEnabled(tester, 'camera-btn'), isFalse);
    expect(buttonEnabled(tester, 'album-btn'), isFalse);
    expect(find.text('当前模型未启用视觉，暂不能发图'), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('模型未就绪：结论指向模型，视觉原因与网络故障区分', (tester) async {
    final c = await makeController(
      result: ProbeResult(
        outcome: ProbeOutcome.ok,
        statusCode: 200,
        rttMs: 18.0,
        address: 'http://192.168.1.5:8090',
        payload: okPayload(modelReady: false),
      ),
    );
    await pumpHome(tester, c);

    expect(find.text('主机模型未就绪，请检查 llama-server 是否已启动'), findsOneWidget);
    expect(find.text('视觉能力检测中'), findsOneWidget);
    expect(buttonEnabled(tester, 'camera-btn'), isFalse);
    expect(find.text('主机模型未就绪，无法探测视觉能力'), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('网络连不上：结论「暂时连不上主机」，与模型未就绪区分', (tester) async {
    final c = await makeController(
      result: const ProbeResult(
          outcome: ProbeOutcome.unreachable, error: '连接超时'),
    );
    await pumpHome(tester, c);

    expect(find.text('暂时连不上主机'), findsOneWidget);
    expect(find.byKey(const Key('conclusion-detail')), findsOneWidget);
    expect(find.textContaining('正在自动重试'), findsOneWidget);
    expect(find.byKey(const Key('camera-btn')), findsNothing);
    expect(find.text('未连接主机，暂不能发图'), findsOneWidget);
    expect(find.byKey(const Key('status-rebind-btn')), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('等待批准（403）：结论等待批准，视觉入口灰化', (tester) async {
    final c = await makeController(
      result: const ProbeResult(
        outcome: ProbeOutcome.denied,
        statusCode: 403,
        rttMs: 12.0,
        address: 'http://192.168.1.5:8090',
        error: '等待主机所有者批准，批准后再试',
      ),
    );
    await pumpHome(tester, c);

    expect(find.text('主机已连通，但尚未获准访问'), findsOneWidget);
    expect(find.text('等待主机所有者批准，批准后再试'), findsOneWidget);
    expect(find.byKey(const Key('camera-btn')), findsNothing);
    expect(find.text('等待主机所有者批准，暂不能发图'), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('已绑定但连不上：结论层不漏原始英文报错，重新绑定入口可见', (tester) async {
    final c = await makeController(
      result: const ProbeResult(
          outcome: ProbeOutcome.unreachable, error: 'No route to host'),
    );
    await pumpHome(tester, c);

    expect(find.textContaining('No route to host'), findsNothing);
    expect(find.textContaining('网络不可达，请检查主机地址与网络'), findsOneWidget);
    await tester.tap(find.byKey(const Key('details-toggle')));
    await tester.pump();
    expect(find.textContaining('No route to host'), findsOneWidget);
    // 连不上时也要能看到正在尝试的地址，便于排查
    expect(find.text('http://192.168.1.5:8090'), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('右上角菜单提供重新绑定与解绑入口', (tester) async {
    final c = await makeController();
    await pumpHome(tester, c);

    await tester.tap(find.byKey(const Key('home-more-btn')));
    await tester.pump();
    expect(find.byKey(const Key('rebind-menu-btn')), findsOneWidget);
    expect(find.byKey(const Key('unbind-menu-btn')), findsOneWidget);
    expect(find.byKey(const Key('theme-menu-btn')), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-menu-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('theme-option-system')), findsOneWidget);
    expect(find.byKey(const Key('theme-option-dark')), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('绑定对话框：非法连接串报中文错误，直签连接串绑定成功进入状态卡片', (tester) async {
    final c = await makeController(bound: false);
    await pumpHome(tester, c);

    await tester.tap(find.byKey(const Key('bind-open-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('bind-input')), findsOneWidget);

    // 非法连接串
    await tester.enterText(find.byKey(const Key('bind-input')), 'abc');
    await tester.tap(find.byKey(const Key('bind-submit')));
    await tester.pump();
    expect(find.byKey(const Key('bind-error')), findsOneWidget);
    expect(find.textContaining('不是有效的连接串'), findsOneWidget);

    // 直签连接串：绑定成功 → 对话框关闭 → 状态卡片出现
    await tester.enterText(
        find.byKey(const Key('bind-input')),
        'llmbutler://connect?host=192.168.1.5&port=8090&token=SECRET-TK'
            '&host_id=h-abc&host_name=mbp&instance_id=i-1&name=%E8%B4%A2%E5%8A%A1');
    await tester.tap(find.byKey(const Key('bind-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bind-input')), findsNothing);
    expect(find.text('一切正常，可以随时使用'), findsOneWidget);
    expect(find.text('mbp · 财务'), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('普通设备：不显示管理入口', (tester) async {
    final c = await makeController(
        me: {'id': 'd-2', 'role': 'device', 'status': 'active'});
    await pumpHome(tester, c);
    expect(find.byKey(const Key('admin-open-btn')), findsNothing);
    expect(find.byKey(const Key('chat-open-btn')), findsOneWidget);
    await tearDownController(tester, c);
  });

  testWidgets('管理员：显示管理入口并可打开管理页', (tester) async {
    final c = await makeController(
        me: {'id': 'd-1', 'role': 'admin', 'status': 'active'});
    await tester.pumpWidget(MaterialApp(
      home: HomePage(
        controller: c,
        adminPageBuilder: (context, ctrl) =>
            const Scaffold(body: Center(child: Text('管理页占位'))),
      ),
    ));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('admin-open-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('admin-open-btn')));
    await tester.pumpAndSettle();
    expect(find.text('管理页占位'), findsOneWidget);
    await tearDownController(tester, c);
  });
}
