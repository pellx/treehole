import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'models.dart';

typedef SessionProvider = Future<TreeholeSession?> Function();

class TreeholeClient {
  final Uri baseUri;
  final SessionProvider? sessionProvider;
  final Duration timeout;
  final http.Client _http;
  final bool _ownsClient;
  final Map<String, Future<TreeholePhoneSession>> _refreshes = {};

  TreeholeClient({
    required this.baseUri,
    this.sessionProvider,
    this.timeout = const Duration(seconds: 25),
    http.Client? httpClient,
  })  : _http = httpClient ?? http.Client(),
        _ownsClient = httpClient == null {
    if (!(baseUri.scheme == 'http' || baseUri.scheme == 'https') ||
        baseUri.host.isEmpty ||
        baseUri.hasQuery ||
        baseUri.hasFragment ||
        baseUri.userInfo.isNotEmpty) {
      throw ArgumentError('Use an HTTP(S) API base URL with its prefix.');
    }
  }

  void close() {
    if (_ownsClient) _http.close();
  }

  /// Identifies the hardware model. Never use this value as a device credential.
  static String? iosModelHash(String? machine) {
    final model = machine?.replaceAll(RegExp(r'^ +| +$'), '');
    if (model == null || model.isEmpty) return null;
    return sha256.convert(utf8.encode(model)).toString();
  }

  Future<bool> checkIosDevice({
    required String? userToken,
    required TreeholeDeviceCredential? device,
  }) async {
    if (userToken == null || userToken.isEmpty || device == null) return false;
    final data = await _object('POST', 'user/check', body: {
      'fingerprint_version': 2,
      'user_token': userToken,
      if (device.deviceId != null) 'device_id': device.deviceId,
      'device_secret': device.secret,
    });
    return data['registered'] as bool;
  }

  Future<TreeholeRegistration> registerWithCaptcha({
    required String displayName,
    required JsonObject fingerprint,
    required String registrationRequestId,
    required String challengeId,
    required int nonce,
    String? captchaTicket,
    String? captchaVerification,
  }) async {
    if ((captchaTicket == null) == (captchaVerification == null)) {
      throw ArgumentError('Supply exactly one captcha credential.');
    }
    return TreeholeRegistration.fromJson(
        await _object('POST', 'user/registerV2', body: {
      'user_display_id': displayName,
      'device_finger_print': fingerprint,
      'registration_request_id': registrationRequestId,
      'verification_pow': {'challenge_id': challengeId, 'nonce': nonce},
      if (captchaTicket != null) 'verification_captcha_ticket': captchaTicket,
      if (captchaVerification != null)
        'verification_captcha': captchaVerification,
    }));
  }

  Future<TreeholeRegistration> recoverRegistration(String requestId) async =>
      TreeholeRegistration.fromJson(await _object(
          'GET', 'user/registerV2/result',
          query: {'registration_request_id': requestId}));

  Future<TreeholeRegistration> registerWithSms({
    required String displayName,
    required String phone,
    required String code,
    required JsonObject fingerprint,
  }) async =>
      TreeholeRegistration.fromJson(
          await _object('POST', 'user/sms/register', body: {
        'user_display_id': displayName,
        'phone': phone,
        'code': code,
        'device_finger_print': fingerprint,
      }));

  Future<TreeholeDeviceSession> createIosSession({
    required String userToken,
    required TreeholeDeviceCredential device,
    String? machine,
  }) async =>
      TreeholeDeviceSession.fromJson(
          await _object('POST', 'user/session/create', body: {
            'user_token': userToken,
            ..._iosProof(device, machine),
          }),
          userToken: userToken,
          original: device);

  Future<TreeholeDeviceCredential> bindIosDevice({
    required String userToken,
    required TreeholeDeviceCredential device,
    String? machine,
  }) async {
    final data = await _object('POST', 'user/binding/create', body: {
      'user_token': userToken,
      ..._iosProof(device, machine),
    });
    return TreeholeDeviceCredential(
        deviceId: data['device_id'] as int, secret: device.secret);
  }

  Future<TreeholeDeviceSession> activateIosRegistration(
    TreeholeRegistration registration, {
    String? machine,
  }) async {
    final token = registration.userToken;
    try {
      return await createIosSession(
          userToken: token, device: registration.device, machine: machine);
    } on TreeholeApiException catch (error) {
      if (!error.messages.contains('DEVICE_NOT_BOUND')) rethrow;
    }
    final bound = await bindIosDevice(
        userToken: token, device: registration.device, machine: machine);
    return createIosSession(userToken: token, device: bound, machine: machine);
  }

