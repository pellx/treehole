import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimens_accent.dart';

/// 登录设备列表项展示数据（短信认证 v2 的 `listPhoneSessions()`）
class DeviceCardData {
  /// 手机号登录会话 ID，`revokePhoneSession(id)` 用
  final int sessionId;

  /// 登录时上报的设备名；服务端未记录时为空
  final String? deviceName;

  /// 服务端最后一次见到该会话的时间
  final DateTime? lastSeenAt;

  /// 是否为本机当前账号的会话
  final bool isCurrent;

  const DeviceCardData({
    required this.sessionId,
    this.deviceName,
    this.lastSeenAt,
    this.isCurrent = false,
  });

  String get displayName {
    final name = deviceName?.trim();
    return (name != null && name.isNotEmpty) ? name : '设备';
  }

  DeviceCardData copyWith({
    int? sessionId,
    String? deviceName,
    DateTime? lastSeenAt,
    bool? isCurrent,
  }) {
    return DeviceCardData(
      sessionId: sessionId ?? this.sessionId,
      deviceName: deviceName ?? this.deviceName,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      isCurrent: isCurrent ?? this.isCurrent,
    );
  }
}

/// 设备卡片：设备名 + 最近活跃时间；右侧操作让该设备退出登录
class DeviceCard extends StatelessWidget {
  final DeviceCardData data;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  const DeviceCard({
    super.key,
    required this.data,
    this.onTap,
    this.onDelete,
  });

  Future<void> _confirmDelete(BuildContext context) async {
    final message = data.isCurrent
        ? '是否确认退出本机登录？退出后需重新用手机号登录'
        : '是否确认让该设备退出登录？该设备将无法继续使用本账户';
    final ok = await _confirmDialog(context, message: message);
    if (ok) {
      HapticFeedback.mediumImpact();
      onDelete?.call();
    }
  }

  Future<bool> _confirmDialog(
    BuildContext context, {
    required String message,
  }) async {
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
                              alpha: AccentDimens.dialogCancelTextAlpha),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                              horizontal: AccentDimens.dialogActionHPadding),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                                AccentDimens.dialogActionRadius),
                          ),
                          textStyle: const TextStyle(
                              fontSize: AccentDimens.dialogActionFontSize),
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
                              horizontal: AccentDimens.dialogActionHPadding),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                                AccentDimens.dialogActionRadius),
                          ),
                          textStyle: const TextStyle(
                              fontSize: AccentDimens.dialogActionFontSize),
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
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final metaStyle = TextStyle(
      fontSize: AccentDimens.deviceCardMetaSize,
      height: 1.35,
      color: onSurface.withValues(alpha: AccentDimens.deviceCardMetaAlpha),
    );

    return Material(
      color: colors.common.surface,
      borderRadius: BorderRadius.circular(AccentDimens.deviceCardRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AccentDimens.deviceCardRadius),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AccentDimens.deviceCardRadius),
            border: Border.all(
              color: colors.common.divider,
              width: AccentDimens.deviceCardBorderWidth,
            ),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(AccentDimens.deviceCardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Transform.translate(
                          offset:
                              Offset(0, AccentDimens.deviceCardIconTopInset),
                          child: Icon(
                            Icons.smartphone_outlined,
                            size: AccentDimens.deviceCardIconSize,
                            color: onSurface.withValues(
                                alpha: AccentDimens.deviceCardMetaAlpha),
                          ),
                        ),
                        const SizedBox(width: AccentDimens.deviceCardIconGap),
                        Expanded(
                          child: Text(
                            data.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AccentDimens.deviceCardTitleSize,
                              fontWeight: FontWeight.w500,
                              color: onSurface,
                            ),
                          ),
                        ),
                        Transform.translate(
                          offset: Offset(
                              0, AccentDimens.deviceCardDeleteTopInset),
                          child: IconButton(
                            onPressed:
                                onDelete == null ? null : () => _confirmDelete(context),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 28, minHeight: 28),
                            icon: Icon(
                              Icons.delete_outline,
                              size: AccentDimens.deviceCardDeleteSize,
                              color: colors.common.deviceDeleteIcon,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AccentDimens.deviceCardTitleBottom),
                    Padding(
                      padding: const EdgeInsets.only(
                          left: AccentDimens.deviceCardMetaLeftInset),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('设备 ID：${data.sessionId}', style: metaStyle),
                          const SizedBox(
                              height: AccentDimens.deviceCardMetaGap),
                          Text(
                            '最近活跃：${_formatLastSeen(data.lastSeenAt)}',
                            style: metaStyle,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (data.isCurrent)
                Positioned(
                  right: AccentDimens.accountCardCurrentDotRight,
                  bottom: AccentDimens.accountCardCurrentDotBottom,
                  child: Container(
                    width: AccentDimens.accountCardCurrentDotSize,
                    height: AccentDimens.accountCardCurrentDotSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.common.green,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatLastSeen(DateTime? at) {
    if (at == null) return '未知';
    final local = at.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}/${two(local.month)}/${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}
