/// 绑定对话框：粘贴连接串（直签令牌 / 申请码）完成绑定。
///
/// 直签模式立即绑定；申请码模式走 [BindingFlow] 提交 + 轮询，
/// 批准并领取成功后自动关闭。扫码相机入口在后续任务接入。
library;

import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/binding/binding_flow.dart';
import '../../core/protocol/connect_string.dart';
import '../../core/status/connection_controller.dart';

class BindDialog extends StatefulWidget {
  const BindDialog({super.key, required this.controller});

  final ConnectionController controller;

  @override
  State<BindDialog> createState() => _BindDialogState();
}

class _BindDialogState extends State<BindDialog> {
  final _text = TextEditingController();
  String? _error;
  BindingFlow? _flow;

  @override
  void dispose() {
    _flow?.status.removeListener(_onFlow);
    _text.dispose();
    super.dispose();
  }

  void _onFlow() {
    final s = _flow?.status.value;
    if (s == null) return;
    if (s.phase == BindingPhase.bound) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    if (mounted) setState(() {});
  }

  Future<void> _submit() async {
    final raw = _text.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请粘贴连接串');
      return;
    }
    setState(() => _error = null);
    try {
      final flow = await widget.controller.bindFromString(raw);
      if (!mounted) return;
      if (flow == null) {
        Navigator.of(context).pop(); // 直签模式：立即绑定成功
        return;
      }
      _flow?.status.removeListener(_onFlow);
      _flow = flow;
      flow.status.addListener(_onFlow);
      setState(() {});
    } on ConnectStringException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final flowStatus = _flow?.status.value;
    final pending = flowStatus != null &&
        (flowStatus.phase == BindingPhase.submitting ||
            flowStatus.phase == BindingPhase.pending ||
            flowStatus.phase == BindingPhase.claiming);
    return AlertDialog(
      title: const Text('绑定主机'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('粘贴主机给出的连接串（扫码入口将在后续版本接入）'),
          const SizedBox(height: 8),
          TextField(
            key: const Key('bind-input'),
            controller: _text,
            maxLines: 3,
            minLines: 2,
            enabled: !pending,
            decoration: const InputDecoration(
              hintText: 'llmbutler://connect?host=…&port=…',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!,
                key: const Key('bind-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          if (flowStatus != null && flowStatus.message != null) ...[
            const SizedBox(height: 8),
            Text(flowStatus.message!,
                key: const Key('bind-status'),
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('bind-submit'),
          onPressed: pending ? null : _submit,
          child: const Text('绑定'),
        ),
      ],
    );
  }
}
