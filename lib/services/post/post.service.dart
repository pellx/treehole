import '../../api/posts/posts.api.dart';
import '../../api/posts/reports.api.dart';
import '../../models/post/comment.model.dart';
import '../../models/post/post.model.dart';
import '../../models/post/post_meta.model.dart';
import '../../storage/post.storage.dart';

abstract final class PostService {
  static Future<IdListV2Result> getIdListV2({
    String? search,
    String? author,
    String? dateStart,
    String? dateEnd,
    String? category,
  }) async {
    final params = <String, String>{};
    if (search != null && search.isNotEmpty) params['search'] = search;
    if (author != null && author.isNotEmpty) params['author'] = author;
    if (dateStart != null && dateStart.isNotEmpty) {
      params['dateStart'] = dateStart;
    }
    if (dateEnd != null && dateEnd.isNotEmpty) {
      params['dateEnd'] = dateEnd;
    }
    if (category != null && category.isNotEmpty) params['category'] = category;
    final decoded = await PostsApi.list(params);
    await syncCachedVisibility();
    decoded['items'] = (decoded['items'] as List)
        .where((row) => !PostStorage.isPostHidden(row['id'] as int))
        .toList();
    return IdListV2Result.fromJson(decoded);
  }

  static Future<Post?> getPostV2(int id) async {
    try {
      final data = await PostsApi.post(id);

      if (data['hidden'] == true) {
        await PostStorage.applyHidden(posts: [id]);
        return null;
      }
      if (data['hidden_comment_ids'] is List) {
        final ids = (data['hidden_comment_ids'] as List).cast<int>();
        if (ids.isNotEmpty) await PostStorage.applyHidden(comments: ids);
      }
      if (PostStorage.isPostHidden(id)) return null;
      return Post.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  static Future<Comment?> getComment(int id) async {
    try {
      final data = await PostsApi.comment(id);
      if (data['hidden'] == true) {
        await PostStorage.applyHidden(comments: [id]);
        return null;
      }
      return PostStorage.isCommentHidden(id) ? null : Comment.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  static Future<void> syncCachedVisibility() async {
    final posts = PostStorage.getVisibilityPostIds();
    final comments = PostStorage.getCachedCommentIds();
    for (var i = 0; i < posts.length || i < comments.length; i += 200) {
      final data = await ReportsApi.visibility(
        posts.skip(i).take(200).toList(),
        comments.skip(i).take(200).toList(),
      );
      final hiddenPosts = (data['hidden_posts'] as List).cast<int>();
      final hiddenComments = (data['hidden_comments'] as List).cast<int>();
      if (hiddenPosts.isNotEmpty || hiddenComments.isNotEmpty) {
        await PostStorage.applyHidden(
          posts: hiddenPosts,
          comments: hiddenComments,
        );
      }
    }
  }

  static Future<Map<String, dynamic>> reportContent({
    required String type,
    required int id,
    required String reason,
    required int sessionId,
  }) async {
    final data = await ReportsApi.report(type, id, reason, sessionId);
    if (data['hidden'] == true) {
      await PostStorage.applyHidden(
        posts: type == 'post' ? [id] : [],
        comments: type == 'comment' ? [id] : [],
      );
    }
    return data;
  }
}
