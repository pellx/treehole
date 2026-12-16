import 'package:flutter/material.dart';

/// 手机号验证码页（sms_login / sms_register）全部样式参数。
///
/// 这两页是系统默认路由推入的正式子页（官方「手机号登录」样式）：
/// 白底、左对齐大标题 + 灰色副标题、圆角描边输入框、大号圆角主按钮。
/// 颜色在 app_colors.dart 的 SmsPageColors（亮/暗色成对），这里只管形状。
class SmsTheme {
  const SmsTheme._();

  // ── 页面框架 ──
  static const double pageHPadding = 24;
  static const back = (
    iconSize: 22.0,
    // 返回按钮图标左缘距屏幕左缘的绝对距离（不受点击区宽度和页面边距影响）
    iconLeftInset: 10.0,
    tapHeight: 36.0,
  );
  static const double titleTopGap = 20;
  static const title = (fontSize: 30.0, fontWeight: FontWeight.bold);
  static const double subtitleTopGap = 10;
  static const subtitle = (fontSize: 15.0, lineHeight: 1.5);
  static const double formTopGap = 16;
  static const double fieldGap = 16;
  static const double buttonTopGap = 20;
  static const double restartBottomGap = 12;
  static const double errorTopGap = 16;
  static const double errorFontSize = 13;

  // ── 圆角描边输入框 ──
  static const box = (height: 56.0, radius: 14.0, borderWidth: 1.0);
  static const double boxHPadding = 16;

  // ── 手机区号 ──
  static const prefix = (
    fontSize: 18.0,
    fontWeight: FontWeight.w600,
    iconSize: 20.0,
  );
  static const double prefixGap = 10;
  static const divider = (width: 1.0, height: 18.0);
  static const double dividerGap = 12;

  // ── 输入框内文字 ──
  static const field = (
    fontSize: 17.0,
    // 名字输入框提示语略小一号
    nameHintFontSize: 15.0,
    suffixFontSize: 13.0,
  );

  /// 「重新发送」链接的水平/垂直点击内边距
  static const double suffixHPadding = 8;
  static const double suffixVPadding = 8;

  // 原账号确认页
  static const double savedAvatarRadius = 28;
  static const double savedAvatarGap = 14;
  static const double savedNameGap = 6;
  static const double savedMetaGap = 2;
  static const double savedTagHPadding = 8;
  static const double savedTagVPadding = 2;
  static const double savedTagRadius = 4;
  static const double savedRegisterFontSize = 15;
  static const double savedDisclaimerFontSize = 12;

  // ── 主按钮 ──
  static const button = (
    height: 50.0,
    radius: 14.0,
    fontSize: 16.0,
    secondaryFontSize: 14.0,
    spinnerSize: 20.0,
    spinnerStroke: 2.0,
  );

  // ── 令牌登录链接 ──
  static const tokenLogin = (topGap: 16.0, fontSize: 14.0);
}
