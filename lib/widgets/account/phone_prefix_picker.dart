import 'package:flutter/material.dart';

import '../../theme/account/sms_theme.dart';
import '../../theme/common/app_colors.dart';

enum PhoneRegion {
  mainland('中国大陆', '+86'),
  hongKong('中国香港', '+852'),
  macao('中国澳门', '+853'),
  taiwan('中国台湾', '+886'),
  northAmerica('美国 / 加拿大', '+1'),
  japan('日本', '+81'),
  korea('韩国', '+82'),
  singapore('新加坡', '+65'),
  malaysia('马来西亚', '+60'),
  thailand('泰国', '+66'),
  australia('澳大利亚', '+61'),
  newZealand('新西兰', '+64'),
  uk('英国', '+44'),
  france('法国', '+33'),
  germany('德国', '+49'),
  india('印度', '+91');

  const PhoneRegion(this.label, this.prefix);
  final String label;
  final String prefix;

  // 当前阿里云号码认证通道只接收中国大陆 11 位本地号码。
  bool get supportsSms => this == mainland;
  bool canSend(String digits) =>
      supportsSms && RegExp(r'^\d{11}$').hasMatch(digits);
  int get maxDigits => supportsSms ? 11 : 15 - (prefix.length - 1);
}

class PhonePrefixPicker extends StatelessWidget {
  const PhonePrefixPicker({
    super.key,
    this.allowSwitching = false,
    required this.region,
    required this.onChanged,
  });

  // 短信服务支持其他区号后，再由调用方显式启用。
  final bool allowSwitching;
  final PhoneRegion region;
  final ValueChanged<PhoneRegion>? onChanged;

  Future<void> _open(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final colors = Theme.of(context).extension<AppColors>()!.smsPage;
    final choice = await showModalBottomSheet<PhoneRegion>(
      context: context,
      backgroundColor: colors.pageBg,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .62,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 10, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '选择国家或地区',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                          color: colors.title,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close, color: colors.subtitle),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '目前仅支持向中国大陆（+86）发送验证码。',
                    style: TextStyle(fontSize: 13, color: colors.subtitle),
                  ),
                ),
              ),
              Divider(height: 1, color: colors.boxBorder),
              Expanded(
                child: ListView.builder(
                  itemCount: PhoneRegion.values.length,
                  itemBuilder: (context, index) {
                    final item = PhoneRegion.values[index];
                    final selected = item == region;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      selected: selected,
                      selectedColor: colors.suffixLink,
                      textColor: colors.fieldText,
                      selectedTileColor: colors.suffixLink.withValues(
                        alpha: .08,
                      ),
                      title: Text(item.label),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.prefix,
                            style: TextStyle(
                              fontSize: 16,
                              color: selected
                                  ? colors.suffixLink
                                  : colors.subtitle,
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 22,
                            child: selected
                                ? Icon(
                                    Icons.check_rounded,
                                    color: colors.suffixLink,
                                    size: 22,
                                  )
                                : null,
                          ),
                        ],
                      ),
                      onTap: () => Navigator.pop(context, item),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted && choice != null && choice != region) {
      onChanged?.call(choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.smsPage;
    final prefix = Text(
      region.prefix,
      style: TextStyle(
        fontSize: SmsTheme.prefix.fontSize,
        fontWeight: SmsTheme.prefix.fontWeight,
        color: colors.fieldText,
      ),
    );
    if (!allowSwitching) return prefix;
    return Semantics(
      button: true,
      enabled: onChanged != null,
      label: '手机区号，${region.label}',
      child: InkWell(
        onTap: onChanged == null ? null : () => _open(context),
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              prefix,
              Icon(
                Icons.expand_more,
                size: SmsTheme.prefix.iconSize,
                color: onChanged == null
                    ? colors.suffixDisabled
                    : colors.prefixIcon,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
