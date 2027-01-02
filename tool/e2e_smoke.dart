// 核心协议层真实联调冒烟脚本（非单元测试，需真实服务端在运行）。
//
// 用法：
//   dart run tool/e2e_smoke.dart --connect "llmbutler://connect?host=...&port=...&token=..."
//     [--admin-token <owner 管理令牌>] [--model local] [--skip-chat]
//
// 覆盖：
//   1. 连接串解析 → /v1/status 状态解析（中文结论 + 技术指标）
//   2. /v1/me 设备身份与角色
//   3. 对话 SSE 流式（真实模型，要求收到终止帧）
//   4. 端侧表格：表头+需求 → 主机模型生成受限计划 → 白名单校验 → 确定性执行 → 回执/分享文本
//   5. 管理接口（需 --admin-token）：状态、设备列表、申请码创建
//   6. 申请码绑定全流程（需 --admin-token）：提交申请 → 待批准 → 批准 → 一次性领取 → 吊销
//
// 注意：本脚本会向主机模型发真实请求（耗时数十秒），并在第 6 步创建/吊销一个临时设备。
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:io';

import 'package:llm_butler_app/core/admin/admin_api.dart';
import 'package:llm_butler_app/core/api/api_client.dart';
import 'package:llm_butler_app/core/api/device_identity.dart';
import 'package:llm_butler_app/core/chat/chat_transport.dart';
import 'package:llm_butler_app/core/protocol/connect_string.dart';
import 'package:llm_butler_app/core/status/host_status.dart';
import 'package:llm_butler_app/core/table/csv_parser.dart';
import 'package:llm_butler_app/core/table/sheet_builder.dart';
import 'package:llm_butler_app/core/table/table_executor.dart';
import 'package:llm_butler_app/core/table/table_plan.dart';
import 'package:llm_butler_app/core/table/table_plan_generator.dart';
import 'package:llm_butler_app/core/table/table_receipt.dart';
import 'package:llm_butler_app/core/table/table_share.dart';

class _Opts {
  String connect = '';
  String adminToken = '';
  String model = 'local';
  bool skipChat = false;
}

_Opts _parseArgs(List<String> argv) {
  final o = _Opts();
  for (var i = 0; i < argv.length; i++) {
    switch (argv[i]) {
      case '--connect':
        o.connect = argv[++i];
        break;
      case '--admin-token':
        o.adminToken = argv[++i];
        break;
      case '--model':
        o.model = argv[++i];
        break;
      case '--skip-chat':
        o.skipChat = true;
        break;
    }
  }
  return o;
}

int _passed = 0;
int _failed = 0;

Future<void> _step(String name, Future<void> Function() body) async {
  final sw = Stopwatch()..start();
  try {
    await body();
    _passed++;
    print('  [PASS] $name（${sw.elapsedMilliseconds} ms）');
  } catch (e) {
    _failed++;
    print('  [FAIL] $name：$e');
  }
}

void _expect(bool cond, String msg) {
  if (!cond) throw StateError(msg);
}

const _sampleCsv = '''
部门,姓名,金额
销售,张三,100
销售,李四,300
技术,王五,200
技术,赵六,n/a
''';

