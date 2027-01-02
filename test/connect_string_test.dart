import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/protocol/connect_string.dart';

void main() {
  group('连接串解析：直签令牌模式', () {
    test('完整字段 + 百分号编码用途名', () {
      final c = parseConnectString(
          'llmbutler://connect?host=100.107.4.120&port=8090&token=abc123'
          '&host_id=h-abc&host_name=mbp&instance_id=i-1&name=%E8%B4%A2%E5%8A%A1'
          '&model=qwen3-32b');
      expect(c.host, '100.107.4.120');
      expect(c.port, 8090);
      expect(c.mode, 'token');
      expect(c.token, 'abc123');
      expect(c.hostId, 'h-abc');
      expect(c.hostName, 'mbp');
      expect(c.instanceId, 'i-1');
      expect(c.name, '财务');
      expect(c.model, 'qwen3-32b');
      expect(c.baseUrl, 'http://100.107.4.120:8090');
    });

    test('最简直签串（仅 host/port/token）', () {
      final c = parseConnectString('llmbutler://connect?host=10.0.0.2&port=8090&token=t');
      expect(c.mode, 'token');
      expect(c.name, '');
      expect(c.hostId, '');
    });
  });

  group('连接串解析：申请码模式', () {
    test('mode=request 携带 code', () {
      final c = parseConnectString(
          'llmbutler://connect?host=192.168.1.5&port=8090&mode=request&code=REQ1'
          '&name=%E5%90%88%E5%90%8C%E7%9C%8B%E5%9B%BE');
      expect(c.mode, 'request');
      expect(c.token, ''); // 申请码模式不带令牌
      expect(c.code, 'REQ1');
      expect(c.name, '合同看图');
    });

    test('申请码串缺 code → 中文报错', () {
      expect(
        () => parseConnectString('llmbutler://connect?host=1.2.3.4&port=8090&mode=request'),
        throwsA(isA<ConnectStringException>()
            .having((e) => e.message, 'msg', contains('申请码'))),
      );
    });
  });

  group('连接串解析：非法输入', () {
    test('前缀不对', () {
      expect(
        () => parseConnectString('https://example.com?x=1'),
        throwsA(isA<ConnectStringException>()),
      );
    });

    test('直签缺令牌', () {
      expect(
        () => parseConnectString('llmbutler://connect?host=1.2.3.4&port=8090'),
        throwsA(isA<ConnectStringException>()
            .having((e) => e.message, 'msg', contains('令牌'))),
      );
    });

    test('端口非法', () {
      expect(
        () => parseConnectString('llmbutler://connect?host=1.2.3.4&port=0&token=t'),
        throwsA(isA<ConnectStringException>()),
      );
      expect(
        () => parseConnectString('llmbutler://connect?host=1.2.3.4&port=abc&token=t'),
        throwsA(isA<ConnectStringException>()),
      );
    });

    test('未知模式拒绝', () {
      expect(
        () => parseConnectString('llmbutler://connect?host=1.2.3.4&port=8090&mode=zzz&token=t'),
        throwsA(isA<ConnectStringException>()),
      );
    });
  });

  group('连接串 → 端点', () {
    test('toEndpoint：key 为 host:port，链路自动分类', () {
      final c = parseConnectString(
          'llmbutler://connect?host=100.107.4.120&port=8090&token=t&name=%E8%B4%A2%E5%8A%A1');
      final ep = c.toEndpoint();
      expect(ep.key, '100.107.4.120:8090');
      expect(ep.mode, 'token');
      expect(ep.token, 't');
      expect(ep.displayName, '财务');
      expect(ep.primary!.linkType, isTailscaleLike);
    });
  });
}

/// 避免直接 import link_type 只为一个枚举：用 matcher 表达。
final isTailscaleLike = predicate((v) => v.toString().contains('tailscale'), 'tailscale');
