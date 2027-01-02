import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/admin/admin_controller.dart';
import 'package:llm_butler_app/core/api/api_client.dart';
import 'package:llm_butler_app/core/models/endpoint.dart';
import 'package:llm_butler_app/core/network/endpoint_store.dart';
import 'package:llm_butler_app/core/network/prober.dart';
import 'package:llm_butler_app/core/secure/secure_store.dart';
import 'package:llm_butler_app/core/secure/token_vault.dart';
import 'package:llm_butler_app/core/status/host_status.dart';
import 'package:llm_butler_app/features/admin/admin_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'admin_controller_test.dart'
    show FakeAdminApi, dev, mkEp, okRes, payload;
import 'prober_test.dart' show FakeTransport;

class Harness {
  Harness(this.api, this.controller, this.store);
  final FakeAdminApi api;
  final AdminController controller;
  final EndpointStore store;
}

Future<Harness> makeHarness() async {
  SharedPreferences.setMockInitialValues({});
  final store = EndpointStore(vault: TokenVault(MemorySecureStore()));
  final e1 = mkEp('192.168.1.5', 8090,
      hostId: 'h1', hostName: 'mbp', instanceId: 'i-1', name: '财务');
  final e2 = mkEp('192.168.1.5', 8091,
      hostId: 'h1', hostName: 'mbp', instanceId: 'i-2', name: '代码');
  final e3 = mkEp('10.0.0.8', 8090, hostId: 'h2', hostName: '办公室');
  await store.put(e1);
  await store.put(e2);
  await store.put(e3);
  await store.setCurrent(e1.key);

  final api = FakeAdminApi()
    ..usersResult = [
      dev('d-1', label: '张总的 iPhone', role: 'admin', active: true),
      dev('d-2', label: '', enabled: false),
      dev('d-3', label: '待批准', status: 'pending', applied: true, role: 'pending'),
    ]
    ..requestsResult = [
      dev('r-1', label: '李四的手机', status: 'pending', applied: true, role: 'pending'),
      dev('r-2', label: '未扫码设备', status: 'pending', applied: false, role: 'pending'),
    ]
    ..statusResult = HostStatus.tryParse(payload(hostId: 'h1', hostName: 'mbp'));

  final prober = Prober(
    transport: FakeTransport([
      okRes(payload(hostId: 'h1', hostName: 'mbp', vision: true),
          'http://192.168.1.5:8090'),
      okRes(payload(hostId: 'h1', hostName: 'mbp', vision: false),
          'http://192.168.1.5:8091'),
      const ProbeResult(outcome: ProbeOutcome.unreachable, error: '连接超时'),
    ]),
  );
  final controller = AdminController(api: api, store: store, prober: prober);
  return Harness(api, controller, store);
}

