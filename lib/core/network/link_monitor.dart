/// 链路监视器：心跳采样 RTT 与链路类型，断线指数退避重探，
/// 网络切换 / 手动操作时提供立即重探入口。
///
/// 状态语义（对照 PROTOCOL.md 控制面约束）：
/// - [LinkState.ok]：主机可达且令牌有效；
/// - [LinkState.denied]：主机可达但令牌无效 / 等待批准（网络是通的）；
/// - [LinkState.down]：连不上主机；
/// - [LinkState.unknown]：未开始或已停止。
/// 断线时保留「上次已知状态 + 时间」，供结论层展示。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/endpoint.dart';
import 'backoff.dart';
import 'link_type.dart';
import 'prober.dart';

enum LinkState { unknown, ok, denied, down }

/// 链路状态快照（结论层 / 技术指标层共用）。
@immutable
class LinkStatus {
  final LinkState state;
  final double? rttMs;
  final String? activeAddress; // 本次成功的地址
  final LinkType? linkType;
  final DateTime? lastOkAt; // 上次正常时间（断线展示「上次已知状态」用）
  final String? lastError; // 最近一次失败原因（中文）
  final Map<String, dynamic>? statusPayload; // 200 时的 /v1/status JSON

  const LinkStatus({
    required this.state,
    this.rttMs,
    this.activeAddress,
    this.linkType,
    this.lastOkAt,
    this.lastError,
    this.statusPayload,
  });

  const LinkStatus.unknown()
      : state = LinkState.unknown,
        rttMs = null,
        activeAddress = null,
        linkType = null,
        lastOkAt = null,
        lastError = null,
        statusPayload = null;

  /// 结论层：一句话中文结论。
  String get summary {
    switch (state) {
      case LinkState.unknown:
        return '尚未探测连接';
      case LinkState.ok:
        final via = linkType == null ? '' : '（${linkTypeLabel(linkType!)}';
        final rtt = rttMs == null ? '' : '${rttMs!.round()}ms';
        final tail = via.isEmpty ? '' : '$via${rtt.isEmpty ? '' : '，RTT $rtt'}）';
        return '已连接$tail';
      case LinkState.denied:
        return '主机已连通，但${lastError ?? '令牌无效'}';
      case LinkState.down:
        final last = lastOkAt == null
            ? ''
            : '，上次正常 ${_fmt(lastOkAt!)}';
        return '暂时连不上主机$last，正在自动重试';
    }
  }

  static String _fmt(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  LinkStatus copyWith({
    LinkState? state,
    double? rttMs,
    String? activeAddress,
    LinkType? linkType,
    DateTime? lastOkAt,
    String? lastError,
    Map<String, dynamic>? statusPayload,
    bool clearError = false,
  }) =>
      LinkStatus(
        state: state ?? this.state,
        rttMs: rttMs ?? this.rttMs,
        activeAddress: activeAddress ?? this.activeAddress,
        linkType: linkType ?? this.linkType,
        lastOkAt: lastOkAt ?? this.lastOkAt,
        lastError: clearError ? null : (lastError ?? this.lastError),
        statusPayload: statusPayload ?? this.statusPayload,
      );
}

/// 链路监视器。UI 层监听 [status]；网络恢复 / 切地址时调用 [probeNow]。
class LinkMonitor {
  LinkMonitor({
    required this.prober,
    this.heartbeatInterval = const Duration(seconds: 5),
    Backoff? backoff,
  })  : _backoff = backoff ?? Backoff(),
        status = ValueNotifier(const LinkStatus.unknown());

  final Prober prober;
  final Duration heartbeatInterval;
  final Backoff _backoff;
  final ValueNotifier<LinkStatus> status;

  Endpoint? _endpoint;
  Timer? _timer;
  bool _probing = false;
  bool _disposed = false;

  Endpoint? get endpoint => _endpoint;

  void start(Endpoint ep) {
    _endpoint = ep;
    _backoff.reset();
    status.value = const LinkStatus.unknown();
    probeNow();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _endpoint = null;
    if (!_disposed) status.value = const LinkStatus.unknown();
  }

  /// 立即重探（网络切换 / 手动刷新 / 切换地址时调用）。
  Future<void> probeNow() async {
    final ep = _endpoint;
    if (ep == null || _probing || _disposed) return;
    _timer?.cancel();
    _timer = null;
    _probing = true;
    ProbeResult r;
    try {
      r = await prober.probe(ep);
    } finally {
      _probing = false;
    }
    if (_disposed) return;
    _apply(r);
    _schedule();
  }

  /// 手动切换首选地址：把目标地址移到队首并立即重探。
  Future<void> switchAddress(String url) async {
    final ep = _endpoint;
    if (ep == null) return;
    final i = ep.addresses.indexWhere((a) => a.url == url);
    if (i < 0) return;
    final addrs = [...ep.addresses]..removeAt(i);
    addrs.insert(0, ep.addresses[i]);
    _endpoint = _endpoint!.copyWith(addresses: addrs);
    await probeNow();
  }

  void _apply(ProbeResult r) {
    final prev = status.value;
    switch (r.outcome) {
      case ProbeOutcome.ok:
        _backoff.reset();
        final addr = _endpoint?.addresses
            .where((a) => a.url == r.address)
            .firstOrNull;
        status.value = LinkStatus(
          state: LinkState.ok,
          rttMs: r.rttMs,
          activeAddress: r.address,
          linkType: addr?.linkType,
          lastOkAt: DateTime.now(),
          statusPayload: r.payload,
        );
      case ProbeOutcome.denied:
        _backoff.reset(); // 主机可达：链路正常，按正常心跳间隔轮询审批结果
        status.value = prev.copyWith(
          state: LinkState.denied,
          rttMs: r.rttMs,
          activeAddress: r.address,
          linkType: _linkTypeOf(r.address),
          lastOkAt: prev.state == LinkState.ok ? prev.lastOkAt : prev.lastOkAt,
          lastError: r.error,
        );
      case ProbeOutcome.unreachable:
        status.value = prev.copyWith(
          state: LinkState.down,
          rttMs: null,
          lastError: r.error,
        );
    }
  }

  LinkType? _linkTypeOf(String? url) {
    if (url == null) return null;
    final a = _endpoint?.addresses.where((x) => x.url == url).firstOrNull;
    return a?.linkType ?? EndpointAddress.parse(url)?.linkType;
  }

  void _schedule() {
    if (_disposed || _endpoint == null) return;
    final healthy = status.value.state == LinkState.ok ||
        status.value.state == LinkState.denied;
    final delay = healthy ? heartbeatInterval : _backoff.next();
    _timer?.cancel();
    _timer = Timer(delay, probeNow);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    status.dispose();
  }
}
