/// 设备令牌保险库：按端点 key 存取正式令牌（安全存储）。
///
/// 端点注册表（shared_preferences）落盘时剥离令牌，明文令牌只在这里。
library;

import 'secure_store.dart';

class TokenVault {
  TokenVault(this._store);

  final SecureStore _store;
  static const _prefix = 'llmbutler.token.';

  Future<void> save(String endpointKey, String token) =>
      _store.write('$_prefix$endpointKey', token);

  Future<String?> read(String endpointKey) => _store.read('$_prefix$endpointKey');

  Future<void> delete(String endpointKey) => _store.delete('$_prefix$endpointKey');
}
