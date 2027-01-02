import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/share/share_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 假分享平台：记录调用，可注入异常。
class FakeSharePlatform implements SharePlatform {
  final calls = <(String, String?, Rect?)>[];
  Object? error;

  @override
  Future<void> shareText(String text, {String? subject, Rect? origin}) async {
    if (error != null) throw error!;
    calls.add((text, subject, origin));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('首次提示标记默认未展示；标记后持久化，跨实例仍为已展示', () async {
    final p = FakeSharePlatform();
    final s1 = ShareService(platform: p);
    expect(await s1.noticeShown, isFalse);
    await s1.markNoticeShown();
    expect(await s1.noticeShown, isTrue);

    final s2 = ShareService(platform: p);
    expect(await s2.noticeShown, isTrue, reason: '标记存本地，重启后不再重复提示');
  });

  test('shareText 透传文本、主题与来源矩形', () async {
    final p = FakeSharePlatform();
    final s = ShareService(platform: p);
    const rect = Rect.fromLTWH(10, 20, 30, 40);
    await s.shareText('内容', subject: '主题', origin: rect);
    expect(p.calls.single.$1, '内容');
    expect(p.calls.single.$2, '主题');
    expect(p.calls.single.$3, rect);
  });

  test('本地存储不可用时不抛异常（降级为每次都提示）', () async {
    final s = ShareService(
      platform: FakeSharePlatform(),
      spFactory: () async => throw StateError('no prefs'),
    );
    expect(await s.noticeShown, isFalse);
    await s.markNoticeShown();
    expect(await s.noticeShown, isFalse);
  });

  test('默认平台为 share_plus 实现', () {
    expect(ShareService().platform, isA<SharePlusPlatform>());
  });
}
