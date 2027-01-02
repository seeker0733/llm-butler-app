/// 聊天消息与会话模型。
///
/// 完整性判定（PROTOCOL.md 第 5 节）：SSE 必须收到终止帧（`[DONE]` 或
/// `finish_reason`）才算「完成」；未收到即「未完成，已收到部分」，不得静默当成成功。
library;

enum MessageStatus {
  streaming, // 生成中
  complete, // 收到终止帧
  stopped, // 用户主动停止（未完成）
  incomplete, // 流中断且未收到终止帧（已收到部分）
  failed, // 失败（无内容或请求被拒）
}

class ChatMessage {
  final String id;
  final String role; // user | assistant
  final String content;
  final String reasoning; // 思考过程（reasoning_content 字段或思考标签内文本）
  final MessageStatus status;
  final DateTime createdAt;

  /// 客户端 request_id：重试整条时复用（服务端去重），新请求重新生成。
  final String? requestId;

  /// 服务端 X-Gateway-Request-Id（与接入层 L0 日志可对照）。
  final String? gatewayRid;

  final int? elapsedMs; // 总耗时
  final int? ttftMs; // 首字延迟
  final String? finishReason; // stop / length ...
  final String? error; // 失败/中断原因（中文）

  const ChatMessage({
    required this.id,
    required this.role,
    this.content = '',
    this.reasoning = '',
    this.status = MessageStatus.complete,
    required this.createdAt,
    this.requestId,
    this.gatewayRid,
    this.elapsedMs,
    this.ttftMs,
    this.finishReason,
    this.error,
  });

  bool get isUser => role == 'user';
  bool get isStreaming => status == MessageStatus.streaming;
  bool get canRetry =>
      !isUser &&
      (status == MessageStatus.stopped ||
          status == MessageStatus.incomplete ||
          status == MessageStatus.failed);

  ChatMessage copyWith({
    String? content,
    String? reasoning,
    MessageStatus? status,
    String? requestId,
    String? gatewayRid,
    int? elapsedMs,
    int? ttftMs,
    String? finishReason,
    String? error,
  }) =>
      ChatMessage(
        id: id,
        role: role,
        content: content ?? this.content,
        reasoning: reasoning ?? this.reasoning,
        status: status ?? this.status,
        createdAt: createdAt,
        requestId: requestId ?? this.requestId,
        gatewayRid: gatewayRid ?? this.gatewayRid,
        elapsedMs: elapsedMs ?? this.elapsedMs,
        ttftMs: ttftMs ?? this.ttftMs,
        finishReason: finishReason ?? this.finishReason,
        error: error ?? this.error,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'content': content,
        'reasoning': reasoning,
        'status': status.name,
        'createdAt': createdAt.millisecondsSinceEpoch,
        if (requestId != null) 'requestId': requestId,
        if (gatewayRid != null) 'gatewayRid': gatewayRid,
        if (elapsedMs != null) 'elapsedMs': elapsedMs,
        if (ttftMs != null) 'ttftMs': ttftMs,
        if (finishReason != null) 'finishReason': finishReason,
        if (error != null) 'error': error,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String? ?? '',
        role: j['role'] as String? ?? 'assistant',
        content: j['content'] as String? ?? '',
        reasoning: j['reasoning'] as String? ?? '',
        status: MessageStatus.values.byName(j['status'] as String? ?? 'complete'),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            j['createdAt'] as int? ?? 0),
        requestId: j['requestId'] as String?,
        gatewayRid: j['gatewayRid'] as String?,
        elapsedMs: j['elapsedMs'] as int?,
        ttftMs: j['ttftMs'] as int?,
        finishReason: j['finishReason'] as String?,
        error: j['error'] as String?,
      );
}

class ChatSession {
  final String id;
  final String title;
  final String endpointKey;
  final String model;
  final List<ChatMessage> messages;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ChatSession({
    required this.id,
    required this.title,
    required this.endpointKey,
    required this.model,
    required this.messages,
    required this.createdAt,
    required this.updatedAt,
  });

  ChatSession copyWith({
    String? title,
    List<ChatMessage>? messages,
    DateTime? updatedAt,
  }) =>
      ChatSession(
        id: id,
        title: title ?? this.title,
        endpointKey: endpointKey,
        model: model,
        messages: messages ?? this.messages,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'endpointKey': endpointKey,
        'model': model,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory ChatSession.fromJson(Map<String, dynamic> j) => ChatSession(
        id: j['id'] as String? ?? '',
        title: j['title'] as String? ?? '',
        endpointKey: j['endpointKey'] as String? ?? '',
        model: j['model'] as String? ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            j['createdAt'] as int? ?? 0),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
            j['updatedAt'] as int? ?? 0),
        messages: (j['messages'] as List<dynamic>? ?? [])
            .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
            .toList(),
      );
}
