import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/status/host_status.dart';

Map<String, dynamic> payload({
  bool modelReady = true,
  bool? vision = true,
}) =>
    {
      'summary': [
        modelReady ? '一切正常，可以随时使用' : '主机模型未就绪，请检查 llama-server 是否已启动',
        if (vision == true) '支持拍照/图片提问',
        if (vision == false) '视觉未启用，暂不能发图',
      ],
      'details': {
        'model_ready': modelReady,
        'model': 'qwen3-32b',
        'vision': vision,
        'context': 32768,
        'slots': 2,
        'active': 1,
        'queued': 0,
        'tokens_per_sec': 12.5,
        'cache_gb': 0.42,
        'upstream': 'http://127.0.0.1:8080',
      },
      'queue_position': 0,
      'host_id': 'h-abc',
      'host_name': 'mbp',
      'instance_id': 'i-1',
      'name': '财务',
      'model': 'qwen3-32b',
      'protocol_version': 1,
    };

void main() {
  test('完整载荷解析：summary 数组、details 全字段、身份块', () {
    final s = HostStatus.tryParse(payload())!;
    expect(s.summary, ['一切正常，可以随时使用', '支持拍照/图片提问']);
    expect(s.details.modelReady, isTrue);
    expect(s.details.vision, isTrue);
    expect(s.details.model, 'qwen3-32b');
    expect(s.details.context, 32768);
    expect(s.details.slots, 2);
    expect(s.details.active, 1);
    expect(s.details.tokensPerSec, 12.5);
    expect(s.hostId, 'h-abc');
    expect(s.hostName, 'mbp');
    expect(s.instanceId, 'i-1');
    expect(s.name, '财务');
    expect(s.model, 'qwen3-32b');
    expect(s.protocolVersion, 1);
  });

  test('模型未就绪：vision=null 可区分「未探测」与「未启用」', () {
    final s = HostStatus.tryParse(payload(modelReady: false, vision: null))!;
    expect(s.details.modelReady, isFalse);
    expect(s.details.vision, isNull);
    expect(s.summary.first, contains('主机模型未就绪'));
  });

  test('视觉未启用：vision=false', () {
    final s = HostStatus.tryParse(payload(vision: false))!;
    expect(s.details.vision, isFalse);
  });

  test('空载荷 / 缺字段容错', () {
    expect(HostStatus.tryParse(null), isNull);
    final s = HostStatus.tryParse({'summary': '单字符串结论'})!;
    expect(s.summary, ['单字符串结论']);
    expect(s.details.modelReady, isFalse);
    expect(s.details.vision, isNull);
    expect(s.details.active, 0);
    expect(s.hostName, '');
    expect(s.protocolVersion, isNull);
  });
}
