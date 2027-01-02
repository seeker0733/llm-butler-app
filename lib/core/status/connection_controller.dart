/// 连接控制器：App 级状态中枢（端点、链路、主机状态、视觉能力）。
///
/// UI 只依赖本类：监听变更 → 读取结论层 / 技术指标 / 视觉门禁。
/// 依赖全部可注入（store / api / prober），测试用假传输。
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/device_identity.dart';
import '../binding/binding_flow.dart';
import '../models/endpoint.dart';
import '../network/endpoint_store.dart';
import '../network/link_monitor.dart';
import '../network/prober.dart';
import '../protocol/connect_string.dart';
import 'host_status.dart';

class ConnectionController extends ChangeNotifier {
  ConnectionController({
    required this.store,
    required this.api,
    required this.prober,
  });

  final EndpointStore store;
  final ApiClient api;
  final Prober prober;

  Endpoint? _endpoint;
  LinkMonitor? _monitor;
  HostStatus? _host;
  BindingFlow? _bindFlow;
  DeviceIdentity? _identity;
  bool _identityFetching = false;

  Endpoint? get endpoint => _endpoint;
  LinkStatus get link => _monitor?.status.value ?? const LinkStatus.unknown();
  HostStatus? get host => _host;
  BindingFlow? get bindFlow => _bindFlow;

  /// 设备自身身份（`/v1/me`）；角色决定管理入口显隐。
  DeviceIdentity? get identity => _identity;
  bool get isAdmin => _identity?.role == 'admin';

  /// 视觉能力：true=可用 / false=未启用 / null=未知（未连接、被拒或模型未就绪）。
  bool? get vision =>
      link.state == LinkState.ok ? _host?.details.vision : null;

  bool get visionReady => vision == true;

  /// 拍照/发图入口灰化原因（可用时为 null）。
  String? get visionBlockReason {
    switch (link.state) {
      case LinkState.unknown:
        return '尚未连接主机';
      case LinkState.down:
        return '未连接主机，暂不能发图';
      case LinkState.denied:
        return '等待主机所有者批准，暂不能发图';
      case LinkState.ok:
        final h = _host;
        if (h == null) return '主机状态读取失败，暂不能发图';
        if (h.details.vision == true) return null;
        if (h.details.vision == false) return '当前模型未启用视觉，暂不能发图';
        return '主机模型未就绪，无法探测视觉能力';
    }
  }

  /// 结论层主句（一行中文结论）。
  String get conclusionTitle {
    switch (link.state) {
      case LinkState.unknown:
        return '尚未连接主机';
      case LinkState.down:
        return '暂时连不上主机';
      case LinkState.denied:
        return '主机已连通，但尚未获准访问';
      case LinkState.ok:
        final h = _host;
        if (h == null || h.summary.isEmpty) return '已连接主机';
        return h.summary.first;
    }
  }

  /// 结论层副句（补充信息，可为空）。
  String? get conclusionDetail {
    switch (link.state) {
      case LinkState.unknown:
        return null;
      case LinkState.down:
        final t = link.lastOkAt;
        final when = t == null
            ? ''
            : '上次正常 ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} · ';
        final why = _friendlyLinkError(link.lastError);
        return '$when正在自动重试${why == null ? '' : '（$why）'}';
      case LinkState.denied:
        return _friendlyLinkError(link.lastError) ?? '等待主机所有者批准';
      case LinkState.ok:
        final h = _host;
        if (h == null || h.summary.length < 2) return null;
        return h.summary.skip(1).join(' · ');
    }
  }

  /// 启动：读取当前端点并开始监视。
  Future<void> init() async {
    final ep = await store.current();
    if (ep != null) await _startFor(ep);
  }

  /// 立即重探（手动刷新 / 网络切换）；同时刷新自身角色（owner 可能已调整）。
  Future<void> refresh() async {
    _identity = null;
    await _monitor?.probeNow();
  }

