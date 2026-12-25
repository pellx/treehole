import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/core/api_exception.dart';
import '../../api/user/profile.api.dart';
import '../../models/account/user_profile.model.dart';
import '../../services/account/account_display.dart';
import '../../services/account/avatar_cropper.service.dart';
import '../../services/account/session.service.dart';
import '../../services/timezone.service.dart';
import '../../storage/account.storage.dart';
import '../../theme/account/account_theme.dart';
import '../../theme/common/app_colors.dart';
import '../../widgets/account/user_avatar.dart';
import '../../widgets/app_toast.dart';
import '../settings/settings_navigation.dart';
import '../settings/settings_page.dart';
import '../settings/version_page.dart';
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
  DateTime? _nextRename;
  String? _avatarUrl;
  String? _phoneLast4;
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
        AccountStorage.getDisplayName() ?? AccountStorage.getUserName();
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
    _phoneLast4 = null;
    _avatarUrl = null;
    _uploadingAvatar = false;
    _nameController.text =
        AccountStorage.getDisplayName() ?? AccountStorage.getUserName();
    _displayIdChangedAt = null;
    _nextRename = null;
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

  Future<String> _uploadAvatarWithToast(File file) async {
    final dismiss = showAppToast(
      context,
      message: '正在上传并审核…',
      duration: const Duration(seconds: 90),
    );
    _dismissAvatarProgress = dismiss;
    try {
      return await ProfileApi.uploadAvatar(file);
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
      final session = SessionService.instance.current;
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
      preparedAvatar = await AvatarCropperService.crop(
        path,
        theme: Theme.of(context),
      );
      if (!mounted ||
          generation != _accountGeneration ||
          preparedAvatar == null) {
        return;
      }
      setState(() => _uploadingAvatar = true);
      final url = await _uploadAvatarWithToast(preparedAvatar);
      if (!mounted || generation != _accountGeneration) return;
      setState(() {
        _avatarRevision++;
        _avatarUrl = _avatarDisplayUrl(url);
      });
      // 以服务器刚写入的资料为准，避免上传响应或旧缓存覆盖新头像。
      await _loadProfile();
      await _showAvatarMessage('头像已通过审核并更新');
    } catch (error) {
      if (mounted && generation == _accountGeneration) {
        await _showAvatarMessage(
          error is ApiException ? error.message : '头像上传失败，请稍后重试',
        );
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

  Future<void> _loadProfile() async {
    final generation = _accountGeneration;
    final avatarRevision = _avatarRevision;
    final session = SessionService.instance.current;
    if (!mounted || generation != _accountGeneration) return;
    if (session == null) {
      debugPrint('[UserPage] profile: session 未就绪');
      return;
    }
    late final UserProfileResult profile;
    try {
      profile = await ProfileApi.show();
    } catch (_) {
      return;
    }
    if (!mounted || generation != _accountGeneration) return;
    setState(() {
      if (profile.userDisplayId.isNotEmpty) {
        _nameController.text = profile.userDisplayId;
      }
      _displayIdChangedAt = profile.displayIdChangedAt;
      _phoneLast4 = profile.phoneLast4;
      if (avatarRevision == _avatarRevision) {
        _avatarUrl = _avatarDisplayUrl(profile.avatarUrl);
      }
    });
    if (profile.userDisplayId.isNotEmpty) {
      await AccountStorage.saveDisplayName(profile.userDisplayId);
    }
  }

  String? _avatarDisplayUrl(String? url) {
    if (url == null || url.isEmpty) return url;
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    return uri
        .replace(queryParameters: {...uri.queryParameters, 'v': '$_avatarRevision'})
        .toString();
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
    final fromApi = _nextRename;
    if (fromApi != null) return fromApi;
    final last = _displayIdChangedAt;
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
    final current =
        AccountStorage.getDisplayName() ?? AccountStorage.getUserName();
    if (name == current) {
      _nameFocus.unfocus();
      setState(() {
        _editingName = false;
        _error = null;
      });
      return;
    }

    setState(() {
      _submittingName = true;
      _error = null;
    });
    try {
      final session = SessionService.instance.current;
      if (session == null) {
        if (mounted) _exitNameEditing(error: '会话验证失败，请稍后重试');
        return;
      }
      late final RenameResult result;
      try {
        result = await ProfileApi.rename(name);
      } on ApiException catch (e) {
        if (!mounted || session.id != SessionService.instance.current?.id) {
          return;
        }
        _nextRename = e.nextRenameAt;
        _exitNameEditing(error: _mapRenameError(e.message));
        return;
      }
      if (!mounted || session.id != SessionService.instance.current?.id) return;
      _nextRename = null;
      await AccountStorage.saveDisplayName(result.userDisplayId);
      _nameController.text = result.userDisplayId;
      setState(() {
        _editingName = false;
        _displayIdChangedAt = result.displayIdChangedAt ?? DateTime.now();
      });
    } catch (e) {
      if (mounted) _exitNameEditing(error: '网络异常：$e');
    } finally {
      if (mounted) setState(() => _submittingName = false);
    }
  }

  /// 提交失败后退出编辑态，恢复为上次已保存名字
  void _exitNameEditing({String? error}) {
    _nameFocus.unfocus();
    _nameController.text =
        AccountStorage.getDisplayName() ?? AccountStorage.getUserName();
    setState(() {
      _editingName = false;
      _error = error;
    });
  }

  Future<void> _changePhone() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const RegisterPage(changePhone: true)),
    );
    if (mounted && changed == true) await _openRegister();
  }

  Future<void> _openDeviceBinding() async {
    HapticFeedback.lightImpact();
    // 未注册账户时先走注册流程
    if (!AccountStorage.isRegistered()) {
      await Navigator.of(context).push(bottomUpRoute(const RegisterPage()));
      if (!mounted) return;
      _reloadAccountUi();

      return;
    }
    Navigator.of(context).push(topDownRoute(const DeviceBindingPage()));
  }

  void _openSettings() {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(topDownRoute(const SettingsPage()));
  }

  void _openVersionUpdate() {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(topDownRoute(const VersionPage()));
  }

  Future<void> _openLoginOther() async {
    HapticFeedback.lightImpact();
    // 未注册账户时先走注册流程
    if (!AccountStorage.isRegistered()) {
      await Navigator.of(context).push(bottomUpRoute(const RegisterPage()));
      if (!mounted) return;
      _reloadAccountUi();

      return;
    }
    await Navigator.of(context).push(topDownRoute(const SwitchAccountPage()));
    if (!mounted) return;
    // 切号后立刻用本地已写入的昵称刷新，再拉 profile/头像
    _reloadAccountUi();
  }

  /// 退出登录：确认后注销服务端 session 并清空本机登录态，跳转注册/登录页
  Future<void> _confirmAndLogout() async {
    HapticFeedback.lightImpact();
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    const message =
        '退出后本机将清除该账户的登录凭证\n'
        '再次使用需短信验证码登录\n是否退出登录？';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: colors.common.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AccountTheme.dialog.radius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AccountTheme.dialogPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AccountTheme.dialog.messageFontSize,
                  height: AccountTheme.dialog.messageLineHeight,
                  color: onSurface,
                ),
              ),
              const SizedBox(height: AccountTheme.dialogActionsTopGap),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: AccountTheme.dialog.actionHeight,
                      child: TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        style: TextButton.styleFrom(
                          foregroundColor: onSurface.withValues(
                            alpha: AccountTheme.dialog.cancelTextAlpha,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AccountTheme.dialogActionHPadding,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AccountTheme.dialog.actionRadius,
                            ),
                          ),
                          textStyle: Theme.of(context).textTheme.labelLarge!
                              .copyWith(
                                fontSize: AccountTheme.dialogActionFontSize,
                              ),
                        ),
                        child: const Text('取消'),
                      ),
                    ),
                  ),
                  const SizedBox(width: AccountTheme.dialogActionGap),
                  Expanded(
                    child: SizedBox(
                      height: AccountTheme.dialog.actionHeight,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.postCreate.submitBg,
                          foregroundColor: colors.postCreate.submitText,
                          elevation: 0,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AccountTheme.dialogActionHPadding,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AccountTheme.dialog.actionRadius,
                            ),
                          ),
                          textStyle: Theme.of(context).textTheme.labelLarge!
                              .copyWith(
                                fontSize: AccountTheme.dialogActionFontSize,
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

    await SessionService.instance.logout();
    if (!mounted) return;
    _reloadAccountUi();

    await Navigator.of(context).push(bottomUpRoute(const RegisterPage()));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final isRegistered = AccountStorage.isRegistered();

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
                                '更换手机号',
                                Icons.phone_android,
                                _changePhone,
                                trailing: _phoneLast4 == null
                                    ? null
                                    : Flexible(
                                        child: Text(
                                          '**** $_phoneLast4',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: onSurface.withValues(
                                              alpha: 0.65,
                                            ),
                                          ),
                                        ),
                                      ),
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
        UserProfilePage(
          avatarUrl: _avatarUrl,
          name: _nameController.text,
          userId: SessionService.instance.current?.userId.toString() ?? '',
        ),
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
    final isRegistered = AccountStorage.isRegistered();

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
                                  maxLength: AccountTheme.nameMaxLength,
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
                            '登录 / 注册',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: onSurface,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '使用手机号验证',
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
    VoidCallback onTap, {
    Widget? trailing,
  }) => _listTile(
    colors,
    onSurface,
    icon: icon,
    title: title,
    onTap: () {
      HapticFeedback.lightImpact();
      onTap();
    },
    trailing: trailing,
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