  Future<TreeholeDeviceCredential> loginIosWithToken({
    required String userToken,
    required TreeholeDeviceCredential device,
    String? machine,
  }) async =>
      TreeholeDeviceCredential.fromJson(
          await _object('POST', 'user/login', body: {
        'user_token': userToken,
        ..._iosProof(device, machine),
      }));

  Future<TreeholeDeviceSession> loginIosWithSms({
    required String phone,
    required String code,
    required TreeholeDeviceCredential device,
    String? machine,
  }) async {
    final data = await _object('POST', 'user/sms/login', body: {
      'phone': phone,
      'code': code,
      ..._iosProof(device, machine),
    });
    return TreeholeDeviceSession.fromJson(data,
        userToken: data['user_token'] as String, original: device);
  }

  JsonObject _iosProof(TreeholeDeviceCredential device, String? machine) {
    final modelHash = iosModelHash(machine);
    return {
      'fingerprint_version': 2,
      if (modelHash != null) 'fingerprint_hash': modelHash,
      if (device.deviceId != null) 'device_id': device.deviceId,
      'device_secret': device.secret,
    };
  }

  Future<PhoneAuthFlow> startPhoneAuth(String captchaVerification) async =>
      PhoneAuthFlow.fromJson(await _object('POST', 'user/phone-auth/start',
          body: {'captcha_verify_param': captchaVerification}));

  Future<PhoneAuthSms> sendPhoneAuthCode(String flowId, String phone) async =>
      PhoneAuthSms.fromJson(await _object('POST', 'user/phone-auth/send',
          body: {'flow_id': flowId, 'phone': phone}));

  Future<PhoneAuthResult> verifyPhoneAuthCode({
    required String flowId,
    required String code,
    required JsonObject fingerprint,
    TreeholeDeviceCredential? device,
    TreeholeRegistration? savedAccount,
  }) async =>
      PhoneAuthResult.fromJson(
          await _object('POST', 'user/phone-auth/verify', body: {
        'flow_id': flowId,
        'code': code,
        'device_finger_print': fingerprint,
        if (device != null) 'device': _phoneProof(device),
        if (savedAccount != null)
          'saved_account': _savedAccountProof(savedAccount),
      }));

  Future<TreeholeDeviceSession> finishPhoneAuthLogin(
    String flowId, {
    required String captchaVerification,
    TreeholeDeviceCredential? device,
  }) =>
      _completePhoneAuth(flowId, 'login', {
        'captcha_verify_param': captchaVerification,
        if (device != null) 'device': _phoneProof(device),
      });

  Future<TreeholeDeviceSession> finishPhoneAuthRegistration(
    String flowId, {
    required String displayName,
  }) =>
      _completePhoneAuth(flowId, 'register', {'user_display_id': displayName});

  Future<TreeholeDeviceSession> finishPhoneAuthBinding(
    String flowId, {
    required TreeholeRegistration savedAccount,
    String? captchaVerification,
  }) =>
      _completePhoneAuth(flowId, 'bind', {
        'saved_account': _savedAccountProof(savedAccount),
        if (captchaVerification != null)
          'captcha_verify_param': captchaVerification,
      });

  Future<TreeholeDeviceSession> createPhoneAuthSession({
    required String userToken,
    required TreeholeDeviceCredential device,
    required JsonObject fingerprint,
    String? captchaVerification,
  }) async =>
      TreeholeDeviceSession.fromJson(
        await _object('POST', 'user/session/create', body: {
          'user_token': userToken,
          'fingerprint_version': 2,
          ..._phoneProof(device),
          'device_finger_print': fingerprint,
          if (captchaVerification != null)
            'captcha_verify_param': captchaVerification,
        }),
        userToken: userToken,
        original: device,
      );

  Future<PhoneAuthSms> sendPhoneBindingCode(String phone) async =>
      PhoneAuthSms.fromJson(await _object('POST', 'user/phone-auth/bind/send',
          authenticated: true, body: {'phone': phone}));

  Future<void> bindPhoneNumber(
      {required String phone, required String code}) async {
    await _object('POST', 'user/sms/bind',
        authenticated: true, body: {'phone': phone, 'code': code});
  }

