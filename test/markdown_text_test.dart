import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/features/chat/markdown_text.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('containsMarkdown：纯文本走快路径，Markdown 构造走渲染', () {
    expect(containsMarkdown('你好！'), isFalse);
    expect(containsMarkdown('普通 [方括号] 不是链接'), isFalse);
    expect(containsMarkdown('## 常见用法'), isTrue);
    expect(containsMarkdown('- **茶饮**：干品'), isTrue);
    expect(containsMarkdown('参考 [说明](https://example.com)'), isTrue);
    expect(containsMarkdown('```dart\nprint(1);\n```'), isTrue);
  });

  test('buildInlineSpans：加粗、行内代码、链接与斜体', () {
    const base = TextStyle(fontSize: 13);
    const cs = ColorScheme.light();
    final spans = buildInlineSpans(
        '说明 **重要** 与 `code` 和 *斜体* 及 [链接](https://a.b)',
        base: base,
        cs: cs);
    final texts = spans.whereType<TextSpan>().toList();
    expect(texts.map((s) => s.text).join(),
        '说明 重要 与 code 和 斜体 及 链接');
    expect(texts[1].style?.fontWeight, FontWeight.w600);
    expect(texts[3].style?.fontFamily, 'Menlo');
    expect(texts[5].style?.fontStyle, FontStyle.italic);
    expect(texts[7].style?.decoration, TextDecoration.underline);
  });

  testWidgets('MarkdownText：纯文本保持 Text 语义，Markdown 不漏原始符号',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            Text('纯文本'),
            MarkdownText('你好！'),
            MarkdownText('## 常见用法\n- **茶饮**：干品约 2–5 克\n- **口感**：苦后回甘'),
          ],
        ),
      ),
    ));
    expect(find.text('你好！'), findsOneWidget);
    expect(find.textContaining('##'), findsNothing);
    expect(find.textContaining('**'), findsNothing);
    bool hasRich(String needle) => tester
        .widgetList<RichText>(find.byType(RichText))
        .any((w) => w.text.toPlainText().contains(needle));
    expect(hasRich('常见用法'), isTrue);
    expect(hasRich('茶饮'), isTrue);
    expect(find.text('-'), findsNWidgets(2));
  });
}
