import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/timezone.service.dart';
import '../../theme/account/account_theme.dart';
import '../../theme/common/app_colors.dart';

class DeviceCardData {
  final String displayName;
  final String? platform;
  final String? deviceModel;
  final String? systemVersion;
  final DateTime? lastSeen;
  final bool isCurrent;
  const DeviceCardData({
    required this.displayName,
    required this.isCurrent,
    this.platform,
    this.deviceModel,
    this.systemVersion,
    this.lastSeen,
  });
}

/// 设备卡片：显示名可原位编辑；解绑立即生效
class DeviceCard extends StatefulWidget {
  final DeviceCardData data;
  final VoidCallback? onTap;
  final ValueChanged<String>? onRenameSubmit;
  final VoidCallback? onDelete;
  const DeviceCard({
    super.key,
    required this.data,
    this.onTap,
    this.onRenameSubmit,
    this.onDelete,
  });

  @override
  State<DeviceCard> createState() => _DeviceCardState();
}

class _DeviceCardState extends State<DeviceCard> {
  final _nameController = TextEditingController();
  final _nameFocus = FocusNode();
  bool _editing = false;
  bool _committing = false;

  @override
  void initState() {
    super.initState();
    _nameController.text = widget.data.displayName;
    _nameFocus.addListener(_onNameFocusChange);
  }

