/// 确定性执行器：在端侧按受限计划做筛选 / 分组 / 聚合 / 排序 / 截断。
///
/// 语义对齐服务端 `table.py` 的 `query()`：
/// - 筛选：数值列与数值比较时按数值比较，否则按大小写不敏感文本比较；
///   `>` `>=` `<` `<=` 仅在两侧都是数值时成立；
/// - 聚合：分组键按首次出现顺序分桶；非数值单元格忽略并计数；`*` 仅计数；
/// - 排序：数值排在文本前，降序仅影响数值，文本保持升序；
/// - 截断：返回前 limit 行并给出说明。
library;

import 'dart:math' as math;

import 'table_limits.dart';
import 'table_math.dart';
import 'table_plan.dart';
import 'table_sheet.dart';

class TableExecutionResult {
  final List<String> headers;
  final List<List<String>> rows;
  final List<String> notes;

  /// 扫描的数据行数（工作表总行数）。
  final int scannedRows;

  /// 命中筛选条件的行数。
  final int matchedRows;

  /// 排序后、截断前的总行数。
  final int totalRows;

  /// 是否因 limit 截断。
  final bool truncatedByLimit;

  const TableExecutionResult({
    required this.headers,
    required this.rows,
    required this.notes,
    required this.scannedRows,
    required this.matchedRows,
    required this.totalRows,
    required this.truncatedByLimit,
  });
}

class TableExecutor {
  const TableExecutor();

