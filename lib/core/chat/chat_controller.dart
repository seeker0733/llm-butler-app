/// 对话控制器：发送、流式增量、停止、完整性判定、整条重试、会话持久化。
///
/// 完整性判定（PROTOCOL.md 第 5 节）：
/// - 收到终止帧（`finish_reason` 或 `[DONE]`）→ complete；
/// - 流自然结束/中断但未收到终止帧 → incomplete（「未完成，已收到部分」）或 failed（无内容）；
/// - 用户停止 → stopped（「已停止（未完成）」）。
/// 重试整条消息复用同一 request_id（服务端去重）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../models/chat_message.dart';
import '../store/session_store.dart';
import 'chat_transport.dart';
import 'think_splitter.dart';

class ChatController extends ChangeNotifier {
  ChatController({
    required this.transport,
    required this.sessionStore,
    required this.baseUrl,
    required this.token,
    required this.model,
    this.endpointKey = '',
    String Function()? idFactory,
  }) : _idFactory = idFactory ?? _randomId;

  final ChatTransport transport;
  final SessionStore sessionStore;
  final String baseUrl;
  final String token;
  final String model;
  final String endpointKey;
  final String Function() _idFactory;

  final List<ChatMessage> messages = [];
  bool _streaming = false;
  final ValueNotifier<bool> _streamingNotifier = ValueNotifier<bool>(false);
  bool _notifyPending = false;
  bool _disposed = false;
  String? _sessionId;
  DateTime? _sessionCreatedAt;
  StreamSubscription<ChatEvent>? _sub;

  bool _stopRequested = false;
  bool _sawTerminal = false;
  String? _finishReason;
  String? _gatewayRid;
  int? _ttftMs;
  DateTime? _startedAt;
  ThinkSplitter _splitter = ThinkSplitter();

  bool get streaming => _streaming;

  /// 仅在「发送 ↔ 停止/完成」切换时变化，供输入区监听：
  /// 流式每帧正文增量不会触发输入框重建（避免 iOS 键盘闪烁）。
  ValueListenable<bool> get streamingListenable => _streamingNotifier;

  String? get sessionId => _sessionId;
  bool get hasMessages => messages.isNotEmpty;

