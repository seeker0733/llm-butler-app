import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/api/device_identity.dart';

void main() {
  test('/v1/me 响应解析：全字段 + 身份块', () {
    final d = DeviceIdentity.parse('''
      {"id": "d-1", "label": "我的手机", "role": "device", "status": "active",
       "platform": "ios",
       "host_id": "h-abc", "host_name": "mbp", "instance_id": "i-1",
       "name": "财务", "model": "qwen3-32b", "protocol_version": 1}
    ''');
    expect(d.id, 'd-1');
    expect(d.role, 'device');
    expect(d.isAdmin, isFalse);
    expect(d.isPending, isFalse);
    expect(d.hostId, 'h-abc');
    expect(d.name, '财务');
    expect(d.model, 'qwen3-32b');
    expect(d.protocolVersion, 1);
  });

  test('pending / admin 角色标记', () {
    final p = DeviceIdentity.fromJson({
      'id': 'd-2', 'role': 'pending', 'status': 'pending',
    });
    expect(p.isPending, isTrue);
    expect(p.isAdmin, isFalse);

    final a = DeviceIdentity.fromJson({'id': 'd-3', 'role': 'admin'});
    expect(a.isAdmin, isTrue);
  });

  test('缺失字段回退空串，protocol_version 非法回退 null', () {
    final d = DeviceIdentity.fromJson({'id': 'x'});
    expect(d.label, '');
    expect(d.role, '');
    expect(d.hostName, '');
    expect(d.protocolVersion, isNull);
  });
}
