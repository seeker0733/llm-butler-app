/// 会话本地加密存储：AES-256-GCM 加密后存 shared_preferences，
/// 密钥存安全存储（Keychain / Keystore），正文不落明文。
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chat_message.dart';
import '../secure/secure_store.dart';

class SessionStore {
  SessionStore({
    required this.secure,
    Future<SharedPreferences> Function()? spFactory,
  }) : _sp = spFactory ?? SharedPreferences.getInstance;

  static const _kSessions = 'llmbutler.sessions';
  static const _kKey = 'llmbutler.sessionKey';

  final SecureStore secure;
  final Future<SharedPreferences> Function() _sp;
  final AesGcm _cipher = AesGcm.with256bits();

  Future<SecretKey> _key() async {
    final stored = await secure.read(_kKey);
    if (stored != null && stored.isNotEmpty) {
      return SecretKey(base64Decode(stored));
    }
    final k = await _cipher.newSecretKey();
    final bytes = await k.extractBytes();
    await secure.write(_kKey, base64Encode(bytes));
    return k;
  }

  Future<String> _encrypt(String plain) async {
    final box = await _cipher.encrypt(utf8.encode(plain), secretKey: await _key());
    return base64Encode(box.concatenation());
  }

  Future<String?> _decrypt(String b64) async {
    try {
      final box = SecretBox.fromConcatenation(base64Decode(b64),
          nonceLength: 12, macLength: 16);
      final clear = await _cipher.decrypt(box, secretKey: await _key());
      return utf8.decode(clear);
    } catch (_) {
      return null; // 密钥不匹配或数据损坏：视为无数据，不抛异常
    }
  }

  Future<List<ChatSession>> _loadAll() async {
    final sp = await _sp();
    final raw = sp.getString(_kSessions);
    if (raw == null || raw.isEmpty) return [];
    final plain = await _decrypt(raw);
    if (plain == null) return [];
    try {
      final arr = jsonDecode(plain) as List<dynamic>;
      return arr
          .map((e) => ChatSession.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveAll(List<ChatSession> list) async {
    final sp = await _sp();
    await sp.setString(
        _kSessions, await _encrypt(jsonEncode(list.map((s) => s.toJson()).toList())));
  }

  Future<List<ChatSession>> list() async {
    final all = await _loadAll();
    all.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return all;
  }

  Future<ChatSession?> load(String id) async {
    for (final s in await _loadAll()) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<void> save(ChatSession session) async {
    final all = await _loadAll();
    final i = all.indexWhere((s) => s.id == session.id);
    if (i >= 0) {
      all[i] = session;
    } else {
      all.add(session);
    }
    await _saveAll(all);
  }

  Future<void> delete(String id) async {
    final all = await _loadAll();
    all.removeWhere((s) => s.id == id);
    await _saveAll(all);
  }
}
