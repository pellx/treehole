import 'package:hive/hive.dart';

import 'credential.storage.dart';

abstract final class DraftStorage {
  static Box get _commentBox => Hive.box('comments');
  static Box get _draftBox => Hive.box('post_draft');

  // ---- 发帖页本地暂存草稿 ----

  static Map? getPostDraft() {
    final raw = _draftBox.get(CredentialStorage.localKey('draft'));
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  static Future<void> savePostDraft(Map<String, dynamic> draft) {
    return _draftBox.put(CredentialStorage.localKey('draft'), draft);
  }

  static Future<void> clearPostDraft() {
    return _draftBox.delete(CredentialStorage.localKey('draft'));
  }

  // ---- 评论草稿 ----

  static String? getCommentDraft(int postId) {
    return _commentBox.get(CredentialStorage.localKey('draft_$postId'))
        as String?;
  }

  static Future<void> saveCommentDraft(int postId, String text) async {
    final key = CredentialStorage.localKey('draft_$postId');
    if (text.isEmpty) {
      await _commentBox.delete(key);
    } else {
      await _commentBox.put(key, text);
    }
  }

  static Future<void> clearCommentDraft(int postId) async {
    await _commentBox.delete(CredentialStorage.localKey('draft_$postId'));
  }

  static Future<void> removeHiddenPostDrafts(int postId) {
    final suffix = ':draft_$postId';
    final keys = _commentBox.keys.whereType<String>().where(
      (key) => key == 'draft_$postId' || key.endsWith(suffix),
    );
    return _commentBox.deleteAll(keys.toList());
  }
}
