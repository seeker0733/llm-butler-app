import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/models/endpoint.dart';
import 'package:llm_butler_app/core/network/endpoint_store.dart';
import 'package:llm_butler_app/core/secure/secure_store.dart';
import 'package:llm_butler_app/core/secure/token_vault.dart';
import 'package:shared_preferences/shared_preferences.dart';

Endpoint epWithToken(String key, String token) => Endpoint(
      key: key,
      token: token,
      mode: 'token',
      hostId: 'h',
      hostName: 'mbp',
      instanceId: 'i',
      name: '财务',
      addresses: [],
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('令牌入保险库：注册表落盘剥离明文，加载时注水', () async {
    final mem = MemorySecureStore();
    final store = EndpointStore(vault: TokenVault(mem));

    await store.put(epWithToken('10.0.0.2:8090', 'SECRET-TOKEN'));

    // 保险库里有明文
    expect(await mem.read('llmbutler.token.10.0.0.2:8090'), 'SECRET-TOKEN');
    // 注册表持久化里没有明文
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('llmbutler.endpoints')!, isNot(contains('SECRET-TOKEN')));

    // 加载时注水
    final list = await store.list();
    expect(list.single.token, 'SECRET-TOKEN');

    // 无保险库的新实例读不到令牌（只有剥离副本）
    final plain = EndpointStore();
    expect((await plain.list()).single.token, '');
  });

  test('申请码端点（无令牌）不写保险库', () async {
    final mem = MemorySecureStore();
    final store = EndpointStore(vault: TokenVault(mem));
    final ep = Endpoint(
      key: '192.168.1.5:8090',
      token: '',
      mode: 'request',
      code: 'REQ1',
      hostId: 'h',
      hostName: 'mbp',
      instanceId: 'i',
      name: '合同看图',
      addresses: [],
    );
    await store.put(ep);
    expect(mem.contains('llmbutler.token.192.168.1.5:8090'), isFalse);
  });

  test('remove 同时清理保险库令牌', () async {
    final mem = MemorySecureStore();
    final store = EndpointStore(vault: TokenVault(mem));
    await store.put(epWithToken('a:1', 'TK'));
    await store.remove('a:1');
    expect(mem.contains('llmbutler.token.a:1'), isFalse);
    expect(await store.list(), isEmpty);
  });
}
