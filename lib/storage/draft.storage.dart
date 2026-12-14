import 'package:hive/hive.dart';

abstract final class DraftStorage {
  static Box get _commentBox => Hive.box('comments');
  static Box get _draftBox => Hive.box('post_draft');

  // ---- 发帖页本地暂存草稿 ----

  static Map? getPostDraft() {
    final raw = _draftBox.get('draft');
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  static Future<void> savePostDraft(Map<String, dynamic> draft) {
    return _draftBox.put('draft', draft);
  }

  static Future<void> clearPostDraft() {
    return _draftBox.delete('draft');
  }

  // ---- 评论草稿 ----

  static String? getCommentDraft(int postId) {
    return _commentBox.get('draft_$postId') as String?;
  }

  static Future<void> saveCommentDraft(int postId, String text) async {
    if (text.isEmpty) {
      await _commentBox.delete('draft_$postId');
    } else {
      await _commentBox.put('draft_$postId', text);
    }
  }

  static Future<void> clearCommentDraft(int postId) async {
    await _commentBox.delete('draft_$postId');
  }
}
