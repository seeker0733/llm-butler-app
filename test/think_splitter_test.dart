import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/chat/think_splitter.dart';

const open = '<' 'think' '>';
const close = '<' '/' 'think' '>';

void main() {
  test('普通正文直接透传', () {
    final s = ThinkSplitter();
    expect(s.add('你好'), ('', '你好'));
    expect(s.add('世界'), ('', '世界'));
  });

  test('单块思考标签拆分', () {
    final s = ThinkSplitter();
    expect(s.add('$open思考内容$close正文'), ('思考内容', '正文'));
  });

  test('跨块的开标签与闭标签', () {
    final s = ThinkSplitter();
    expect(s.add('<thi'), ('', ''), reason: '可能是开标签前缀，先缓冲');
    expect(s.add('nk>想'), ('', ''), reason: '已进入思考，尾长不足不输出');
    expect(s.add('法'), ('', ''));
    expect(s.add('$close正文'), ('想法', '正文'));
    expect(s.add('继续'), ('', '继续'));
  });

  test('长思考增量输出（尾部保留防跨块标签）', () {
    final s = ThinkSplitter();
    final r1 = s.add('$open${'a' * 20}');
    expect(r1.$1, 'a' * 12);
    expect(r1.$2, '');
    final r2 = s.add('$close答');
    expect(r2, ('a' * 8, '答'));
  });

  test('不是思考标签的 "<" 开头正常输出', () {
    final s = ThinkSplitter();
    expect(s.add('<'), ('', ''), reason: '前缀待定');
    expect(s.add('好'), ('', '<好'));
  });

  test('flush：未闭合的思考冲刷为思考内容', () {
    final s = ThinkSplitter();
    s.add('$open未闭合');
    final f = s.flush();
    expect(f.$1, '未闭合');
    expect(f.$2, '');
  });

  test('flush：缓冲中的前缀当正文', () {
    final s = ThinkSplitter();
    expect(s.add('<thi'), ('', ''));
    expect(s.flush(), ('', '<thi'));
  });
}
