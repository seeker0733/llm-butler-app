/// 端侧表格受限计划：模型只产出「筛选 / 分组 / 聚合 / 排序 / 截断」的结构化
/// JSON，端侧按白名单校验后由 Dart 确定性执行（明细数据不出手机）。
library;

import 'table_limits.dart';

/// 允许的筛选运算符（与执行器一致）。
const List<String> kTableFilterOps = [
  '=',
  '!=',
  '>',
  '>=',
  '<',
  '<=',
  'contains',
  'empty',
  'not_empty',
];

/// 允许的聚合方式。
const List<String> kTableAggOps = ['sum', 'count', 'avg', 'min', 'max'];

const Map<String, String> _opAlias = {
  '==': '=',
  'eq': '=',
  'ne': '!=',
  '包含': 'contains',
  '为空': 'empty',
  '非空': 'not_empty',
};

const Map<String, String> _filterOpLabel = {
  '=': '=',
  '!=': '≠',
  '>': '>',
  '>=': '≥',
  '<': '<',
  '<=': '≤',
  'contains': '包含',
  'empty': '为空',
  'not_empty': '非空',
};

const Map<String, String> _aggOpLabel = {
  'sum': '求和',
  'count': '计数',
  'avg': '平均',
  'min': '最小',
  'max': '最大',
};

/// 计划允许出现的顶层字段（`reason` 仅用于展示，不参与执行）。
const Set<String> _allowedPlanKeys = {
  'filters',
  'group_by',
  'agg',
  'columns',
  'sort_by',
  'desc',
  'limit',
  'reason',
};

class TableFilter {
  final String column;
  final String op;
  final String value;

  const TableFilter({required this.column, required this.op, required this.value});

  String get label {
    if (op == 'empty' || op == 'not_empty') {
      return '$column ${_filterOpLabel[op]}';
    }
    return '$column ${_filterOpLabel[op]} $value';
  }
}

class TableAgg {
  final String column;
  final String op;

  const TableAgg({required this.column, required this.op});

  String get label =>
      column == '*' ? '行数（计数）' : '$column ${_aggOpLabel[op]}';
}

class TablePlan {
  final List<TableFilter> filters;
  final List<String> groupBy;
  final List<TableAgg> aggs;
  final List<String> columns;
  final String? sortBy;
  final bool desc;
  final int limit;
  final String? reason;

  const TablePlan({
    this.filters = const [],
    this.groupBy = const [],
    this.aggs = const [],
    this.columns = const [],
    this.sortBy,
    this.desc = false,
    this.limit = kTableDefaultLimit,
    this.reason,
  });

  bool get isAggregate => groupBy.isNotEmpty || aggs.isNotEmpty;

  /// 中文摘要（给用户看的计划说明）。
  String get summary {
    final parts = <String>[];
    if (filters.isNotEmpty) {
      parts.add('筛选：${filters.map((f) => f.label).join(' 且 ')}');
    }
    if (groupBy.isNotEmpty) {
      parts.add('分组：${groupBy.join('、')}');
    }
    if (aggs.isNotEmpty) {
      parts.add('聚合：${aggs.map((a) => a.label).join('、')}');
    }
    if (!isAggregate && columns.isNotEmpty) {
      parts.add('输出列：${columns.join('、')}');
    }
    if (sortBy != null) {
      parts.add('排序：$sortBy ${desc ? '降序' : '升序'}');
    }
    parts.add('最多返回 $limit 行');
    return parts.join('；');
  }
}

