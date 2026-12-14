# treehole_flutter

树洞（匿名论坛）Flutter 客户端。后端为 NestJS，旧版客户端接口见 [API.md](docs/API.md)。新版用户接口以 NestJS 后端的 `src/user` 为准。

## 技术栈

| 层 | 选型 | 说明 |
|---|------|------|
| UI | Flutter 3.x / Dart | 纯 Flutter 单代码库（Android + iOS） |
| 状态管理 | 无第三方库 | `StatefulWidget` + `setState` 为主；跨组件通信用 `ValueNotifier` |
| 本地存储 | Hive | 键值数据库，多 Box 分域 |
| 安全存储 | FlutterSecureStorage | Android Keystore / iOS Keychain |
| HTTP | Dio | 由 `ApiClient` 统一处理请求、鉴权、错误和超时 |
| 实时通信 | Socket.IO (`socket_io_client`) | 接收服务端推送事件 |
| 验证码 | 阿里云无痕验证 2.0 | WebView 嵌入 JS SDK |
| 登录 | 手机号短信验证 | 验证后登录或设置昵称注册 |

## 目录结构

- 客户端仅支持 Android 和 iOS，原生工程分别位于 `android/` 和 `ios/`。
- `docs/` 收录接口文档、注册测试清单、发布记录和调试日志。
- `.github/check_ios_release.py` 用于检查 iOS 发布配置、签名和安装包。
- `test/` 按 `account`、`messages`、`post`、`storage`、`widgets` 分类。可用 `flutter test test/account` 单独运行账号测试。

```
lib/
├── main.dart              # 入口：初始化 Hive → 并行启动服务 → runApp
├── app.dart               # MaterialApp 根组件：主题、生命周期、路由
├── app_navigator.dart     # GlobalKey<NavigatorState>，供服务层触发导航
│
├── debug/messages/        # 仅 Debug 构建可用，设置 → 数据与调试 → 调试模式 → 消息模块测试
├── config/                # 常量配置
│   ├── local.dart         #   密钥 / SDK 配置（gitignore，不入仓库）
│   └── post_limits.dart   #   发帖限制（图片数、附件大小等）
│
├── api/                   # 后端接口
│   ├── core/              # 配置、Dio、异常和鉴权
│   ├── user/              # auth、phone、session、profile、device
│   ├── posts/             # 帖子、回复、举报与可见性
│   ├── messages/          # 私信和系统消息
│   ├── files/             # 文件上传和图片读取
│   └── versions/          # 版本列表和下载
├── models/                # 账号、帖子、文件、消息等数据结构
├── storage/               # Hive、安全存储和文件缓存
├── utils/                 # 无状态的时间解析等工具
├── services/              # 业务流程
│   ├── account/           # 会话、指纹、验证与头像
│   ├── files/             # 缩略图下载、解码与缓存
│   ├── messages/          # 私信、收件箱、增量同步与通知
│   ├── post/              # 帖子、预加载与审核提示
│   └── *.dart             # 实时连接、时区与页面通信
├── pages/                 # 页面，按功能模块划分子目录
│   ├── main_shell.dart    #   底部导航壳（IndexedStack 保活 4 个 tab）
│   ├── account/           #   注册、登录、验证码、设备绑定、用户资料
│   ├── square/            #   广场（信息流首页）
│   ├── post/              #   发帖 / 帖子详情
│   ├── search/            #   搜索
│   ├── messages/          #   消息通知
│   ├── favorites/         #   收藏
│   └── settings/          #   设置（主题、隐私、版本等）
├── theme/                 # 主题与样式常量
└── widgets/               # 通用组件放在本层
    ├── account/           # 账户卡片、设备卡片、头像
    ├── messages/          # 会话行、收件箱入口
    └── post/              # 帖子卡片与图片预览
```

## 分层规则

```
pages/ → services/ ┬→ api/ → api/core/
                   └→ storage/
```

