typedef JsonObject = Map<String, dynamic>;

class TreeholeDeviceCredential {
  final int? deviceId;
  final String secret;

  const TreeholeDeviceCredential({this.deviceId, required this.secret});

  TreeholeDeviceCredential.fromJson(JsonObject data)
      : deviceId = data['device_id'] as int?,
        secret = data['device_secret'] as String;
}

class TreeholeRegistration {
  final String userToken;
  final TreeholeDeviceCredential device;
  final String? iosModelHash;

  const TreeholeRegistration({
    required this.userToken,
    required this.device,
    this.iosModelHash,
  });

  TreeholeRegistration.fromJson(JsonObject data)
      : userToken = data['user_token'] as String,
        device = TreeholeDeviceCredential.fromJson(data),
        iosModelHash = data['ios_model_hash'] as String?;
}

class TreeholeDeviceSession {
  final TreeholeSession session;
  final TreeholeDeviceCredential device;
  final String userToken;

  factory TreeholeDeviceSession.fromAuthentication(JsonObject data) =>
      TreeholeDeviceSession.fromJson(
        data,
        userToken: data['user_token'] as String,
        original: TreeholeDeviceCredential.fromJson(data),
      );

  TreeholeDeviceSession.fromJson(
    JsonObject data, {
    required this.userToken,
    required TreeholeDeviceCredential original,
  })  : session = TreeholeSession(
          id: data['session_id'] as int,
          secret: data['session_secret'] as String,
        ),
        device = TreeholeDeviceCredential(
          deviceId: data['device_id'] as int? ?? original.deviceId,
          secret: data['device_secret'] as String? ?? original.secret,
        );
}

class TreeholeSession {
  final int id;
  final String secret;

  const TreeholeSession({required this.id, required this.secret});
}

class TreeholePhoneSession {
  final int userId;
  final TreeholeSession session;
  final String refreshToken;
  final DateTime expiresAt;

  const TreeholePhoneSession({
    required this.userId,
    required this.session,
    required this.refreshToken,
    required this.expiresAt,
  });

  TreeholePhoneSession.fromJson(JsonObject data)
      : userId = data['user_id'] as int,
        session = TreeholeSession(
          id: data['session_id'] as int,
          secret: data['session_secret'] as String,
        ),
        refreshToken = data['refresh_token'] as String,
        expiresAt = DateTime.now().add(
          Duration(seconds: data['expires_in'] as int),
        );
}

class TreeholePhoneAuthV2Result {
  final String status;
  final TreeholePhoneSession? session;
  final bool canBind;
  final String? savedDisplayName;

  /// 可认领的原账号卡片信息：ID / 头像 / 创建日期
  final int? savedUserId;
  final String? savedAvatarUrl;
  final DateTime? savedCreatedAt;
  final PhoneAuthFlow? nextFlow;

  TreeholePhoneAuthV2Result.fromJson(JsonObject data)
      : status = data['status'] as String,
        session = data['session_id'] != null
            ? TreeholePhoneSession.fromJson(data)
            : null,
        canBind = data['can_bind'] == true,
        savedDisplayName = (data['saved_account']
            as JsonObject?)?['user_display_id'] as String?,
        savedUserId =
            (data['saved_account'] as JsonObject?)?['user_id'] as int?,
        savedAvatarUrl =
            (data['saved_account'] as JsonObject?)?['avatar_url'] as String?,
        savedCreatedAt = DateTime.tryParse(
          (data['saved_account'] as JsonObject?)?['created_at'] as String? ??
              '',
        ),
        nextFlow =
            data['flow_id'] != null ? PhoneAuthFlow.fromJson(data) : null;
}

class PhoneAuthFlow {
  final String id;
  final int expiresIn;

  PhoneAuthFlow.fromJson(JsonObject data)
      : id = data['flow_id'] as String,
        expiresIn = data['expires_in'] as int;
}

class PhoneAuthSms {
  final bool sent;
  final int cooldownSeconds;

  /// This flow has already sent a code and can continue during the cooldown.
  final bool canVerify;

  /// v2 发送时确定的手机号场景：login / register / bind；旧接口可能不返回。
  final String? scene;

  PhoneAuthSms.fromJson(JsonObject data)
      : sent = data['sent'] as bool,
        cooldownSeconds = data['cooldown_seconds'] as int,
        canVerify = data['can_verify'] == true,
        scene = data['scene'] as String?;
}

enum PhoneAuthStatus { authenticated, captchaRequired, registrationRequired }

class PhoneAuthResult {
  final PhoneAuthStatus status;
  final TreeholeDeviceSession? session;
  final bool canBind;
  final bool bindingCaptchaRequired;
  final bool deviceProofRequired;
  final String? savedAccountName;
  final int? expiresIn;

