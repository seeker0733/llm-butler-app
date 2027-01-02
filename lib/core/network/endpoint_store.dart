/// 端点注册表：本机/远端实例的持久化存储（shared_preferences）。
///
/// 对应服务端 CLI 的 `endpoints.json` 语义：本机 local + 远端多实例注册表。
/// 移动端没有「本机直连模型」场景（模型在主机上），全部为远端端点。
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/endpoint.dart';

class EndpointStore {
  static const _kList = 'llmbutler.endpoints';
  static const _kCurrent = 'llmbutler.currentEndpoint';

  final Future<SharedPreferences> Function() _sp;
  List<Endpoint>? _cache;

  EndpointStore({Future<SharedPreferences> Function()? spFactory})
      : _sp = spFactory ?? SharedPreferences.getInstance;

  Future<List<Endpoint>> list() async {
    final c = _cache;
    if (c != null) return List.unmodifiable(c);
    final sp = await _sp();
    final raw = sp.getString(_kList);
    final items = <Endpoint>[];
    if (raw != null) {
      final arr = jsonDecode(raw) as List<dynamic>;
      for (final e in arr) {
        try {
          items.add(Endpoint.fromJson(e as Map<String, dynamic>));
        } catch (_) {/* 单条损坏跳过，不影响整体 */}
      }
    }
    _cache = items;
    return List.unmodifiable(items);
  }

  /// 新增或按 key 覆盖。
  Future<void> put(Endpoint ep) async {
    final items = [...await list()];
    final i = items.indexWhere((x) => x.key == ep.key);
    if (i >= 0) {
      items[i] = ep;
    } else {
      items.add(ep);
    }
    await _save(items);
  }

  Future<void> remove(String key) async {
    final items = [...await list()]..removeWhere((x) => x.key == key);
    await _save(items);
    final cur = await currentKey();
    if (cur == key) {
      final sp = await _sp();
      await sp.remove(_kCurrent);
      _currentCache = null;
    }
  }

  Future<void> _save(List<Endpoint> list) async {
    _cache = list;
    final sp = await _sp();
    await sp.setString(
        _kList, jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  String? _currentCache;

  Future<String?> currentKey() async {
    if (_currentCache != null) return _currentCache;
    final sp = await _sp();
    _currentCache = sp.getString(_kCurrent);
    return _currentCache;
  }

  Future<Endpoint?> current() async {
    final k = await currentKey();
    if (k == null) return null;
    final items = await list();
    for (final e in items) {
      if (e.key == k) return e;
    }
    return null;
  }

  Future<void> setCurrent(String? key) async {
    _currentCache = key;
    final sp = await _sp();
    if (key == null) {
      await sp.remove(_kCurrent);
    } else {
      await sp.setString(_kCurrent, key);
    }
  }

  /// 测试辅助：清空内存缓存。
  void resetCache() {
    _cache = null;
    _currentCache = null;
  }
}
