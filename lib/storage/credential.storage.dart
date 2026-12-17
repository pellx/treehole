import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../models/account/session.model.dart';

/// One secure record keeps the selected account and all its credentials atomic.
abstract final class CredentialStorage {
  static const _storage = FlutterSecureStorage();
  static const _key = 'phone_sessions_v1';
  static final _accounts = <int, Session>{};
  static Session? _current;
  static Session? get current => _current;
  static final _owner = ValueNotifier<int?>(null);
  static ValueListenable<int?> get owner => _owner;

  static String localKey(String name) {
    final userId = current?.userId;
    return userId == null ? 'guest:$name' : 'user:$userId:$name';
  }

  static late String installationId;
  static Session? saved(int uid) => _accounts[uid];
  static Future<int?> getSessionId() async => current?.id;

  static Future<void> init() async {
    const key = 'installation_id_v1';
    installationId = await _storage.read(key: key) ?? const Uuid().v4();
    await _storage.write(key: key, value: installationId);
    final raw = await _storage.read(key: _key);
    _accounts.clear();
    _current = null;
    if (raw == null) {
      _owner.value = null;
      return;
    }
    // Corrupt optional credentials must not prevent browsing public posts.
    try {
      final record = jsonDecode(raw) as Map;
      for (final item in record['accounts'] as List) {
        final session = Session.fromJson(item);
        _accounts[session.userId] = session;
      }
      _current = _accounts[record['active']];
    } on FormatException {
      _accounts.clear();
    } on TypeError {
      _accounts.clear();
    }
    _owner.value = current?.userId;
  }

  // Order writes even if a refresh overlaps logout or an account switch.
  static Future<void> _tail = Future.value();
  static Future<void> select(Session? next, {int? remove}) {
    if (remove != null) _accounts.remove(remove);
    if (next != null) _accounts[next.userId] = next;
    _current = next;
    _owner.value = next?.userId;
    final data = jsonEncode({
      'active': next?.userId,
      'accounts': _accounts.values.map((s) => s.toJson()).toList(),
    });
    final pending = _tail.then((_) => _storage.write(key: _key, value: data));
    _tail = pending.catchError((Object _) {});
    return pending;
  }
}
