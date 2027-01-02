/// 管理控制器：设备/申请/主机状态管理 + 多主机聚合视图。
///
/// 聚合视图：遍历端点注册表（本机可能绑定多个主机实例），逐个探测
/// `/v1/status`，按主机分组（host_id 稳定主键）、组内列实例（用途名 + 能力标记）。
library;

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../models/endpoint.dart';
import '../network/endpoint_store.dart';
import '../network/prober.dart';
import '../status/host_status.dart';
import 'admin_api.dart';

/// 单个实例的聚合视图条目。
class InstanceOverview {
  final Endpoint endpoint;
  final ProbeResult probe;
  final HostStatus? host;

  const InstanceOverview({
    required this.endpoint,
    required this.probe,
    this.host,
  });

  bool get online => probe.outcome == ProbeOutcome.ok;
  bool get modelReady => host?.details.modelReady ?? false;

  /// 能力标记：true=支持发图 / false=仅文字 / null=未知（离线或模型未就绪）
  bool? get vision => host?.details.vision;

  String get displayName => endpoint.displayName;
}

/// 主机分组。
class HostGroup {
  final String hostId;
  final String hostName;
  final List<InstanceOverview> instances;

  const HostGroup({
    required this.hostId,
    required this.hostName,
    required this.instances,
  });
}

class AdminController extends ChangeNotifier {
  AdminController({
    required this.api,
    required this.store,
    required this.prober,
  });

  final AdminApi api;
  final EndpointStore store;
  final Prober prober;

  bool loading = false;
  bool loaded = false;
  String? error;
  HostStatus? hostStatus;
  List<AdminDevice> devices = [];
  List<AdminDevice> requests = [];
  List<HostGroup> overview = [];

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  /// 加载全部管理数据（设备、待审批、主机状态、多主机聚合）。
  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      devices = await api.users();
      requests = await api.requests();
      hostStatus = await api.status();
      overview = await _buildOverview();
      loaded = true;
    } on ApiException catch (e) {
      error = e.message;
    } catch (e) {
      error = '加载失败：$e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<List<HostGroup>> _buildOverview() async {
    final eps = await store.list();
    final items = await Future.wait(eps.map((ep) async {
      final r = await prober.probe(ep);
      final host =
          r.outcome == ProbeOutcome.ok ? HostStatus.tryParse(r.payload) : null;
      return InstanceOverview(endpoint: ep, probe: r, host: host);
    }));
    final byHost = <String, List<InstanceOverview>>{};
    final names = <String, String>{};
    for (final it in items) {
      final hid = it.endpoint.hostId.isNotEmpty
          ? it.endpoint.hostId
          : 'host-${it.endpoint.hostName}';
      final hname = (it.host?.hostName.isNotEmpty ?? false)
          ? it.host!.hostName
          : (it.endpoint.hostName.isNotEmpty ? it.endpoint.hostName : '未知主机');
      names[hid] = hname;
      byHost.putIfAbsent(hid, () => []).add(it);
    }
    final groups = byHost.entries
        .map((e) => HostGroup(
              hostId: e.key,
              hostName: names[e.key]!,
              instances: e.value,
            ))
        .toList()
      ..sort((a, b) => a.hostName.compareTo(b.hostName));
    return groups;
  }

  Future<bool> _run(Future<void> Function() fn) async {
    error = null;
    try {
      await fn();
      await load();
      return true;
    } on ApiException catch (e) {
      error = e.message;
      loading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> approve(String id) => _run(() => api.approve(id));
  Future<bool> reject(String id) => _run(() => api.reject(id));
  Future<bool> setEnabled(String id, bool enabled) =>
      _run(() => api.setEnabled(id, enabled));
  Future<bool> setRole(String id, String role) =>
      _run(() => api.setRole(id, role));
  Future<bool> revoke(String id) => _run(() => api.revoke(id));
  Future<bool> kick(String tokenId) => _run(() => api.kick(tokenId: tokenId));

  Future<CreatedRequest?> createRequest(String label) async {
    error = null;
    try {
      final r = await api.createRequest(label);
      await load();
      return r;
    } on ApiException catch (e) {
      error = e.message;
      notifyListeners();
      return null;
    }
  }
}
