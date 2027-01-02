import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/models/endpoint.dart';
import 'package:llm_butler_app/core/network/endpoint_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Endpoint makeEp(String key, {String token = 't', List<String>? urls}) => Endpoint(
      key: key,
      token: token,
      mode: 'token',
      hostId: 'h-$key',
      hostName: 'mbp',
      instanceId: 'i-$key',
      name: '财务',
      addresses: (urls ?? ['http://$key'])
          .map((u) => EndpointAddress.parse(u)!)
          .toList(),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('空存储：列表为空、current 为空', () async {
    final s = EndpointStore();
    expect(await s.list(), isEmpty);
    expect(await s.current(), isNull);
  });

  test('put 新增与按 key 覆盖，重启（重开 store）后仍在', () async {
    var s = EndpointStore();
    await s.put(makeEp('192.168.1.5:8090'));
    await s.put(makeEp('100.107.4.120:8090'));
    await s.put(makeEp('192.168.1.5:8090', token: 't2')); // 覆盖
    expect((await s.list()).length, 2);

    // 模拟重启：新实例、清缓存
    s = EndpointStore();
    final list = await s.list();
    expect(list.length, 2);
    final hit = list.firstWhere((e) => e.key == '192.168.1.5:8090');
    expect(hit.token, 't2');
    expect(hit.displayName, '财务');
    expect(hit.primary!.url, 'http://192.168.1.5:8090');
  });

  test('setCurrent / current / 指向已删端点时返回 null', () async {
    final s = EndpointStore();
    await s.put(makeEp('10.0.0.2:8090'));
    await s.setCurrent('10.0.0.2:8090');
    expect((await s.current())!.key, '10.0.0.2:8090');

    await s.remove('10.0.0.2:8090');
    expect(await s.current(), isNull);
    expect(await s.list(), isEmpty);
  });

  test('remove 当前端点后 currentKey 清空，其他端点不受影响', () async {
    final s = EndpointStore();
    await s.put(makeEp('a:1'));
    await s.put(makeEp('b:2'));
    await s.setCurrent('a:1');
    await s.remove('a:1');
    expect(await s.current(), isNull);
    expect((await s.list()).single.key, 'b:2');
  });

  test('损坏的持久化数据：跳过坏条目不影响其余', () async {
    SharedPreferences.setMockInitialValues({
      'llmbutler.endpoints':
          '[{"key":"a:1","token":"t","mode":"token","addresses":[]},"BROKEN",{"key":"b:2"}]',
    });
    final s = EndpointStore();
    final list = await s.list();
    expect(list.map((e) => e.key), ['a:1', 'b:2']);
  });
}
