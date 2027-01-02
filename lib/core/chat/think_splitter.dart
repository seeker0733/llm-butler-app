/// 思考标签分割器：兼容把思考内容包在思考标签里的模型（如 ＜think＞…＜/think＞，全角示意）
/// （无 `reasoning_content` 字段时，正文增量经此拆出思考与正文）。
///
/// 增量输入、增量输出；跨块的标签边界（`<thi` + `nk>`）正确处理。
library;

class ThinkSplitter {
  static const _open = '<' 'think' '>';
  static const _close = '<' '/' 'think' '>';
  static const _tailHold = 8; // 闭合标签最大长度，尾部保留以防跨块切断

  String _buf = '';
  bool _decided = false; // 是否已判定是否以思考标签开头
  bool _inThink = false;

  /// 喂入正文增量，返回 (reasoningDelta, contentDelta)。
  (String, String) add(String delta) {
    if (delta.isEmpty) return ('', '');
    if (_decided && !_inThink) return ('', delta);
    _buf += delta;

    if (!_decided) {
      if (_buf.startsWith(_open)) {
        _decided = true;
        _inThink = true;
        _buf = _buf.substring(_open.length);
      } else if (_open.startsWith(_buf)) {
        return ('', ''); // 可能是思考标签的前缀，等更多字符
      } else {
        _decided = true;
        _inThink = false;
        final out = _buf;
        _buf = '';
        return ('', out);
      }
    }

    if (_inThink) {
      final idx = _buf.indexOf(_close);
      if (idx >= 0) {
        final r = _buf.substring(0, idx);
        final rest = _buf.substring(idx + _close.length);
        _buf = '';
        _inThink = false;
        return (r, rest);
      }
      if (_buf.length > _tailHold) {
        final emit = _buf.substring(0, _buf.length - _tailHold);
        _buf = _buf.substring(_buf.length - _tailHold);
        return (emit, '');
      }
      return ('', '');
    }
    return ('', '');
  }

  /// 流结束时冲刷剩余缓冲。
  (String, String) flush() {
    final b = _buf;
    _buf = '';
    if (b.isEmpty) return ('', '');
    if (_inThink) return (b, '');
    return ('', b);
  }
}