  TableExecutionResult execute(TableSheet sheet, TablePlan plan) {
    final idx = sheet.index();
    final matched = <List<String>>[];
    for (final r in sheet.rows) {
      if (_match(r, idx, plan.filters)) matched.add(r);
    }
    final scanned = sheet.height;
    if (matched.isEmpty) {
      return TableExecutionResult(
        headers: plan.columns.isNotEmpty ? plan.columns : sheet.headers,
        rows: const [],
        notes: const ['没有符合筛选条件的行'],
        scannedRows: scanned,
        matchedRows: 0,
        totalRows: 0,
        truncatedByLimit: false,
      );
    }

    final notes = <String>[];
    List<String> outHeaders;
    List<List<String>> outRows;

    if (plan.groupBy.isNotEmpty || plan.aggs.isNotEmpty) {
      final aggs = plan.aggs.isEmpty
          ? const [TableAgg(column: '*', op: 'count')]
          : plan.aggs;
      outHeaders = [
        ...plan.groupBy,
        for (final a in aggs)
          a.column == '*' ? '行数' : '${a.column}_${a.op}',
      ];
      // 分组键按「值」判等（List 默认按引用比较，不能直接当 Map 键）
      final buckets = <String, (List<String>, List<List<String>>)>{};
      for (final r in matched) {
        final key = [for (final g in plan.groupBy) r[idx[g]!]];
        final k = key.join('\u0000');
        buckets.putIfAbsent(k, () => (key, <List<String>>[])).$2.add(r);
      }
      var skipped = 0;
      outRows = [];
      for (final entry in buckets.values) {
        final row = [...entry.$1];
        final items = entry.$2;
        for (final a in aggs) {
          if (a.op == 'count') {
            if (a.column == '*') {
              row.add('${items.length}');
            } else {
              final ci = idx[a.column]!;
              row.add('${items.where((r) => r[ci].trim().isNotEmpty).length}');
            }
            continue;
          }
          final ci = idx[a.column]!;
          final nums = <double>[];
          for (final r in items) {
            final n = parseNumber(r[ci]);
            if (n != null) nums.add(n);
          }
          skipped += items.length - nums.length;
          if (nums.isEmpty) {
            row.add('');
            continue;
          }
          switch (a.op) {
            case 'sum':
              row.add(formatNumber(nums.fold(0.0, (x, y) => x + y)));
            case 'avg':
              row.add(formatNumber(
                  nums.fold(0.0, (x, y) => x + y) / nums.length));
            case 'min':
              row.add(formatNumber(nums.reduce(math.min)));
            case 'max':
              row.add(formatNumber(nums.reduce(math.max)));
            default:
              row.add('');
          }
        }
        outRows.add(row);
      }
      if (skipped > 0) {
        notes.add('聚合时有 $skipped 个非数值单元格被忽略');
      }
      if (plan.groupBy.isEmpty) {
        notes.add('未指定 group_by，已对全部命中行做整体汇总');
      }
    } else {
      outHeaders =
          plan.columns.isNotEmpty ? plan.columns : List<String>.of(sheet.headers);
      final chosen = [for (final c in outHeaders) idx[c]!];
      outRows = [
        for (final r in matched) [for (final i in chosen) r[i]]
      ];
    }

    final sortCol = plan.sortBy;
    if (sortCol != null) {
      var si = outHeaders.indexOf(sortCol);
      if (si < 0) {
        // 模型常把聚合结果的排序写成源列名（如「金额」），而结果列是
        // 「金额_sum」。仅当该源列在结果中恰好对应一个聚合输出列时按它排序；
        // 对应多个（如同时 sum 与 avg）时仍报错，避免歧义。
        final aliases = [
          for (final a in plan.aggs)
            if (a.column == sortCol) '${a.column}_${a.op}',
        ];
        if (aliases.length == 1) si = outHeaders.indexOf(aliases.single);
      }
      if (si < 0) {
        throw TableException(
            '排序列不存在于结果中：$sortCol（结果列：${outHeaders.join('、')}）');
      }
      final indexed = [
        for (var i = 0; i < outRows.length; i++) (i, outRows[i])
      ];
      indexed.sort((a, b) {
        final c = _compareSort(a.$2[si], b.$2[si], desc: plan.desc);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
      outRows = [for (final e in indexed) e.$2];
    }

    final total = outRows.length;
    var truncated = false;
    if (plan.limit > 0 && plan.limit < total) {
      outRows = outRows.sublist(0, plan.limit);
      truncated = true;
      notes.add('仅显示前 ${plan.limit} / $total 行；可加大 limit 或加筛选条件');
    }

    return TableExecutionResult(
      headers: outHeaders,
      rows: outRows,
      notes: notes,
      scannedRows: scanned,
      matchedRows: matched.length,
      totalRows: total,
      truncatedByLimit: truncated,
    );
  }

  bool _match(List<String> row, Map<String, int> idx, List<TableFilter> filters) {
    for (final f in filters) {
      final cell = row[idx[f.column]!];
      switch (f.op) {
        case 'empty':
          if (cell.trim().isNotEmpty) return false;
          continue;
        case 'not_empty':
          if (cell.trim().isEmpty) return false;
          continue;
        case 'contains':
          if (!cell.toLowerCase().contains(f.value.toLowerCase())) {
            return false;
          }
          continue;
      }
      final a = parseNumber(cell);
      final b = parseNumber(f.value);
      if (f.op == '>' || f.op == '>=' || f.op == '<' || f.op == '<=') {
        if (a == null || b == null) return false;
        final ok = switch (f.op) {
          '>' => a > b,
          '>=' => a >= b,
          '<' => a < b,
          _ => a <= b,
        };
        if (!ok) return false;
        continue;
      }
      // = / !=：两侧都是数值时按数值比较，否则大小写不敏感文本比较
      if (a != null && b != null) {
        if (f.op == '=' && !(a == b)) return false;
        if (f.op == '!=' && !(a != b)) return false;
      } else {
        final left = cell.toLowerCase();
        final right = f.value.toLowerCase();
        if (f.op == '=' && !(left == right)) return false;
        if (f.op == '!=' && !(left != right)) return false;
      }
    }
    return true;
  }

  int _compareSort(String va, String vb, {required bool desc}) {
    final na = parseNumber(va);
    final nb = parseNumber(vb);
    if (na != null && nb != null) {
      final a = desc ? -na : na;
      final b = desc ? -nb : nb;
      return a.compareTo(b);
    }
    if (na != null) return -1; // 数值排在文本前
    if (nb != null) return 1;
    return va.toLowerCase().compareTo(vb.toLowerCase());
  }
}
