/// 绑定审批流（App 侧）：扫码 → 提交申请 → pending 轮询 → 一次性领取。
///
/// 对应 PROTOCOL.md 第 3 节：
/// 1. `POST /v1/requests {code, nonce, label, platform}` → `{id}`；
/// 2. 轮询 `GET /v1/requests/<id>`（Bearer 申请码）→ pending / active / expired；
/// 3. active → `POST /v1/requests/<id>/claim`（Bearer 申请码 + `{nonce}`）
///    → `{token, connect}` 一次性领取；领取后 grant 清除，重放 403。
///
/// 已知限制：领取请求网络中断但服务端已处理时，grant 已清除无法重放，
/// 重试上限后提示「请重新扫码」。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../models/endpoint.dart';
import '../network/endpoint_store.dart';

/// 一次性 nonce：24 字节随机值的 base64url（无填充）。
String generateNonce() {
  final r = Random.secure();
  final bytes = List<int>.generate(24, (_) => r.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}

enum BindingPhase {
  idle, // 未开始
  submitting, // 正在提交申请
  pending, // 等待主机所有者批准（轮询中）
  claiming, // 已批准，正在领取令牌
  bound, // 绑定完成
  failed, // 失败（不可自动恢复）
  expired, // 申请码无效/过期
}

@immutable
class BindingStatus {
  final BindingPhase phase;
  final String? requestId;
  final String? message; // 中文
  final Endpoint? endpoint; // bound 时携带更新后的端点

  const BindingStatus({
    required this.phase,
    this.requestId,
    this.message,
    this.endpoint,
  });

  const BindingStatus.idle()
      : phase = BindingPhase.idle,
        requestId = null,
        message = null,
        endpoint = null;
}

class BindingFlow {
  BindingFlow({
    required this.api,
    required this.store,
    String Function()? nonceFactory,
    this.platform = '',
    this.deviceLabel = '我的手机',
    this.pollInterval = const Duration(seconds: 5),
  }) : _nonceFactory = nonceFactory ?? generateNonce;

  final ApiClient api;
  final EndpointStore store;
  final String Function() _nonceFactory;
  final String platform;
  String deviceLabel;
  final Duration pollInterval;

  final ValueNotifier<BindingStatus> status =
      ValueNotifier(const BindingStatus.idle());

  String? _nonce;
  String? _code;
  String? _requestId;
  Endpoint? _endpoint;
  Timer? _timer;
  int _claimAttempts = 0;
  static const _maxClaimAttempts = 3;

  Endpoint? get endpoint => _endpoint;

  /// 提交绑定申请（连接串须为申请码模式）。
  Future<void> start(Endpoint ep, {String? label}) async {
    stopPolling();
    _endpoint = ep;
    _nonce = _nonceFactory();
    _code = ep.code;
    _claimAttempts = 0;
    status.value = const BindingStatus(
        phase: BindingPhase.submitting, message: '正在提交绑定申请…');
    try {
      final r = await api.postJson('${_base(ep)}/v1/requests', {
        'code': _code,
        'nonce': _nonce,
        'label': label ?? deviceLabel,
        'platform': platform,
      });
      _requestId = r['id']?.toString();
      if (_requestId == null || _requestId!.isEmpty) {
        status.value = const BindingStatus(
            phase: BindingPhase.failed, message: '主机响应缺少申请编号');
        return;
      }
      status.value = BindingStatus(
        phase: BindingPhase.pending,
        requestId: _requestId,
        message: '等待主机所有者批准…',
        endpoint: ep,
      );
      await store.put(ep); // 申请码端点先落库（无令牌）
      startPolling();
    } on ApiException catch (e) {
      final expired = e.message.contains('申请码');
      status.value = BindingStatus(
        phase: expired ? BindingPhase.expired : BindingPhase.failed,
        message: e.message,
        endpoint: ep,
      );
    }
  }

  /// 轮询一次审批状态；active 时自动领取。终态（bound/failed/expired）下为空操作。
  Future<void> poll() async {
    final ep = _endpoint;
    if (_requestId == null || _code == null || ep == null) return;
    switch (status.value.phase) {
      case BindingPhase.bound:
      case BindingPhase.failed:
      case BindingPhase.expired:
        return;
      default:
        break;
    }
    try {
      final r =
          await api.getJson('${_base(ep)}/v1/requests/$_requestId', bearer: _code);
      final st = r['status']?.toString();
      if (st == 'active') {
        await _claim();
      } else if (st == 'expired') {
        stopPolling();
        status.value = BindingStatus(
          phase: BindingPhase.expired,
          message: r['message']?.toString() ?? '申请码无效或已过期，请重新扫码',
          endpoint: ep,
        );
      } else if (status.value.phase == BindingPhase.pending) {
        // 保持 pending；服务端 message 为「等待主机所有者批准」
        status.value = BindingStatus(
          phase: BindingPhase.pending,
          requestId: _requestId,
          message: r['message']?.toString() ?? '等待主机所有者批准…',
          endpoint: ep,
        );
      }
    } on ApiException catch (e) {
      if (e.statusCode == null) {
        // 网络抖动：保持 pending 继续轮询，不清流程
        status.value = BindingStatus(
          phase: BindingPhase.pending,
          requestId: _requestId,
          message: '网络波动，继续等待批准…',
          endpoint: ep,
        );
      } else {
        stopPolling();
        status.value = BindingStatus(
            phase: BindingPhase.failed, message: e.message, endpoint: ep);
      }
    }
  }

  Future<void> _claim() async {
    final ep = _endpoint!;
    status.value = BindingStatus(
        phase: BindingPhase.claiming,
        requestId: _requestId,
        message: '已批准，正在领取设备令牌…',
        endpoint: ep);
    _claimAttempts++;
    try {
      final r = await api.postJson(
        '${_base(ep)}/v1/requests/$_requestId/claim',
        {'nonce': _nonce},
        bearer: _code,
      );
      final token = r['token']?.toString();
      if (token == null || token.isEmpty) {
        throw ApiException(200, '主机响应缺少令牌');
      }
      stopPolling();
      final bound = ep.copyWith(token: token, mode: 'token', code: null);
      await store.put(bound); // TokenVault 保存令牌、注册表剥离明文
      _endpoint = bound;
      status.value = BindingStatus(
          phase: BindingPhase.bound,
          requestId: _requestId,
          message: '绑定完成',
          endpoint: bound);
    } on ApiException catch (e) {
      if (e.statusCode == null && _claimAttempts < _maxClaimAttempts) {
        // 网络中断：若服务端已处理会 403 重放；先退回 pending 继续轮询重试
        status.value = BindingStatus(
            phase: BindingPhase.pending,
            requestId: _requestId,
            message: '领取中断，正在重试…',
            endpoint: ep);
        return;
      }
      stopPolling();
      status.value = BindingStatus(
          phase: BindingPhase.failed,
          message: e.statusCode == null ? '领取失败，请重新扫码' : e.message,
          endpoint: ep);
    }
  }

  void startPolling() {
    stopPolling();
    _timer = Timer.periodic(pollInterval, (_) => poll());
  }

  void stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  String _base(Endpoint ep) =>
      ep.primary!.url.replaceAll(RegExp(r'/+$'), '');

  void dispose() {
    stopPolling();
    status.dispose();
  }
}
