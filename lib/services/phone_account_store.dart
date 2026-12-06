import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:treehole_sdk/treehole_sdk.dart';

/// 短信认证 v2 的一个已登录账号：Session 与续期令牌成对保存。
class PhoneAccount {
  final int userId;
  final int sessionId;
  final String sessionSecret;
  final String refreshToken;

  /// 当前 Session 的到期时间（服务端下发 30 分钟）
  final DateTime expiresAt;

  /// 最近一次已知的昵称，仅用于账号列表展示
  final String? displayName;

  /// 最近一次在本机使用的时间，账号列表按此排序
  final DateTime lastUsedAt;

  /// 续签结果不确定（超时 / 断网）：令牌可能已在服务端轮换，
  /// 不能再自动重放；现有 Session 用到过期后只能重新短信登录。
  final bool refreshUncertain;

  const PhoneAccount({
    required this.userId,
    required this.sessionId,
    required this.sessionSecret,
    required this.refreshToken,
    required this.expiresAt,
    this.displayName,
    required this.lastUsedAt,
    this.refreshUncertain = false,
  });

  factory PhoneAccount.fromSession(
    TreeholePhoneSession session, {
    String? displayName,
  }) => PhoneAccount(
    userId: session.userId,
    sessionId: session.session.id,
    sessionSecret: session.session.secret,
    refreshToken: session.refreshToken,
    expiresAt: session.expiresAt,
    displayName: displayName,
    lastUsedAt: DateTime.now(),
  );

  PhoneAccount copyWith({
    int? sessionId,
    String? sessionSecret,
    String? refreshToken,
    DateTime? expiresAt,
    String? displayName,
    DateTime? lastUsedAt,
    bool? refreshUncertain,
  }) => PhoneAccount(
    userId: userId,
    sessionId: sessionId ?? this.sessionId,
    sessionSecret: sessionSecret ?? this.sessionSecret,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
    displayName: displayName ?? this.displayName,
    lastUsedAt: lastUsedAt ?? this.lastUsedAt,
    refreshUncertain: refreshUncertain ?? this.refreshUncertain,
  );

  TreeholeSession get session =>
      TreeholeSession(id: sessionId, secret: sessionSecret);

  Map<String, Object?> toJson() => {
    'user_id': userId,
    'session_id': sessionId,
    'session_secret': sessionSecret,
    'refresh_token': refreshToken,
    'expires_at': expiresAt.toUtc().toIso8601String(),
    if (displayName != null) 'display_name': displayName,
    'last_used_at': lastUsedAt.toUtc().toIso8601String(),
    'refresh_uncertain': refreshUncertain,
  };

  /// 字段缺失或类型不对时返回 null（视为没有这个账号）
  static PhoneAccount? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final userId = raw['user_id'];
    final sessionId = raw['session_id'];
    final sessionSecret = raw['session_secret'];
    final refreshToken = raw['refresh_token'];
    final expiresAt = DateTime.tryParse('${raw['expires_at']}');
    if (userId is! int ||
        sessionId is! int ||
        sessionSecret is! String ||
        sessionSecret.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        expiresAt == null) {
      return null;
    }
    final displayName = raw['display_name'];
    return PhoneAccount(
      userId: userId,
      sessionId: sessionId,
      sessionSecret: sessionSecret,
      refreshToken: refreshToken,
      expiresAt: expiresAt,
      displayName: displayName is String && displayName.isNotEmpty
          ? displayName
          : null,
      lastUsedAt:
          DateTime.tryParse('${raw['last_used_at']}') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      refreshUncertain: raw['refresh_uncertain'] == true,
    );
  }
}

/// 短信认证 v2 的本机账号存储（Keystore / Keychain）。
///
///   - installation_id  每次安装生成的 UUID v4，登录流程用它标识本机
///   - phone_accounts   全部账号的 `{ userId: 账号 }`，放在同一个 JSON 值里，
///                      续签时一次写入同时替换 Session 和续期令牌
///   - current_user_id  当前账号
///
/// 读改写串行执行，避免并发续签互相覆盖。
class PhoneAccountStore {
  PhoneAccountStore._();

  static const _storage = FlutterSecureStorage();

  static const _kInstallationId = 'installation_id';
  static const _kAccounts = 'phone_accounts';
  static const _kCurrentUserId = 'current_user_id';

  static Future<void> _tail = Future.value();

  static Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  static final RegExp _uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  /// 本次安装的 UUID；已保存则复用
  static Future<String> installationId() => _serial(() async {
    final saved = await _storage.read(key: _kInstallationId);
    if (saved != null && _uuidV4.hasMatch(saved)) return saved;
    final id = TreeholeClient.newRequestId();
    await _storage.write(key: _kInstallationId, value: id);
    return id;
  });

