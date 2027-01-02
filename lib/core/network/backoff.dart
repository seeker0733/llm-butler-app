/// 重连退避：1s → 2s → 4s → … → 30s 封顶；成功后重置。
class Backoff {
  Backoff({
    this.initial = const Duration(seconds: 1),
    this.max = const Duration(seconds: 30),
  }) : _current = initial;

  final Duration initial;
  final Duration max;
  Duration _current;

  /// 取下一次退避时长（首次调用返回 initial）。
  Duration next() {
    final d = _current;
    final doubled = _current * 2;
    _current = doubled > max ? max : doubled;
    return d;
  }

  /// 探测成功后调用：重置为初始间隔。
  void reset() => _current = initial;

  /// 当前值（测试与调试用）。
  Duration get current => _current;
}
