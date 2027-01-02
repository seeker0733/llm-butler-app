/// 轻量 Markdown 渲染：标题、加粗、斜体、行内代码、代码块、列表、引用与分隔线。
///
/// 不引入外部依赖；纯文本直接走普通 Text，保持既有行为与测试语义一致。
library;

import 'package:material_ui/material_ui.dart';

/// 判断是否需要走 Markdown 渲染（纯文本快速路径）。
bool containsMarkdown(String s) {
  if (s.contains('**') || s.contains('`') || s.contains('[')) {
    // `[` 仅当形如 [text](url) 才算链接，避免普通方括号误判。
    if (s.contains('**') || s.contains('`') ||
        RegExp(r'\[[^\]]+\]\([^)]+\)').hasMatch(s)) {
      return true;
    }
  }
  return RegExp(r'(^|\n)\s*(#{1,4}\s|[-*+]\s|\d+\.\s|>\s|```|---)',
      multiLine: true).hasMatch(s);
}

/// 构建行内富文本片段。
List<InlineSpan> buildInlineSpans(
  String text, {
  required TextStyle base,
  required ColorScheme cs,
}) {
  final out = <InlineSpan>[];
  final pattern = RegExp(
    r'(\*\*([^*]+)\*\*|`([^`]+)`|\*([^*]+)\*|\[([^\]]+)\]\([^)]+\))',
  );
  var start = 0;
  for (final m in pattern.allMatches(text)) {
    if (m.start > start) {
      out.add(TextSpan(text: text.substring(start, m.start), style: base));
    }
    if (m.group(2) != null) {
      out.add(TextSpan(
          text: m.group(2),
          style: base.copyWith(fontWeight: FontWeight.w600)));
    } else if (m.group(3) != null) {
      out.add(TextSpan(
        text: m.group(3),
        style: base.copyWith(
          fontFamily: 'Menlo',
          fontSize: (base.fontSize ?? 13.5) - 1,
          color: cs.primary,
        ),
      ));
    } else if (m.group(4) != null) {
      out.add(TextSpan(
          text: m.group(4), style: base.copyWith(fontStyle: FontStyle.italic)));
    } else if (m.group(5) != null) {
      out.add(TextSpan(
          text: m.group(5),
          style: base.copyWith(
              color: cs.primary, decoration: TextDecoration.underline)));
    }
    start = m.end;
  }
  if (start < text.length) {
    out.add(TextSpan(text: text.substring(start), style: base));
  }
  return out.isEmpty ? [TextSpan(text: text, style: base)] : out;
}

class MarkdownText extends StatelessWidget {
  const MarkdownText(
    this.data, {
    super.key,
    this.style,
  });

  final String data;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final base = style ?? Theme.of(context).textTheme.bodyMedium ??
        const TextStyle(fontSize: 13.5, height: 1.55);
    if (!containsMarkdown(data)) {
      return Text(data, key: key, style: base);
    }
    return _Blocks(data: data, base: base, cs: cs);
  }
}

class _Blocks extends StatelessWidget {
  const _Blocks({required this.data, required this.base, required this.cs});

  final String data;
  final TextStyle base;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    final lines = data.replaceAll('\r\n', '\n').split('\n');
    final widgets = <Widget>[];
    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      if (trimmed.isEmpty) {
        i++;
        continue;
      }
      if (trimmed.startsWith('```')) {
        final code = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          code.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        widgets.add(_codeBlock(code.join('\n')));
        continue;
      }
      final heading = RegExp(r'^(#{1,4})\s+(.*)$').firstMatch(trimmed);
      if (heading != null) {
        final level = heading.group(1)!.length;
        final size = switch (level) {
          1 => 16.0,
          2 => 15.0,
          3 => 14.0,
          _ => 13.5,
        };
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text.rich(TextSpan(
            children: buildInlineSpans(heading.group(2)!,
                base: base.copyWith(
                    fontSize: size,
                    fontWeight: FontWeight.w600,
                    height: 1.4),
                cs: cs),
          )),
        ));
        i++;
        continue;
      }
      if (RegExp(r'^([-*_])\1{2,}$').hasMatch(trimmed)) {
        widgets.add(const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1)));
        i++;
        continue;
      }
      final listMatch =
          RegExp(r'^(\s*)([-*+]|\d+\.)\s+(.*)$').firstMatch(line);
      if (listMatch != null) {
        final items = <({String bullet, String text})>[];
        while (i < lines.length) {
          final m =
              RegExp(r'^(\s*)([-*+]|\d+\.)\s+(.*)$').firstMatch(lines[i]);
          if (m == null) break;
          items.add((bullet: m.group(2)!, text: m.group(3)!));
          i++;
        }
        for (final it in items) {
          widgets.add(Padding(
            padding: const EdgeInsets.only(left: 8, top: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 20,
                  child: Text(it.bullet,
                      style: base.copyWith(color: cs.primary, height: 1.55)),
                ),
                Expanded(
                  child: Text.rich(TextSpan(
                      children: buildInlineSpans(it.text, base: base, cs: cs))),
                ),
              ],
            ),
          ));
        }
        continue;
      }
      if (trimmed.startsWith('>')) {
        final quote = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          quote.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        widgets.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: const BorderRadius.only(
              topRight: Radius.circular(6),
              bottomRight: Radius.circular(6),
            ),
            border: Border(left: BorderSide(color: cs.primary, width: 2)),
          ),
          child: Text.rich(TextSpan(
              children: buildInlineSpans(quote.join('\n'),
                  base: base.copyWith(color: cs.outline), cs: cs))),
        ));
        continue;
      }
      final para = <String>[trimmed];
      i++;
      while (i < lines.length &&
          lines[i].trim().isNotEmpty &&
          !RegExp(r'^\s*(#{1,4}\s|[-*+]\s|\d+\.\s|>\s|```|---)')
              .hasMatch(lines[i])) {
        para.add(lines[i].trim());
        i++;
      }
      widgets.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text.rich(TextSpan(
            children: buildInlineSpans(para.join('\n'), base: base, cs: cs))),
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  Widget _codeBlock(String code) => Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          code,
          style: TextStyle(
            fontFamily: 'Menlo',
            fontSize: 12,
            color: cs.onSurface,
            height: 1.5,
          ),
        ),
      );
}
