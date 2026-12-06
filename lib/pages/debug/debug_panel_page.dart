import 'package:flutter/material.dart';

import '../../config/api_config.dart';
import '../../services/device_credential_store.dart';
import '../../services/phone_account_store.dart';
import '../../services/session_service.dart';
import '../../services/test_api.dart';
import '../../widgets/app_toast.dart';
import '../account/register_page.dart';

/// 调试面板：只在 debug 构建里出现（入口在「我的」页）。
///
/// 本机操作不通知服务端；「测试后端」一栏调用 `/test/*`，只有测试后端
/// （`TEST_MODEL=true`）才有这些接口。
class DebugPanelPage extends StatefulWidget {
  const DebugPanelPage({super.key});

  @override
  State<DebugPanelPage> createState() => _DebugPanelPageState();
}

class _DebugPanelPageState extends State<DebugPanelPage> {
  String _installationId = '';
  List<PhoneAccount> _accounts = const [];
  int? _currentUserId;
  int? _legacySessionId;
  int? _legacyDeviceId;
  String? _legacyToken;

  Map<String, dynamic>? _backendInfo;
  bool _busy = false;

  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _importSessionId = TextEditingController();
  final _importSessionSecret = TextEditingController();
  final _importDeviceId = TextEditingController();
  final _importDeviceSecret = TextEditingController();
  final _importUserToken = TextEditingController();

  PhoneAccount? get _current {
    for (final account in _accounts) {
      if (account.userId == _currentUserId) return account;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    _importSessionId.dispose();
    _importSessionSecret.dispose();
    _importDeviceId.dispose();
    _importDeviceSecret.dispose();
    _importUserToken.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    showAppToast(
      context,
      message: message,
      duration: const Duration(seconds: 3),
    );
  }

  Future<void> _run(Future<String> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    String message;
    try {
      message = await action();
    } catch (e) {
      message = '出错：$e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _refresh();
    _toast(message);
  }

  Future<void> _refresh() async {
    final installationId = await PhoneAccountStore.installationId();
    final accounts = await PhoneAccountStore.accounts();
    final current = await PhoneAccountStore.current();
    final legacySessionId = await DeviceCredentialStore.getLegacySessionId();
    final legacyDeviceId = await DeviceCredentialStore.getDeviceId();
    final legacyToken = await DeviceCredentialStore.getUserExternalToken();
    if (!mounted) return;
    setState(() {
      _installationId = installationId;
      _accounts = accounts;
      _currentUserId = current?.userId;
      _legacySessionId = legacySessionId;
      _legacyDeviceId = legacyDeviceId;
      _legacyToken = legacyToken;
    });
  }

  void _goLogin() {
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const RegisterPage()));
  }

  // ── 本机 ──

  Future<String> _clearAccounts() async {
    await SessionService.instance.debugClearLocal(keepLegacyCredentials: true);
    _goLogin();
    return '已清空本机账号（旧凭据保留）';
  }

  Future<String> _simulateReinstall() async {
    await SessionService.instance.debugClearLocal();
    _goLogin();
    return '已模拟卸载重装';
  }

  Future<String> _resetInstallationId() async {
    await PhoneAccountStore.clearInstallationId();
    return '安装 ID 已重置';
  }

  Future<String> _markExpiry(Duration fromNow) async {
    final ok = await SessionService.instance.debugSetSessionExpiry(
      DateTime.now().add(fromNow),
    );
    return ok ? '本机 Session 到期时间已改，下一次请求会续签' : '没有当前账号';
  }

  // ── 测试后端 ──

  Future<String> _loadBackendInfo() async {
    final info = await TestApi.info();
    if (info == null) return TestApi.lastError ?? '读取失败';
    setState(() => _backendInfo = info);
    return '测试后端已连接';
  }

  Future<String> _releasePhone() async {
    final phone = _phone.text.trim();
    if (phone.isEmpty) return '先填手机号';
    final ok = await TestApi.releasePhone(phone);
    if (!ok) return TestApi.lastError ?? '释放失败';
    return '手机号已释放，可以重新注册';
  }

  Future<String> _createLegacyAccount() async {
    final creds = await TestApi.createLegacyAccount(
      displayName: _name.text.trim(),
    );
    if (creds == null) return TestApi.lastError ?? '创建失败';
    await TestApi.importLegacyCredentials(creds);
    await SessionService.instance.debugClearLocal(keepLegacyCredentials: true);
    _goLogin();
    return '旧账号「${creds['user_display_id']}」已创建并导入，用测试号段登录即可认领';
  }

  /// 服务端让当前 Session 过期后立即续签：观察自动续签链路
  Future<String> _expireOnServer() async {
    final current = _current;
    if (current == null) return '没有当前账号';
    if (!await TestApi.expireSession(current.sessionId)) {
      return TestApi.lastError ?? '操作失败';
    }
    await SessionService.instance.invalidate(current);
    final ok =
        await SessionService.instance.freshAccount(
          expectedUserId: current.userId,
        ) !=
        null;
    if (!ok) return '续签失败：账号已移除';
    final after = await PhoneAccountStore.current();
    return '续签成功：Session ${current.sessionId} → ${after?.sessionId}';
  }

