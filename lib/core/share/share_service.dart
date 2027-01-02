/// 系统分享服务：只调用系统分享面板（iOS UIActivityViewController /
/// Android ACTION_SEND Intent），把用户选定的内容发给用户指定的联系人或应用。
///
/// 边界：分享不经 llm-butler 接入层与任何自有服务器，也不内置第三方云存储或
/// 公有 AI 通道；首次分享前给出一次轻量中文提示（用户确认后不再重复提示）。
library;

import 'dart:ui' show Rect;

import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 分享平台适配（默认 share_plus；测试注入假实现）。
abstract class SharePlatform {
  Future<void> shareText(String text, {String? subject, Rect? origin});
}

/// share_plus 实现：iOS 系统分享面板 / Android Intent 外发。
class SharePlusPlatform implements SharePlatform {
  const SharePlusPlatform();

  @override
  Future<void> shareText(String text, {String? subject, Rect? origin}) async {
    await SharePlus.instance.share(ShareParams(
      text: text,
      subject: subject,
      title: subject,
      sharePositionOrigin: origin,
    ));
  }
}

class ShareService {
  ShareService({
    SharePlatform? platform,
    Future<SharedPreferences> Function()? spFactory,
  })  : platform = platform ?? const SharePlusPlatform(),
        _sp = spFactory ?? SharedPreferences.getInstance;

  /// 首次分享提示是否已展示（持久化在本地，不上传）。
  static const noticeKey = 'llmbutler.shareNoticeShown';

  final SharePlatform platform;
  final Future<SharedPreferences> Function() _sp;

  Future<bool> get noticeShown async {
    try {
      return (await _sp()).getBool(noticeKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> markNoticeShown() async {
    try {
      await (await _sp()).setBool(noticeKey, true);
    } catch (_) {/* 本地存储不可用时仅影响下次是否再提示 */}
  }

  Future<void> shareText(String text, {String? subject, Rect? origin}) =>
      platform.shareText(text, subject: subject, origin: origin);
}
