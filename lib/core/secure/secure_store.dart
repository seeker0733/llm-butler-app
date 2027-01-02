/// 安全存储抽象与实现。
///
/// 隐私红线（PROTOCOL.md 第 7 节）：设备令牌仅存手机本地安全存储
/// （iOS Keychain / Android EncryptedSharedPreferences），不进明文持久化。
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 安全键值存储抽象（测试注入内存实现）。
abstract class SecureStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// flutter_secure_storage 实现：iOS Keychain / Android 加密存储。
class FlutterSecureStore implements SecureStore {
  final FlutterSecureStorage _s = const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _s.read(key: key);

  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

/// 内存实现（测试用）。
class MemorySecureStore implements SecureStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<void> delete(String key) async => _data.remove(key);

  bool contains(String key) => _data.containsKey(key);
}