  Future<PhoneAuthFlow> startPhoneAuthV2({
    required String installationId,
    required String captchaVerification,
    String? deviceName,
  }) async =>
      PhoneAuthFlow.fromJson(await _object('POST', 'user/phone-auth/v2/start',
          body: {
            'installation_id': installationId,
            'captcha_verify_param': captchaVerification,
            if (deviceName != null) 'device_name': deviceName,
          }));

  Future<PhoneAuthSms> sendPhoneAuthV2Code(String flowId, String phone) async =>
      PhoneAuthSms.fromJson(await _object('POST', 'user/phone-auth/v2/send',
          body: {'flow_id': flowId, 'phone': phone}));

  Future<TreeholePhoneAuthV2Result> verifyPhoneAuthV2Code(
    String flowId,
    String code, {
    TreeholeSession? legacySession,
    TreeholeRegistration? savedAccount,
  }) async =>
      TreeholePhoneAuthV2Result.fromJson(
          await _object('POST', 'user/phone-auth/v2/verify', body: {
        'flow_id': flowId,
        'code': code,
        ..._legacyAccountProof(legacySession, savedAccount),
      }));

  Future<TreeholePhoneSession> registerPhoneAuthV2(
          String flowId, String displayName) async =>
      TreeholePhoneSession.fromJson(
          await _object('POST', 'user/phone-auth/v2/complete', body: {
        'flow_id': flowId,
        'action': 'register',
        'user_display_id': displayName,
      }));

  Future<TreeholePhoneSession> claimPhoneAuthV2(
    String flowId, {
    TreeholeSession? legacySession,
    TreeholeRegistration? savedAccount,
  }) async {
    if (legacySession == null && savedAccount == null) {
      throw ArgumentError('Provide the existing account session or device proof.');
    }
    return TreeholePhoneSession.fromJson(
        await _object('POST', 'user/phone-auth/v2/complete', body: {
      'flow_id': flowId,
      'action': 'bind',
      ..._legacyAccountProof(legacySession, savedAccount),
    }));
  }

  Future<TreeholePhoneSession> refreshPhoneSession(String refreshToken) =>
      _refreshes.putIfAbsent(refreshToken, () async {
        try {
          return TreeholePhoneSession.fromJson(
              await _object('POST', 'user/phone-auth/v2/refresh',
                  body: {'refresh_token': refreshToken}));
        } finally {
          _refreshes.remove(refreshToken);
        }
      });

  Future<List<JsonObject>> listPhoneSessions({TreeholeSession? session}) async {
    final data = await _object('GET', 'user/phone-auth/v2/devices',
        authenticated: true, sessionOverride: session);
    return (data['devices'] as List).cast<JsonObject>();
  }

  Future<void> revokePhoneSession(int id, {TreeholeSession? session}) async {
    await _object('POST', 'user/phone-auth/v2/devices/revoke',
        authenticated: true, sessionOverride: session, body: {'id': id});
  }

  Future<void> revokeAllPhoneSessions({TreeholeSession? session}) async {
    await _object('POST', 'user/phone-auth/v2/devices/revoke-all',
        authenticated: true, sessionOverride: session);
  }

  Future<PhoneAuthFlow> startPhoneChange(String captchaVerification, {TreeholeSession? session}) async =>
      PhoneAuthFlow.fromJson(await _object(
          'POST', 'user/phone-auth/v2/phone/change/start',
          authenticated: true, sessionOverride: session,
          body: {'captcha_verify_param': captchaVerification}));

  JsonObject _legacyAccountProof(
          TreeholeSession? session, TreeholeRegistration? saved) =>
      {
        if (session != null)
          'legacy_session': {
            'session_id': session.id,
            'session_secret': session.secret,
          },
        if (saved != null) 'saved_account': _savedAccountProof(saved),
      };

  Future<TreeholeDeviceSession> _completePhoneAuth(
    String flowId,
    String action,
    JsonObject fields,
  ) async {
    final data = await _object('POST', 'user/phone-auth/complete', body: {
      'flow_id': flowId,
      'action': action,
      ...fields,
    });
    return TreeholeDeviceSession.fromAuthentication(data);
  }

  JsonObject _phoneProof(TreeholeDeviceCredential device) => {
        if (device.deviceId != null) 'device_id': device.deviceId,
        'device_secret': device.secret,
      };

  JsonObject _savedAccountProof(TreeholeRegistration saved) =>
      {'user_token': saved.userToken, ..._phoneProof(saved.device)};