  PhoneAuthResult.fromJson(JsonObject data)
      : status = switch (data['status']) {
          'authenticated' => PhoneAuthStatus.authenticated,
          'captcha_required' => PhoneAuthStatus.captchaRequired,
          'registration_required' => PhoneAuthStatus.registrationRequired,
          _ =>
            throw const FormatException('Unknown phone authentication state'),
        },
        session = data['status'] == 'authenticated'
            ? TreeholeDeviceSession.fromAuthentication(data)
            : null,
        canBind = data['can_bind'] == true,
        bindingCaptchaRequired = data['binding_captcha_required'] == true,
        deviceProofRequired = data['device_proof_required'] == true,
        savedAccountName = (data['saved_account']
            as JsonObject?)?['user_display_id'] as String?,
        expiresIn = data['expires_in'] as int?;
}

class TreeholeApiException implements Exception {
  final int statusCode;
  final String? code;
  final List<String> messages;
  final DateTime? bannedUntil;
  final bool permanent;

  TreeholeApiException(this.statusCode, JsonObject body)
      : code = body['code'] as String?,
        messages = switch (body['message']) {
          String message => [message],
          List<dynamic> messages => messages.whereType<String>().toList(),
          _ => const [],
        },
        bannedUntil = parseDate(body['banned_until']),
        permanent = body['permanent'] == true;

  bool get isSessionError => statusCode == 401;

  @override
  String toString() =>
      'TreeholeApiException($statusCode${code == null ? '' : ', $code'})';
}

DateTime? parseDate(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

class TreeholePost {
  final JsonObject data;

  TreeholePost(JsonObject data) : data = Map.unmodifiable(data);

  int get id => data['id'] as int;
  String? get title => data['title'] as String?;
  String? get content => data['content'] as String?;
  String? get author => data['author'] as String?;
  String? get category => data['category'] as String?;
  bool get hidden => data['hidden'] == true;
  bool get isAnonymous => data['is_anonymous'] == true;
  DateTime? get createdAt => parseDate(data['created_at']);
}

class PostPage {
  final int total;
  final int offset;
  final int limit;
  final List<TreeholePost> items;

  PostPage.fromJson(JsonObject data)
      : total = data['total'] as int,
        offset = data['offset'] as int,
        limit = data['limit'] as int,
        items = List.unmodifiable(
          (data['items'] as List).cast<JsonObject>().map(TreeholePost.new),
        );

  int? get nextOffset => offset + limit < total ? offset + limit : null;
}

enum UploadKind { image, attachment }

class PostUpload {
  final UploadKind kind;
  final String filename;
  final String originalName;

  const PostUpload({
    required this.kind,
    required this.filename,
    required this.originalName,
  });

  JsonObject toJson() => {
        'type': kind.name,
        'filename': filename,
        'original': originalName,
      };
}

class DmConversation {
  final JsonObject data;

  DmConversation(JsonObject data) : data = Map.unmodifiable(data);

  int get id => data['id'] as int;
  String get status => data['status'] as String;
  bool get canSend => data['can_send'] == true;
  bool get isRequester => data['is_requester'] == true;
  bool get canRespond => status == 'pending' && !isRequester;
  int get unreadCount => data['unread_count'] as int? ?? 0;
  String? get syncHash => data['sync_hash'] as String?;
}

class ConversationCursor {
  final int id;
  final bool pinned;

  const ConversationCursor(this.id, {required this.pinned});
}

class ConversationPage {
  final List<DmConversation> items;
  final ConversationCursor? nextBefore;
  final int? nextAfterId;
  final bool hasMoreAfter;

  ConversationPage.fromJson(JsonObject data)
      : items = List.unmodifiable(
          (data['items'] as List).cast<JsonObject>().map(DmConversation.new),
        ),
        nextBefore = data['next_before_id'] == null
            ? null
            : ConversationCursor(
                data['next_before_id'] as int,
                pinned: data['next_before_pinned'] == 1,
              ),
        nextAfterId = data['next_after_id'] as int?,
        hasMoreAfter = data['has_more'] == true;
}

class DmMessage {
  final JsonObject data;

  DmMessage(JsonObject data) : data = Map.unmodifiable(data);

  int get id => data['id'] as int;
  int get sequence => data['seq'] as int;
  int get senderId => data['sender_id'] as int;
  String get content => data['content'] as String;
}

class MessagePage {
  final DmConversation conversation;
  final List<DmMessage> items;
  final int? nextBeforeSequence;
  final int? nextAfterSequence;
  final bool hasMoreAfter;

  MessagePage.fromJson(JsonObject data)
      : conversation = DmConversation(data),
        items = List.unmodifiable(
          (data['items'] as List).cast<JsonObject>().map(DmMessage.new),
        ),
        nextBeforeSequence = data['next_before_seq'] as int?,
        nextAfterSequence = data['next_after_seq'] as int?,
        hasMoreAfter = data['has_more'] == true;
}

enum SystemCategory { announcement, moderation, reply }
