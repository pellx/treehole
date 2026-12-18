import 'credential.storage.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../models/post/comment.model.dart';
import '../models/post/post.model.dart';
import 'draft.storage.dart';
import 'image.storage.dart';

abstract final class PostStorage {
  static Box get _idBox => Hive.box('id_list');
  static Box get _postBox => Hive.box('posts');
  static Box get _commentBox => Hive.box('comments');

  static const _idListKey = 'id_list';
  static final visibilityRevision = ValueNotifier<int>(0);
  static final Set<int> _hiddenPosts = {};
  static final Set<int> _hiddenComments = {};
  static bool _ready = false;
  static final _excluded = <int>{};
  static final _masked = <int, String>{};
  static int? _viewer;
  static bool isPostHidden(int id) =>
      _hiddenPosts.contains(id) ||
      (_viewer == CredentialStorage.current?.userId && _excluded.contains(id));
  static void viewerVisibility(Set<int> excluded, Map<int, String> masked) {
    final viewer = CredentialStorage.current?.userId;
    if (viewer == _viewer &&
        setEquals(_excluded, excluded) &&
        mapEquals(_masked, masked)) {
      return;
    }
    _viewer = viewer;
    _excluded
      ..clear()
      ..addAll(excluded);
    _masked
      ..clear()
      ..addAll(masked);
    visibilityRevision.value++;
  }

  static bool isCommentHidden(int id) => _hiddenComments.contains(id);
  static List<int> getCachedCommentIds() =>
      _ready ? _commentBox.keys.whereType<int>().toList() : [];
  static List<int> getVisibilityPostIds() => _ready ? getCachedIds() : [];

  /// Tombstones are set before awaiting disk writes so older requests cannot restore content.
  static Future<void> applyHidden({
    List<int> posts = const [],
    List<int> comments = const [],
  }) async {
    _hiddenPosts.addAll(posts);
    _hiddenComments.addAll(comments);
    if (_hiddenPosts.isEmpty && _hiddenComments.isEmpty) return;
    if (_ready) {
      for (final key in _commentBox.keys.whereType<int>().toList()) {
        final raw = _commentBox.get(key);
        if (raw is Map && _hiddenPosts.contains(raw['post_id'])) {
          _hiddenComments.add(key);
        }
      }
      await _idBox.put('hidden_posts', _hiddenPosts.toList());
      await _idBox.put('hidden_comments', _hiddenComments.toList());
      for (final id in posts) {
        final raw = _postBox.get(id);
        if (raw is Map) {
          for (final image in (raw['images'] as List? ?? [])) {
            final name = image['file_name'] as String?;
            if (name != null) {
              await ImageStorage.hide(name);
            }
          }
        }
        await _postBox.delete(id);
        await DraftStorage.removeHiddenPostDrafts(id);
      }
      await _commentBox.deleteAll(_hiddenComments);
      for (final key in _postBox.keys.whereType<int>().toList()) {
        final raw = Map<String, dynamic>.from(_postBox.get(key) as Map);
        raw['comments'] = (raw['comments'] as List? ?? [])
            .where((id) => !_hiddenComments.contains(id))
            .toList();
        await _postBox.put(key, raw);
      }
      await _idBox.put(
        _idListKey,
        getIdList().where((id) => !isPostHidden(id)).toList(),
      );
    }
    visibilityRevision.value++;
  }

  static Future<void> restoreVisibility() async {
    _hiddenPosts
      ..clear()
      ..addAll((_idBox.get('hidden_posts') as List? ?? []).cast<int>());
    _hiddenComments
      ..clear()
      ..addAll((_idBox.get('hidden_comments') as List? ?? []).cast<int>());
    _ready = true;
    await applyHidden(
      posts: _hiddenPosts.toList(),
      comments: _hiddenComments.toList(),
    );
  }

  // ---- ID 列表 ----

  static List<int> getIdList() {
    final raw = _idBox.get(_idListKey);
    if (raw == null) return [];
    return List<int>.from(
      raw as List,
    ).where((id) => !isPostHidden(id)).toList();
  }

  static Future<void> saveIdList(List<int> ids) async {
    await _idBox.put(_idListKey, ids.where((id) => !isPostHidden(id)).toList());
  }

  static List<int> mergeAndSaveIdList(List<int> newIds) {
    final old = getIdList();
    final merged = <int>[...newIds];
    for (final id in old) {
      if (!merged.contains(id)) merged.add(id);
    }
    _idBox.put(_idListKey, merged);
    return merged;
  }

  // ---- 帖子内容 ----

