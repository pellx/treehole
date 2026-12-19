import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/post/comment.model.dart';
import '../../services/post/post.service.dart';
import '../../storage/credential.storage.dart';
import '../../storage/post.storage.dart';
import 'square_page.dart';

/// 由回复通知打开广场。原帖实际出现在前台后才允许调用方标记已读。
Future<bool> openReplyPost(
  BuildContext context, {
  required int postId,
  required int sessionId,
}) async {
  if (!context.mounted || postId <= 0 || sessionId <= 0) return false;
  final source = ModalRoute.of(context);
  final navigator = Navigator.of(context);
  var switched = false;
  Route<void>? opened;

  bool available() =>
      !switched &&
      CredentialStorage.current?.id == sessionId &&
      !PostStorage.isPostHidden(postId);
  bool canPush() => context.mounted && source?.isCurrent == true && available();
  void dismiss() {
    final route = opened;
    if (route != null && route.isActive) navigator.removeRoute(route);
  }

  void accountChanged() {
    switched = true;
    dismiss();
  }

  void stopWatching() => CredentialStorage.owner.removeListener(accountChanged);

  if (!canPush()) return false;
  CredentialStorage.owner.addListener(accountChanged);
  try {
    // 不能用旧缓存兜底：原帖可能已删除、被隐藏或不再对当前账号可见。
    final post = await PostService.getPostV2(postId);
    if (!canPush() ||
        post == null ||
        post.id != postId ||
        post.title.trim().isEmpty) {
      return false;
    }
    // idListv2 默认只返回 30 条。按创建时间取附近一页，同一时间再按 ID 定位。
    final list = await PostService.getIdListV2(dateEnd: post.createdAt);
    final index = list.items.indexWhere((item) => item.id == postId);
    if (!canPush() || index < 0) return false;
    await PostStorage.savePost(post);
    if (!canPush()) return false;

    final cardKey = GlobalKey();
    final page = SquarePage(
      replyTarget: (
        post: post,
        items: list.items.sublist(index),
        cardKey: cardKey,
      ),
    );
    final route = MaterialPageRoute<void>(
      builder: (_) => available() ? page : const SizedBox.shrink(),
    );
    unawaited(navigator.push(route).whenComplete(stopWatching));
    opened = route;
    // 转场首帧可能只在屏幕外预排版，不能仅凭卡片已创建就标记已读。
    do {
      await WidgetsBinding.instance.endOfFrame;
      if (!route.isCurrent || !context.mounted || !available()) break;
      final target = cardKey.currentContext;
      final card = target?.findRenderObject();
      if (!route.offstage &&
          route.animation?.value != 0 &&
          target != null &&
          card is RenderBox &&
          card.attached &&
          card.hasSize &&
          !card.size.isEmpty) {
        final bounds = card.localToGlobal(Offset.zero) & card.size;
        if (bounds.overlaps(Offset.zero & MediaQuery.sizeOf(target))) {
          return true;
        }
      }
    } while (route.animation?.status == AnimationStatus.forward);
    dismiss();
    return false;
  } catch (_) {
    dismiss();
    return false;
  } finally {
    if (opened == null) stopWatching();
  }
}

/// 通知页已校验会话并写入缓存；同步通知仍挂载的广场，不重置分类或滚动位置。
void onQuickCommentCreated(Comment comment) {
  if (CredentialStorage.current == null) return;
  SquarePage.notifyCommentCreated(comment);
}