  /// 服务端注销当前会话（含续期令牌）后尝试续签：应得到 PHONE_SESSION_INVALID
  Future<String> _revokeOnServer() async {
    final current = _current;
    if (current == null) return '没有当前账号';
    if (!await TestApi.revokeSession(current.sessionId)) {
      return TestApi.lastError ?? '操作失败';
    }
    await SessionService.instance.invalidate(current);
    final ok =
        await SessionService.instance.freshAccount(
          expectedUserId: current.userId,
        ) !=
        null;
    return ok ? '会话仍然有效（未注销？）' : '续签被拒，账号已移除，需重新短信登录';
  }

  Future<String> _importManual() async {
    final sessionId = int.tryParse(_importSessionId.text.trim());
    final deviceId = int.tryParse(_importDeviceId.text.trim());
    if (sessionId == null || deviceId == null) {
      return 'session_id / device_id 必须是数字';
    }
    await TestApi.importLegacyCredentials({
      'session_id': sessionId,
      'session_secret': _importSessionSecret.text.trim(),
      'device_id': deviceId,
      'device_secret': _importDeviceSecret.text.trim(),
      'user_token': _importUserToken.text.trim(),
    });
    return '旧凭据已导入';
  }

  // ── UI ──

  String _mask(String? value) {
    if (value == null || value.isEmpty) return '无';
    return value.length <= 8 ? value : '${value.substring(0, 8)}…';
  }

  String _expiryText(PhoneAccount account) {
    final remaining = account.expiresAt.difference(DateTime.now());
    final minutes = (remaining.inSeconds / 60).toStringAsFixed(1);
    return remaining.isNegative ? '已过期 $minutes 分钟' : '剩余 $minutes 分钟';
  }

  Widget _section(String title, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(
          title,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      ...children,
    ],
  );

  Widget _action(String label, Future<String> Function() action) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: OutlinedButton(
      onPressed: _busy ? null : () => _run(action),
      child: Align(alignment: Alignment.centerLeft, child: Text(label)),
    ),
  );

  Widget _field(TextEditingController controller, String hint) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final current = _current;
    final info = _backendInfo;
    return Scaffold(
      appBar: AppBar(
        title: const Text('调试面板'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _busy ? null : _refresh,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (_busy) const LinearProgressIndicator(),
          _section('本机状态', [
            Text('后端：$kApiOrigin'),
            Text('测试模式：${kTestMode ? '开' : '关'}'),
            Text('安装 ID：$_installationId'),
            Text(
              '当前账号：${current == null ? '未登录' : 'user ${current.userId} / session ${current.sessionId}'}',
            ),
            if (current != null) ...[
              Text(
                'Session：${_expiryText(current)}'
                '${current.refreshUncertain ? '（续签结果不确定）' : ''}',
              ),
            ],
            Text('本机账号数：${_accounts.length}'),
            for (final account in _accounts)
              Text(
                '  · user ${account.userId} / session ${account.sessionId}'
                '${account.userId == _currentUserId ? '（当前）' : ''}',
              ),
            Text(
              '旧凭据：session ${_legacySessionId ?? '无'} / device ${_legacyDeviceId ?? '无'} / token ${_mask(_legacyToken)}',
            ),
          ]),
          _section('本机操作（不通知服务端）', [
            _action('清空本机账号（保留旧凭据）→ 去登录', _clearAccounts),
            _action('模拟卸载重装（账号 + 旧凭据 + 安装 ID 全清）→ 去登录', _simulateReinstall),
            _action('只重置安装 ID', _resetInstallationId),
            _action(
              '把当前 Session 标记为「即将过期」',
              () => _markExpiry(const Duration(minutes: 1)),
            ),
            _action(
              '把当前 Session 标记为「已过期」',
              () => _markExpiry(const Duration(minutes: -1)),
            ),
          ]),
          _section('测试后端（/test/*）', [
            _action('读取测试后端配置', _loadBackendInfo),
            if (info != null) ...[
              Text(
                '测试号段：${info['phone_prefix']}（如 ${info['phone_prefix']}000001）',
              ),
              Text('固定验证码：${info['sms_code']}'),
              Text('人机验证令牌：${_mask('${info['captcha_token']}')}'),
            ],
            const SizedBox(height: 8),
            _field(_phone, '手机号（测试号段）'),
            _action('释放该手机号（可重新注册）', _releasePhone),
            const SizedBox(height: 8),
            _field(_name, '旧账号昵称（可留空）'),
            _action('造一个旧账号并导入本机 → 去登录认领', _createLegacyAccount),
            const SizedBox(height: 8),
            _action('服务端让当前 Session 过期，并立即续签', _expireOnServer),
            _action('服务端注销当前会话，并尝试续签', _revokeOnServer),
          ]),
          _section('手动导入旧凭据', [
            _field(_importSessionId, 'session_id'),
            _field(_importSessionSecret, 'session_secret（64 位十六进制）'),
            _field(_importDeviceId, 'device_id'),
            _field(_importDeviceSecret, 'device_secret（64 位十六进制）'),
            _field(_importUserToken, 'user_token'),
            _action('导入', _importManual),
          ]),
        ],
      ),
    );
  }
}
