/// 端点注册表：本机/远端实例的持久化存储（shared_preferences）。
///
/// 对应服务端 CLI 的 `endpoints.json` 语义：本机 local + 远端多实例注册表。
/// 移动端没有「本机直连模型」场景（模型在主机上），全部为远端端点。
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/endpoint.dart';
import '../secure/token_vault.dart';

class EndpointStore {
  static const _kList = 'llmbutler.endpoints';
  static const _kCurrent = 'llmbutler.currentEndpoint';

  final Future<SharedPreferences> Function() _sp;
  final TokenVault? vault;
  List<Endpoint>? _cache;

  EndpointStore({Future<SharedPreferences> Function()? spFactory, this.vault})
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
    // 从保险库注水令牌（明文令牌不进注册表持久化）
    final v = vault;
    if (v != null) {
      for (var i = 0; i < items.length; i++) {
        final ep = items[i];
        if (ep.token.isEmpty) {
          final t = await v.read(ep.key);
          if (t != null && t.isNotEmpty) items[i] = ep.copyWith(token: t);
        }
      }
    }
    _cache = items;
    return List.unmodifiable(items);
  }

  /// 新增或按 key 覆盖。令牌非空时存入保险库，注册表落盘时剥离明文；
  /// 内存缓存保留完整令牌供当前会话使用。
  Future<void> put(Endpoint ep) async {
    final items = [...await list()];
    if (ep.token.isNotEmpty && vault != null) {
      await vault!.save(ep.key, ep.token);
    }
    final i = items.indexWhere((x) => x.key == ep.key);
    if (i >= 0) {
      items[i] = ep;
    } else {
      items.add(ep);
    }
    _cache = items;
    final v = vault;
    final persist = v == null
        ? items
        : items
            .map((e) => e.token.isEmpty ? e : e.copyWith(token: ''))
            .toList();
    await _save(persist);
  }

  Future<void> remove(String key) async {
    final items = [...await list()]..removeWhere((x) => x.key == key);
    _cache = items;
    await _save(items);
    await vault?.delete(key);
    final cur = await currentKey();
    if (cur == key) {
      final sp = await _sp();
      await sp.remove(_kCurrent);
      _currentCache = null;
    }
  }

  Future<void> _save(List<Endpoint> list) async {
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