Future<void> pumpAdmin(
  WidgetTester tester,
  Harness h, {
  String currentKey = '192.168.1.5:8090',
  Future<void> Function(Endpoint ep)? onSwitch,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: AdminPage(
      controller: h.controller,
      currentKey: currentKey,
      onSwitchEndpoint: onSwitch,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('概览：主机状态详情 + 多主机分组（组内列实例、当前标记、切换）', (tester) async {
    final h = await makeHarness();
    Endpoint? switched;
    await pumpAdmin(tester, h, onSwitch: (ep) async => switched = ep);

    expect(find.byKey(const Key('host-status-card')), findsOneWidget);
    expect(find.text('· 一切正常，可以随时使用'), findsOneWidget);
    expect(find.text('主机状态详情'), findsOneWidget);

    // 主机分组
    expect(find.byKey(const Key('host-group-h1')), findsOneWidget);
    expect(find.byKey(const Key('host-group-h2')), findsOneWidget);
    expect(find.text('mbp（h1）'), findsOneWidget);
    expect(find.text('办公室（h2）'), findsOneWidget);

    // 组内实例：用途名 + 能力标记
    expect(find.text('财务'), findsOneWidget);
    expect(find.text('代码'), findsOneWidget);
    expect(find.text('支持发图'), findsOneWidget);
    expect(find.text('仅文字'), findsOneWidget);
    expect(find.text('能力未知'), findsOneWidget);
    expect(find.text('当前'), findsOneWidget);

    // 当前实例无切换按钮；在线非当前实例可切换；离线实例无切换
    expect(find.byKey(const Key('switch-192.168.1.5:8090')), findsNothing);
    expect(find.byKey(const Key('switch-192.168.1.5:8091')), findsOneWidget);
    expect(find.byKey(const Key('switch-10.0.0.8:8090')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('switch-192.168.1.5:8091')));
    await tester.tap(find.byKey(const Key('switch-192.168.1.5:8091')));
    await tester.pump();
    expect(switched, isNotNull);
    expect(switched!.key, '192.168.1.5:8091');
    expect(switched!.name, '代码');
    h.controller.dispose();
  });

  testWidgets('待审批：仅已扫码的申请可批准，拒绝可用；生成申请码显示连接串', (tester) async {
    final h = await makeHarness();
    await pumpAdmin(tester, h);

    await tester.tap(find.byKey(const Key('tab-requests')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('request-r-1')), findsOneWidget);
    expect(find.byKey(const Key('request-r-2')), findsOneWidget);
    expect(find.text('李四的手机'), findsOneWidget);
    expect(find.text('未扫码设备'), findsOneWidget);
    expect(find.textContaining('设备已扫码提交，等待批准'), findsOneWidget);
    expect(find.text('等待设备扫码提交'), findsOneWidget);

    final approve1 =
        tester.widget<FilledButton>(find.byKey(const Key('approve-r-1')));
    final approve2 =
        tester.widget<FilledButton>(find.byKey(const Key('approve-r-2')));
    expect(approve1.onPressed, isNotNull);
    expect(approve2.onPressed, isNull, reason: '未扫码的申请不可批准');

    await tester.tap(find.byKey(const Key('approve-r-1')));
    await tester.pumpAndSettle();
    expect(h.api.args['approve'], 'r-1');

    await tester.ensureVisible(find.byKey(const Key('reject-r-2')));
    await tester.tap(find.byKey(const Key('reject-r-2')));
    await tester.pumpAndSettle();
    expect(h.api.args['reject'], 'r-2');

    // 生成申请码
    await tester.tap(find.byKey(const Key('create-request-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('req-label-input')), findsOneWidget);
    await tester.enterText(
        find.byKey(const Key('req-label-input')), '张总的 iPhone');
    await tester.tap(find.byKey(const Key('req-create-confirm')));
    await tester.pumpAndSettle();
    expect(h.api.args['label'], '张总的 iPhone');
    expect(find.byKey(const Key('created-connect')), findsOneWidget);
    expect(find.text('llmbutler://connect?code=REQ-9'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('created-connect')), findsNothing);
    h.controller.dispose();
  });

  testWidgets('设备：启停、踢出、角色变更、吊销确认', (tester) async {
    final h = await makeHarness();
    await pumpAdmin(tester, h);

    await tester.tap(find.byKey(const Key('tab-devices')));
    await tester.pumpAndSettle();

    // pending 申请不进入设备列表
    expect(find.byKey(const Key('device-d-3')), findsNothing);
    expect(find.byKey(const Key('device-d-1')), findsOneWidget);
    expect(find.byKey(const Key('device-d-2')), findsOneWidget);
    expect(find.text('张总的 iPhone'), findsOneWidget);
    expect(find.text('管理员'), findsOneWidget);
    expect(find.byKey(const Key('inflight-d-1')), findsOneWidget);
    expect(find.byKey(const Key('inflight-d-2')), findsNothing);
    // 未命名设备回退显示设备 id
    expect(find.text('d-2'), findsOneWidget);

    // 停用
    await tester.tap(find.byKey(const Key('toggle-d-1')));
    await tester.pumpAndSettle();
    expect(h.api.args['setEnabled'], 'd-1:false');

    // 踢出（仅占用中的设备显示）
    expect(find.byKey(const Key('kick-d-2')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('kick-d-1')));
    await tester.tap(find.byKey(const Key('kick-d-1')));
    await tester.pumpAndSettle();
    expect(h.api.args['kick'], 'd-1|');

    // 角色变更
    await tester.ensureVisible(find.byKey(const Key('role-d-1')));
    await tester.tap(find.byKey(const Key('role-d-1')));
    await tester.pumpAndSettle();
    expect(h.api.args['setRole'], 'd-1:device');
    await tester.ensureVisible(find.byKey(const Key('role-d-2')));
    await tester.tap(find.byKey(const Key('role-d-2')));
    await tester.pumpAndSettle();
    expect(h.api.args['setRole'], 'd-2:admin');

    // 吊销需确认
    await tester.ensureVisible(find.byKey(const Key('revoke-d-2')));
    await tester.tap(find.byKey(const Key('revoke-d-2')));
    await tester.pumpAndSettle();
    expect(find.text('吊销设备'), findsOneWidget);
    expect(h.api.args.containsKey('revoke'), isFalse);
    await tester.tap(find.byKey(const Key('revoke-confirm')));
    await tester.pumpAndSettle();
    expect(h.api.args['revoke'], 'd-2');
    h.controller.dispose();
  });

  testWidgets('操作失败：顶部错误条显示服务端中文提示，可关闭', (tester) async {
    final h = await makeHarness();
    h.api
      ..error = ApiException(403, '只有所有者可变更管理员角色')
      ..errorMethod = 'setRole';
    await pumpAdmin(tester, h);

    await tester.tap(find.byKey(const Key('tab-devices')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('role-d-1')));
    await tester.tap(find.byKey(const Key('role-d-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('admin-error')), findsOneWidget);
    expect(find.text('只有所有者可变更管理员角色'), findsOneWidget);

    await tester.tap(find.byKey(const Key('admin-error-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('admin-error')), findsNothing);
    h.controller.dispose();
  });

  testWidgets('加载失败：错误条显示中文原因', (tester) async {
    final h = await makeHarness();
    h.api
      ..error = ApiException(403, '仅管理员可访问')
      ..errorMethod = 'users';
    await pumpAdmin(tester, h);
    expect(find.byKey(const Key('admin-error')), findsOneWidget);
    expect(find.text('仅管理员可访问'), findsOneWidget);
    h.controller.dispose();
  });
}
