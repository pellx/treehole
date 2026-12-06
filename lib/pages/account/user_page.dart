import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api.dart';
import '../../services/phone_account_store.dart';
import '../../services/avatar_cropper.dart';
import '../../services/account_display.dart';
import '../../widgets/user_avatar.dart';
import '../../services/session_service.dart';
import '../../services/storage.dart';
import '../../services/timezone_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens_accent.dart';
import '../debug/debug_panel_page.dart';
import '../settings/settings_navigation.dart';
import '../settings/settings_page.dart';
import '../settings/version_page.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/app_confirm_dialog.dart';
import 'device_binding_page.dart';
import 'register_page.dart';
import 'switch_account_page.dart';
import 'user_profile_page.dart';

class UserPage extends StatefulWidget {
  const UserPage({super.key});

  @override
  State<UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<UserPage> {
  final _nameController = TextEditingController();
  final _nameFocus = FocusNode();
  bool _editingName = false;
  bool _submittingName = false;
  String? _error;
  AccountAccess? _accountAccess;
  bool _closingAccount = false;
  String? _avatarUrl;
  VoidCallback? _dismissAvatarProgress;
  bool _uploadingAvatar = false;
  bool _choosingAvatar = false;
  int _accountGeneration = 0;
  int _avatarRevision = 0;
  DateTime? _displayIdChangedAt;

  @override
  void initState() {
    super.initState();
    _nameController.text =
        PostStorage.getDisplayName() ?? PostStorage.getUserName();
    _nameFocus.addListener(_onNameFocusChange);
    _reloadAccountUi();
    accountDisplayEpoch.addListener(_onAccountDisplayChanged);
  }

  void _onAccountDisplayChanged() {
    if (!mounted) return;
    // registered 由同步 Hive 状态读取；先立即重建，避免等后续异步资料
    // 请求完成后才从“未注册”切换到“已注册”。
    setState(() {});
    _reloadAccountUi();
  }

  void _reloadAccountUi() {
    _dismissAvatarProgress?.call();
    _dismissAvatarProgress = null;
    _accountGeneration++;
    _avatarUrl = null;
    _uploadingAvatar = false;
    _editingName = false;
    _submittingName = false;
    _error = null;
    _accountAccess = null;
    _nameController.text =
        PostStorage.getDisplayName() ?? PostStorage.getUserName();
    _loadProfile();
  }

  /// 点到输入框外导致失焦时退出编辑；延后一帧以免与「提交」按钮抢序
  void _onNameFocusChange() {
    if (_nameFocus.hasFocus || !_editingName || _submittingName) return;
    Future.microtask(() {
      if (!mounted || _nameFocus.hasFocus || !_editingName || _submittingName) {
        return;
      }
      _exitNameEditing();
    });
  }

  Future<void> _showAvatarMessage(String message) async {
    showAppToast(
      context,
      message: message,
      duration: const Duration(seconds: 3),
    );
  }

  Future<String?> _uploadAvatarWithToast(
    File file, {
    required int sessionId,
    required String sessionSecret,
  }) async {
    final dismiss = showAppToast(
      context,
      message: '正在上传并审核…',
      duration: const Duration(seconds: 90),
    );
    _dismissAvatarProgress = dismiss;
    try {
      return await ApiService.uploadAvatar(
        file,
        sessionId: sessionId,
        sessionSecret: sessionSecret,
      );
    } finally {
      dismiss();
      if (_dismissAvatarProgress == dismiss) _dismissAvatarProgress = null;
    }
  }

  Future<void> _pickAvatar() async {
    if (_choosingAvatar || _uploadingAvatar) return;
    final generation = _accountGeneration;
    _choosingAvatar = true;
    File? preparedAvatar;
    try {
      final session = await _readySession();
      if (!mounted || generation != _accountGeneration) return;
      if (session == null) {
        await _showAvatarMessage('请先登录后再上传头像');
        return;
      }
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'gif', 'webp'],
      );
      if (!mounted || generation != _accountGeneration) return;
      final path = result?.files.single.path;
      if (path == null) return;
      preparedAvatar = await AvatarCropper.crop(path, theme: Theme.of(context));
      if (!mounted ||
          generation != _accountGeneration ||
          preparedAvatar == null) {
        return;
      }
      setState(() => _uploadingAvatar = true);
      final url = await _uploadAvatarWithToast(
        preparedAvatar,
        sessionId: session.id,
        sessionSecret: session.secret,
      );
      final error = ApiService.lastError;
      if (!mounted || generation != _accountGeneration) return;
      if (url == null) {
        await _showAvatarMessage(error ?? '头像上传失败，请稍后重试');
        return;
      }
      setState(() {
        _avatarRevision++;
        _avatarUrl = url;
      });
      await _showAvatarMessage('头像已通过审核并更新');
    } catch (error) {
      if (mounted && generation == _accountGeneration) {
        await _showAvatarMessage('头像上传失败，请稍后重试');
      }
    } finally {
      _choosingAvatar = false;
      if (preparedAvatar != null) {
        await preparedAvatar.delete().catchError((_) => preparedAvatar!);
      }
      if (mounted && generation == _accountGeneration) {
        setState(() => _uploadingAvatar = false);
      }
    }
  }

  /// 当前账号的 Session；临近到期或已过期时先续签
  Future<({int id, String secret})?> _readySession() async {
    final session = await SessionService.instance.freshSession();
    if (session == null) return null;
    return (id: session.id, secret: session.secret);
  }

  Future<void> _loadProfile() async {
    final generation = _accountGeneration;
    final avatarRevision = _avatarRevision;
    final sessions = SessionService.instance;
    final account = await sessions.freshAccount();
    final access = account == null
        ? await sessions.currentAccess()
        : AccountAccess.ready;
    if (!mounted || generation != _accountGeneration) return;
    setState(() => _accountAccess = access);
    if (account == null) return;
    final profile = await ApiService.getUserProfile(
      sessionId: account.sessionId,
      sessionSecret: account.sessionSecret,
    );
    if (!mounted || profile == null || generation != _accountGeneration) return;
    final name = profile.userDisplayId;
    final accepted =
        name.isNotEmpty &&
        await PhoneAccountStore.updateDisplayName(
          account,
          name,
          fromProfile: true,
          updateActiveDisplay: () => PostStorage.saveDisplayName(name),
        );
    if (!mounted || generation != _accountGeneration) return;
    setState(() {
      if (accepted && !_editingName && !_submittingName) {
        _nameController.text = PostStorage.getDisplayName() ?? name;
        _displayIdChangedAt = profile.displayIdChangedAt;
      }
      if (avatarRevision == _avatarRevision) _avatarUrl = profile.avatarUrl;
    });
  }

  @override
  void dispose() {
    _dismissAvatarProgress?.call();
    accountDisplayEpoch.removeListener(_onAccountDisplayChanged);
    _nameFocus.removeListener(_onNameFocusChange);
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  String _formatRenameDate(DateTime dt) {
    return TimezoneService.formatDateTime(dt, showTime: false);
  }

  /// 冷却结束日：优先用错误体 next_rename_at，否则上次改名 + 14 天
  DateTime? _nextRenameAt() {
    final fromApi = ApiService.lastNextRenameAt;
    if (fromApi != null) return fromApi;
    final last = ApiService.lastDisplayIdChangedAt ?? _displayIdChangedAt;
    if (last == null) return null;
    return last.add(const Duration(days: 14));
  }

  String _mapRenameError(String? raw) {
    return switch (raw) {
      'NAME_EMPTY' => '名字不能为空',
      'NAME_UNCHANGED' => '名字未改变',
      'RENAME_TOO_FREQUENT' => () {
        final next = _nextRenameAt();
        if (next == null) return '改名冷却中，每两周可改一次';
        return '改名冷却中，每两周可改一次\n下一次可更改日期：${_formatRenameDate(next)}';
      }(),
      'NAME_TAKEN' => '用户名被占用',
      null => '改名失败',
      _ => raw,
    };
  }

  /// 「更改」→ 进入原位编辑；「提交」→ 调后端改名
  Future<void> _onNameButtonTap() async {
    if (!_editingName) {
      setState(() {
        _editingName = true;
        _error = null;
      });
      _nameFocus.requestFocus();
      return;
    }

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _exitNameEditing(error: '名字不能为空');
      return;
    }
    final current = PostStorage.getDisplayName() ?? PostStorage.getUserName();
    if (name == current) {
      _nameFocus.unfocus();
      setState(() {
        _editingName = false;
        _error = null;
      });
      return;
    }

    final generation = _accountGeneration;
    setState(() {
      _submittingName = true;
      _error = null;
    });
    try {
      final account = await SessionService.instance.freshAccount();
      if (!mounted || generation != _accountGeneration) return;
      if (account == null) {
        _exitNameEditing(error: '会话验证失败，请稍后重试');
        return;
      }
      final result = await ApiService.rename(
        sessionId: account.sessionId,
        sessionSecret: account.sessionSecret,
        newName: name,
      );
      if (result != null) {
        await PhoneAccountStore.updateDisplayName(
          account,
          result.userDisplayId,
          updateActiveDisplay: () =>
              PostStorage.saveDisplayName(result.userDisplayId),
        );
      }
      final current = await PhoneAccountStore.current();
      if (!mounted ||
          generation != _accountGeneration ||
          current?.sessionId != account.sessionId) {
        return;
      }
      if (result == null) {
        final changedAt = ApiService.lastDisplayIdChangedAt;
        if (changedAt != null) _displayIdChangedAt = changedAt;
        _exitNameEditing(error: _mapRenameError(ApiService.lastError));
        return;
      }
      _nameController.text = result.userDisplayId;
      setState(() {
        _editingName = false;
        _displayIdChangedAt = result.displayIdChangedAt ?? DateTime.now();
      });
    } catch (e) {
      if (mounted && generation == _accountGeneration) {
        _exitNameEditing(error: '网络异常：$e');
      }
    } finally {
      if (mounted && generation == _accountGeneration) {
        setState(() => _submittingName = false);
      }
    }
  }

  /// 提交失败后退出编辑态，恢复为上次已保存名字
  void _exitNameEditing({String? error}) {
    _nameFocus.unfocus();
    _nameController.text =
        PostStorage.getDisplayName() ?? PostStorage.getUserName();
    setState(() {
      _editingName = false;
      _error = error;
    });
  }

  Future<void> _openDeviceBinding() async {
    HapticFeedback.lightImpact();
    // 未注册账户时先走注册流程
    if (!PostStorage.isRegistered()) {
      await Navigator.of(context).push(bottomUpRoute(const RegisterPage()));
      if (!mounted) return;
      _reloadAccountUi();
      return;
    }
    Navigator.of(context).push(topDownRoute(const DeviceBindingPage()));
  }

  /// 换绑手机号：人机验证 → 验证旧手机号 → 验证新手机号。
  /// 成功后服务端注销该账号的全部会话，本机退出并引导用新手机号重新登录。
  Future<void> _openPhoneChange() async {
    HapticFeedback.lightImpact();
    final changed = await SessionService.instance.changePhone((userId) async {
      if (!mounted) return false;
      return Navigator.of(context).push<bool>(
        bottomUpRoute<bool>(
          RegisterPage(changePhone: true, changeUserId: userId),
        ),
      );
    });
    if (!mounted || !changed) return;
    _reloadAccountUi();
    showAppToast(
      context,
      message: '手机号已更换，请用新手机号重新登录',
      duration: const Duration(seconds: 3),
    );
    await Navigator.of(context).push(bottomUpRoute(const RegisterPage()));
    if (!mounted) return;
    _reloadAccountUi();
  }

  void _openSettings() {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(topDownRoute(const SettingsPage()));
  }

  void _openVersionUpdate() {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(topDownRoute(const VersionPage()));
  }

  /// 仅 debug 构建：联调用的调试面板
  void _openDebugPanel() {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(topDownRoute(const DebugPanelPage()));
  }

  Future<void> _openLoginOther() async {
    HapticFeedback.lightImpact();
    // 未注册账户时先走注册流程
    if (!PostStorage.isRegistered()) {
      await Navigator.of(context).push(bottomUpRoute(const RegisterPage()));
      if (!mounted) return;
      _reloadAccountUi();
      return;
    }
    await Navigator.of(context).push(topDownRoute(const SwitchAccountPage()));
    if (!mounted) return;
    // 切号后立刻用本地已写入的昵称刷新，再拉 profile / 头像
    _reloadAccountUi();
  }

  /// 退出登录：确认后注销服务端 session 并清空本机登录态，跳转注册/登录页
  Future<void> _confirmAndLogout() async {
    final owner = await PhoneAccountStore.current();
    if (!mounted || owner == null) return;
    HapticFeedback.lightImpact();
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    const message =
        '退出后本机将清除该账户的登录凭证\n'
        '再次使用需重新用手机号登录\n是否退出登录？';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: colors.common.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AccentDimens.dialogRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AccentDimens.dialogPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AccentDimens.dialogMessageFontSize,
                  height: AccentDimens.dialogMessageLineHeight,
                  color: onSurface,
                ),
              ),
              const SizedBox(height: AccentDimens.dialogActionsTopGap),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: AccentDimens.dialogActionHeight,
                      child: TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        style: TextButton.styleFrom(
                          foregroundColor: onSurface.withValues(
                            alpha: AccentDimens.dialogCancelTextAlpha,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AccentDimens.dialogActionHPadding,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AccentDimens.dialogActionRadius,
                            ),
                          ),
                          textStyle: const TextStyle(
                            fontSize: AccentDimens.dialogActionFontSize,
                          ),
                        ),
                        child: const Text('取消'),
                      ),
                    ),
                  ),
                  const SizedBox(width: AccentDimens.dialogActionGap),
                  Expanded(
                    child: SizedBox(
                      height: AccentDimens.dialogActionHeight,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.postCreate.submitBg,
                          foregroundColor: colors.postCreate.submitText,
                          elevation: 0,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AccentDimens.dialogActionHPadding,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AccentDimens.dialogActionRadius,
                            ),
                          ),
                          textStyle: const TextStyle(
                            fontSize: AccentDimens.dialogActionFontSize,
                          ),
                        ),
                        child: const Text('退出'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final result = await SessionService.instance.logout(
      expectedUserId: owner.userId,
    );
    if (!mounted) return;
    if (result == LocalLogoutResult.unchanged) return;
    if (result == LocalLogoutResult.localOnly) {
      showAppToast(context, message: '已退出本机，但未能确认服务器已撤销此会话');
      _reloadAccountUi();
      return;
    }
    final account = await PhoneAccountStore.current();
    if (!mounted) return;
    _reloadAccountUi();
    if (account == null) {
      await Navigator.of(context).push(bottomUpRoute(const RegisterPage()));
    }
  }

  Future<void> _confirmAccountClosure() async {
    if (_closingAccount) return;
    final account = await PhoneAccountStore.current();
    if (!mounted || account == null || _closingAccount) return;
    setState(() => _closingAccount = true);
    try {
      final confirmed = await showAppConfirmDialog(
        context,
        title: '注销账号',
        message:
            '确认永久注销账号 #${account.userId}？所有设备将退出登录，历史私信保留并显示为已注销用户。此操作无法撤销。',
        confirmText: '确认注销',
      );
      if (!mounted || confirmed != true) return;
      final closed = await SessionService.instance.closeAccount(account.userId);
      if (!mounted) return;
      showAppToast(
        context,
        message: closed ? '账号已注销' : '未能确认账号已注销，请检查当前账号及网络状态',
      );
    } finally {
      if (mounted) setState(() => _closingAccount = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final isRegistered = PostStorage.isRegistered();

    final pageBg = isLight ? const Color(0xFFF2F2F2) : const Color(0xFF111111);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: pageBg,
        statusBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: pageBg,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () {
            if (_editingName && !_submittingName) _exitNameEditing();
          },
          child: SafeArea(
            child: CustomScrollView(
              physics: const ClampingScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  // 不设垂直 padding，让首尾卡片贴边：内容放得下时 scrollExtent
                  // 与视口等长（min==max），ClampingScrollPhysics 会直接禁用拖动，
                  // 不会再出现拉伸形变
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _profileCard(colors, onSurface),
                          if (isRegistered &&
                              _accountAccess != AccountAccess.ready)
                            switch (_accountAccess) {
                              null => const Text('正在验证登录状态…'),
                              AccountAccess.signedOut ||
                              AccountAccess.reauthenticate => TextButton(
                                onPressed: () async {
                                  await Navigator.of(
                                    context,
                                  ).push(bottomUpRoute(const RegisterPage()));
                                  if (mounted) _reloadAccountUi();
                                },
                                child: const Text('登录已失效，使用手机号重新登录'),
                              ),
                              AccountAccess.unavailable => TextButton(
                                onPressed: () {
                                  setState(() => _accountAccess = null);
                                  _loadProfile();
                                },
                                child: const Text('暂时无法验证登录，点击重试'),
                              ),
                              AccountAccess.ready => const SizedBox.shrink(),
                            },
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 12,
                                left: 4,
                                right: 4,
                              ),
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.register.errorText,
                                ),
                              ),
                            ),
                          const SizedBox(height: 20),
                          if (isRegistered) ...[
                            _sectionTitle('账户安全', onSurface),
                            _sectionCard(colors, [
                              _navTile(
                                colors,
                                onSurface,
                                '换绑手机号',
                                Icons.sim_card_outlined,
                                _openPhoneChange,
                              ),
                            ]),
                            const SizedBox(height: 20),
                          ],
                          _sectionTitle('应用', onSurface),
                          _sectionCard(colors, [
                            _navTile(
                              colors,
                              onSurface,
                              '设置',
                              Icons.settings_outlined,
                              _openSettings,
                            ),
                            if (Platform.isAndroid) ...[
                              _navDivider(colors),
                              _navTile(
                                colors,
                                onSurface,
                                '更新',
                                Icons.system_update_outlined,
                                _openVersionUpdate,
                              ),
                            ],
                            if (kDebugMode) ...[
                              _navDivider(colors),
                              _navTile(
                                colors,
                                onSurface,
                                '调试面板',
                                Icons.bug_report_outlined,
                                _openDebugPanel,
                              ),
                            ],
                          ]),
                          const SizedBox(height: 20),
                          if (isRegistered) ...[
                            _sectionTitle('账户管理', onSurface),
                            _sectionCard(colors, [
                              _navTile(
                                colors,
                                onSurface,
                                '设备绑定',
                                Icons.devices_outlined,
                                _openDeviceBinding,
                              ),
                              _navDivider(colors),
                              _navTile(
                                colors,
                                onSurface,
                                '账户切换',
                                Icons.switch_account_outlined,
                                _openLoginOther,
                              ),
                              _navDivider(colors),
                              _navTile(
                                colors,
                                onSurface,
                                '退出登录',
                                Icons.logout_outlined,
                                _confirmAndLogout,
                              ),
                              _navDivider(colors),
                              _navTile(
                                colors,
                                onSurface,
                                '注销账号',
                                Icons.person_off_outlined,
                                _confirmAccountClosure,
                              ),
                            ]),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- 个人资料卡片 ----

  void _openProfile() {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(
      topDownRoute(
        UserProfilePage(avatarUrl: _avatarUrl, name: _nameController.text),
      ),
    );
  }

  Future<void> _openRegister() async {
    HapticFeedback.lightImpact();
    await Navigator.of(context).push(bottomUpRoute(const RegisterPage()));
    if (!mounted) return;
    _reloadAccountUi();
  }

  Widget _profileCard(AppColors colors, Color onSurface) {
    final isRegistered = PostStorage.isRegistered();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.common.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: _uploadingAvatar
                ? null
                : (isRegistered ? _pickAvatar : _openRegister),
            child: UserAvatar(
              url: _avatarUrl,
              radius: 36,
              backgroundColor: colors.common.idTint.withValues(alpha: 0.2),
              loading: _uploadingAvatar,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: isRegistered ? _openProfile : _openRegister,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isRegistered) ...[
                          _editingName
                              ? TextField(
                                  controller: _nameController,
                                  focusNode: _nameFocus,
                                  maxLength: AccentDimens.nameMaxLength,
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    color: onSurface,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    counterText: '',
                                    hintText: '昵称',
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    enabledBorder: UnderlineInputBorder(
                                      borderSide: BorderSide(
                                        color: onSurface.withValues(alpha: 0.3),
                                      ),
                                    ),
                                    focusedBorder: UnderlineInputBorder(
                                      borderSide: BorderSide(
                                        color: colors.common.green,
                                      ),
                                    ),
                                  ),
                                )
                              : Text(
                                  _nameController.text.isEmpty
                                      ? '未设置昵称'
                                      : _nameController.text,
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    color: onSurface,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                          const SizedBox(height: 6),
                          if (_submittingName)
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.common.green,
                              ),
                            )
                          else
                            GestureDetector(
                              onTap: _onNameButtonTap,
                              child: Text(
                                _editingName ? '保存' : '点击修改昵称',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: _editingName
                                      ? colors.common.green
                                      : onSurface.withValues(alpha: 0.5),
                                ),
                              ),
                            ),
                        ] else ...[
                          Text(
                            '手机号登录 / 注册',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: onSurface,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '支持登录、注册及认领原账号',
                            style: TextStyle(
                              fontSize: 13,
                              color: onSurface.withValues(alpha: 0.5),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!_editingName)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Icon(
                        Icons.chevron_right,
                        size: 21,
                        color: colors.common.arrowIcon,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_editingName && isRegistered)
            IconButton(
              icon: Icon(
                Icons.close,
                size: 20,
                color: onSurface.withValues(alpha: 0.5),
              ),
              onPressed: _exitNameEditing,
            ),
        ],
      ),
    );
  }

  // ---- 分组卡片 ----

  Widget _sectionTitle(String title, Color onSurface) => Padding(
    padding: const EdgeInsets.only(left: 8, bottom: 8),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: onSurface.withValues(alpha: 0.5),
      ),
    ),
  );

  Widget _sectionCard(AppColors colors, List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: colors.common.surface,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(children: children),
  );

  // ---- 列表行 ----

  Widget _navTile(
    AppColors colors,
    Color onSurface,
    String title,
    IconData icon,
    VoidCallback onTap,
  ) => _listTile(
    colors,
    onSurface,
    icon: icon,
    title: title,
    onTap: () {
      HapticFeedback.lightImpact();
      onTap();
    },
    trailing: null,
  );

  Widget _listTile(
    AppColors colors,
    Color onSurface, {
    required IconData icon,
    required String title,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(icon, size: 22, color: colors.common.green),
            const SizedBox(width: 12),
            Text(title, style: TextStyle(fontSize: 16, color: onSurface)),
            const Spacer(),
            if (trailing != null) trailing,
          ],
        ),
      ),
    );
  }

  Widget _navDivider(AppColors colors) => Divider(
    height: 1,
    thickness: 0.5,
    indent: 50,
    color: colors.common.divider,
  );
}