  static String newRequestId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = bytes[6] & 0x0f | 0x40;
    bytes[8] = bytes[8] & 0x3f | 0x80;
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20)
    ].join('-');
  }

  Future<PostPage> listPosts({
    int offset = 0,
    int limit = 30,
    String? search,
    String? author,
    String? category,
    DateTime? dateStart,
    DateTime? dateEnd,
  }) async =>
      PostPage.fromJson(await _object('GET', 'posts/idListv2', query: {
        'offset': offset,
        'limit': limit,
        'search': search,
        'author': author,
        'category': category,
        'dateStart': dateStart?.toUtc().toIso8601String(),
        'dateEnd': dateEnd?.toUtc().toIso8601String(),
      }));

  Future<TreeholePost?> getPost(int id) async {
    final data = await _json('GET', 'posts/v2/$id');
    return data == null ? null : TreeholePost(data as JsonObject);
  }

  Future<PostUpload> upload({
    required List<int> bytes,
    required String filename,
    required UploadKind kind,
    String? requestId,
  }) async {
    final session = await _requireSession();
    final request = http.MultipartRequest(
        'POST', _uri('file-processor/upload', {}))
      ..headers.addAll(_headers(session, requestId))
      ..fields['type'] = kind.name
      ..files
          .add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final data = await _send(request) as JsonObject;
    return PostUpload(
        kind: kind,
        filename: data['filename'] as String,
        originalName: data['originalName'] as String);
  }

  Future<TreeholePost> publishPost({
    required String title,
    String? content,
    String? category,
    bool anonymous = false,
    Iterable<PostUpload> uploads = const [],
    String? requestId,
  }) async =>
      TreeholePost(await _object('POST', 'posts/v2',
          authenticated: true,
          sessionInBody: true,
          requestId: requestId,
          body: {
            'title': title,
            if (content != null) 'content': content,
            if (category != null) 'category': category,
            'is_anonymous': anonymous,
            'uploaded': uploads.map((upload) => upload.toJson()).toList(),
          }));

  Future<JsonObject> publishReply(
    int postId, {
    required String content,
    bool anonymous = false,
    String? requestId,
  }) =>
      _object('POST', 'posts/v2/comment',
          authenticated: true,
          sessionInBody: true,
          requestId: requestId,
          body: {
            'postId': postId,
            'content': content,
            'is_anonymous': anonymous
          });

  Future<ConversationPage> listConversations({
    ConversationCursor? before,
    int? afterId,
  }) async {
    if (before != null && afterId != null) {
      throw ArgumentError('Choose before or afterId.');
    }
    return ConversationPage.fromJson(await _dm('GET', 'conversations', query: {
      'before_id': before?.id,
      if (before != null) 'before_pinned': before.pinned ? 1 : 0,
      'after_id': afterId,
    }));
  }

  Future<DmConversation> requestConversation({required int peerUserId}) async =>
      _conversation(await _dm('POST', 'conversations',
          body: {'peer_user_id': peerUserId}));

  Future<DmConversation> requestConversationFromPost(int postId) async =>
      _conversation(await _dm('POST', 'conversations/from-post',
          body: {'post_id': postId}));

  Future<DmConversation> acceptConversation(int id) async =>
      _conversation(await _dm('POST', 'conversations/$id/accept'));

  Future<DmConversation> rejectConversation(int id) async =>
      _conversation(await _dm('POST', 'conversations/$id/reject'));

  Future<MessagePage> listMessages(int id,
      {int? beforeSequence, int? afterSequence}) async {
    if (beforeSequence != null && afterSequence != null) {
      throw ArgumentError('Choose beforeSequence or afterSequence.');
    }
    return MessagePage.fromJson(
        await _dm('GET', 'conversations/$id/messages', query: {
      'before_seq': beforeSequence,
      'after_seq': afterSequence,
    }));
  }

  Future<DmMessage> sendMessage(
    int id, {
    required String clientMessageId,
    required String content,
  }) async =>
      DmMessage(await _dm('POST', 'conversations/$id/messages',
          body: {'client_message_id': clientMessageId, 'content': content}));

  Future<void> markConversationRead(int id, int lastReadSequence) async {
    await _dm('POST', 'conversations/$id/read',
        body: {'last_read_seq': lastReadSequence});
  }

  Future<void> markAllRead() async {
    await _dm('POST', 'read-all');
  }

  Future<JsonObject> unreadCounts() => _dm('GET', 'unread');

  Future<JsonObject> updateConversationPreferences(
    int id, {
    bool? pinned,
    bool? muted,
    bool? blocked,
  }) =>
      _dm('POST', 'conversations/$id/preferences', body: {
        if (pinned != null) 'pinned': pinned,
        if (muted != null) 'muted': muted,
        if (blocked != null) 'blocked': blocked,
      });

  Future<JsonObject> syncConversationState(Map<int, String> known) =>
      _dm('POST', 'conversations/state', body: {'known': _known(known)});

  Future<JsonObject> listSystemMessages(
    SystemCategory category, {
    int? beforeId,
    int? afterId,
    DateTime? afterTime,
  }) =>
      _object('GET', 'messages/system', authenticated: true, query: {
        'category': category.name,
        'before_id': beforeId,
        'after_id': afterId,
        'after_time': afterTime?.toUtc().toIso8601String(),
      });

  Future<JsonObject> systemSummary() =>
      _object('GET', 'messages/system/summary', authenticated: true);

  Future<JsonObject> syncSystemState(
          SystemCategory category, Map<int, String> known) =>
      _object('POST', 'messages/system/state', authenticated: true, body: {
        'category': category.name,
        'known': _known(known),
      });

  Future<void> markSystemMessageRead(int id) async {
    await _object('POST', 'messages/system/$id/read', authenticated: true);
  }

  List<JsonObject> _known(Map<int, String> known) => known.entries
      .map((item) => <String, dynamic>{'id': item.key, 'hash': item.value})
      .toList();

  DmConversation _conversation(JsonObject result) =>
      DmConversation(result['conversation'] as JsonObject);

  Future<JsonObject> _dm(
    String method,
    String path, {
    Map<String, Object?> query = const {},
    JsonObject? body,
  }) =>
      _object(method, 'messages/dm/$path',
          query: query, body: body, authenticated: true);

  Future<JsonObject> _object(
    String method,
    String path, {
    Map<String, Object?> query = const {},
    JsonObject? body,
    bool authenticated = false,
    bool sessionInBody = false,
    TreeholeSession? sessionOverride,
    String? requestId,
  }) async =>
      await _json(method, path,
          query: query,
          body: body,
          authenticated: authenticated,
          sessionInBody: sessionInBody,
          sessionOverride: sessionOverride,
          requestId: requestId) as JsonObject;

  Future<Object?> _json(
    String method,
    String path, {
    Map<String, Object?> query = const {},
    JsonObject? body,
    bool authenticated = false,
    bool sessionInBody = false,
    TreeholeSession? sessionOverride,
    String? requestId,
  }) async {
    final session = sessionOverride ?? (authenticated ? await _requireSession() : null);
    final request = http.Request(method, _uri(path, query))
      ..headers.addAll(_headers(session, requestId));
    if (body != null || method == 'POST') {
      request.headers['content-type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode({
        ...?body,
        if (sessionInBody && session != null) ...{
          'session_id': session.id,
          'session_secret': session.secret,
        },
      }));
    }
    return _send(request);
  }

  Future<TreeholeSession> _requireSession() async {
    final session = await sessionProvider?.call();
    if (session == null) {
      throw TreeholeApiException(
          401, {'message': 'MISSING_SESSION', 'code': 'MISSING_SESSION'});
    }
    return session;
  }

  Map<String, String> _headers(TreeholeSession? session, String? requestId) => {
        'accept': 'application/json',
        if (session != null) ...{
          'x-session-id': session.id.toString(),
          'x-session-secret': session.secret
        },
        if (requestId != null) 'x-publish-id': requestId,
      };

  Uri _uri(String route, Map<String, Object?> values) {
    final path = [
      ...baseUri.pathSegments.where((segment) => segment.isNotEmpty),
      ...route.split('/')
    ];
    final query = <String, String>{
      for (final entry in values.entries)
        if (entry.value != null) entry.key: entry.value.toString(),
    };
    return baseUri.replace(
        pathSegments: path, queryParameters: query.isEmpty ? null : query);
  }

  Future<Object?> _send(http.BaseRequest request) async {
    request.followRedirects = false;
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
    final ok = response.statusCode >= 200 && response.statusCode < 300;
    Object? data;
    if (response.bodyBytes.isNotEmpty) {
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        if (ok) rethrow;
      }
    }
    if (!ok) {
      throw TreeholeApiException(
          response.statusCode, data is JsonObject ? data : {});
    }
    return data;
  }
}