  @override
  void didUpdateWidget(covariant DeviceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editing && oldWidget.data.displayName != widget.data.displayName) {
      _nameController.text = widget.data.displayName;
    }
  }

  @override
  void dispose() {
    _nameFocus.removeListener(_onNameFocusChange);
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  /// 点到输入框外失焦时取消编辑；延后一帧以免与对勾提交抢序
  void _onNameFocusChange() {
    if (_nameFocus.hasFocus || !_editing || _committing) return;
    Future.microtask(() {
      if (!mounted || _nameFocus.hasFocus || !_editing || _committing) return;
      _cancelEditing();
    });
  }

  void _cancelEditing() {
    _nameFocus.unfocus();
    _nameController.text = widget.data.displayName;
    setState(() => _editing = false);
  }

  void _onEditOrSubmit() {
    if (!_editing) {
      setState(() {
        _editing = true;
        _nameController.text = widget.data.displayName;
      });
      _nameFocus.requestFocus();
      return;
    }
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _nameFocus.unfocus();
      setState(() => _editing = false);
      _nameController.text = widget.data.displayName;
      return;
    }
    // 与当前展示名相同则不请求后端
    if (name == widget.data.displayName) {
      _nameFocus.unfocus();
      setState(() => _editing = false);
      return;
    }
    // 先提交再失焦，避免失焦取消把名字打回旧值
    _committing = true;
    _nameController.text = name;
    setState(() => _editing = false);
    widget.onRenameSubmit?.call(name);
    _nameFocus.unfocus();
    _committing = false;
  }

  Future<void> _confirmDelete() async {
    final message = widget.data.isCurrent
        ? '确认立即解绑本机并退出当前账户？'
        : '是否确认立即解绑该设备？解绑后该设备将无法继续使用本账户';
    final ok = await _confirmDialog(message: message);
    if (ok) {
      HapticFeedback.mediumImpact();
      if (mounted) widget.onDelete?.call();
    }
  }

  Future<bool> _confirmDialog({required String message}) async {
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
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
      fontSize: AccountTheme.deviceCard.metaSize,
      height: 1.35,
      color: onSurface.withValues(alpha: AccountTheme.deviceCard.metaAlpha),
    );

    return Material(
      color: colors.common.surface,
      borderRadius: BorderRadius.circular(AccountTheme.deviceCard.radius),
      child: InkWell(
        onTap: _editing ? null : widget.onTap,
        borderRadius: BorderRadius.circular(AccountTheme.deviceCard.radius),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AccountTheme.deviceCard.radius),
            border: Border.all(
              color: colors.common.divider,
              width: AccountTheme.deviceCard.borderWidth,
            ),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(AccountTheme.deviceCardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Transform.translate(
                          offset: Offset(
                            0,
                            AccountTheme.deviceCard.iconTopInset,
                          ),
                          child: Icon(
                            Icons.smartphone_outlined,
                            size: AccountTheme.deviceCard.iconSize,
                            color: onSurface.withValues(
                              alpha: AccountTheme.deviceCard.metaAlpha,
                            ),
                          ),
                        ),
                        const SizedBox(width: AccountTheme.deviceCardIconGap),
                        if (!_editing) ...[
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _nameField(onSurface),
                              Transform.translate(
                                offset: Offset(
                                  AccountTheme.deviceCard.renameGap,
                                  0,
                                ),
                                child: _editButton(onSurface),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Transform.translate(
                            offset: Offset(
                              0,
                              AccountTheme.deviceCard.deleteTopInset,
                            ),
                            child: _unbindActions(colors, onSurface),
                          ),
                        ] else ...[
                          Expanded(child: _nameField(onSurface)),
                          Transform.translate(
                            offset: Offset(
                              AccountTheme.deviceCard.renameGap,
                              0,
                            ),
                            child: _editButton(onSurface),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AccountTheme.deviceCardTitleBottom),
                    Padding(
                      padding: const EdgeInsets.only(
                        left: AccountTheme.deviceCardMetaLeftInset,
                      ),
                      child: Text(
                        [
                          widget.data.platform ?? '未知平台',
                          if (widget.data.deviceModel?.isNotEmpty == true)
                            widget.data.deviceModel!,
                          if (widget.data.systemVersion?.isNotEmpty == true)
                            '系统 ${widget.data.systemVersion}',
                          if (widget.data.lastSeen != null)
                            '最近登录 ${TimezoneService.formatDateTime(widget.data.lastSeen!)}',
                        ].join(' · '),
                        style: metaStyle,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.data.isCurrent)
                Positioned(
                  right: AccountTheme.accountCard.currentDotRight,
                  bottom: AccountTheme.accountCard.currentDotBottom,
                  child: Container(
                    width: AccountTheme.accountCard.currentDotSize,
                    height: AccountTheme.accountCard.currentDotSize,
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

  Widget _nameField(Color onSurface) {
    final style = TextStyle(
      fontSize: AccountTheme.deviceCard.titleSize,
      fontWeight: FontWeight.w500,
      color: onSurface,
    );
    if (!_editing) {
      return Text(widget.data.displayName, style: style);
    }
    return TextField(
      controller: _nameController,
      focusNode: _nameFocus,
      maxLength: AccountTheme.nameMaxLength,
      style: style,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _onEditOrSubmit(),
      decoration: InputDecoration(
        isDense: true,
        counterText: '',
        contentPadding: const EdgeInsets.symmetric(
          vertical: AccountTheme.nameInputVPadding,
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(
            color: onSurface.withValues(
              alpha: AccountTheme.profile.nameInputUnderlineAlpha,
            ),
            width: AccountTheme.profile.nameInputUnderlineWidth,
          ),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(
            color: onSurface,
            width: AccountTheme.profile.nameInputUnderlineWidth,
          ),
        ),
      ),
    );
  }

  Widget _unbindActions(AppColors colors, Color onSurface) => _iconAction(
    icon: Icons.delete_outline,
    color: colors.common.deviceDeleteIcon,
    onPressed: _confirmDelete,
  );
  Widget _iconAction({
    required IconData icon,
    required Color color,
    required Future<void> Function()? onPressed,
  }) {
    return IconButton(
      onPressed: _editing || onPressed == null
          ? null
          : () {
              onPressed();
            },
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      icon: Icon(icon, size: AccountTheme.deviceCard.deleteSize, color: color),
    );
  }

  Widget _editButton(Color onSurface) {
    return IconButton(
      onPressed: _onEditOrSubmit,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      icon: Icon(
        _editing ? Icons.check : Icons.edit_outlined,
        size: AccountTheme.deviceCard.renameSize,
        color: onSurface.withValues(alpha: AccountTheme.deviceCard.renameAlpha),
      ),
    );
  }
}
