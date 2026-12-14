import 'package:flutter/material.dart';

import '../../theme/common/app_colors.dart';
import '../../theme/account/account_theme.dart';

/// 账户切换列表项展示数据
class AccountCardData {
  final int userId;
  final String displayId;

  /// 是否为当前登录账户
  final bool isCurrent;

  /// 是否可交互
  final bool enabled;

  const AccountCardData({
    required this.userId,
    required this.displayId,
    this.isCurrent = false,
    this.enabled = true,
  });
}

/// 账户卡片：上行昵称，下行用户 ID；整卡可点切换
class AccountCard extends StatelessWidget {
  final AccountCardData data;
  final VoidCallback? onTap;

  const AccountCard({super.key, required this.data, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final metaStyle = TextStyle(
      fontSize: AccountTheme.deviceCard.metaSize,
      height: 1.35,
      color: onSurface.withValues(alpha: AccountTheme.deviceCard.metaAlpha),
    );
    final titleStyle = TextStyle(
      fontSize: AccountTheme.deviceCard.titleSize,
      color: onSurface,
      fontWeight: FontWeight.w500,
    );

    final card = Material(
      color: colors.common.surface,
      borderRadius: BorderRadius.circular(AccountTheme.deviceCard.radius),
      child: InkWell(
        onTap: data.enabled ? onTap : null,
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
                      children: [
                        Expanded(
                          child: Text(
                            data.displayId,
                            style: titleStyle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(
                          width: AccountTheme.deviceCardMetaColGap + 8,
                        ),
                        Text(data.isCurrent ? '当前账户' : '', style: metaStyle),
                      ],
                    ),
                    const SizedBox(height: AccountTheme.deviceCardTitleBottom),
                    Text(
                      '用户 ID ${data.userId}',
                      style: TextStyle(
                        fontSize: AccountTheme.token.valueFontSize,
                        color: onSurface.withValues(
                          alpha: AccountTheme.token.valueAlpha,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (data.isCurrent)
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

    if (data.enabled) return card;
    return Opacity(
      opacity: AccountTheme.accountCard.disabledOpacity,
      child: card,
    );
  }
}
