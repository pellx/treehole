# Treehole SDK for Flutter

把本仓库作为 Flutter 项目可访问的依赖，并在 Flutter 项目的 `pubspec.yaml` 中加入以下配置。调整路径，使它指向本仓库里的 `sdk/flutter`。

```yaml
dependencies:
  treehole_sdk:
    path: ../treehole-nest/sdk/flutter
```

执行 `flutter pub get`。初始化客户端时保留完整 API 前缀，例如 `/node/`。`sessionProvider` 每次读取当前会话，可以直接对接 App 已有的登录和存储逻辑。App 持有客户端，并在销毁时调用 `close()`。

Flutter 项目也可以从 GitHub 引用此目录。

```yaml
dependencies:
  treehole_sdk:
    git:
      url: https://github.com/pellx/treehole_backend_nestjs.git
      ref: master
      path: sdk/flutter
```

```dart
import 'package:treehole_sdk/treehole_sdk.dart';

TreeholeClient createApi(Future<TreeholeSession?> Function() readSession) {
  return TreeholeClient(
    baseUri: Uri.parse('https://api.example.com/node/'),
    sessionProvider: readSession,
  );
}

Future<void> loadPosts(TreeholeClient api) async {
  final page = await api.listPosts(search: '资料');
  final next = page.nextOffset;
  if (next != null) {
    final more = await api.listPosts(search: '资料', offset: next);
    // 把 more.items 合并到同一个搜索列表。
  }
}

Future<TreeholePost> publishWithImage(TreeholeClient api, List<int> bytes) async {
  final upload = await api.upload(
    bytes: bytes,
    filename: 'photo.jpg',
    kind: UploadKind.image,
  );
  return api.publishPost(title: '分享一张照片', uploads: [upload]);
}

Future<DmMessage> sendDraft(
  TreeholeClient api,
  DmConversation conversation,
  String draftId,
  String content,
) {
  return api.sendMessage(
    conversation.id,
    clientMessageId: draftId,
    content: content,
  );
}
```

## 页面和错误处理

- **帖子列表**使用 `PostPage.nextOffset` 判断下一页。切换关键字、分类、作者或日期时，从第一页重新请求。发帖后可以用返回的 ID 拉取详情，搜索结果会在后台索引同步后出现。发帖遇到网络超时时，先确认是否写入，再决定是否重发。
- **私信**根据 `canRespond` 显示接受与拒绝操作，根据 `canSend` 启用输入框。首次发送前用 `TreeholeClient.newRequestId()` 生成并保存草稿 ID。同一草稿重试时带上原 ID 和原正文。会话向前翻页用 `nextBefore`，它会携带置顶位。断线补拉用 `nextAfterId` 或 `nextAfterSequence`。现有 Socket.IO 连接收到变更事件后，可以调用 SDK 刷新 HTTP 数据。
- **错误**通过 `TreeholeApiException.statusCode`、`code` 和 `messages` 读取服务器反馈。401 时走 App 的会话恢复流程，429 时稍后重试，503 时保留草稿。封禁信息可从 `permanent` 和 `bannedUntil` 读取。传输错误和超时由 Dart HTTP 层抛出，SDK 不自动重发写请求。

可在该目录执行 `dart pub get`、`dart analyze` 和 `dart test`。

## 统一手机号认证

SDK 0.3.1 使用统一的手机号入口。页面打开时先通过现有阿里云组件完成人机验证，将回调原样传给 `startPhoneAuth()`。拿到 `flow.id` 后再收集手机号和发送验证码。

```dart
final flow = await api.startPhoneAuth(initialCaptchaToken);
final sms = await api.sendPhoneAuthCode(flow.id, phone);
// sms.sent 为 false 时显示 cooldownSeconds，等待后重新发送。
final next = await api.verifyPhoneAuthCode(
  flowId: flow.id,
  code: enteredSmsCode,
  fingerprint: fingerprint.toJson(),
  device: savedDeviceCredential,
  savedAccount: locallySavedAccount,
);
```

实际页面应在短信提交按钮触发后调用 `verifyPhoneAuthCode()`，按 `next.status` 处理。

- `authenticated` 已登录。持久化 `next.session` 中的会话、账号令牌与设备凭据。
- `captchaRequired` 打开新的阿里云人机验证，调用 `finishPhoneAuthLogin(flow.id, captchaVerification: token, device: savedDeviceCredential)`。如果 `deviceProofRequired` 为 true，带回本次提交的设备凭据。通过后保存返回的会话与设备凭据。
- `registrationRequired` 显示昵称输入，调用 `finishPhoneAuthRegistration(flow.id, displayName: name)`。仅当 `canBind` 为 true 时，才显示「绑定已有账号」，使用本次提供的本地账号凭据调用 `finishPhoneAuthBinding()`。若 `bindingCaptchaRequired` 为 true，先完成新的人机验证，再带上 `captchaVerification`。