  static String _randomId() {
    final r = Random.secure();
    final bytes = List<int>.generate(16, (_) => r.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// 恢复最近一次会话（无则保持空会话）。
  Future<void> restore() async {
    final sessions = await sessionStore.list();
    if (sessions.isEmpty) return;
    await restoreSession(sessions.first.id);
  }

  /// 恢复指定会话（侧边栏历史列表点选）。
  Future<void> restoreSession(String id) async {
    if (_streaming) await stop();
    final s = await sessionStore.load(id);
    if (s == null) return;
    _sessionId = s.id;
    _sessionCreatedAt = s.createdAt;
    messages
      ..clear()
      ..addAll(s.messages);
    notifyListeners();
  }

  /// 新建会话（清空当前消息）。
  Future<void> newSession() async {
    if (_streaming) await stop();
    _sessionId = null;
    _sessionCreatedAt = null;
    messages.clear();
    notifyListeners();
  }

  /// 发送一条用户消息并开始流式请求。
  Future<void> send(String text) async {
    final t = text.trim();
    if (_streaming || t.isEmpty) return;
    messages.add(ChatMessage(
      id: _idFactory(),
      role: 'user',
      content: t,
      status: MessageStatus.complete,
      createdAt: DateTime.now(),
    ));
    await _runCompletion(requestId: _idFactory());
  }

  /// 重试最后一条失败/未完成/已停止的助手消息（整条重发，复用 request_id）。
  Future<void> retry(ChatMessage failed) async {
    if (_streaming) return;
    final idx = messages.indexWhere((m) => m.id == failed.id);
    if (idx < 0 || idx != messages.length - 1) return;
    final requestId = failed.requestId ?? _idFactory();
    messages.removeAt(idx);
    notifyListeners();
    await _runCompletion(requestId: requestId);
  }

  /// 删除一条消息（流式进行中不可删）。
  void deleteMessage(String id) {
    if (_streaming) return;
    final before = messages.length;
    messages.removeWhere((m) => m.id == id);
    if (messages.length != before) {
      notifyListeners();
      unawaited(_persist());
    }
  }

  /// 主动停止生成：立即收尾 UI（已停止），连接在后台断开
  /// （网关检测断流后释放槽位）。
  Future<void> stop() async {
    if (!_streaming) return;
    _stopRequested = true;
    final sub = _sub;
    _finalize(); // 立即收尾：_streaming 置 false，后续迟到事件被忽略
    await sub?.cancel(); // 断开连接
  }

  Future<void> _runCompletion({required String requestId}) async {
    final now = DateTime.now();
    messages.add(ChatMessage(
      id: _idFactory(),
      role: 'assistant',
      status: MessageStatus.streaming,
      createdAt: now,
      requestId: requestId,
    ));
    _setStreaming(true);
    _stopRequested = false;
    _sawTerminal = false;
    _finishReason = null;
    _gatewayRid = null;
    _ttftMs = null;
    _startedAt = now;
    _splitter = ThinkSplitter();
    notifyListeners();

    final body = <String, dynamic>{
      'model': model.isEmpty ? 'local' : model,
      'stream': true,
      'messages': _historyForApi(),
    };
    _sub = transport
        .chat(baseUrl: baseUrl, token: token, body: body, requestId: requestId)
        .listen(_onEvent, onError: _onStreamError, onDone: _onStreamDone);
  }

  /// 请求历史：排除流式占位消息，只带有效正文（失败且无内容的助手消息不带）。
  List<Map<String, String>> _historyForApi() {
    final out = <Map<String, String>>[];
    for (final m in messages) {
      if (m.status == MessageStatus.streaming) continue;
      if (m.isUser) {
        out.add({'role': 'user', 'content': m.content});
      } else if (m.content.isNotEmpty) {
        out.add({'role': 'assistant', 'content': m.content});
      }
    }
    return out;
  }

  void _onEvent(ChatEvent e) {
    if (!_streaming) return;
    final idx = messages.length - 1;
    var cur = messages[idx];
    switch (e.kind) {
      case ChatEventKind.meta:
        _gatewayRid = e.gatewayRid;
        cur = cur.copyWith(gatewayRid: e.gatewayRid);
      case ChatEventKind.contentDelta:
        _markFirstToken();
        final (rd, cd) = _splitter.add(e.text!);
        cur = cur.copyWith(
            reasoning: cur.reasoning + rd, content: cur.content + cd);
      case ChatEventKind.reasoningDelta:
        _markFirstToken();
        cur = cur.copyWith(reasoning: cur.reasoning + e.text!);
      case ChatEventKind.finishReason:
        _sawTerminal = true;
        _finishReason = e.finishReason;
        cur = cur.copyWith(finishReason: e.finishReason);
      case ChatEventKind.done:
        _sawTerminal = true;
      case ChatEventKind.error:
        cur = cur.copyWith(error: e.error ?? '请求失败');
    }
    messages[idx] = cur;
    _notifyUi();
  }

  /// 按帧合并流式增量通知：同一帧内多次 delta 只触发一次列表重建。
  void _notifyUi() {
    if (_disposed || _notifyPending) return;
    try {
      SchedulerBinding.instance.scheduleFrameCallback((_) {
        _notifyPending = false;
        if (!_disposed) notifyListeners();
      });
      _notifyPending = true;
    } on FlutterError {
      // 纯单元测试未初始化 Flutter binding：退化为同步通知。
      notifyListeners();
    }
  }

  void _setStreaming(bool value) {
    if (_streaming == value) return;
    _streaming = value;
    if (!_disposed) _streamingNotifier.value = value;
  }

  void _markFirstToken() {
    if (_ttftMs != null || _startedAt == null) return;
    _ttftMs = DateTime.now().difference(_startedAt!).inMilliseconds;
  }

  void _onStreamError(Object error) {
    if (!_streaming) return;
    final idx = messages.length - 1;
    messages[idx] = messages[idx].copyWith(error: '连接中断（$error）');
    // onDone 随后会触发 _finalize；此处仅记录原因
  }

  void _onStreamDone() {
    if (!_streaming) return;
    _finalize();
  }

  void _finalize() {
    if (!_streaming) return;
    _setStreaming(false);
    _sub = null;
    final idx = messages.length - 1;
    var cur = messages[idx];
    final (rd, cd) = _splitter.flush();
    cur = cur.copyWith(
        reasoning: cur.reasoning + rd, content: cur.content + cd);
    final elapsed =
        _startedAt == null ? null : DateTime.now().difference(_startedAt!).inMilliseconds;
    final common = (
      elapsedMs: elapsed,
      ttftMs: _ttftMs,
      gatewayRid: _gatewayRid,
      finishReason: _finishReason,
    );

    if (_stopRequested) {
      cur = cur.copyWith(
        status: MessageStatus.stopped,
        error: cur.error ?? '已停止（未完成）',
        elapsedMs: common.elapsedMs,
        ttftMs: common.ttftMs,
        gatewayRid: common.gatewayRid,
        finishReason: common.finishReason,
      );
    } else if (_sawTerminal) {
      cur = cur.copyWith(
        status: MessageStatus.complete,
        elapsedMs: common.elapsedMs,
        ttftMs: common.ttftMs,
        gatewayRid: common.gatewayRid,
        finishReason: common.finishReason,
      );
    } else if (cur.content.isEmpty && cur.reasoning.isEmpty) {
      cur = cur.copyWith(
        status: MessageStatus.failed,
        error: cur.error ?? '未收到任何回复内容',
        elapsedMs: common.elapsedMs,
        gatewayRid: common.gatewayRid,
      );
    } else {
      // 收到部分内容但未收到终止帧：不得静默当成成功
      cur = cur.copyWith(
        status: MessageStatus.incomplete,
        error: cur.error == null
            ? '未完成，已收到部分（连接中断）'
            : '未完成，已收到部分（${cur.error}）',
        elapsedMs: common.elapsedMs,
        ttftMs: common.ttftMs,
        gatewayRid: common.gatewayRid,
        finishReason: common.finishReason,
      );
    }
    messages[idx] = cur;
    notifyListeners();
    unawaited(_persist());
  }

  Future<void> _persist() async {
    if (messages.isEmpty) return;
    final now = DateTime.now();
    _sessionId ??= _idFactory();
    _sessionCreatedAt ??= now;
    final title = _titleFromMessages();
    final session = ChatSession(
      id: _sessionId!,
      title: title,
      endpointKey: endpointKey,
      model: model,
      messages: List.unmodifiable(messages),
      createdAt: _sessionCreatedAt!,
      updatedAt: now,
    );
    try {
      await sessionStore.save(session);
    } catch (_) {
      // 持久化失败不影响当前会话展示
    }
  }

  String _titleFromMessages() {
    for (final m in messages) {
      if (m.isUser && m.content.trim().isNotEmpty) {
        final t = m.content.trim().replaceAll('\n', ' ');
        return t.length > 24 ? '${t.substring(0, 24)}…' : t;
      }
    }
    return '新对话';
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _sub = null;
    _setStreaming(false);
    _streamingNotifier.dispose();
    super.dispose();
  }
}
