/// 已送达消息和本地待发送消息共用的只读视图。
extension type DmMessage(Map<String, dynamic> _data) {
  int? get senderId => _data['sender_id'] as int?;
  String? get createdAt => _data['created_at'] as String?;
  String get content => _data['content'] as String;
  String get clientMessageId => _data['client_message_id'] as String;
  int? get replyToSeq => _data['reply_to_seq'] as int?;
  bool get failed => _data['local_status'] == 'failed';
  String? get localError => _data['local_error'] as String?;
}