/// 白名单校验：把模型返回的 JSON 转为受限 [TablePlan]；任何越界内容抛中文异常。
TablePlan validateTablePlan(Object? raw, List<String> headers) {
  if (raw is! Map) {
    throw TableException('计划必须是 JSON 对象');
  }
  final map = <String, dynamic>{
    for (final e in raw.entries) e.key.toString(): e.value
  };
  final unknown =
      map.keys.where((k) => !_allowedPlanKeys.contains(k)).toList();
  if (unknown.isNotEmpty) {
    throw TableException('计划包含未允许的字段：${unknown.join('、')}');
  }

  String checkColumn(String name, String what) {
    final n = name.trim();
    if (!headers.contains(n)) {
      throw TableException('$what列名不存在：$n（可用列：${headers.join('、')}）');
    }
    return n;
  }

  // filters
  final filters = <TableFilter>[];
  final rawFilters = map['filters'];
  if (rawFilters != null) {
    if (rawFilters is! List) {
      throw TableException('filters 必须是条件数组');
    }
    for (final item in rawFilters) {
      if (item is! Map) {
        throw TableException('筛选条件格式不对：$item');
      }
      final keys = item.keys.map((k) => k.toString()).toSet();
      final bad = keys.where((k) => !{'column', 'op', 'value'}.contains(k));
      if (bad.isNotEmpty) {
        throw TableException('筛选条件包含未允许的字段：${bad.join('、')}');
      }
      final col = checkColumn(
          (item['column'] ?? '').toString(), '筛选');
      var op = (item['op'] ?? '=').toString().trim();
      op = _opAlias[op] ?? op;
      if (!kTableFilterOps.contains(op)) {
        throw TableException(
            '不支持的筛选运算符：$op（可用：${kTableFilterOps.join('、')}）');
      }
      final rawVal = item['value'];
      final String val;
      if (rawVal == null) {
        val = '';
      } else if (rawVal is num || rawVal is bool || rawVal is String) {
        val = rawVal.toString();
      } else {
        throw TableException('筛选条件的值必须是文本或数值：$rawVal');
      }
      filters.add(TableFilter(column: col, op: op, value: val));
    }
  }

  // group_by
  final groupBy = <String>[];
  final rawGroup = map['group_by'];
  if (rawGroup != null) {
    final list = rawGroup is List ? rawGroup : [rawGroup];
    for (final g in list) {
      if (g is! String && g is! num) {
        throw TableException('分组列名格式不对：$g');
      }
      groupBy.add(checkColumn(g.toString(), '分组'));
    }
  }

  // agg
  final aggs = <TableAgg>[];
  final rawAgg = map['agg'];
  if (rawAgg != null) {
    if (rawAgg is! Map) {
      throw TableException('agg 必须是对象，如 {"金额": "sum"}');
    }
    for (final e in rawAgg.entries) {
      final col = e.key.toString().trim();
      if (col != '*') checkColumn(col, '聚合');
      final ops = e.value is List ? (e.value as List) : [e.value];
      if (ops.isEmpty) {
        throw TableException('聚合方式不能为空：$col');
      }
      for (final o in ops) {
        final op = o.toString().trim().toLowerCase();
        if (!kTableAggOps.contains(op)) {
          throw TableException(
              '不支持的聚合方式：$op（可用：${kTableAggOps.join('、')}）');
        }
        if (col == '*' && op != 'count') {
          throw TableException('列 * 仅支持 count（统计行数）');
        }
        aggs.add(TableAgg(column: col, op: op));
      }
    }
  }

  // columns
  final columns = <String>[];
  final rawCols = map['columns'];
  if (rawCols != null) {
    if (rawCols is! List) {
      throw TableException('columns 必须是列名数组');
    }
    for (final c in rawCols) {
      if (c is! String) {
        throw TableException('输出列名格式不对：$c');
      }
      columns.add(checkColumn(c, '输出'));
    }
  }

  // sort_by：排序在结果列上进行（聚合结果列名如「金额_sum」并非源表头），
  // 因此这里只做非空字符串检查，列是否存在由执行器在结果表头上校验。
  String? sortBy;
  final rawSort = map['sort_by'];
  if (rawSort != null && rawSort.toString().trim().isNotEmpty) {
    sortBy = rawSort.toString().trim();
  }

  // desc
  bool desc = false;
  final rawDesc = map['desc'];
  if (rawDesc != null) {
    if (rawDesc is! bool) {
      throw TableException('desc 必须是 true 或 false');
    }
    desc = rawDesc;
  }

  // limit
  var limit = kTableDefaultLimit;
  final rawLimit = map['limit'];
  if (rawLimit != null) {
    int? n;
    if (rawLimit is int) n = rawLimit;
    if (rawLimit is double && rawLimit == rawLimit.roundToDouble()) {
      n = rawLimit.round();
    }
    if (n == null || n < 1 || n > kTableMaxLimit) {
      throw TableException('limit 必须是 1~$kTableMaxLimit 的整数');
    }
    limit = n;
  }

  String? reason;
  if (map['reason'] != null) {
    reason = map['reason'].toString();
  }

  return TablePlan(
    filters: filters,
    groupBy: groupBy,
    aggs: aggs,
    columns: columns,
    sortBy: sortBy,
    desc: desc,
    limit: limit,
    reason: reason,
  );
}
