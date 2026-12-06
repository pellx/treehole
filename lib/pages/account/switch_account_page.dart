import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api.dart';
import '../../services/phone_account_store.dart';
import '../../services/session_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_dimens_accent.dart';
import '../../widgets/account_card.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_empty_state.dart';
import '../../widgets/app_toast.dart';
import '../settings/settings_navigation.dart';
import 'register_page.dart';

/// 账户切换页（短信认证 v2）：列出本机保存的账号，切换只换当前账号。
class SwitchAccountPage extends StatefulWidget {
  const SwitchAccountPage({super.key});

  @override
  State<SwitchAccountPage> createState() => _SwitchAccountPageState();
}

class _SwitchAccountPageState extends State<SwitchAccountPage> {
  List<PhoneAccount> _accounts = [];
  int? _currentUserId;
  bool _switching = false;

  @override
  void initState() {
    super.initState();
    _refreshPage();
  }

  Future<void> _refreshPage() async {
    final accounts = await PhoneAccountStore.accounts();
    final current = await PhoneAccountStore.current();
    if (!mounted) return;
    setState(() {
      _currentUserId = current?.userId;
      _accounts = _withCurrentFirst(accounts);
    });
  }

  /// 当前账户置顶，其余保持相对顺序
  List<PhoneAccount> _withCurrentFirst(List<PhoneAccount> list) {
    final current = <PhoneAccount>[];
    final others = <PhoneAccount>[];
    for (final a in list) {
      if (a.userId == _currentUserId) {
        current.add(a);
      } else {
        others.add(a);
      }
    }
    return [...current, ...others];
  }

  AccountCardData _toCard(PhoneAccount a) {
    final name = a.displayName?.trim();
    return AccountCardData(
      bindingId: 0,
      deviceId: 0,
      displayId: (name != null && name.isNotEmpty) ? name : '未命名账户',
      userToken: '',
      subtitle: 'ID ${a.userId}',
      isCurrent: a.userId == _currentUserId,
    );
  }

  Future<bool> _confirmSwitch(String displayId) async {
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    const message = '是否要切换到「{id}」？';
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
                message.replaceFirst('{id}', displayId),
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

  Future<void> _onAccountTap(PhoneAccount a) async {
    HapticFeedback.lightImpact();
    if (_switching) return;
    final card = _toCard(a);
    if (card.isCurrent) {
      if (!mounted) return;
      showAppToast(context, message: '已是当前账户', duration: const Duration(seconds: 1));
      return;
    }

    final ok = await _confirmSwitch(card.displayId);
    if (!ok || !mounted) return;

    HapticFeedback.mediumImpact();
    setState(() => _switching = true);
    final success = await SessionService.instance.switchToAccount(a.userId);
    if (!mounted) return;
    setState(() => _switching = false);

    if (!success) {
      showAppToast(
        context,
        message: ApiService.lastError ?? '切换失败',
      );
      await _refreshPage();
      return;
    }

    await _refreshPage();
    if (!mounted) return;
    showAppToast(
      context,
      message: '已切换账户',
      duration: const Duration(seconds: 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;

    return AppScaffold(
      title: '账户切换',
      body: _accounts.isEmpty
          ? const AppEmptyState(
              message: '暂无已登录账号',
              icon: Icons.account_circle_outlined,
            )
          : RefreshIndicator(
              onRefresh: _refreshPage,
              child: ListView.separated(
                padding: const EdgeInsets.all(AccentDimens.pagePadding),
                itemCount: _accounts.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: AccentDimens.deviceCardGap),
                itemBuilder: (context, index) {
                  final a = _accounts[index];
                  return AccountCard(
                    data: _toCard(a),
                    onTap: () => _onAccountTap(a),
                  );
                },
              ),
            ),
      trailing: Padding(
        padding: const EdgeInsets.only(
            right: AppDimens.postCreateSubmitMarginRight),
        child: SizedBox(
          height: AppDimens.postCreateSubmitHeight,
          child: ElevatedButton(
            onPressed: _switching ? null : _openLoginUser,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.postCreate.submitBg,
              foregroundColor: colors.postCreate.submitText,
              disabledBackgroundColor:
                  colors.postCreate.submitBg.withValues(alpha: 0.35),
              disabledForegroundColor:
                  colors.postCreate.submitText.withValues(alpha: 0.45),
              elevation: 0,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(
                  horizontal: AppDimens.postCreateSubmitHPadding),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                    AppDimens.postCreateSubmitRadius),
              ),
            ),
            child: const Text('登录用户'),
          ),
        ),
      ),
    );
  }

  /// 「登录用户」：用手机号登录另一个账号，登录后与本机已有账号并存
  Future<void> _openLoginUser() async {
    await Navigator.of(context).push(
      bottomUpRoute(const RegisterPage()),
    );
    if (!mounted) return;
    await _refreshPage();
  }
}
