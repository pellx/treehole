/// 会话行的只读视图，保留缓存中的同步标记和游标。
extension type Conversation(Map<String, dynamic> _data) {
  Map? get _peer => _data['peer'] as Map?;
  Map? get _last => _data['last_message'] as Map?;
  String? get displayName => _peer?['user_display_id'] as String?;
  String? get avatarUrl => _peer?['avatar_url'] as String?;
  String? get avatarAsset => _peer?['avatar_asset'] as String?;
  int? get peerId => _data['peer_user_id'] as int?;
  bool get hasLastMessage => _last != null;
  String? get lastContent => _last?['content'] as String?;
  String? get lastCreatedAt => _last?['created_at'] as String?;
  String get status => _data['status'] as String? ?? 'accepted';
  bool get requester => _data['is_requester'] == true;
  int get unreadCount => _data['unread_count'] as int? ?? 0;
  bool get muted => _data['muted'] == true;
  bool get pinned => _data['pinned'] == true;
}
