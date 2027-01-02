/// 系统分享的首次轻提示与统一入口。
///
/// 首次分享前弹一句中文说明（调用系统分享面板、不经过主机或自有服务器），
/// 用户确认后记住不再提示；取消则本次不分享、下次仍会提示。
library;

import 'package:material_ui/material_ui.dart';

import '../../core/share/share_service.dart';

/// 首次分享轻提示：返回 true 表示用户同意继续分享。
Future<bool> confirmShareNotice(BuildContext context, ShareService service) async {
  if (await service.noticeShown) return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('分享说明'),
      content: const Text(
          '将通过系统分享面板，把内容发给你选择的联系人或应用。分享不经过 llm-butler 主机，也不经过任何自有服务器。'),
      actions: [
        TextButton(
          key: const Key('share-notice-cancel'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('share-notice-confirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('继续分享'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  await service.markNoticeShown();
  return true;
}

/// 统一分享入口：空内容提示、首次轻提示、调起系统分享面板、失败中文提示。
Future<void> shareWithNotice(
  BuildContext context,
  ShareService service,
  String text, {
  String? subject,
}) async {
  if (text.trim().isEmpty) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('没有可分享的内容')));
    return;
  }
  final ok = await confirmShareNotice(context, service);
  if (!ok || !context.mounted) return;

  // iPad / macOS 上分享面板需锚定来源区域，取触发分享的组件矩形
  Rect? origin;
  final box = context.findRenderObject();
  if (box is RenderBox && box.hasSize) {
    origin = box.localToGlobal(Offset.zero) & box.size;
  }
  try {
    await service.shareText(text, subject: subject, origin: origin);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('无法调起系统分享：$e')));
    }
  }
}
