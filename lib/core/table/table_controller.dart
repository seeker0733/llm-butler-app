/// 端侧表格控制器：选文件 → 解析与概览 → 生成受限计划 → 白名单校验 →
/// 确定性执行 → 完成回执。
library;

import 'package:flutter/foundation.dart';

import '../chat/chat_transport.dart';
import '../network/native_http.dart';
import 'table_executor.dart';
import 'table_limits.dart';
import 'table_overview.dart';
import 'table_plan.dart';
import 'table_plan_generator.dart';
import 'table_reader.dart';
import 'table_receipt.dart';
import 'table_sheet.dart';

enum TablePhase { idle, parsed, planning, done, failed }

class TableController extends ChangeNotifier {
  TableController({
    required this.baseUrl,
    required this.token,
    required this.model,
    ChatTransport? transport,
    this.idFactory,
  }) : transport = transport ?? AppTransports.chat;

  final String baseUrl;
  final String token;
  final String model;
  final ChatTransport transport;
  final String Function()? idFactory;

  TablePhase phase = TablePhase.idle;
  String? error;
  TableReadResult? data;
  int sheetIndex = 0;
  String? need;
  TablePlan? plan;
  TableExecutionResult? result;
  TableReceipt? receipt;

  TableSheet? get sheet {
    final d = data;
    if (d == null || sheetIndex < 0 || sheetIndex >= d.sheets.length) {
      return null;
    }
    return d.sheets[sheetIndex];
  }

  TableOverview? get overview {
    final s = sheet;
    final d = data;
    if (s == null || d == null) return null;
    return TableOverview.fromSheet(
      s,
      fileName: d.fileName,
      rowLimitReached: d.rowLimitReached,
      colLimitReached: d.colLimitReached,
    );
  }

  bool get planning => phase == TablePhase.planning;

  /// 读取用户选择的文件字节并解析（失败给出中文原因）。
  void loadBytes(String fileName, List<int> bytes) {
    try {
      data = readTableBytes(fileName, bytes);
      sheetIndex = 0;
      plan = null;
      result = null;
      receipt = null;
      error = null;
      phase = TablePhase.parsed;
    } on TableException catch (e) {
      data = null;
      plan = null;
      result = null;
      receipt = null;
      error = e.message;
      phase = TablePhase.failed;
    } catch (e) {
      data = null;
      plan = null;
      result = null;
      receipt = null;
      error = '读取表格失败：$e';
      phase = TablePhase.failed;
    }
    notifyListeners();
  }

  /// 切换工作表（清空上一次的分析结果）。
  void selectSheet(int index) {
    final d = data;
    if (d == null || index < 0 || index >= d.sheets.length) return;
    if (index == sheetIndex) return;
    sheetIndex = index;
    plan = null;
    result = null;
    receipt = null;
    error = null;
    phase = TablePhase.parsed;
    notifyListeners();
  }

  /// 按自然语言需求生成受限计划并确定性执行，产出结果与回执。
  Future<void> analyze(String needText) async {
    final s = sheet;
    final d = data;
    if (s == null || d == null) return;
    final trimmed = needText.trim();
    if (trimmed.isEmpty) {
      error = '请先输入统计需求（例如：各部门的金额合计）';
      phase = TablePhase.failed;
      notifyListeners();
      return;
    }
    need = trimmed;
    error = null;
    plan = null;
    result = null;
    receipt = null;
    phase = TablePhase.planning;
    notifyListeners();

    final gen = TablePlanGenerator(
      transport: transport,
      baseUrl: baseUrl,
      token: token,
      model: model,
      idFactory: idFactory,
    );
    try {
      final g = await gen.generate(sheet: s, need: trimmed);
      plan = g.plan;
      final sw = Stopwatch()..start();
      final ex = const TableExecutor().execute(s, g.plan);
      sw.stop();
      result = ex;
      receipt = TableReceipt(
        fileName: d.fileName,
        sheetName: s.name,
        scannedRows: ex.scannedRows,
        matchedRows: ex.matchedRows,
        resultRows: ex.rows.length,
        rowLimitReached: d.rowLimitReached,
        colLimitReached: d.colLimitReached,
        limitTruncated: ex.truncatedByLimit,
        elapsedMs: sw.elapsedMilliseconds,
        at: DateTime.now(),
      );
      phase = TablePhase.done;
    } on TableException catch (e) {
      error = e.message;
      phase = TablePhase.failed;
    } catch (e) {
      error = '分析失败：$e';
      phase = TablePhase.failed;
    }
    notifyListeners();
  }

  /// 清空已选文件与结果，回到初始状态。
  void reset() {
    data = null;
    sheetIndex = 0;
    need = null;
    plan = null;
    result = null;
    receipt = null;
    error = null;
    phase = TablePhase.idle;
    notifyListeners();
  }
}