  static Post? getPost(int id) {
    if (isPostHidden(id)) return null;
    final raw = _postBox.get(id);
    if (raw == null) return null;
    final map = Map<String, dynamic>.from(raw as Map);
    map.remove('fetched');
    map.remove('comments_checked_at');
    return Post.fromJson(map);
  }

  /// 评论列表本地刷新 TTL：期间内不再重复 getPost 拉全帖
  static const Duration commentRefreshTtl = Duration(minutes: 5);

  /// 记录最近一次评论列表从服务端刷新的时间
  static Future<void> setCommentsCheckedAt(int postId) async {
    final raw = _postBox.get(postId);
    if (raw == null) return;
    final map = Map<String, dynamic>.from(raw as Map);
    map['comments_checked_at'] = DateTime.now().millisecondsSinceEpoch;
    await _postBox.put(postId, map);
  }

  /// 最近一次评论刷新是否仍在 TTL 内（在则跳过重新 getPost）
  static bool commentsFresh(int postId) {
    final raw = _postBox.get(postId);
    if (raw == null) return false;
    final map = raw as Map;
    final at = map['comments_checked_at'];
    if (at is! num) return false;
    final checked = DateTime.fromMillisecondsSinceEpoch(at.toInt());
    return DateTime.now().difference(checked) < commentRefreshTtl;
  }

  static Future<void> savePost(Post post) async {
    if (isPostHidden(post.id)) return;
    final map = <String, dynamic>{
      'id': post.id,
      'title': post.title,
      'content': post.content,
      'author': post.author,
      'is_anonymous': post.isAnonymous,
      'created_at': post.createdAt,
      'update_at': post.updateAt,
      'images': post.images
          .map(
            (e) => {
              'file_name': e.fileName,
              'width': e.width,
              'height': e.height,
            },
          )
          .toList(),
      'attachments': post.attachments
          .map((e) => {'file_name': e.fileName, 'source_name': e.sourceName})
          .toList(),
      'comments': post.comments.where((id) => !isCommentHidden(id)).toList(),
      'fetched': true,
    };
    await _postBox.put(post.id, map);
  }

  static Future<void> updatePostCommentIds(int postId, List<int> newIds) async {
    final raw = _postBox.get(postId);
    if (raw == null) return;
    final map = Map<String, dynamic>.from(raw as Map);
    map['comments'] = newIds.where((id) => !isCommentHidden(id)).toList();
    await _postBox.put(postId, map);
  }

  static Future<void> markFetched(int id) async {
    final raw = _postBox.get(id);
    if (raw != null) {
      final map = Map<String, dynamic>.from(raw as Map);
      map['fetched'] = true;
      await _postBox.put(id, map);
    }
  }

  static bool isFetched(int id) {
    final raw = _postBox.get(id);
    if (raw == null) return false;
    final map = raw as Map;
    return map['fetched'] == true;
  }

  static List<int> getCachedIds() {
    return _postBox.keys.cast<int>().toList();
  }

  static List<int> getFetchedIds() {
    return _postBox.keys.cast<int>().where((id) => isFetched(id)).toList();
  }

  static List<Post> getAllCachedPosts() {
    return _postBox.keys
        .cast<int>()
        .map((id) => getPost(id))
        .whereType<Post>()
        .toList();
  }

  static Future<void> deletePost(int id) async {
    await _postBox.delete(id);
  }

  // ---- 回复缓存 ----

  static Comment? getComment(int id) {
    if (isCommentHidden(id)) return null;
    final raw = _commentBox.get(id);
    if (raw == null) return null;
    final map = Map<String, dynamic>.from(raw as Map);
    final label = _viewer == CredentialStorage.current?.userId
        ? _masked[id]
        : null;
    if (label != null) {
      return Comment(
        id: id,
        postId: map['post_id'] as int,
        content: label,
        createdAt: map['created_at'] as String? ?? '',
      );
    }
    return Comment.fromJson(map);
  }

  static Future<void> saveComment(Comment comment) async {
    if (comment.blocked ||
        isCommentHidden(comment.id) ||
        isPostHidden(comment.postId)) {
      return;
    }
    await _commentBox.put(comment.id, <String, dynamic>{
      'id': comment.id,
      'post_id': comment.postId,
      'to_id': comment.toId,
      'author': comment.author,
      'is_anonymous': comment.isAnonymous,
      'content': comment.content,
      'created_at': comment.createdAt,
    });
  }

  static List<Comment> getComments(List<int> ids) {
    return ids.map((id) => getComment(id)).whereType<Comment>().toList();
  }
}