- 页面通过业务方法处理交互，简单查询可直接调用领域 API。接口路径、请求字段和鉴权由 API 层维护。
- `services/` 处理多步骤流程、会话生命周期、缓存和实时通知。
- `models/` 定义传输与展示用的数据结构，可由 API、服务、存储与界面共用。
- `storage/` 封装本地数据读写。`StorageInitializer.init()` 打开共享的 Hive Box，再恢复隐藏记录。旧版主题模式与账号共用 `account`，评论草稿与评论共用 `comments`。
- 消息页使用 `DmService` 校验当前账号并协调 `MessageSyncService` 和 `MessageStorage`。`DmApi` 和 `SystemApi` 只发送绑定到该会话的 HTTP 请求。
- **theme/** 提供颜色和尺寸常量，被 pages 和 widgets 消费。

## 命名规范

### 文件

| 类型 | 规则 | 示例 |
|------|------|------|
| 通用组件 | `app_<name>.dart` | `app_app_bar.dart`、`app_toast.dart` |
| 领域组件 | `<domain>.dart` | `post_card.dart`、`device_card.dart` |
| 页面 | `<feature>_page.dart` | `square_page.dart`、`user_page.dart` |
| 模型 | `<entity>.model.dart` | `post.model.dart`、`session.model.dart` |
| 服务 | `<name>.service.dart` | `session.service.dart`、`phone_auth.service.dart` |
| 接口 | `<name>.api.dart` | `phone.api.dart`、`posts.api.dart` |
| 存储 | `<name>.storage.dart` | `account.storage.dart`、`draft.storage.dart` |
| 主题 | `<feature>_theme.dart` | `post_card_theme.dart` |

### 类与变量

- 类名 `PascalCase`：`PostCard`、`SessionService`、`LoginResult`
- 变量 `camelCase`，私有加 `_` 前缀：`_editing`、`_nameController`
- 常量类用私有构造：`class PostLimits { const PostLimits._(); }` + `static const` 字段
- JSON key 保持后端 `snake_case`，Dart 字段用 `camelCase`，在 `fromJson` 中转换
- API 结果优先使用模型或命名记录，例如 `Session`、`SmsSendResult`。
- Widget 数据类后缀 `Data`：`AccountCardData`、`DeviceCardData`

## 弹窗、提示与加载状态规范

信息提示统一为以下两类：

- **中部大弹窗**：重要说明、需要用户确认的操作，例如清除数据、解绑设备、退出登录。普通确认优先复用 `showAppConfirmDialog`（`lib/widgets/app_confirm_dialog.dart`）；确需自定义内容时沿用现有中部 Dialog 样式。
- **页面下半部小 Toast**：刷新、复制、保存、上传等普通反馈，例如“已刷新该帖子”。统一调用 `showAppToast`（`lib/widgets/app_toast.dart`）。头像上传进度、审核结果、成功和失败信息都使用这一类。

**加载信息不得混入页面文档流。** 加载、上传、审核等临时状态应通过浮层提示显示，不在页面的 Row、Column、ListView 等布局中新增提示文字、进度组件或占位间距，不让原有内容移动、增高或闪动。禁止恢复头像下方的“上传并审核中”等小字。

不要新增第三种信息提示样式，不使用系统 `ScaffoldMessenger.showSnackBar`。旧的 `showAppSnackBar` 和 `app_snackbar.dart` 已移除。底部操作菜单、图片预览和评论输入浮层属于交互面板，继续使用各自组件，不作为普通信息提示入口。

### 重要内容：中部确认弹窗

```dart
import 'package:treehole/widgets/app_confirm_dialog.dart';

final confirmed = await showAppConfirmDialog(
  context,
  title: '清除数据',
  message: '确认清除本机数据？',
  cancelText: '取消',
  confirmText: '确认清除',
);
if (!context.mounted || confirmed != true) return;
// 执行已确认的操作。
```

返回 `true` 表示确认，`false` 表示取消，`null` 表示关闭。此组件使用 App 主题及现有弹窗尺寸配置。

### 普通反馈：下半部小提示

```dart
import 'package:treehole/widgets/app_toast.dart';

showAppToast(context, message: '已刷新该帖子');

showAppToast(
  context,
  message: '头像已通过审核并更新',
  duration: const Duration(seconds: 3),
);
```

- 默认显示 1500 毫秒；可通过 `duration` 调整。
- 使用 OverlayEntry 浮层，不占用页面布局；IgnorePointer 保证提示本身不拦截点击。
- 同一 Overlay 同时只显示一条小提示，新提示替换旧提示。
- 返回一个可重复调用的关闭函数；旧提示的关闭函数不会误关新提示。
- 异步操作后显示提示前，必须检查页面或 context 是否仍然 mounted。

### 上传、审核等耗时操作

开始时显示小 Toast，结束时主动关闭，再显示结果。以下示例放在页面 State 中：

```dart
VoidCallback? _dismissProgress;
bool _uploading = false;

Future<void> runAvatarUpload(Future<void> Function() upload) async {
  if (_uploading) return;
  _uploading = true;
  final dismiss = showAppToast(
    context,
    message: '正在上传并审核…',
    duration: const Duration(seconds: 90),
  );
  _dismissProgress = dismiss;
  var message = '头像已通过审核并更新';
  try {
    await upload(); // 请求应有超时；业务失败也必须传回失败结果。
  } catch (_) {
    message = '头像上传失败，请稍后重试';
  } finally {
    dismiss();
    if (_dismissProgress == dismiss) _dismissProgress = null;
    _uploading = false;
  }
  if (!mounted) return;
  showAppToast(context, message: message);
}

@override
void dispose() {
  _dismissProgress?.call();
  super.dispose();
}
```

Toast 不阻止重复操作，业务层仍需使用忙碌标记避免重复提交。切换账号时也应关闭旧进度提示，并防止旧请求结果覆盖新账号。实际头像流程见 `lib/pages/account/user_page.dart`。

修改小提示行为后，可运行 `flutter test test/widgets/app_toast_test.dart`，验证下半部位置、页面布局不变、提示替换和关闭行为。
## 核心模式

### 模型类（Model）

```dart
class SomeResult {
  final String name;
  final DateTime? createdAt;

  const SomeResult({required this.name, this.createdAt});

  factory SomeResult.fromJson(Map<String, dynamic> json) {
    return SomeResult(
      name: json['name'] as String? ?? '',
      createdAt: ServerTime.parse(json['created_at']),
    );
  }
}
```

- 不可变：所有字段 `final`，构造 `const`
- 防御性解析：nullable cast + `??` 默认值
- 日期字段统一用 `ServerTime.parse()` 解析（**不要用** `DateTime.tryParse`）
- `fromJson` 是 `factory`，不是普通构造

### 接口调用

可以通过 `package:treehole/api/endpoints.dart` 一次导入所有领域接口，也可以单独导入 `api/user/phone.api.dart` 等文件。页面无需导入 Dio。

```dart
final result = await PhoneApi.sendSms(flowId: flowId, phone: phone);
if (result.sent) startCountdown(result.cooldownSeconds);
```

新增接口时，在对应领域文件里定义 Dart 方法。GET 使用 `ApiClient.get`，POST 使用 `ApiClient.post`。需要会话时传 `signed: true`，审核发布请求传 `publish: true`。从 `ApiException` 读取当前请求的错误，不共享全局错误字符串。可在 `test/support/api_mock.dart` 替换传输层测试请求与响应。

### 主题目录与命名

`lib/theme/` 下的目录和 `lib/pages/` 的业务名称保持一致。跨页面共用的布局、配色与底部导航放在 `common/`。

- 主题文件使用小写下划线，类名使用同名的大驼峰写法，如 `post/post_card_theme.dart` 对应 `PostCardTheme`。
- 组件参数使用具名 Record，按 `主题类.组件.属性` 取值。单个常量或编译期需要的值可直接放在主题类上。
- 全局颜色入口保留为 `common/app_colors.dart` 中的 `AppColors`。审核反馈文案维护在 `lib/services/post/moderation_feedback.dart`。

### 主题消费

```dart
// 颜色：从 ThemeExtension 取
final colors = Theme.of(context).extension<AppColors>()!;
final cardColor = colors.postCard.cardBg;

// 相关尺寸放在同一个具名 Record 中
final avatar = DmTheme.avatar;
final radius = avatar.size / 2;
final gap = avatar.gap;

// Dart 3.8 的常量表达式不能读取 Record 字段。
// 构造参数默认值和 const 组件使用独立常量。
const padding = EdgeInsets.all(AccountTheme.dialogPadding);
```

### 跨组件通信

不用 Provider/Riverpod/Bloc，用 Flutter 原生机制：

```dart
// 广播型：计数器 +1，监听方自动刷新
// services/account/account_display.dart
final ValueNotifier<int> accountDisplayEpoch = ValueNotifier<int>(0);
void notifyAccountDisplayChanged() => accountDisplayEpoch.value++;

// 消费方
ValueListenableBuilder<int>(
  valueListenable: accountDisplayEpoch,
  builder: (_, __, ___) => AccountWidget(),
)
```

### 导航

```dart
// 页面间跳转
Navigator.of(context).push(topDownRoute(TargetPage()));
Navigator.of(context).push(bottomUpRoute(TargetPage()));

// 服务层跳转（无 BuildContext）
appNavigatorKey.currentState?.push(topDownRoute(TargetPage()));
```

- `topDownRoute` — 从顶部滑入
- `bottomUpRoute` — 从底部滑入
- 定义在 `lib/pages/settings/settings_navigation.dart`

### 初始化顺序

```dart
// main.dart
WidgetsFlutterBinding.ensureInitialized();
await Hive.initFlutter();
final storage = StorageInitializer.init();
final timezone = TimezoneService.init();
await storage;
PostPreloadService.start();
await Future.wait([SessionService.instance.init(), timezone]);
runApp(TreeholeApp(key: appKey));
```

## 关键设计决策

### 为什么不用状态管理库？

项目规模适中，`setState` + `ValueNotifier` 已足够。避免引入 Provider/Riverpod 的学习成本和样板代码。跨组件通信场景少，`ValueNotifier` 足够覆盖。

### 会话和鉴权

登录和注册共用 `PhoneAuthService`，验证码通过后才决定是否需要昵称。新会话通过安全存储保存。升级时旧令牌无法换取新版会话，需要重新验证手机号。已保存的新账号可在切换时各自续期。

`ApiConfig` 支持通过 `--dart-define=API_ORIGIN=https://example.org` 和 `--dart-define=MEDIA_BASE=https://example.org/upload` 切换环境。使用不同后端时应隔离本地数据。HTTP 使用 Bearer，Socket.IO 仍在握手中传递会话。刷新时合并同一会话的并发请求，只在服务端明确返回 401 `SESSION_INVALID` 时重试原请求一次。网络错误不会触发写请求重放。

### 时间处理

- 服务端返回无时区字符串 → 按 UTC+8 解析为 UTC `DateTime`
- 展示时通过 `TimezoneService.convert()` 转到用户选定时区
- 所有 DTO 的 `fromJson` 在解析阶段完成转换，展示层直接读 `DateTime` 字段
- 格式化用 `TimezoneService.formatDateTime()`，紧凑格式 `26.1.5-14:30`

### 安全存储分层

| 数据类型 | 存储位置 | 封装 |
|---------|---------|------|
| 安装 ID、各账号的会话与长期凭证 | FlutterSecureStorage | `CredentialStorage` |
| 帖子、评论、草稿与缩略图 | Hive 和文件 | `PostStorage`、`DraftStorage`、`ImageStorage` |
| 账号、偏好、搜索历史与版本 | Hive | `AccountStorage`、`SettingsStorage`、`SearchStorage`、`VersionStorage` |
| 消息缓存 | 按用户 ID 隔离的加密 Hive | `MessageStorage` |

### 设备绑定模型

`DeviceApi.bindings` 查询绑定历史，`DeviceApi.sessions` 查询有效会话，`DeviceApi.accounts` 查询本设备上的账户。解绑立即撤销目标设备的会话。换手机号需要分别验证原号码和新号码，完成后需重新登录。

### 触觉反馈

交互时统一使用触觉反馈：
- 选择/确认：`HapticFeedback.lightImpact()`
- 破坏性操作：`HapticFeedback.mediumImpact()`

## 测试

```bash
flutter test          # 运行所有测试
dart analyze          # 静态分析（CI 必须通过）
```


## 举报与自动隐藏

帖子菜单可举报；回复长按提供复制、举报、收藏（占位）。同一内容由三个不同登录账号举报后自动隐藏，重复举报不计数。App 消费隐藏标记清理缓存。数据库迁移与部署步骤见仓库外的 `../scripts/deploy/REPORTS_DEPLOY.md`。

## 消息缓存与私信审核

消息列表和已加载历史按账号加密缓存，联网时增量同步。私信发送须通过审核，连续三条明确拒绝后关闭该账号发送能力；审核服务异常不计违规。数据库、审核配置与启用步骤见 `../scripts/deploy/MESSAGE_CACHE_MODERATION_DEPLOY.md`。

### 统一内容安全

违规历史和账号封禁统一由后端内容安全模块管理。App 图片上传携带会话请求头；审核失败与账号封禁沿用底部小提示。处罚与数据库更名迁移见 `../scripts/deploy/CONTENT_SAFETY_DEPLOY.md`。本说明替代之前私信三次永久禁发规则。

消息页左侧铃铛直接打开 Android/iOS 系统通知设置，空心/实心对勾状态取自操作系统权限。`app_settings: 7.0.0` 兼容当前 iOS CocoaPods 工程。

铃铛样式在 [lib/theme/messages/messages_theme.dart](lib/theme/messages/messages_theme.dart) 中统一调整：

- notificationBellOffsetX / notificationBellOffsetY：水平和垂直偏移，正数向右 / 向下，负数向左 / 向上。图标与点击区域一起移动，请保持按钮在顶栏内。
- light / dark 中的 notificationBellOffColor、notificationBellOnColor、notificationCheckColor：浅色 / 深色主题下未开启、已开启、对勾的颜色。
- notification.bellSize / notification.checkSize：铃铛和对勾大小，单位为逻辑像素。

补齐消息写入锁表与权限的手动 SQL 见 `../scripts/deploy/MESSAGE_PUBLISH_LOCK_FIX.md`。

首次启动后，未开启系统通知时显示一次“开启消息通知”确认弹窗；确认后请求系统授权。显示前在 Hive 的 dm_notification_preferences 中保存 startup_prompt_seen 标记，因此取消、关闭或拒绝授权后，后续启动也不再提醒；已有权限或以前已请求过授权的用户跳过提示。标记按本机安装保存，与账号无关，卸载或清除应用数据后会重置。

消息页排版、会话摘要与后端启用步骤见 `../scripts/deploy/MESSAGE_LIST_LAYOUT_DEPLOY.md`。消息页顶栏、快捷入口和共用未读角标在 `MessagesTheme` 中调整。会话行使用 `DmTheme.conversation`、`DmTheme.avatar` 和 `DmTheme.summary`，分隔线缩进随头像位置自动计算。
