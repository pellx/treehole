import 'package:flutter/material.dart';

/// 私信模块的视觉参数集中在此：会话列表行、聊天页气泡、请求提示条、输入栏。
///
/// 尺寸使用逻辑像素，颜色跟随主题。
class DmTheme {
  const DmTheme._();

  // ===== 会话行：整体尺寸 =====

  static const conversation = (
    // 会话行左右到屏幕边缘的距离。
    horizontalPadding: 16.0,
    // 会话行内部的上下留白。
    verticalPadding: 14.0,
    // 会话行的最小高度；首行不参与最小高度，避免和上方按钮区重叠。
    minHeight: 80.0,
    pinnedBackgroundAlpha: 0.06,
  );

  /// 分隔线与头像右侧的文字左对齐。
  static double get dividerIndent =>
      conversation.horizontalPadding + avatar.size + avatar.gap;

  static const divider = (
    // 会话行底部细分隔线的高度与粗细。
    height: 1.0,
    thickness: 0.5,
  );

  // ===== 会话行：头像与文字 =====

  static const avatar = (
    size: 46.0, // 直径，传给 UserAvatar 时取一半。
    gap: 16.0,
  );

  static const summary = (
    // 昵称字号。
    titleFontSize: 17.0,
    // 最近一条消息摘要的字号。
    previewFontSize: 14.0,
    // 右侧相对时间的字号。
    timeFontSize: 11.0,
  );

  /// 摘要单行显示的最大宽度，超出显示省略号。
  static const double previewMaxWidth = 220;

  /// 相对时间的最大宽度，超出显示省略号。
  static const double timeMaxWidth = 80;

  /// 昵称行与摘要行的垂直间距。
  static const double textGap = 5;

  // ===== 会话行：功能标记 =====

  static const status = (
    // 置顶小图标的尺寸与它到昵称的间距。
    pinIconSize: 13.0,
    // 免打扰小图标的尺寸与它前面的间距。
    muteIconSize: 13.0,
  );
  static const double pinIconGap = 5;

  static const double muteIconGap = 8;

  /// 昵称与右侧时间之间的最小间距。
  static const double timeGap = 12;

  /// 未读角标前的间距。
  static const double unreadGap = 10;

  // ===== 会话行：「请求」标签 =====

  static const requestTag = (
    // 「请求」二字的字号。
    fontSize: 10.0,
    // 标签圆角半径。
    radius: 4.0,
    // 标签底色的透明度（主色叠加，深浅色都适用）。
    backgroundAlpha: 0.12,
  );

  /// 标签内部的左右/上下留白。
  static const double requestTagHorizontalPadding = 5;
  static const double requestTagVerticalPadding = 1;

  /// 标签与昵称之间的间距。
  static const double requestTagGap = 6;

  // ===== 会话行：同意 / 拒绝按钮 =====

  /// 按钮最小高度（会压缩点击热区，保持在一行内）。
  static const double requestButtonMinHeight = 28;

  /// 按钮内部左右留白。
  static const double requestButtonHorizontalPadding = 8;

  /// 按钮文字字号。
  static const double requestButtonFontSize = 12;

  /// 「拒绝」与「同意」之间的间距。
  static const double requestButtonGap = 6;

  // ===== 聊天页：消息列表 =====

  /// 消息列表整体内边距。
  static const double messageListPadding = 16;

  static const bubble = (
    // 气泡最大宽度占屏幕宽度的比例（0~1）。
    maxWidthRatio: 0.78,
    // 气泡圆角半径。
    radius: 12.0,
    // 自己发送的气泡底色透明度（主色叠加）。
    mineAlpha: 0.16,
    // 气泡内头像半径。
    avatarRadius: 16.0,
    // 私信正文字号。
    messageTextFontSize: 15.0,
    // 气泡底部时间的字号与它上方的间距。
    timeFontSize: 11.0,
    // 发送失败感叹号图标的尺寸。
    failedIconSize: 20.0,
    // 气泡内头像与失败图标共用的圆角/间距留白。
    innerGap: 6.0,
  );

  /// 相邻气泡之间的垂直间距。
  static const double bubbleBottomGap = 12;

  /// 气泡内部四周留白。
  static const double bubblePadding = 12;

  /// 气泡内头像与正文的间距。
  static const double bubbleAvatarGap = 6;

  static const double bubbleTimeGap = 4;

  /// 空会话（还没消息）时的占位文字字号。
  static const double emptyChatFontSize = 14;

  /// 「加载更早消息」按钮的文字字号。
  static const double loadOlderFontSize = 14;

  // ===== 聊天页：请求提示条 =====

  /// 提示条外层外边距：左、右。
  static const double bannerHorizontalMargin = 12;

  /// 提示条到输入区/页面底部的距离。
  static const double bannerBottomMargin = 8;

  /// 提示条内部四周留白。
  static const double bannerPadding = 12;

  static const banner = (
    // 提示条圆角半径。
    radius: 12.0,
    // 提示条底色的透明度（主色叠加）。
    backgroundAlpha: 0.08,
    // 提示文字字号。
    textFontSize: 14.0,
    // 提示条内按钮的最小高度。
    buttonMinHeight: 36.0,
  );

  /// 提示条内按钮文字字号。
  static const double bannerButtonFontSize = 14;

  /// 提示文字与下方按钮行的间距。
  static const double bannerActionTopGap = 8;

  /// 「拒绝」「同意」两个按钮之间的间距。
  static const double bannerButtonGap = 8;

  // ===== 聊天页：输入栏 =====

  /// 输入栏外层内边距：左、上、右、下。
  static const double composerHorizontalPadding = 12;
  static const double composerTopPadding = 8;
  static const double composerBottomPadding = 12;

  /// 输入框与「发送」按钮之间的间距。
  static const double composerSendGap = 8;

  static const composer = (
    // 输入框最少/最多显示行数。
    minLines: 1,
    maxLines: 4,
    // 单条消息最大字数（与后端校验一致，改这里会误导用户，一般不要动）。
    maxLength: 2000,
  );

  /// 输入框与「发送」按钮的文字字号。
  static const double composerFontSize = 15;
  static const double composerSendFontSize = 14;

  // ===== 列表页：空状态与加载 =====

  /// 空状态内容距列表顶部的距离。
  static const double emptyTopPadding = 48;

  /// 空状态文字与下方按钮的间距。
  static const double emptyTextGap = 12;

  /// 「加载更多会话」按钮文字字号。
  static const double loadMoreFontSize = 14;

  /// 列表页叠加的加载遮罩透明度（0~1）。
  static const double loadingOverlayAlpha = 0.2;

  /// 半透明加载遮罩的颜色（黑底 + loadingOverlayAlpha）。
  static const Color loadingOverlayColor = Color(0x33000000);
}
