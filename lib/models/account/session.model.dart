class Session {
  final int userId, id;
  final String secret, refreshToken;
  final DateTime expiresAt;
  const Session(
    this.userId,
    this.id,
    this.secret,
    this.refreshToken,
    this.expiresAt,
  );
  factory Session.fromJson(Map<String, dynamic> json, {String? refreshToken}) =>
      Session(
        json['user_id'] as int,
        json['session_id'] as int,
        json['session_secret'] as String,
        refreshToken ?? json['refresh_token'] as String,
        json.containsKey('expires_at')
            ? DateTime.parse(json['expires_at'] as String)
            : DateTime.now().add(Duration(seconds: json['expires_in'] as int)),
      );
  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'session_id': id,
    'session_secret': secret,
    'refresh_token': refreshToken,
    'expires_at': expiresAt.toUtc().toIso8601String(),
  };
}
