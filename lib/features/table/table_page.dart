/// 表格页：选文件前明示上限与格式支持；解析后展示概览；
/// 输入自然语言需求 → 主机模型生成受限计划 → 端侧白名单校验与确定性执行 →
/// 结果表与完成回执。
library;

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/share/share_service.dart';
import '../../core/table/table_controller.dart';
import '../../core/table/table_limits.dart';
import '../../core/table/table_overview.dart';
import '../../core/table/table_plan.dart';
import '../../core/table/table_share.dart';
import '../share/share_notice.dart';

/// 用户选中的表格文件（文件名 + 字节）。
class TablePickedFile {
  final String name;
  final List<int> bytes;
  const TablePickedFile(this.name, this.bytes);
}

typedef TableFilePick = Future<TablePickedFile?> Function();

/// 默认文件选择：系统文件选择器，仅允许 CSV / TSV / XLSX / ODS。
Future<TablePickedFile?> pickTableFile() async {
  final f = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['csv', 'tsv', 'xlsx', 'ods'],
  );
  if (f == null) return null;
  final bytes = await f.readAsBytes();
  return TablePickedFile(f.name, bytes);
}

class TablePage extends StatefulWidget {
  const TablePage({
    super.key,
    required this.controller,
    this.filePicker,
    this.shareService,
  });

  final TableController controller;

  /// 测试注入用：自定义文件选择；默认调用系统文件选择器。
  final TableFilePick? filePicker;

  /// 测试注入用：自定义分享服务；默认调用系统分享面板。
  final ShareService? shareService;

  @override
  State<TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<TablePage> {
  final _needCtrl = TextEditingController();
  late final ShareService _share = widget.shareService ?? ShareService();
  bool _showStats = false;
  bool _picking = false;

  @override
  void dispose() {
    _needCtrl.dispose();
    widget.controller.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final picker = widget.filePicker ?? pickTableFile;
      final picked = await picker();
      if (picked != null && mounted) {
        widget.controller.loadBytes(picked.name, picked.bytes);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('无法打开文件选择器：$e')));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _analyze() async {
    await widget.controller.analyze(_needCtrl.text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('表格')),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final c = widget.controller;
          final data = c.data;
          final sheet = c.sheet;
          final overview = c.overview;
          return Column(
            children: [
              if (c.error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: _ErrorCard(message: c.error!),
                ),
              Expanded(
                child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _NoticeCard(),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.icon(
                    key: const Key('table-pick-btn'),
                    onPressed: _picking ? null : _pick,
                    icon: const Icon(Icons.table_chart_outlined),
                    label: const Text('选择表格文件'),
                  ),
                  const SizedBox(width: 8),
                  if (data != null)
                    TextButton(
                      key: const Key('table-reset-btn'),
                      onPressed: c.planning ? null : c.reset,
                      child: const Text('清空'),
                    ),
                ],
              ),
              if (data != null && sheet != null && overview != null) ...[
                const SizedBox(height: 12),
                _FileCard(
                  fileName: data.fileName,
                  formatLabel: data.format.label,
                  sheet: sheet.name,
                  overview: overview,
                ),
                if (data.sheets.length > 1) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < data.sheets.length; i++)
                        ChoiceChip(
                          key: Key('sheet-$i'),
                          label: Text(data.sheets[i].name),
                          selected: i == c.sheetIndex,
                          onSelected: c.planning
                              ? null
                              : (_) => c.selectSheet(i),
                        ),
                    ],
                  ),
                ],
                if (data.rowLimitReached || data.colLimitReached) ...[
                  const SizedBox(height: 8),
                  _LimitBanner(
                    rowLimitReached: data.rowLimitReached,
                    colLimitReached: data.colLimitReached,
                  ),
                ],
                const SizedBox(height: 12),
                _SectionTitle('表头（${sheet.width} 列）'),
                Wrap(
                  key: const Key('table-headers'),
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final h in sheet.headers)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(h, style: const TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _SectionTitle('前 ${overview.previewRows.length} 行预览'),
                    const Spacer(),
                    TextButton(
                      key: const Key('stats-toggle'),
                      onPressed: () => setState(() => _showStats = !_showStats),
                      child: Text(_showStats ? '收起列概况' : '展开列概况'),
                    ),
                  ],
                ),
                _PreviewTable(overview: overview),
                if (_showStats) _StatsBlock(columns: overview.columns),
                const SizedBox(height: 16),
                _SectionTitle('用自然语言描述要做的统计'),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('table-need-input'),
                  controller: _needCtrl,
                  enabled: !c.planning,
                  decoration: const InputDecoration(
                    hintText: '例如：各部门的金额合计，按金额从高到低',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) {
                    if (!c.planning) unawaited(_analyze());
                  },
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    key: const Key('table-analyze-btn'),
                    onPressed: c.planning ? null : () => unawaited(_analyze()),
                    icon: const Icon(Icons.auto_awesome_outlined),
                    label: const Text('开始分析'),
                  ),
                ),
                if (c.planning) ...[
                  const SizedBox(height: 12),
                  Row(
                    key: const Key('table-planning'),
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text('正在让主机模型生成统计计划（仅发送表头与需求）',
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ],
                if (c.plan != null) ...[
                  const SizedBox(height: 12),
                  _PlanCard(plan: c.plan!),
                ],
                if (c.result != null) ...[
                  const SizedBox(height: 12),
                  _SectionTitle('统计结果（${c.result!.rows.length} 行）'),
                  const SizedBox(height: 6),
                  _ResultTable(
                    headers: c.result!.headers,
                    rows: c.result!.rows,
                    notes: c.result!.notes,
                  ),
                ],
                if (c.receipt != null) ...[
                  const SizedBox(height: 12),
                  _ReceiptCard(
                    summary: c.receipt!.summary,
                    badges: c.receipt!.limitBadges,
                  ),
                ],
                if (c.result != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('table-share-btn'),
                      onPressed: () => unawaited(shareWithNotice(
                        context,
                        _share,
                        buildTableShareText(
                          fileName: data.fileName,
                          sheetName: sheet.name,
                          headers: c.result!.headers,
                          rows: c.result!.rows,
                          notes: c.result!.notes,
                          receiptSummary: c.receipt?.summary,
                        ),
                        subject: '表格统计结果',
                      )),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('分享结果'),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 24),
            ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.titleSmall);
}