Future<void> main(List<String> argv) async {
  final o = _parseArgs(argv);
  if (o.connect.isEmpty) {
    print('用法：dart run tool/e2e_smoke.dart --connect "<连接串>" '
        '[--admin-token <令牌>] [--model local] [--skip-chat]');
    exit(2);
  }

  print('== llm-butler 核心协议层联调冒烟 ==');
  final api = ApiClient(transport: IOApiTransport());

  ConnectInfo? info;
  String base = '';
  String token = '';
  HostStatus? host;

  await _step('连接串解析（直签模式）', () async {
    info = parseConnectString(o.connect);
    _expect(info!.mode == 'token', '需要直签令牌模式连接串，实际 mode=${info!.mode}');
    _expect(info!.token.isNotEmpty, '连接串缺少令牌');
    base = info!.baseUrl;
    token = info!.token;
    print('     host=${info!.host}:${info!.port} hostName=${info!.hostName} '
        'instance=${info!.instanceId}');
  });

  await _step('/v1/status 状态与中文结论', () async {
    final j = await api.getJson('$base/v1/status', bearer: token);
    host = HostStatus.tryParse(j);
    _expect(host != null, '/v1/status 解析失败');
    _expect(host!.summary.isNotEmpty, '缺少中文结论 summary');
    _expect(host!.details.modelReady, '模型未就绪：${host!.summary.join('；')}');
    print('     结论：${host!.summary.first}');
    print('     模型=${host!.model} 协议=v${host!.protocolVersion} '
        '视觉=${host!.details.vision} 上下文=${host!.details.context}');
  });

  await _step('/v1/me 设备身份', () async {
    final j = await api.getJson('$base/v1/me', bearer: token);
    final me = DeviceIdentity.fromJson(j);
    _expect(me.id.isNotEmpty, '缺少设备 id');
    _expect(me.role == 'device', '直签新设备应为 device 角色，实际 ${me.role}');
    print('     id=${me.id} label=${me.label} role=${me.role} status=${me.status}');
  });

  if (!o.skipChat) {
    final transport = IOChatTransport();
    await _step('对话 SSE 流式（真实模型）', () async {
      final buf = StringBuffer();
      var reasoning = 0;
      var terminated = false;
      String? err;
      final sw = Stopwatch()..start();
      await for (final ev in transport
          .chat(
            baseUrl: base,
            token: token,
            body: {
              'model': o.model,
              'stream': true,
              'messages': [
                {'role': 'user', 'content': '用一句话回答：1+1 等于几？'},
              ],
            },
            requestId: 'e2e-chat-${DateTime.now().millisecondsSinceEpoch}',
          )
          .timeout(const Duration(minutes: 3))) {
        switch (ev.kind) {
          case ChatEventKind.contentDelta:
            buf.write(ev.text ?? '');
            break;
          case ChatEventKind.reasoningDelta:
            reasoning++;
            break;
          case ChatEventKind.finishReason:
          case ChatEventKind.done:
            terminated = true;
            break;
          case ChatEventKind.error:
            err = ev.error ?? '未知错误';
            break;
          case ChatEventKind.meta:
            break;
        }
      }
      _expect(err == null, '流式错误：$err');
      _expect(terminated, '未收到终止帧（连接中断）');
      final text = buf.toString().trim();
      _expect(text.isNotEmpty, '回答正文为空');
      print('     首字耗时 ${sw.elapsedMilliseconds} ms 后累计；思考增量=$reasoning；'
          '正文=${text.replaceAll('\n', ' ').substring(0, text.length.clamp(0, 60))}');
    });
  }

  await _step('端侧表格：真实模型生成受限计划 → 校验 → 执行 → 回执', () async {
    final raw = parseDelimited(_sampleCsv);
    final sheet = buildSheet('销售.csv', raw).sheet;
    _expect(sheet.headers.join(',') == '部门,姓名,金额', '表头解析异常：${sheet.headers}');
    final gen = TablePlanGenerator(
      transport: IOChatTransport(),
      baseUrl: base,
      token: token,
      model: o.model,
    );
    final g = await gen
        .generate(sheet: sheet, need: '各部门的金额合计，按金额从高到低')
        .timeout(const Duration(minutes: 3));
    final plan = validateTablePlan(
      extractTablePlanJson(g.rawText),
      sheet.headers,
    );
    print('     计划：${plan.summary}');
    final sw = Stopwatch()..start();
    final res = const TableExecutor().execute(sheet, plan);
    final receipt = TableReceipt(
      fileName: '销售.csv',
      sheetName: sheet.name,
      scannedRows: res.scannedRows,
      matchedRows: res.matchedRows,
      resultRows: res.rows.length,
      rowLimitReached: false,
      colLimitReached: false,
      limitTruncated: res.truncatedByLimit,
      elapsedMs: sw.elapsedMilliseconds,
      at: DateTime.now(),
    );
    _expect(res.headers.isNotEmpty && res.rows.isNotEmpty, '执行结果为空：${res.notes}');
    print('     结果列=${res.headers} 行=${res.rows}');
    print('     回执：${receipt.summary}');
    final share = buildTableShareText(
      fileName: '销售.csv',
      sheetName: sheet.name,
      headers: res.headers,
      rows: res.rows,
      notes: res.notes,
      receiptSummary: receipt.summary,
    );
    _expect(share.contains('【表格统计结果】') && share.contains('| '), '分享文本格式异常');
  });

  if (o.adminToken.isNotEmpty) {
    final admin = AdminApi(api, baseUrl: base, token: o.adminToken);
    await _step('管理接口：状态 / 设备列表 / 申请列表', () async {
      final st = await admin.status();
      _expect(st != null, '/admin/status 解析失败');
      final users = await admin.users();
      final reqs = await admin.requests();
      _expect(users.isNotEmpty, '设备列表为空');
      print('     设备 ${users.length} 个，待审批 ${reqs.length} 条');
    });

    await _step('申请码绑定全流程：创建 → 提交 → 待批准 → 批准 → 领取 → 吊销', () async {
      final created = await admin.createRequest('e2e-smoke 临时设备');
      _expect(created.id.isNotEmpty && created.code.isNotEmpty, '创建申请码失败');
      _expect(created.connect.contains('mode=request'), '申请码连接串格式异常');
      final code = created.code;

      // App 侧：提交申请（申请码模式，无 Bearer）
      final nonce = 'e2e-nonce-${DateTime.now().millisecondsSinceEpoch}';
      final applied = await api.postJson('$base/v1/requests', {
        'code': code,
        'nonce': nonce,
        'label': 'e2e-smoke 临时设备',
        'platform': 'smoke',
      });
      final rid = applied['id']?.toString() ?? '';
      _expect(rid.isNotEmpty, '提交申请未返回 id');

      // 待批准轮询
      final pending = await api.getJson('$base/v1/requests/$rid', bearer: code);
      _expect(pending['status'] == 'pending',
          '批准前状态应为 pending，实际 ${pending['status']}');

      // 所有者批准
      await admin.approve(rid);
      final active = await api.getJson('$base/v1/requests/$rid', bearer: code);
      _expect(active['status'] == 'active',
          '批准后状态应为 active，实际 ${active['status']}');

      // 一次性领取
      final claim = await api.postJson(
          '$base/v1/requests/$rid/claim', {'nonce': nonce},
          bearer: code);
      final newToken = claim['token']?.toString() ?? '';
      _expect(newToken.isNotEmpty, '领取未返回令牌');
      final me2 = DeviceIdentity.fromJson(
          await api.getJson('$base/v1/me', bearer: newToken));
      _expect(me2.role == 'device', '新绑定设备角色应为 device，实际 ${me2.role}');

      // 重放领取必须失败（一次性）
      var replayed = false;
      try {
        await api.postJson(
            '$base/v1/requests/$rid/claim', {'nonce': nonce},
            bearer: code);
        replayed = true;
      } on ApiException {
        replayed = false;
      }
      _expect(!replayed, '领取令牌可被重放');

      // 吊销后令牌立即失效
      await admin.revoke(me2.id);
      var revoked = false;
      try {
        await api.getJson('$base/v1/status', bearer: newToken);
      } on ApiException catch (e) {
        revoked = e.statusCode == 401;
      }
      _expect(revoked, '吊销后令牌仍可用');
      print('     申请 ${created.id} → 批准 → 领取（${me2.id}）→ 吊销 全链路通过');
    });
  } else {
    print('  [SKIP] 管理接口与申请码全流程（未提供 --admin-token）');
  }

  print('\n== 汇总：通过 $_passed 项，失败 $_failed 项 ==');
  exit(_failed == 0 ? 0 : 1);
}