短信发送后更换手机号时，从新的 `startPhoneAuth()` 开始。收到 `PHONE_AUTH_FLOW_EXPIRED` 时也从头验证。会话过期时调用 `createPhoneAuthSession()`，提交当前设备信息。若返回 `CAPTCHA_REQUIRED`，补做人机验证，再带上新的 `captchaVerification` 调一次。会话仍然有效时继续使用原有校验接口。

Android 的手机号认证风控使用品牌、型号、主板、硬件、受支持的 CPU ABI 等字段，排除系统上报的总内存和总存储。iOS 使用 `utsname.machine`。App 更新或系统升级后，从原有安全存储读取 `deviceId` 和 `secret`。有本机凭据时，在 `verifyPhoneAuthCode` 和随后的 `finishPhoneAuthLogin` 中传入同一份凭据，以便服务端沿用设备记录。

认领旧账号时，服务端先验证本机保存的旧账号凭据，再比对设备参数决定是否需要额外的人机验证。旧版 App 未保存 `deviceId` 时，仍可提交旧账号令牌和设备密钥来认领。

设备列表 `POST /user/devices2user` 可用 `total_storage_bytes` 和 `physical_ram_bytes` 展示 iOS 设备上报的总存储与物理内存。两个字段都是字节，缺少记录时为 `null`。

上线顺序和旧版兼容开关见 [后端认证说明](../../README.md#统一手机号认证)。

## iOS 机型哈希与注册激活

新版 App 使用 SDK 0.4.0 的 [短信认证 v2](#短信认证-v2)。

SDK 0.2.0 的 `TreeholeClient.iosModelHash` 只接受 `utsname.machine`。相同机型可得到相同哈希。登录、会话、建绑使用注册返回的设备凭据校验具体设备。

1. 注册仍发送当前采集的 `device_finger_print`。使用 `registerWithCaptcha` 或 `registerWithSms`，成功后把返回的 `userToken`、`device.secret` 和 `device.deviceId` 保存到现有安全存储。对 `registerV2`，继续持久化同一个 `registrationRequestId`，需要时调用 `recoverRegistration`。
2. 在首次激活或用户点击重试时，用已保存的凭据调用 `activateIosRegistration`。只有服务端确认未绑设备时，SDK 才补建绑定再申请 session。保存返回的 `session` 和 `device`，随后清除待激活状态。旧注册结果里没有 `device_id` 时可传空，后端会在该账号的主设备和活绑定范围内核验证明。
3. 后续申请 session 使用 `createIosSession`，令牌或短信登录可用 `loginIosWithToken`、`loginIosWithSms`，并保存返回的新设备 secret。新版 iOS 登录需要现有设备凭据。凭据缺失时由 App 进入账号找回流程；相同机型的哈希不能恢复设备身份。Android 继续使用原有流程。

```dart
final registration = TreeholeRegistration(
  userToken: savedUserToken,
  device: TreeholeDeviceCredential(
    deviceId: savedDeviceId,
    secret: savedDeviceSecret,
  ),
);

final activated = await api.activateIosRegistration(
  registration,
  machine: iosInfo.utsname.machine,
);
// 保存 activated.session 和 activated.device，再清掉待激活状态。
```

部署需先回填数据库，再上线支持 `fingerprint_version: 2` 的后端，最后发布 Flutter App。 [后端认证接口说明](../../README.md#统一手机号认证)

## 短信认证 v2

1. 每次 App 安装生成并保存一个 UUID v4，可用 `TreeholeClient.newRequestId()`。完成人机验证后调 `startPhoneAuthV2()`，然后调用 `sendPhoneAuthV2Code()` 和 `verifyPhoneAuthV2Code()`。
2. 若返回 `authenticated`，安全保存返回的 `TreeholePhoneSession`。若返回 `registration_required`，用 `registerPhoneAuthV2()` 注册，或在 `canBind` 为 true 时用原会话或旧设备凭据调用 `claimPhoneAuthV2()`。认领会保留原 `user_id`。
3. 按账号安全保存会话和续期令牌。用 `sessionProvider` 返回当前账号的 Session。用户使用 App 时若 Session 临近到期或已过期，调用 `refreshPhoneSession()`，在一次存储操作里替换新 Session 和新续期令牌，再用新会话重连 Socket.IO。每次成功续签后，续期令牌重新有效 30 天。重复提交已轮换的令牌会撤销该登录。刷新请求结果不确定时，引导用户重新验证手机号。
4. 用 `listPhoneSessions()` 查看新版登录设备，使用 `revokePhoneSession()` 或 `revokeAllPhoneSessions()` 退出。换绑手机号从 `startPhoneChange()` 开始，先验证旧号，取得返回的 `nextFlow` 后，再发送并验证新号短信。

旧 App 的接口在升级期间继续提供兼容。v2 普通登录无需上传设备指纹、`user_token` 或 `device_secret`。
