import 'package:flutter/material.dart';

import '../../services/api.dart';
import '../../services/phone_account_store.dart';
import '../../services/phone_auth_service.dart';
import '../../services/session_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_dimens_accent.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_empty_state.dart';
import '../../widgets/app_error_state.dart';
import '../../widgets/app_loading_indicator.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/device_card.dart';

/// 设备绑定页（短信认证 v2）：当前账号已登录的设备。
///
/// 数据来自 `listPhoneSessions()`；「退出该设备」用 `revokePhoneSession()`，
/// 「退出所有」用 `revokeAllPhoneSessions()`。退出本机会话等同退出登录。
class DeviceBindingPage extends StatefulWidget {
  const DeviceBindingPage({super.key});

  @override
  State<DeviceBindingPage> createState() => _DeviceBindingPageState();
}

class _DeviceBindingPageState extends State<DeviceBindingPage> {
  List<DeviceCardData> _devices = [];

  /// 当前账号的会话 ID，用于绿点与置顶
  int? _currentSessionId;

  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  String _errorText(String? raw) {
    return switch (raw) {
      PhoneAuthService.sessionInvalid => '当前账号登录已失效，请重新登录',
      null || '' => '加载设备失败',
      _ => raw,
    };
  }

  int? _deviceOwnerId;
  int _listVersion = 0;

  Future<void> _loadDevices() async {
    final version = ++_listVersion;
    final account = await SessionService.instance.freshAccount(
      expectedUserId: _deviceOwnerId,
    );
    if (!mounted || version != _listVersion) return;
    if (account == null) {
      setState(() {
        _loading = false;
        _error = _errorText(ApiService.lastError);
      });
      return;
    }

    _deviceOwnerId = account.userId;
    final list = await PhoneAuthService.listSessions(session: account.session);
    if (!mounted || version != _listVersion) return;
    if (list == null) {
      setState(() {
        _loading = false;
        _error = _errorText(ApiService.lastError);
      });
      return;
    }

    // 续签后本机会话 ID 可能已变，以最新保存的为准
    final current = await PhoneAccountStore.current();
    if (!mounted || version != _listVersion) return;
    if (current?.userId != account.userId) {
      setState(() {
        _loading = false;
        _devices = [];
        _error = '账号已切换，请重新打开设备管理';
      });
      return;
    }
    setState(() {
      _loading = false;
      _error = null;
      _currentSessionId = current?.sessionId;
      _devices = _withCurrentFirst(list.map(_toCard).toList());
    });
  }

  DeviceCardData _toCard(Map<String, Object?> raw) {
    final id = raw['id'];
    final name = raw['device_name'];
    final lastSeen = raw['last_seen_at'];
    final sessionId = id is num ? id.toInt() : int.tryParse('$id') ?? 0;
    return DeviceCardData(
      sessionId: sessionId,
      deviceName: name is String ? name : null,
      lastSeenAt: lastSeen is String ? DateTime.tryParse(lastSeen) : null,
      isCurrent: _currentSessionId != null && sessionId == _currentSessionId,
    );
  }

  /// 本机会话置顶，其余按最近活跃时间从新到旧
  List<DeviceCardData> _withCurrentFirst(List<DeviceCardData> list) {
    final sorted = [...list]
      ..sort((a, b) {
        final aAt = a.lastSeenAt;
        final bAt = b.lastSeenAt;
        if (aAt == null && bAt == null) return 0;
        if (aAt == null) return 1;
        if (bAt == null) return -1;
        return bAt.compareTo(aAt);
      });
    final current = <DeviceCardData>[];
    final others = <DeviceCardData>[];
    for (final d in sorted) {
      if (d.isCurrent) {
        current.add(d);
      } else {
        others.add(d);
      }
    }
    return [...current, ...others];
  }

  Future<void> _onDelete(DeviceCardData device) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await SessionService.instance.revokeDevice(
      device.sessionId,
      expectedUserId: _deviceOwnerId,
    );
    if (!mounted) return;
    setState(() => _busy = false);

    if (!ok) {
      showAppToast(context, message: _errorText(ApiService.lastError));
      return;
    }

    if (device.isCurrent) {
      // 本机已退出登录：回到上一页，由手机号入口重新登录
      showAppToast(
        context,
        message: '已退出本机登录',
        duration: const Duration(seconds: 1),
      );
      Navigator.of(context).pop();
      return;
    }

    _listVersion++;
    setState(
      () => _devices.removeWhere((item) => item.sessionId == device.sessionId),
    );
    showAppToast(
      context,
      message: '已让该设备退出登录',
      duration: const Duration(seconds: 1),
    );
  }

  Future<void> _onRevokeAll() async {
    if (_busy) return;
    final confirmed = await _confirmRevokeAll();
    if (!confirmed || !mounted || _busy) return;

    setState(() => _busy = true);
    final ok = await SessionService.instance.revokeAllDevices(
      expectedUserId: _deviceOwnerId,
    );
    if (!mounted) return;
    setState(() => _busy = false);

    if (!ok) {
      showAppToast(context, message: _errorText(ApiService.lastError));
      return;
    }

    showAppToast(
      context,
      message: '已退出所有设备',
      duration: const Duration(seconds: 1),
    );
    Navigator.of(context).pop();
  }

  Future<bool> _confirmRevokeAll() async {
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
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
                '是否确认退出所有设备？\n所有设备都需要重新用手机号登录',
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
                        child: const Text('确认'),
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
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;

    Widget body;
    if (_loading) {
      body = const AppLoadingCenter(message: '加载中...');
    } else if (_error != null) {
      body = AppErrorState(message: _error!, onRetry: _loadDevices);
    } else if (_devices.isEmpty) {
      body = const AppEmptyState(
        message: '暂无登录设备',
        icon: Icons.devices_outlined,
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _loadDevices,
        child: ListView.separated(
          padding: const EdgeInsets.all(AccentDimens.pagePadding),
          itemCount: _devices.length,
          separatorBuilder: (_, __) =>
              const SizedBox(height: AccentDimens.deviceCardGap),
          itemBuilder: (context, index) {
            final device = _devices[index];
            return DeviceCard(
              key: ValueKey(device.sessionId),
              data: device,
              onDelete: _busy ? null : () => _onDelete(device),
            );
          },
        ),
      );
    }

    return AppScaffold(
      title: '设备绑定',
      body: body,
      trailing: Padding(
        padding: const EdgeInsets.only(
          right: AppDimens.postCreateSubmitMarginRight,
        ),
        child: SizedBox(
          height: AppDimens.postCreateSubmitHeight,
          child: ElevatedButton(
            onPressed: (_busy || _loading || _error != null || _devices.isEmpty)
                ? null
                : _onRevokeAll,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.postCreate.submitBg,
              foregroundColor: colors.postCreate.submitText,
              disabledBackgroundColor: colors.postCreate.submitBg.withValues(
                alpha: 0.35,
              ),
              disabledForegroundColor: colors.postCreate.submitText.withValues(
                alpha: 0.45,
              ),
              elevation: 0,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimens.postCreateSubmitHPadding,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  AppDimens.postCreateSubmitRadius,
                ),
              ),
            ),
            child: const Text('退出所有'),
          ),
        ),
      ),
    );
  }
}
