/// 对话页：SSE 流式渲染、思考折叠、停止、完整性状态与重试、消息元数据与操作条。
///
/// 布局参考 llama.cpp web chat：用户消息右对齐、助手宽栏；
/// 助手消息自上而下：思考折叠块 → 正文 → 状态/元数据条 → 操作条（复制/重试/删除）。
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/chat/chat_controller.dart';
import '../../core/models/chat_message.dart';
import '../../core/share/share_service.dart';
import '../share/share_notice.dart';
import 'markdown_text.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.controller,
    this.title = '对话',
    this.shareService,
    this.embedded = false,
  });

  final ChatController controller;
  final String title;

  /// 测试注入用：自定义分享服务；默认调用系统分享面板。
  final ShareService? shareService;

  /// 嵌入主框架时为 true：省略自带 AppBar，由外框统一提供顶栏。
  final bool embedded;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  DateTime? _lastAutoScrollAt;
  late final ShareService _share = widget.shareService ?? ShareService();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    if (widget.controller.messages.isEmpty) {
      unawaited(widget.controller.restore());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      // 用户向上翻阅历史时不强行拉回底部；流式期间限频滚动，避免逐帧跳动闪烁。
      if (_scroll.position.extentAfter > 240) return;
      final now = DateTime.now();
      if (_lastAutoScrollAt != null &&
          now.difference(_lastAutoScrollAt!).inMilliseconds < 100) {
        return;
      }
      _lastAutoScrollAt = now;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _onStarter(String text) {
    _input.text = text;
    _input.selection = TextSelection.collapsed(offset: text.length);
  }

  void _send() {
    final c = widget.controller;
    if (c.streaming) return;
    final t = _input.text.trim();
    if (t.isEmpty) return;
    _input.clear();
    unawaited(c.send(t));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(widget.title),
              actions: [
                ValueListenableBuilder<bool>(
                  valueListenable: widget.controller.streamingListenable,
                  builder: (context, streaming, _) => IconButton(
                    key: const Key('chat-new'),
                    tooltip: '新对话',
                    icon: const Icon(Icons.add_comment_outlined),
                    onPressed: streaming
                        ? null
                        : () => unawaited(widget.controller.newSession()),
                  ),
                ),
              ],
            ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              // 点击消息区或空白处收起软键盘；子按钮优先消费点击。
              child: GestureDetector(
                behavior: HitTestBehavior.deferToChild,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                child: ListenableBuilder(
                  listenable: widget.controller,
                  builder: (context, _) {
                    final msgs = widget.controller.messages;
                    if (msgs.isEmpty) {
                      if (widget.embedded) return _EmptyChat(onStarter: _onStarter);
                      return Center(
                        child: Text('输入问题开始对话',
                            style: Theme.of(context).textTheme.bodySmall),
                      );
                    }
                    return ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(12),
                      itemCount: msgs.length,
                      itemBuilder: (context, i) {
                        final m = msgs[i];
                        return _MessageTile(
                          key: ValueKey(m.id),
                          message: m,
                          isLast: i == msgs.length - 1,
                          streaming: widget.controller.streaming,
                          onRetry: () => unawaited(widget.controller.retry(m)),
                          onDelete: () =>
                              widget.controller.deleteMessage(m.id),
                          onShare: m.content.trim().isEmpty
                              ? null
                              : () => unawaited(shareWithNotice(
                                  context, _share, m.content,
                                  subject: 'llm-butler 回答')),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
            _Composer(
              controller: widget.controller,
              input: _input,
              onSend: _send,
            ),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.input,
    required this.onSend,
  });

  final ChatController controller;
  final TextEditingController input;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    // 只监听 streaming 开关：流式逐字增量不重建焦点中的 TextField，避免 iOS 键盘闪烁。
    return ValueListenableBuilder<bool>(
      valueListenable: controller.streamingListenable,
      builder: (context, streaming, _) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('chat-input'),
                  controller: input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  decoration: InputDecoration(
                    hintText: '输入消息…',
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (streaming)
                IconButton.filled(
                  key: const Key('chat-stop'),
                  tooltip: '停止',
                  icon: const Icon(Icons.stop),
                  onPressed: () => unawaited(controller.stop()),
                )
              else
                IconButton.filled(
                  key: const Key('chat-send'),
                  tooltip: '发送',
                  icon: const Icon(Icons.send),
                  onPressed: onSend,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({
    super.key,
    required this.message,
    required this.isLast,
    required this.streaming,
    required this.onRetry,
    required this.onDelete,
    this.onShare,
  });

  final ChatMessage message;
  final bool isLast;
  final bool streaming;
  final VoidCallback onRetry;
  final VoidCallback onDelete;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(message.content, key: const Key('msg-user-content')),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (message.reasoning.isNotEmpty)
            _ReasoningBlock(reasoning: message.reasoning),
          if (message.content.isNotEmpty)
            MarkdownText(message.content,
                key: const Key('msg-assistant-content'))
          else if (message.isStreaming)
            Text('正在思考…',
                key: const Key('msg-assistant-content'),
                style: Theme.of(context).textTheme.bodySmall),
          if (message.error != null) ...[
            const SizedBox(height: 4),
            Text(
              message.error!,
              key: const Key('msg-status-note'),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 6),
          _MetaBar(message: message),
          const SizedBox(height: 2),
          _ActionBar(
            message: message,
            canRetry: message.canRetry && isLast && !streaming,
            onRetry: onRetry,
            onDelete: streaming ? null : onDelete,
            onShare: onShare,
          ),
        ],
      ),
    );
  }
}

/// 思考折叠块：默认收起，点击展开。
class _ReasoningBlock extends StatefulWidget {
  const _ReasoningBlock({required this.reasoning});

  final String reasoning;

  @override
  State<_ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<_ReasoningBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: const Key('reasoning-toggle'),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_expanded ? Icons.expand_less : Icons.expand_more,
                      size: 18, color: cs.outline),
                  const SizedBox(width: 4),
                  Text('思考过程（${widget.reasoning.length} 字）',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: cs.outline)),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: Text(
                widget.reasoning,
                key: const Key('reasoning-text'),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

class _MetaBar extends StatelessWidget {
  const _MetaBar({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (label, bg, fg) = switch (message.status) {
      MessageStatus.streaming => ('生成中', cs.secondaryContainer, cs.onSecondaryContainer),
      MessageStatus.complete => ('完成', cs.primaryContainer, cs.onPrimaryContainer),
      MessageStatus.stopped => ('已停止', cs.surfaceContainerHighest, cs.onSurfaceVariant),
      MessageStatus.incomplete => ('未完成', cs.errorContainer, cs.onErrorContainer),
      MessageStatus.failed => ('失败', cs.errorContainer, cs.onErrorContainer),
    };
    final rid = message.gatewayRid ?? message.requestId;
    final parts = <String>[
      if (message.elapsedMs != null)
        '${(message.elapsedMs! / 1000).toStringAsFixed(1)}s',
      if (message.ttftMs != null) '首字 ${message.ttftMs}ms',
      if (rid != null) 'rid ${rid.length > 8 ? rid.substring(0, 8) : rid}',
    ];
    return Row(
      key: const Key('msg-meta'),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration:
              BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
          child: Text(label,
              key: const Key('msg-status-chip'),
              style: TextStyle(fontSize: 11, color: fg)),
        ),
        if (parts.isNotEmpty) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(parts.join(' · '),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.outline),
                overflow: TextOverflow.ellipsis),
          ),
        ],
      ],
    );
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.message,
    required this.canRetry,
    required this.onRetry,
    required this.onDelete,
    this.onShare,
  });

  final ChatMessage message;
  final bool canRetry;
  final VoidCallback onRetry;
  final VoidCallback? onDelete;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Action(
          key: const Key('msg-copy'),
          icon: Icons.copy_outlined,
          label: '复制',
          onTap: () {
            final text = message.content;
            if (text.isEmpty) return;
            unawaited(Clipboard.setData(ClipboardData(text: text)));
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('已复制')));
          },
        ),
        if (onShare != null)
          _Action(
            key: const Key('msg-share'),
            icon: Icons.share_outlined,
            label: '分享',
            onTap: onShare!,
          ),
        if (canRetry)
          _Action(
            key: const Key('msg-retry'),
            icon: Icons.refresh,
            label: '重试',
            onTap: onRetry,
          ),
        if (onDelete != null)
          _Action(
            key: const Key('msg-delete'),
            icon: Icons.delete_outline,
            label: '删除',
            onTap: onDelete!,
          ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor: Theme.of(context).colorScheme.outline,
        textStyle: const TextStyle(fontSize: 12),
      ),
      icon: Icon(icon, size: 16),
      label: Text(label),
    );
  }
}

/// 主框架内空会话的轻引导：品牌标记、问候语与起手提示，不抢对话主体。
class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.onStarter});

  final ValueChanged<String> onStarter;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: cs.primary,
                borderRadius: BorderRadius.circular(13),
              ),
              alignment: Alignment.center,
              child: Text('l',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      color: cs.onPrimary)),
            ),
            const SizedBox(height: 14),
            Text('今天想聊点什么？',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text('数据只在本机与你的主机之间传输',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 26),
            for (final p in const [
              '整理一份会议纪要',
              '解释一个技术概念',
              '帮我分析一份表格',
            ]) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    key: Key('starter-${p.hashCode}'),
                    onPressed: () => onStarter(p),
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(p,
                        style: TextStyle(fontSize: 12.5, color: cs.onSurface)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