  static Future<Map<int, PhoneAccount>> _readAccounts() async {
    final raw = await _storage.read(key: _kAccounts);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final map = <int, PhoneAccount>{};
      decoded.forEach((_, value) {
        final account = PhoneAccount.fromJson(value);
        if (account != null) map[account.userId] = account;
      });
      return map;
    } catch (_) {
      return {};
    }
  }

  static Future<void> _writeAccounts(Map<int, PhoneAccount> map) async {
    if (map.isEmpty) {
      await _storage.delete(key: _kAccounts);
      return;
    }
    await _storage.write(
      key: _kAccounts,
      value: jsonEncode({
        for (final entry in map.entries) '${entry.key}': entry.value.toJson(),
      }),
    );
  }

  /// 本机保存的全部账号，最近使用的排在前面
  static Future<List<PhoneAccount>> accounts() async {
    final list = (await _readAccounts()).values.toList()
      ..sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
    return list;
  }

  static Future<PhoneAccount?> current() async {
    final raw = await _storage.read(key: _kCurrentUserId);
    final userId = int.tryParse(raw ?? '');
    if (userId == null) return null;
    return (await _readAccounts())[userId];
  }

  static Future<PhoneAccount?> byUserId(int userId) async =>
      (await _readAccounts())[userId];

  /// 新增或整体替换一个账号：Session 与续期令牌在同一次写入里落盘
  static Future<void> save(PhoneAccount account) => _serial(() async {
    final map = await _readAccounts();
    map[account.userId] = account;
    await _writeAccounts(map);
  });

  static Future<PhoneAccount?> setCurrent(
    int userId, {
    bool Function(int?)? acceptCurrent,
  }) => _serial(() async {
    final raw = await _storage.read(key: _kCurrentUserId);
    final accounts = await _readAccounts();
    final selected = accounts[userId];
    if (selected == null ||
        (acceptCurrent != null && !acceptCurrent(int.tryParse(raw ?? '')))) {
      return null;
    }
    final updated = selected.copyWith(lastUsedAt: DateTime.now());
    accounts[userId] = updated;
    await _writeAccounts(accounts);
    await _storage.write(key: _kCurrentUserId, value: '$userId');
    return updated;
  });

  /// 更新会话时只修改仍存在且凭据未变的账号，绝不切换当前账号。
  static Future<bool> updateIfUnchanged(
    PhoneAccount expected,
    PhoneAccount Function(PhoneAccount) update,
  ) => _serial(() async {
    final map = await _readAccounts();
    final saved = map[expected.userId];
    if (saved == null || saved.refreshToken != expected.refreshToken) {
      return false;
    }
    map[expected.userId] = update(saved);
    await _writeAccounts(map);
    return true;
  });

  static Future<bool> updateDisplayName(
    PhoneAccount account,
    String name, {
    required Future<void> Function() updateActiveDisplay,
    bool fromProfile = false,
  }) => _serial(() async {
    final map = await _readAccounts();
    final saved = map[account.userId];
    if (saved == null ||
        saved.sessionId != account.sessionId ||
        (fromProfile && saved.displayName != account.displayName)) {
      return false;
    }
    map[account.userId] = saved.copyWith(displayName: name);
    await _writeAccounts(map);
    if (await _storage.read(key: _kCurrentUserId) == '${account.userId}') {
      await updateActiveDisplay();
    }
    return true;
  });

  /// 移除指定账号，返回它原先是否为当前账号。续签失败不得删除后续登录。
  static Future<bool> remove(
    int userId, {
    String? expectedRefreshToken,
    int? expectedSessionId,
  }) => _serial(() async {
    final map = await _readAccounts();
    final saved = map[userId];
    if (saved == null ||
        (expectedSessionId != null && saved.sessionId != expectedSessionId) ||
        (expectedRefreshToken != null &&
            saved.refreshToken != expectedRefreshToken)) {
      return false;
    }
    map.remove(userId);
    await _writeAccounts(map);
    final raw = await _storage.read(key: _kCurrentUserId);
    if (int.tryParse(raw ?? '') != userId) return false;
    final rest = map.values.toList()
      ..sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
    if (rest.isEmpty) {
      await _storage.delete(key: _kCurrentUserId);
    } else {
      await _storage.write(key: _kCurrentUserId, value: '${rest.first.userId}');
    }
    return true;
  });

  /// 调试 / 测试用：清空全部账号
  static Future<void> clear() => _serial(() async {
    await _storage.delete(key: _kAccounts);
    await _storage.delete(key: _kCurrentUserId);
  });

  /// 调试 / 测试用：重新生成本次安装的 UUID（模拟卸载重装）
  static Future<void> clearInstallationId() =>
      _serial(() => _storage.delete(key: _kInstallationId));
}