class _NoticeCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: const Key('table-notice'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('使用前须知', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            '支持格式：CSV / TSV / XLSX / ODS（不支持旧版 .xls，请先另存为 .xlsx 或 .csv）。\n'
            '单表上限：$kTableMaxRows 行 × $kTableMaxCols 列，超出部分不参与统计并会在回执中标注。\n'
            '明细数据只在手机本地计算，仅把表头和你的需求发给主机模型生成统计计划。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: const Key('table-error'),
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(message,
          style: TextStyle(color: cs.onErrorContainer, fontSize: 13)),
    );
  }
}

class _LimitBanner extends StatelessWidget {
  const _LimitBanner(
      {required this.rowLimitReached, required this.colLimitReached});
  final bool rowLimitReached;
  final bool colLimitReached;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final parts = <String>[
      if (rowLimitReached) '已达 $kTableMaxRows 行上限，仅读取前 $kTableMaxRows 行',
      if (colLimitReached) '已达 $kTableMaxCols 列上限，仅读取前 $kTableMaxCols 列',
    ];
    return Container(
      key: const Key('table-limit-warning'),
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '${parts.join('；')}，统计结果基于已读取部分。',
        style: TextStyle(color: cs.onTertiaryContainer, fontSize: 13),
      ),
    );
  }
}

class _FileCard extends StatelessWidget {
  const _FileCard({
    required this.fileName,
    required this.formatLabel,
    required this.sheet,
    required this.overview,
  });

  final String fileName;
  final String formatLabel;
  final String sheet;
  final TableOverview overview;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('table-file-card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(fileName,
                style: Theme.of(context).textTheme.titleSmall,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(
              '$formatLabel · 工作表 $sheet · ${overview.sizeLabel}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewTable extends StatelessWidget {
  const _PreviewTable({required this.overview});
  final TableOverview overview;

  @override
  Widget build(BuildContext context) {
    if (overview.previewRows.isEmpty) {
      return Text('（没有数据行）', style: Theme.of(context).textTheme.bodySmall);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        key: const Key('table-preview'),
        headingRowHeight: 36,
        dataRowMinHeight: 32,
        dataRowMaxHeight: 40,
        columnSpacing: 18,
        horizontalMargin: 8,
        columns: [
          for (final h in overview.headers) DataColumn(label: Text(h)),
        ],
        rows: [
          for (final r in overview.previewRows)
            DataRow(
              cells: [
                for (var i = 0; i < overview.headers.length; i++)
                  DataCell(Text(i < r.length ? r[i] : '',
                      style: const TextStyle(fontSize: 12))),
              ],
            ),
        ],
      ),
    );
  }
}

class _StatsBlock extends StatelessWidget {
  const _StatsBlock({required this.columns});
  final List<ColumnStat> columns;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('table-stats'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final c in columns)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text('${c.name}：${c.label}',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan});
  final TablePlan plan;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      key: const Key('table-plan-card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('统计计划（端侧白名单校验通过）',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(plan.summary, style: Theme.of(context).textTheme.bodyMedium),
            if (plan.reason != null && plan.reason!.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('模型说明：${plan.reason}',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.outline)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ResultTable extends StatelessWidget {
  const _ResultTable({
    required this.headers,
    required this.rows,
    required this.notes,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (rows.isEmpty)
          Text('没有符合筛选条件的行',
              key: const Key('table-empty-result'),
              style: Theme.of(context).textTheme.bodyMedium)
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              key: const Key('table-result'),
              headingRowHeight: 36,
              dataRowMinHeight: 32,
              dataRowMaxHeight: 40,
              columnSpacing: 18,
              horizontalMargin: 8,
              columns: [
                for (final h in headers) DataColumn(label: Text(h)),
              ],
              rows: [
                for (final r in rows)
                  DataRow(
                    cells: [
                      for (var i = 0; i < headers.length; i++)
                        DataCell(Text(i < r.length ? r[i] : '',
                            style: const TextStyle(fontSize: 12))),
                    ],
                  ),
              ],
            ),
          ),
        for (final n in notes)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('· $n',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.outline)),
          ),
      ],
    );
  }
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.summary, required this.badges});
  final String summary;
  final List<String> badges;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: const Key('table-receipt'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('完成回执', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(summary, style: Theme.of(context).textTheme.bodySmall),
          if (badges.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final b in badges)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: cs.tertiaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(b,
                        style: TextStyle(
                            fontSize: 11, color: cs.onTertiaryContainer)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