  /// 切换到注册表中的另一个端点（多主机聚合视图用）。
  Future<void> switchEndpoint(Endpoint ep) async {
    if (_endpoint?.key == ep.key) return;
    await store.setCurrent(ep.key);
    await _startFor(ep);
  }

  Future<void> _startFor(Endpoint ep) async {
    _endpoint = ep;
    _host = null;
    _identity = null;
    _monitor?.status.removeListener(_onLink);
    _monitor?.dispose();
    final m = LinkMonitor(prober: prober);
    _monitor = m;
    m.status.addListener(_onLink);
    m.start(ep);
    notifyListeners();
  }

  void _onLink() {
    final st = _monitor?.status.value;
    if (st != null && st.state == LinkState.ok) {
      _host = HostStatus.tryParse(st.statusPayload);
      if (_identity == null) unawaited(_fetchIdentity());
    }
    // 断线时保留上次已知的 host（技术指标可回看，结论层以链路状态为准）
    notifyListeners();
  }

  Future<void> _fetchIdentity() async {
    final ep = _endpoint;
    if (ep == null || _identityFetching) return;
    _identityFetching = true;
    try {
      final base = ep.primary!.url.replaceAll(RegExp(r'/+$'), '');
      final j = await api.getJson('$base/v1/me', bearer: ep.token);
      if (_endpoint?.key == ep.key) {
        _identity = DeviceIdentity.fromJson(j);
        notifyListeners();
      }
    } on ApiException {
      // 未授权 / 网络问题：保持未知角色（不显示管理入口），不影响主流程
    } catch (_) {
      // 忽略解析异常
    } finally {
      _identityFetching = false;
    }
  }

  /// 解绑当前端点：清注册表 + 保险库 + 停止监视。
  Future<void> unbind() async {
    final ep = _endpoint;
    if (ep != null) await store.remove(ep.key);
    _endpoint = null;
    _host = null;
    _identity = null;
    _monitor?.status.removeListener(_onLink);
    _monitor?.dispose();
    _monitor = null;
    notifyListeners();
  }

  /// 从连接串绑定：
  /// - 直签令牌模式：直接落库并开始监视，返回 null（无需等待）；
  /// - 申请码模式：启动 [BindingFlow]（提交 + 轮询），批准领取后自动切换；
  ///   连接串非法抛 [ConnectStringException]。
  Future<BindingFlow?> bindFromString(String raw, {String? label}) async {
    final info = parseConnectString(raw);
    final ep = info.toEndpoint();
    if (info.mode == 'token') {
      await store.put(ep);
      await store.setCurrent(ep.key);
      await _startFor(ep);
      return null;
    }
    _bindFlow?.dispose();
    final flow = BindingFlow(
      api: api,
      store: store,
      platform: Platform.operatingSystem,
      deviceLabel: label ?? '我的手机',
    );
    _bindFlow = flow;
    flow.status.addListener(() {
      if (flow.status.value.phase == BindingPhase.bound) {
        final bound = flow.status.value.endpoint!;
        store.setCurrent(bound.key).then((_) => _startFor(bound));
      }
    });
    await flow.start(ep, label: label);
    return flow;
  }

  @override
  void dispose() {
    _bindFlow?.dispose();
    _monitor?.status.removeListener(_onLink);
    _monitor?.dispose();
    super.dispose();
  }
}

/// 把底层网络异常译成中文人话；原始报错只留在展开的技术指标里。
String? _friendlyLinkError(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final s = raw.toLowerCase();
  if (s.contains('no route to host') || s.contains('network is unreachable')) {
    return '网络不可达，请检查主机地址与网络';
  }
  if (s.contains('connection refused')) return '主机拒绝连接，请确认服务已启动';
  if (s.contains('timeout') || s.contains('timed out')) return '连接超时';
  if (s.contains('connection closed') || s.contains('socket exception')) {
    return '连接中断';
  }
  // 已是中文错误（如服务端返回的中文提示）直接透传。
  if (RegExp(r'[\u4e00-\u9fa5]').hasMatch(raw)) return raw;
  return null;
}
