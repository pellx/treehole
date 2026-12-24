# treehole-nest

Base URL: `http://<host>:7300/node`（`GLOBAL_PREFIX` 默认 `node`，端口默认 `7300`）

除文件上传外，请求/响应均为 `Content-Type: application/json`。  
受保护接口（标注 🔒）需在 body 或 header 携带 session：`session_id` / `session_secret`（或 `x-session-id` / `x-session-secret`）。

> 1.2.0 新增的私信、系统消息、举报、头像接口的 DTO **没有** `session_id` / `session_secret` 字段，必须用 header；放进 body 会被 `forbidNonWhitelisted` 判为 400。v2 发布接口（`/posts/v2`、`/posts/v2/comment`）相反，body 也必须带这两个字段。详见各章「鉴权」。

---

## 最近更新

### 2026-09（1.2.0）

- **新增私信 API**（[私信 API](#私信-api)）
  - 会话列表 / 历史 / 发送、已读游标、置顶 / 免打扰 / 拉黑、未读汇总、全量已读、增量状态核对
  - 发送使用客户端 UUID `client_message_id` 幂等；文本先过审核，未通过不写私信、不投递（会写一条审核系统消息）
- **新增系统消息 API**（[系统消息 API](#系统消息-api)）
  - `announcement` / `moderation` / `reply` 三类；分类未读摘要、分页列表、单条已读、增量状态核对
- **新增举报与可见性核对**（[举报 API](#举报-api)、[27b. POST /posts/visibility](#27b-post-postsvisibility)）
  - 同一内容被 **3 名不同用户**举报后自动隐藏，并向举报人与作者写系统消息
- **新增头像上传与审核**（[头像 API](#头像-api)）
  - `POST /user/avatar` 为 multipart；仅接受裁好的 **512×512 JPEG**，审核通过后返回正式 `avatar_url`
- **发帖 / 回复 v2**（[21b](#21b-post-postsv2)、[22b](#22b-post-postsv2comment)）
  - `user_id` 由 session 解析，署名实时取 `user_display_id`；v1 `POST /posts`、`POST /posts/comment` 已停用（**410 Gone**）
  - 新增 `GET /posts/v2/:id`，返回 `hidden` / `hidden_comment_ids`
- **统一错误码与发布重试**
  - `MISSING_SESSION` / `SESSION_INVALID` / `ACCOUNT_BANNED` / `CONTENT_REJECTED`
  - `x-publish-id` 作为发布/上传的**审核拒绝去重键**（不是发帖幂等键，见 [x-publish-id 约定](#x-publish-id-约定)）

### 2026-08

- **新增手机号验证码登录/注册/换绑**
  - 新增接口：`POST /user/sms/send`、`/user/sms/register`、`/user/sms/login`、`/user/sms/bind`
  - 使用阿里云「号码认证服务 - 短信认证」（Dypnsapi）下发和校验验证码
  - 注册一步完成建号 + 建绑；登录直接签发 session
- **iOS fingerprint_hash 冲突解决**
  - Android 保持 `fingerprint_hash` 全局唯一
  - iOS 允许同一指纹在不同用户下重复，登录时按 `(user_id, fingerprint_hash)` 定位设备
  - 数据库需取消 `fingerprints.uk_fingerprints_hash` 全局唯一索引
- **文档补充**
  - 新增附录 F（阿里云验证码 2.0）、附录 G（LLM 二次审核）、附录 H（阿里云短信认证服务）
- **测试清理**
  - 删除原有 4 个无法运行的 `*.spec.ts` 文件（依赖缺失 / 含硬编码 AK）

---

## 目录

- [用户系统 API](#用户系统-api)
  - [1. GET /user/pow-challenge](#1-get-userpow-challenge)
  - [2. POST /user/check](#2-post-usercheck)
  - [3. POST /user/register](#3-post-userregister)
  - [3b. POST /user/registerV2](#3b-post-userregisterv2)
  - [3c. POST /user/captcha/verify](#3c-post-usercaptchaverify)
  - [3d. GET /user/registerV2/result](#3d-get-userregisterv2result)
  - [4. POST /user/login](#4-post-userlogin)
  - [4b. POST /user/sms/send](#4b-post-usersmssend)
  - [4c. POST /user/sms/register](#4c-post-usersmsregister)
  - [4d. POST /user/sms/login](#4d-post-usersmslogin)
  - [4e. POST /user/sms/bind](#4e-post-usersmsbind)
  - [5. POST /user/session/create](#5-post-usersessioncreate)
  - [6. POST /user/session/validate](#6-post-usersessionvalidate)
  - [7. POST /user/profile](#7-post-userprofile)
  - [8. POST /user/rename](#8-post-userrename)
  - [9. POST /user/token/reset](#9-post-usertokenreset)
  - [10. POST /user/devices2user](#10-post-userdevices2user)
  - [11. POST /user/user2device](#11-post-useruser2device)
  - [12. POST /user/binding/create](#12-post-userbindingcreate)
  - [13. POST /user/binding/occupied](#13-post-userbindingoccupied)
  - [14. POST /user/binding/last-switch](#14-post-userbindinglast-switch)
  - [15. POST /user/binding/transfer-request](#15-post-userbindingtransfer-request)
  - [16. POST /user/binding/rename](#16-post-userbindingrename)
  - [17. POST /user/binding/delete](#17-post-userbindingdelete)
  - [18. POST /user/binding/delete-cancel](#18-post-userbindingdelete-cancel)
  - [19. POST /user/binding/primary-transfer](#19-post-userbindingprimary-transfer)
  - [20. POST /user/binding/primary-transfer-cancel](#20-post-userbindingprimary-transfer-cancel)
- [贴文 API](#贴文-api)
  - [21. POST /posts](#21-post-posts)
  - [21b. POST /posts/v2](#21b-post-postsv2)
  - [22. POST /posts/comment](#22-post-postscomment)
  - [22b. POST /posts/v2/comment](#22b-post-postsv2comment)
  - [23. GET /posts/idList](#23-get-postsidlist)
  - [23b. GET /posts/idListv2](#23b-get-postsidlistv2)
  - [24. POST /posts/idListUpdate](#24-post-postsidlistupdate)
  - [25. GET /posts/idListByAuthor/:author](#25-get-postsidlistbyauthorauthor)
  - [26. GET /posts/:id](#26-get-postsid)
  - [26b. GET /posts/v2/:id](#26b-get-postsv2id)
  - [27. GET /posts/comment/:id](#27-get-postscommentid)
  - [27b. POST /posts/visibility](#27b-post-postsvisibility)
  - [隐藏内容字段](#隐藏内容字段)
- [文件 API](#文件-api)
  - [28. POST /file-processor/upload](#28-post-file-processorupload)
  - [29. GET /file-processor/convert/:variant/\*path](#29-get-file-processorconvertvariantpath)
- [版本 API](#版本-api)
  - [30. GET /versions/latest](#30-get-versionslatest)
  - [31. GET /versions](#31-get-versions)
- [其它](#其它)
  - [32. GET /](#32-get-)
  - [统一错误格式](#统一错误格式)
  - [x-publish-id 约定](#x-publish-id-约定)
- [私信 API](#私信-api)
  - [33. GET /messages/dm/conversations](#33-get-messagesdmconversations)
  - [34. GET /messages/dm/conversations/:id/messages](#34-get-messagesdmconversationsidmessages)
  - [35. POST /messages/dm/conversations/:id/messages](#35-post-messagesdmconversationsidmessages)
  - [36. POST /messages/dm/conversations](#36-post-messagesdmconversations)
  - [37. POST /messages/dm/conversations/:id/read](#37-post-messagesdmconversationsidread)
  - [38. GET /messages/dm/conversations/:id/unread](#38-get-messagesdmconversationsidunread)
  - [39. GET /messages/dm/unread](#39-get-messagesdmunread)
  - [40. POST /messages/dm/read-all](#40-post-messagesdmread-all)
  - [41. GET /messages/dm/pinned](#41-get-messagesdmpinned)
  - [42. POST /messages/dm/conversations/:id/preferences](#42-post-messagesdmconversationsidpreferences)
  - [43. POST /messages/dm/conversations/state](#43-post-messagesdmconversationsstate)
  - [私信实时通知](#私信实时通知)
- [系统消息 API](#系统消息-api)
  - [44. GET /messages/system/summary](#44-get-messagessystemsummary)
  - [45. GET /messages/system](#45-get-messagessystem)
  - [46. POST /messages/system/state](#46-post-messagessystemstate)
  - [47. POST /messages/system/:id/read](#47-post-messagessystemidread)
- [举报 API](#举报-api)
  - [48. POST /posts/reports](#48-post-postsreports)
- [头像 API](#头像-api)
  - [49. POST /user/avatar](#49-post-useravatar)
- [绑定状态说明](#绑定状态说明)
- [login / binding/create / session/create 对比](#login--bindingcreate--sessioncreate-对比)
- [附录 A: 设备指纹结构](#附录-a-设备指纹结构)
- [附录 B: fingerprint_hash 计算方法](#附录-b-fingerprint_hash-计算方法)
- [附录 C: 注册 / 登录流程](#附录-c-注册--登录流程)
- [附录 D: Session 使用](#附录-d-session-使用)
- [附录 E: Realtime / Socket.IO](#附录-e-realtime--socketio)
- [附录 F: 阿里云验证码 2.0](#附录-f-阿里云验证码-20)
- [附录 G: LLM 二次内容审核](#附录-g-llm-二次内容审核)
- [附录 H: 阿里云短信认证服务](#附录-h-阿里云短信认证服务)
- [环境变量](#环境变量)
- [数据库迁移](#数据库迁移)
- [开发](#开发)

---

## 用户系统 API

### 1. GET /user/pow-challenge

获取 PoW 挑战（TTL 约 3 分钟）。校验时不消费；**仅注册成功后**使该挑战失效。注册失败（昵称冲突等）可在有效期内用同一 `challenge_id` + `nonce` 重试。

Turnstile 同理：首次 `siteverify` 成功后服务端缓存约 5 分钟，注册失败可复用同一 token；**仅注册成功后**清除缓存（Cloudflare 侧 token 本身仍是一次性，靠服务端缓存实现重试）。

**响应** `200`

```json
{
  "challenge_id": "a1b2...",
  "challenge": "e5f6...",
  "difficulty": 18
}
```

| 字段 | 说明 |
|---|---|
| `challenge_id` | 唯一标识，后续注册时回传 |
| `challenge` | 随机串 |
| `difficulty` | 要求前导零位数 |

客户端计算：遍历 nonce 直至 `SHA-256(challenge + nonce)` 前 `difficulty` 位为零。

---

### 2. POST /user/check

查询设备指纹是否已注册。仅查询，无需 Turnstile / PoW。

**请求**

```json
{
  "device_finger_print": { "platform": "android", "android": {...} }
}
```

结构见 [附录 A](#附录-a-设备指纹结构)。

**响应** `200`

```json
{ "registered": false }
```

---

### 3. POST /user/register

创建用户。需 Turnstile + PoW。指纹冲突时返回 400。  
昵称不得与其他用户的**当前名**或 **`user_identifier_history` 历史名**冲突（`NAME_TAKEN`）。

**请求**

```json
{
  "user_display_id": "昵称（1-100字符）",
  "device_finger_print": { "platform": "android", "android": {...} },
  "verification_turnstile": "Cloudflare Turnstile token",
  "verification_pow": {
    "challenge_id": "来自 pow-challenge",
    "nonce": 123456
  }
}
```

**响应** `201`

```json
{
  "user_token": "16位hex",
  "device_secret": "64位hex"
}
```

| 字段 | 说明 |
|---|---|
| `user_token` | 用户凭证 |
| `device_secret` | 设备凭证 |

**错误**

| 状态码 | message |
|---|---|
| 400 | `该设备环境已注册` |
| 400 | `NAME_TAKEN` |
| 400 | `NAME_EMPTY` |
| 400 | `Turnstile 验证失败` |
| 400 | `PoW 验证失败` |

注册成功后会写入：

- `users` — 用户记录（`user_token`、`user_display_id`、`primary_device_id` = 本机设备）
- `devices` — 设备记录（`device_secret_hash`、`fingerprint_hash`）
- `fingerprints` — 完整指纹字段 + `fingerprint_hash`
- `user_identifier_history` — 初始名字记录
- `user_token_history` — 注册签发的 `user_token`

**不会**写入 `user_device_binding`。须再调 `/user/login` 或 `/user/binding/create` 建绑，再调 `/user/session/create` 拿 session。

成功后将 `user_token` 和 `device_secret` 写入 Keystore/Keychain。

---

### 3b. POST /user/registerV2

创建用户（阿里云验证码 2.0「无痕验证」版）。需 **Captcha + PoW**。指纹冲突时返回 400。
与 v1 `register` 并存：v2 走 `verification_captcha`，v1 仍走 `verification_turnstile`，互不影响。

**请求**

```json
{
  "user_display_id": "昵称（1-100字符）",
  "device_finger_print": { "platform": "android", "android": {...} },
  "registration_request_id": "客户端生成的 uuid（可选，幂等键，推荐）",
  "verification_captcha_ticket": "captcha/verify 签发的凭证（推荐，与 verification_captcha 二选一）",
  "verification_captcha": "阿里云验证码 captchaVerifyParam（客户端原样透传；无凭证时的兼容方式）",
  "verification_pow": {
    "challenge_id": "来自 pow-challenge",
    "nonce": 123456
  }
}
```

**响应** `201`（同 v1）

```json
{
  "user_token": "16位hex",
  "device_secret": "64位hex"
}
```

**错误**

| 状态码 | message |
|---|---|
| 400 | `该设备环境已注册` |
| 400 | `NAME_TAKEN` |
| 400 | `NAME_EMPTY` |
| 400 | `验证码已使用或过期，请重新验证`（F008：token 一次性，重试须重新取 token） |
| 400 | `访问过于频繁，请稍后重试`（F010） |
| 400 | `验证码校验失败，请重试` |
| 400 | `验证码服务异常，请重试` |
| 400 | `验证码服务未配置`（服务端缺 `CAPTCHA_SCENE_ID` / AK） |
| 400 | `PoW 验证失败` |
| 409 | `注册请求处理中，请稍后查询结果`（同一 `registration_request_id` 并发重复提交） |

与 v1 的差异：`captchaVerifyParam` 为**一次性**（复用/过期返回 F008、约 20 分钟过期）。

**幂等（registration_request_id）**：客户端每次注册尝试生成一个 uuid，同一尝试的重试（改名重试除外——`NAME_TAKEN` 属正常业务失败，换名后可沿用同一 ID）必须复用同一 ID。服务端以 Redis 键 `register:req:<id>` 保证：

- 同一 ID 只创建一个用户；并发重复提交返回 409；
- 注册成功后结果缓存 24 小时。客户端请求超时/断连但服务端已建号时，重试同一 ID 直接返回原结果（**跳过 captcha/PoW 校验**，ticket/PoW 已消耗也能恢复）；
- 也可主动调 [3d. GET /user/registerV2/result](#3d-get-userregisterv2result) 查询结果。

**推荐流程（凭证模式）**：客户端在「通过测试」页完成验证后立即调 [3c. POST /user/captcha/verify](#3c-post-usercaptchaverify) 即时校验，拿 `captcha_ticket` 凭证再提交本接口。凭证 10 分钟有效，**注册失败可复用**（如改名重试），**仅注册成功后销毁**；过期返回 `验证码已使用或过期，请重新验证`，客户端须重新完成验证。直传 `verification_captcha` 为旧客户端兼容路径，失败后须重新取 token。

成功后的落库与 v1 相同（users / devices / fingerprints / 两个 history，**不写** `user_device_binding`，须再 `/user/login` 或 `/user/binding/create` 建绑）。

---

### 3c. POST /user/captcha/verify

即时校验阿里云验证码（供「通过测试」页在用户完成交互后立即调用），通过后签发 Redis 凭证供 `registerV2` 使用。使风控结论（F001 等）当场可见，注册时刻无需再调阿里云。

**请求**

```json
{
  "captcha_verify_param": "验证码脚本回调的 captchaVerifyParam，原样透传"
}
```

**响应** `200`

```json
{
  "captcha_ticket": "uuid（10 分钟有效）"
}
```

**错误** `400`：即附录 F 的 verifyCode 映射文案（如 `风险校验未通过，请稍后再试(F001)`）、`验证码服务异常，请重试`。

**行为**

- 凭证键 `captcha:ticket:<uuid>`，TTL 600 秒；
- `registerV2` 校验凭证存在即放行，**仅注册成功后销毁**——注册失败（昵称占用等）改名可直接重试；
- 旧客户端仍可直传 `verification_captcha`（服务端即时调阿里云校验）。

---

### 3d. GET /user/registerV2/result

按注册请求 ID 查询已完成的注册结果（响应丢失恢复）。

**请求**：`GET /user/registerV2/result?registration_request_id=<uuid>`

**响应** `200`

```json
{
  "user_token": "16位hex",
  "device_secret": "64位hex"
}
```

**错误** `404`：`REGISTRATION_RESULT_NOT_FOUND`（不存在或仍在处理中——客户端应视原请求为失败，按原错误提示重试）。

---

### 4. POST /user/login

建绑本机并**轮换** `device_secret`；**不**签发 session。  
适用：本机尚无 secret、secret 丢失、或主动轮换凭证。

不需要提交旧 `device_secret`。成功后旧 secret 立即失效，客户端须用响应中的新值覆盖 Keystore。

**请求** `200`

```json
{
  "user_token": "已有账户的 user_token",
  "fingerprint_hash": "当前设备指纹 SHA-256 hex"
}
```

**响应**

```json
{
  "device_secret": "新的64位hex（须保存）",
  "binding_id": 12,
  "device_id": 5
}
```

**校验链路**

1. `user_token` → 查用户
2. `fingerprint_hash` → 定位本机设备
3. 检查 `session:device_owner`：异用户占用中 → `DEVICE_SESSION_LOCKED`
4. 确保 user↔device 活绑定（无则新建；曾 `unbound` 则复活）
5. 生成新 `device_secret`，`bcrypt(secret + pepper)` 覆盖 `devices.device_secret_hash`

**冷却开关**（环境变量 `TEST_MODEL`）：

| `TEST_MODEL` | 行为 |
|---|---|
| `true` | **取消** 2 天冷却，可立即再 login / binding/create |
| `false` | **启用** 冷却：上次解绑生效（`unbound_at`）在 2 天内则 `REBIND_COOLDOWN` |

未设为 `true` 时按有冷却处理。

**错误**

| 状态码 | message | 说明 |
|---|---|---|
| 401 | `USER_NOT_FOUND` | |
| 401 | `FINGERPRINT_MISMATCH` | |
| 401 | `DEVICE_NOT_FOUND` | |
| 400 | `DEVICE_SESSION_LOCKED` | 本机 2 天切号锁被异用户占用 |
| 400 | `REBIND_COOLDOWN` | 解绑后再绑定冷却（受 `TEST_MODEL` 控制） |
| 400 | `TRANSFER_REQUIRED` | 用户已在其他设备有活绑定，须先在原设备发起转移申请 |
| 400 | `TRANSFER_INVALID` | 转移申请无效 |
| 400 | `用户绑定设备数已达上限` / `设备绑定用户数已达上限` | |

若本机**已有**该用户的活绑定，`login` 只轮换 secret，**不需要**转移申请。建绑后须再调 `session/create` 拿 session。

---

### 4b. POST /user/sms/send

发送短信验证码到指定手机号。调用阿里云「号码认证服务 - 短信认证」接口 `SendSmsVerifyCode`，由阿里云负责验证码生成、存储和生命周期管理。

同一手机号 60 秒内不可重复发送，24 小时内最多 25 条；同一 IP 1 分钟内最多 5 条。阿里云侧也有自身的频率控制和防刷策略。

**请求**

```json
{
  "phone": "13800138000",
  "scene": "register",
  "fingerprint_hash": "当前设备指纹 SHA-256 hex（可选，找回场景建议携带）"
}
```

`scene` 可选：`register` | `login` | `bind`。

**模式判定（携带 `fingerprint_hash` 时）**：响应额外返回 `mode` 字段，客户端据此
决定验证后的提交接口：
- `login`：手机号已注册 → 提交 `/user/sms/login` 直接登录
- `register`：手机号未注册 → 提交 `/user/sms/register` 注册新账户（手机号绑定到
  新账户，主设备为本机）

绑定到本机主设备账户的找回不在本接口判定，由「找回原用户」链路的
`/user/sms/login` 找回路径处理。

阿里云发送场景随模式选择（login/recover → `login`，register → `register`），
与后续校验接口的 scene 一致。

**旧版找回页前置校验**（`scene=login` 不带指纹时）：识别本机账户并比对手机号，
已绑其他手机号 → `PHONE_MISMATCH_FOR_DEVICE`，客户端应提示并引导注册新账号。

**响应** `200`

```json
{
  "sent": true,
  "cooldown_seconds": 60,
  "mode": "register"
}
```

若处于冷却期：`sent: false`，`cooldown_seconds` 为剩余秒数。`mode` 仅在携带
`fingerprint_hash` 时返回，取值 `login` / `register`。

**错误**

| 状态码 | message | 说明 |
|---|---|---|
| 400 | `SMS_DAILY_LIMIT_EXCEEDED` | 该手机号 24 小时内发送次数已达上限 |
| 400 | `SMS_IP_RATE_LIMIT_EXCEEDED` | 当前 IP 发送过于频繁 |
| 400 | `SMS_SEND_FAILED` | 短信服务商调用失败 |
| 400 | `PHONE_MISMATCH_FOR_DEVICE` | 找回场景：手机号与本机账户不符 |

---

### 4c. POST /user/sms/register

手机号验证码注册（新账号）。一步完成建号 + 建绑，返回 `user_token` + `device_secret`；后续仍需调 `/user/session/create` 拿 session。

**请求**

```json
{
  "phone": "13800138000",
  "code": "123456",
  "user_display_id": "昵称",
  "device_finger_print": { "platform": "ios", "ios": {...} }
}
```

**响应** `201`

```json
{
  "user_token": "16位hex",
  "device_secret": "64位hex"
}
```

**特性**

- 无 CAPTCHA/PoW：防刷由短信送达本身承担（发送侧 60s 冷却/每日 25 条/IP 限流 + 验证码核验）。
- 校验链路：短信验证码核验 → 手机号未被占用（`PHONE_TAKEN`）→ 建号建绑；手机号写入账户，注册设备设为主设备（`primary_device_id`）。
- 事务内同时写入 `users`、`devices`、`fingerprints`、`user_device_binding`（active）及两个 history 表。
- iOS 设备允许 `fingerprint_hash` 重复（不同用户各自独立建绑）。
- Android 设备命中已注册指纹时不再拒绝：复用既有设备建新号并轮换 `device_secret`（「已注册设备引导页 → 注册新账号」只会出现在设备已注册的状态下）。

**错误**

| 状态码 | message |
|---|---|
| 400 | `SMS_CODE_INVALID` / `SMS_CODE_EXPIRED` / `SMS_CODE_ATTEMPTS_EXCEEDED` |
| 400 | `PHONE_TAKEN` |
| 400 | `NAME_TAKEN` |

---

### 4d. POST /user/sms/login

手机号验证码登录（已存在账号）。直接签发 session，无需再走 `/user/login` + `/user/session/create`。

**请求**

```json
{
  "phone": "13800138000",
  "code": "123456",
  "fingerprint_hash": "当前设备指纹 SHA-256 hex"
}
```

**响应** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex",
  "user_token": "16位hex"
}
```

`user_token` 供客户端登记本机账户令牌（切号 / 解绑 failover 机制依赖）。

**校验链路**

1. 校验短信验证码
2. 通过 `phone` 找到用户；未找到时进入找回路径（见下）
3. 在该用户的绑定范围内匹配 `fingerprint_hash` 定位设备（兼容 iOS 重复指纹）
4. 主设备规则：以本机为主设备的账户不受切号锁限制，直接登录；
   非主设备账户照常检查 `session:device_owner` 切号锁（被异用户占用时
   返回 `DEVICE_SESSION_LOCKED`）
5. 若尚无绑定则自动建绑
6. 轮换 `device_secret`，签发 session

**找回路径（未注册手机号）**

`phone` 未注册时，按 `fingerprint_hash` 定位本机活绑定（active / unbind_pending）的账户：
若其中**恰好只有一个**从未绑定过手机号的账户，则视为找回该账户——把该手机号绑定为账户手机号
（短信验证码已通过、且全库无其他用户占用该号码），并继续正常登录流程。
候选为 0 个（无匹配设备）或多个（无法消歧）时仍返回 `USER_NOT_FOUND`；
已绑定手机号的账户必须用绑定手机号找回。

**错误**

| 状态码 | message | 说明 |
|---|---|---|
| 400 | `SMS_CODE_INVALID` / `SMS_CODE_EXPIRED` / `SMS_CODE_ATTEMPTS_EXCEEDED` | |
| 401 | `USER_NOT_FOUND` | 手机号未注册，且不满足找回路径条件 |
| 401 | `FINGERPRINT_MISMATCH` | 该用户下无匹配指纹设备 |
| 400 | `DEVICE_SESSION_LOCKED` | 本机切号锁被异用户占用 |
| 400 | `REBIND_COOLDOWN` / `TRANSFER_REQUIRED` / `TRANSFER_INVALID` | 建绑受限 |

---

### 4e. POST /user/sms/bind

🔒 当前 session 用户绑定/换绑手机号。

**请求**

```json
{
  "session_id": 1,
  "session_secret": "...",
  "phone": "13800138000",
  "code": "123456"
}
```

**响应** `200`

```json
{
  "phone": "13800138000"
}
```

**错误**

| 状态码 | message |
|---|---|
| 400 | `SMS_CODE_INVALID` / `SMS_CODE_EXPIRED` / `SMS_CODE_ATTEMPTS_EXCEEDED` |
| 400 | `PHONE_TAKEN` | 该手机号已被其他用户绑定 |

---

### 5. POST /user/session/create

用已有绑定申请 session（**不**自动创建绑定；切号也走此接口）。

**请求** `201`

```json
{
  "user_token": "注册返回的 user_token",
  "device_secret": "当前有效的 device_secret",
  "fingerprint_hash": "当前设备指纹 SHA-256 hex"
}
```

**响应**

```json
{
  "session_id": 1,
  "session_secret": "64位hex"
}
```

**校验链路**

1. `user_token` → 查用户
2. `fingerprint_hash` → 定位本机设备
3. 校验 `device_secret`
4. 查 **该 user + 该 device** 的活绑定
5. 检查 `session:device_owner`：异用户 → `DEVICE_SESSION_LOCKED`
6. 签发 session；**删除本机旧 session**（`session:by_device` 指向的凭证）。若踢掉的是**另一用户**（切号）→ 写入 `device_owner` TTL 2 天，并清理遗留 `session:by_user` 索引
7. 同用户续签或本机首次建 session：**不写 / 不刷新** `device_owner`

**错误**

| 状态码 | message |
|---|---|
| 401 | `USER_NOT_FOUND` |
| 401 | `DEVICE_NOT_BOUND` |
| 401 | `DEVICE_SECRET_INVALID` |
| 401 | `FINGERPRINT_MISMATCH` |
| 400 | `DEVICE_SESSION_LOCKED` |
| 400 | `RATE_LIMITED` |

---

### 6. POST /user/session/validate

校验 session 有效性。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex"
}
```

**响应**

```json
{ "valid": true, "user_id": 7 }
```

服务端从 Redis 取 `session:{id}`，比对 `SHA-256(secret)` 与存储的 hash。Session 数据须同时含 `user_id` 与 `device_id`，否则视为无效。`SessionGuard` 会把二者挂到 request（受保护接口用）。

**错误**

| 状态码 | message |
|---|---|
| 401 | `SESSION_INVALID` |

---

### 7. POST /user/profile

查询当前用户资料（需有效 session）。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex"
}
```

**响应**

```json
{
  "user_display_id": "昵称",
  "avatar_url": "https://tree.leisure.xin/resources/media/user-icon/<uuid>.jpg",
  "display_id_changed_at": "2026-07-01T12:00:00.000Z",
  "token_reset_at": "2026-05-01T12:00:00.000Z",
  "primary_device_id": 5,
  "primary_device_pending_id": null,
  "primary_transfer_requested_at": null,
  "primary_transfer_execute_at": null
}
```

| 字段 | 说明 |
|---|---|
| `user_display_id` | 当前显示名 |
| `avatar_url` | 正式头像地址；未上传/审核未通过为 `null`（见 [头像 API](#头像-api)） |
| `display_id_changed_at` | 上次改名时间；从未改过为 `null` |
| `token_reset_at` | 上次令牌重置时间；从未重置过则回退为注册时间 `created_at` |
| `primary_device_id` | 主设备 id（注册时第一台设备）；不可解绑；旧用户可能为 `null` |
| `primary_device_pending_id` | 迁移中的目标主设备；无申请为 `null` |
| `primary_transfer_requested_at` / `primary_transfer_execute_at` | 迁移申请 / 预计生效时间（申请 + 2 天） |

---

### 8. POST /user/rename

改名。需有效 session。冷却期 **14 天**；名字不得被其他用户使用过（含 `user_identifier_history`）。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex",
  "new_name": "新昵称（1-100字符）"
}
```

**响应**

```json
{
  "user_display_id": "新昵称",
  "display_id_changed_at": "2026-07-18T04:00:00.000Z"
}
```

成功后写入：

- `users.user_display_id` + `user_display_id_changed_at`
- `user_identifier_history`（`type=display_id`）

**错误**

| 状态码 | message |
|---|---|
| 400 | `NAME_EMPTY` |
| 400 | `NAME_UNCHANGED` |
| 400 | `RENAME_TOO_FREQUENT` |
| 400 | `NAME_TAKEN` |
| 401 | `MISSING_SESSION` / `SESSION_INVALID` / `USER_NOT_FOUND` |

`RENAME_TOO_FREQUENT` 时响应体附带：

```json
{
  "statusCode": 400,
  "message": "RENAME_TOO_FREQUENT",
  "display_id_changed_at": "2026-07-04T12:00:00.000Z",
  "next_rename_at": "2026-07-18T12:00:00.000Z"
}
```

| 字段 | 说明 |
|---|---|
| `display_id_changed_at` | 上次改名时间 |
| `next_rename_at` | 下次可改名时间（= `display_id_changed_at` + 14 天） |

---

### 9. POST /user/token/reset

重置用户令牌。需有效 session，**无冷却限制**。返回新 `user_token`；旧 token 立即失效。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex"
}
```

**响应**

```json
{
  "user_token": "16位hex",
  "token_reset_at": "2026-07-18T04:00:00.000Z"
}
```

成功后：

- 将新 `user_token` 写入 `user_token_history`（每次签发都记入；旧 token 若尚未入表也会补记）
- 更新 `users.user_token` 为新值（新 token 不得与当前或其他历史 token 重复）
- 更新 `users.user_token_reset_at`

客户端须立即用新 token 覆盖 Keystore 中的旧值。持有旧 token 的其他设备仍可用旧值查询 `/user/binding/occupied`，但不能再用旧值 login。

**错误**

| 状态码 | message |
|---|---|
| 401 | `MISSING_SESSION` / `SESSION_INVALID` / `USER_NOT_FOUND` |

---

### 10. POST /user/devices2user

查询**当前账户**绑定的所有设备（设备管理页）。需有效 session（取 `user_id`）。

含 `active` 与 `unbind_pending`。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex"
}
```

**响应**

```json
{
  "primary_device_id": 5,
  "primary_device_pending_id": null,
  "primary_transfer_requested_at": null,
  "primary_transfer_execute_at": null,
  "devices": [
    {
      "id": 12,
      "device_id": 5,
      "status": "active",
      "is_primary": true,
      "is_primary_pending": false,
      "unbind_requested_at": null,
      "device_display_name": "我的手机",
      "device_name": "Pixel 8 Pro",
      "fingerprint": "sha256hex…",
      "brand": "Google",
      "model": "Pixel 8 Pro",
      "os": "Android 14",
      "memory": "8 GB"
    }
  ]
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `primary_device_id` | number \| null | 当前主设备 id |
| `primary_device_pending_id` | number \| null | 迁移目标主设备；无申请为 `null` |
| `primary_transfer_*` | string \| null | 迁移申请 / 预计生效时间 |
| `id` | number | **绑定记录 id**（改名 / 解绑 / 主设备迁移用这个） |
| `device_id` | number | 设备 id |
| `status` | string | `active` / `unbind_pending` |
| `is_primary` | boolean | 是否当前主设备（不可解绑） |
| `is_primary_pending` | boolean | 是否迁移中的目标主设备 |
| `unbind_requested_at` | string \| null | 申请解绑时间（ISO8601）；未申请为 `null` |
| `device_display_name` | string \| null | 用户自定义显示名 |
| `device_name` | string \| null | 设备原始名 / 型号兜底 |
| `fingerprint` | string \| null | 指纹 hash |
| `brand` / `model` / `os` / `memory` | string \| null | 卡片展示用 |

展示名建议：`device_display_name ?? device_name ?? '未知设备'`。无绑定时：`{ "primary_device_id": …, "devices": [] }`。

**错误**

| 状态码 | message |
|---|---|
| 401 | `MISSING_SESSION` / `SESSION_INVALID` |

---

### 11. POST /user/user2device

查询**当前设备**绑定的所有账户（用户切换页）。需有效 session（取 `device_id`）。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex"
}
```

**响应**

```json
{
  "users": [
    {
      "id": 12,
      "device_id": 5,
      "status": "unbind_pending",
      "unbind_requested_at": "2026-07-18T12:00:00.000Z",
      "user_token": "16位hex",
      "user_display_id": "昵称"
    }
  ]
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | number | 绑定记录 id |
| `device_id` | number | 当前设备 id |
| `status` | string | `active` / `unbind_pending` |
| `unbind_requested_at` | string \| null | 申请解绑时间 |
| `user_token` | string | 切账户时用于 `/user/login`、`binding/create` 或 `session/create` |
| `user_display_id` | string \| null | 显示名 |

无绑定时：`{ "users": [] }`。Session 缺少 `device_id` 时返回 `SESSION_INVALID`。

---

### 12. POST /user/binding/create

建绑本机并**校验现有** `device_secret`；**不**轮换 secret、**不**签发 session。  
适用：本机已有有效 secret（多账户共用），再绑另一用户且不想踢掉现有 secret。

建绑规则与 `login` 相同（`ensureLiveBinding`、transfer、再绑冷却、`device_owner` 校验）。

**请求** `200`

```json
{
  "user_token": "已有账户的 user_token",
  "fingerprint_hash": "当前设备指纹 SHA-256 hex",
  "device_secret": "当前有效的 device_secret"
}
```

**响应**

```json
{
  "binding_id": 12,
  "device_id": 5
}
```

**错误**

| 状态码 | message | 说明 |
|---|---|---|
| 401 | `USER_NOT_FOUND` | |
| 401 | `FINGERPRINT_MISMATCH` | |
| 401 | `DEVICE_NOT_FOUND` | |
| 401 | `DEVICE_SECRET_INVALID` | |
| 400 | `DEVICE_SESSION_LOCKED` | |
| 400 | `REBIND_COOLDOWN` | |
| 400 | `TRANSFER_REQUIRED` | |
| 400 | `TRANSFER_INVALID` | |
| 400 | `用户绑定设备数已达上限` / `设备绑定用户数已达上限` | |

---

### 13. POST /user/binding/occupied

按 `user_token` 查询该用户的 **MySQL 活绑定设备数**（`active` / `unbind_pending`）。  
可用**当前 token** 或 **`user_token_history` 中的旧 token** 定位用户。  
旧 token **不能**用于 `login` / `binding/create` / `session/create`。

**请求** `200`

```json
{
  "user_token": "16位hex"
}
```

**响应**

```json
{
  "device_count": 2
}
```

| 字段 | 说明 |
|---|---|
| `device_count` | 活绑定设备数；`0` 表示未绑定任何设备 |

**错误**

| 状态码 | message |
|---|---|
| 401 | `USER_NOT_FOUND` |

---

### 14. POST /user/binding/last-switch

查询**本机**上次切号时间（读 `session:device_owner`）。需有效 session（用 session 定位 `device_id`）。

同路径别名：`POST /user/session/last-switch`（请求/响应相同）。

无切号锁（从未切号，或锁已过期）时 `switched_at` / `owner_user_id` / `expires_at` 均为 `null`。  
旧格式锁（仅存 user_id、无时间戳）时 `switched_at` 可能为 `null`，但仍返回 `owner_user_id` 与 `expires_at`。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "..."
}
```

**响应**

```json
{
  "switched_at": "2026-07-18T10:00:00.000Z",
  "owner_user_id": 3,
  "expires_at": "2026-07-20T10:00:00.000Z"
}
```

| 字段 | 说明 |
|---|---|
| `switched_at` | 上次切号成功时间 ISO8601；无则 `null` |
| `owner_user_id` | 锁占用的用户；无锁则 `null` |
| `expires_at` | 锁预计过期时间；无锁则 `null` |

**错误**

| 状态码 | message |
|---|---|
| 401 | `MISSING_SESSION` / `SESSION_INVALID` |

---

### 15. POST /user/binding/transfer-request

在**已绑定本机**上发起跨设备绑定转移申请。申请写入 Redis，**15 分钟**有效；期内须在新设备调用 `/user/login` 或 `/user/binding/create` 完成绑定，成功后申请作废（一次性）。

**何时需要**：该用户在其他设备仍有活绑定，且要在**新设备**上首次建立/复活绑定。  
**何时不需要**：新设备上已有该用户活绑定；或用户当前没有任何活绑定。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex"
}
```

Session 须对应本机活绑定（`user_id` + `device_id`）。

**响应**

```json
{
  "from_device_id": 5,
  "expires_in": 900,
  "expires_at": "2026-07-19T06:02:00.000Z"
}
```

| 字段 | 说明 |
|---|---|
| `from_device_id` | 发起申请的本机设备 id |
| `expires_in` | 有效秒数（900 = 15 分钟） |
| `expires_at` | 过期时间 ISO8601 |

**错误**

| 状态码 | message |
|---|---|
| 401 | `DEVICE_NOT_BOUND` / `MISSING_SESSION` / `SESSION_INVALID` |

**推荐流程**

```
旧设备（已绑定）:
  POST /user/binding/transfer-request  → 15 分钟窗口

新设备:
  POST /user/login { user_token, fingerprint_hash }
  → 消耗申请并建立绑定 + 下发新 device_secret
  （或 binding/create 校验旧 secret、不轮换）
  POST /user/session/create → session
```

---

### 16. POST /user/binding/rename

修改绑定设备显示名（写入 `user_device_binding.device_display_name`）。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex",
  "id": 12,
  "new_name": "我的手机"
}
```

| 字段 | 说明 |
|---|---|
| `id` | `devices2user` 返回的绑定 id |
| `new_name` | 新名称，1–100 字符（trim 后不能为空） |

**响应**

```json
{
  "id": 12,
  "device_id": 5,
  "device_display_name": "我的手机"
}
```

成功后建议立刻更新本地列表的 `device_display_name`。

**错误**

| 状态码 | message |
|---|---|
| 400 | `NAME_EMPTY` / `NAME_TOO_LONG` / `NAME_UNCHANGED` |
| 401 | `DEVICE_NOT_BOUND` / `MISSING_SESSION` / `SESSION_INVALID` |

---

### 17. POST /user/binding/delete

| 场景 | 行为 |
|---|---|
| 解绑**主设备**（`device_id` = `users.primary_device_id`） | **禁止**，`PRIMARY_DEVICE_PROTECTED` |
| 解绑**当前登录本机**（非主设备） | **2 小时**等待：`unbind_pending`，到期后 `unbound` |
| 解绑**其他非主设备** | **立刻** `unbound` |

本机等待期内仍可申请 session、仍出现在列表；可用 `delete-cancel` 取消。其他设备立刻解绑后不可 cancel。  
主设备在注册时写入（创建用户时的第一台 `device_id`），不可解绑。

**解绑生效后的踢下线**（立刻 `unbound`，或本机延迟到期正式解绑时）：

- 若目标设备当前 Redis session 属于被解绑用户 → 删除该 session（下次请求 `SESSION_INVALID`）
- 始终清除该设备的 `session:device_owner` 切号锁 → 被踢设备可立即用其他账户登录
- 若该设备当前有 Socket.IO 长连接 → 推送 `binding.unbound` 并断开连接（见 [附录 E](#附录-e-realtime--socketio)）
- pending 等待期内不踢、不清锁、不推送

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex",
  "id": 12
}
```

**响应（本机，延迟）**

```json
{
  "id": 12,
  "device_id": 5,
  "status": "unbind_pending",
  "delayed": true,
  "unbind_requested_at": "2026-07-18T12:00:00.000Z",
  "unbind_execute_at": "2026-07-18T14:00:00.000Z"
}
```

**响应（其他设备，立刻）**

```json
{
  "id": 12,
  "device_id": 8,
  "status": "unbound",
  "delayed": false,
  "unbind_requested_at": "2026-07-18T12:00:00.000Z",
  "unbind_execute_at": "2026-07-18T12:00:00.000Z"
}
```

| 字段 | 说明 |
|---|---|
| `delayed` | `true` 本机等待中；`false` 已立刻解绑 |
| `unbind_requested_at` | 申请 / 解绑时间 |
| `unbind_execute_at` | 本机为预计正式解绑时间（申请 + 2 小时）；立刻解绑时等于申请时间 |

本机延迟解绑会写入 Redis 计时，约每分钟扫描到期项。

**错误**

| 状态码 | message | 说明 |
|---|---|---|
| 400 | `PRIMARY_DEVICE_PROTECTED` | 主设备不可解绑 |
| 400 | `UNBIND_ALREADY_PENDING` | 本机已在解绑等待中 |
| 401 | `DEVICE_NOT_BOUND` | 绑定不存在或不属于当前用户 |
| 401 | `SESSION_INVALID` | session 缺少 `device_id` |

---

### 18. POST /user/binding/delete-cancel

取消**本机**解绑等待（`unbind_pending` → `active`）。立刻解绑的其他设备无需 / 无法 cancel。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "64位hex",
  "id": 12
}
```

**响应**

```json
{
  "id": 12,
  "device_id": 5,
  "status": "active"
}
```

**错误**

| 状态码 | message | 说明 |
|---|---|---|
| 400 | `UNBIND_NOT_PENDING` | 当前没有可取消的解绑申请 |

---

### 19. POST /user/binding/primary-transfer

申请将**主设备**迁移到另一台已绑定设备。申请后 **2 天**生效；期间可 `primary-transfer-cancel`。  
已有主设备时，须在**当前主设备**的 session 上发起。`id` 为目标设备的绑定记录 id。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "...",
  "id": 15
}
```

**响应**

```json
{
  "primary_device_id": 5,
  "primary_device_pending_id": 8,
  "primary_transfer_requested_at": "2026-07-20T00:00:00.000Z",
  "primary_transfer_execute_at": "2026-07-22T00:00:00.000Z"
}
```

**错误**

| 状态码 | message | 说明 |
|---|---|---|
| 400 | `PRIMARY_TRANSFER_ALREADY_PENDING` | 已有未完成的迁移 |
| 400 | `PRIMARY_TRANSFER_REQUIRES_PRIMARY_DEVICE` | 须在主设备上发起 |
| 400 | `ALREADY_PRIMARY_DEVICE` | 目标已是主设备 |
| 401 | `DEVICE_NOT_BOUND` | 目标绑定无效 |
| 401 | `SESSION_INVALID` | |

申请状态仅存 **Redis**（`binding:primary_transfer:{userId}` + 队列），不落 MySQL。到期后若目标仍为活绑定，则更新 `users.primary_device_id`；若目标已解绑则清除申请。

---

### 20. POST /user/binding/primary-transfer-cancel

取消未生效的主设备迁移。已有主设备时须在主设备 session 上取消。

**请求** `200`

```json
{
  "session_id": 1,
  "session_secret": "..."
}
```

**响应**

```json
{
  "primary_device_id": 5,
  "cancelled": true
}
```

**错误**

| 状态码 | message |
|---|---|
| 400 | `PRIMARY_TRANSFER_NOT_PENDING` |
| 400 | `PRIMARY_TRANSFER_REQUIRES_PRIMARY_DEVICE` |

---

## 贴文 API

发帖前须先用 [28. POST /file-processor/upload](#28-post-file-processorupload) 预上传文件，再把返回的 `filename` 填入 `uploaded`。  
创建贴文/回复时：服务端用 session 用户写入 `user_id`，并把 `author` 落库为当前 `user_display_id`（请求体里的 `author` 会被忽略）。  
查询时：**不返回** `user_id`；`author` 规则：

| 条件 | 返回的 `author` |
|---|---|
| `is_anonymous = true` | `null` |
| 有 `user_id` | 该用户**当前** `user_display_id` |
| 无 `user_id`（旧数据） | 落库时的 `author` |

### 21. POST /posts

> ⚠️ **已停用（410 Gone）**：服务端 `createPost` 现在直接抛出 `410 旧版匿名发布接口已停用，请使用登录后的 v2 接口`。
> 新客户端请改用 [21b. POST /posts/v2](#21b-post-postsv2)。以下字段说明仅保留给旧客户端排障。

旧接口字段（仅历史参考；当前参数校验通过的请求一律 410，不会审核或创建内容）：

**请求**（停用前的字段，仅作历史参考；当前一律 410）

```json
{
  "title": "标题",
  "content": "正文可选",
  "is_anonymous": false,
  "category": "问答",
  "uploaded": [
    { "type": "image", "filename": "预上传返回的filename.jpg" },
    { "type": "attachment", "filename": "xxx.txt", "original": "原始名.txt" }
  ],
  "session_id": 1,
  "session_secret": "64位hex"
}
```

| 字段 | 说明 |
|---|---|
| `title` | 必填，最长 255 |
| `content` | 可选 |
| `is_anonymous` | 可选，默认 `false`；为 `true` 时对外 `author` 为 `null` |
| `category` | 可选，`问答` \| `资料` \| `兴趣` \| `梗图`；缺省时先存「默认」，再由 AI 异步分类更新（见下） |
| `uploaded` | 可选，最多 13 项；图片合计 ≤12 张且总大小 ≤8MB；单附件 ≤3.5MB |
| `uploaded[].type` | `image` \| `attachment` |
| `uploaded[].filename` | 预上传返回的服务端文件名 |
| `uploaded[].original` | 附件建议传原始文件名 |

**AI 自动分类**（缺省 `category` 时）：

- 发帖成功后异步调用大模型（默认硅基流动 `Qwen/Qwen2.5-VL-7B-Instruct`，OpenAI 兼容接口）判断品类：纯文本按标题+正文语义；**有图片时发视觉模型识图**（最多 `AI_CLASSIFY_MAX_IMAGES` 张，默认 4）
- 模型返回 JSON `{"category": "..."}`，服务端校验必须落在 `问答/资料/兴趣/梗图/默认` 五值之一，**非法或调用报错一律保持「默认」**
- 分类为异步：发帖响应不等待模型，返回时 `category` 为「默认」，随后自动更新到 MySQL 与 ES 索引（前端可刷新列表看到最终品类）
- 显式传了 `category` 的帖子**不触发** AI 分类，尊重用户选择
- 未配置 `SILICONFLOW_API_KEY` 时跳过 AI 分类，等价于全部「默认」

**响应（公开字段）**

```json
{
  "id": 100,
  "title": "标题",
  "content": "正文",
  "author": "昵称",
  "is_anonymous": false,
  "category": "问答",
  "reply_times": 0,
  "created_at": "...",
  "update_at": "...",
  "images": [],
  "attachments": []
}
```

**错误**

| 状态码 | 说明 |
|---|---|
| 410 | `旧版匿名发布接口已停用，请使用登录后的 v2 接口` |
| 400 | 参数校验失败（进入 service 之前） |

---

### 21b. POST /posts/v2

🔒 创建贴文（App 端，**当前唯一可用**）。`SessionGuard` + `PublishGuard`：`user_id` 由 session 解析，署名作者取**实时** `users.user_display_id` 落库；请求体**不接受** `author` / `user_id`（全局 `forbidNonWhitelisted` 会直接 400）。

**鉴权**

- `session_id`（int）、`session_secret`（string）为 DTO 必填字段，**即使使用 header 也必须在 body 中带上**，否则 400。
- 也可用 header `x-session-id` / `x-session-secret`；两者同时存在时 body 优先（`SessionGuard` 先读 body）。
- 可选 header `x-publish-id`（见 [x-publish-id 约定](#x-publish-id-约定)）。

**请求**（`Content-Type: application/json`）

```json
{
  "title": "标题",
  "content": "正文可选",
  "category": "问答",
  "is_anonymous": false,
  "uploaded": [
    { "type": "image", "filename": "预上传返回的filename.jpg" },
    { "type": "attachment", "filename": "xxx.txt", "original": "原始名.txt" }
  ],
  "session_id": 1,
  "session_secret": "64位hex"
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `title` | 是 | 字符串，最长 255；不能为空 |
| `content` | 否 | 字符串；服务端 `trim()` 后落库，缺省空串 |
| `category` | 否 | `问答` \| `资料` \| `兴趣` \| `梗图` \| `默认`；缺省存「默认」并异步 AI 分类（仅**完全未传**时触发，显式传「默认」不触发） |
| `is_anonymous` | 否 | 默认 `false`；`true` 时对外 `author` 为 `null`，但 `user_id` 仍落库 |
| `uploaded` | 否 | 最多 13 项，结构同 [21](#21-post-posts)：图片 ≤12 张且合计 ≤8MB，单附件 ≤3.5MB |
| `session_id` / `session_secret` | 是 | 见上方「鉴权」 |

**响应** `201`（Nest POST 默认状态码；返回公开贴文对象，**不含** `user_id`）

```json
{
  "is_hidden": false,
  "id": 100,
  "title": "标题",
  "content": "正文",
  "author": "当前显示名或null",
  "is_anonymous": false,
  "category": "默认",
  "reply_times": 0,
  "created_at": "2026-09-29T10:00:00.000Z",
  "update_at": "2000-01-01T00:00:00.000Z",
  "images": [],
  "attachments": []
}
```

> `is_hidden` 是实体内部字段，未从公开响应中剔除；可见内容固定为 `false`，判断下架请用 [26b](#26b-get-postsv2id) 的 `hidden`。

**错误**

| 状态码 | message / 说明 |
|---|---|
| 400 | 文件不存在（`filePath:<路径>、文件 xxx 不存在`）、`图片最多 12 张`、`图片总大小超过 8MB`、`附件 原名 超过 3.5MB` |
| 400 | `无效的发布请求标识`（`x-publish-id` 非 36 位 UUID 形状） |
| 400 | 参数校验失败（`message` 为字符串数组，如 `title must be a string`） |
| 401 | `MISSING_SESSION` / `SESSION_INVALID` |
| 403 | `ACCOUNT_BANNED`（封禁中）或 `CONTENT_REJECTED`（本次内容未过审），响应体见 [统一错误格式](#统一错误格式) |
| 500 | `发布失败，请检查数据` |
| 503 | `内容审核服务暂不可用，请稍后重试` |

审核通过后才会落库并移动预上传文件；失败会回滚并回滚文件位置。

---

### 22. POST /posts/comment

> ⚠️ **已停用（410 Gone）**：服务端 `createReply` 现在直接抛出 `410 旧版匿名发布接口已停用，请使用登录后的 v2 接口`。
> 新客户端请改用 [22b. POST /posts/v2/comment](#22b-post-postsv2comment)。

旧接口字段（仅历史参考；当前参数校验通过后立即 410，不会创建回复）：

**请求**

```json
{
  "postId": 100,
  "content": "回复内容",
  "is_anonymous": false,
  "session_id": 1,
  "session_secret": "64位hex"
}
```

**响应**

```json
{
  "id": 55,
  "post_id": 100,
  "to_id": null,
  "reply_times": 0,
  "author": "昵称",
  "is_anonymous": false,
  "content": "回复内容",
  "created_at": "..."
}
```

成功后所属贴文的 `reply_times` +1，并刷新 `update_at`。

---

### 22b. POST /posts/v2/comment

🔒 创建回复（App 端，**当前唯一可用**）。`SessionGuard` + `PublishGuard`；`user_id` 由 session 解析，署名取实时 `user_display_id`，请求体不接受 `author` / `user_id`。

**鉴权**：同 [21b](#21b-post-postsv2)，`session_id` / `session_secret` 为 body 必填字段；可选 header `x-publish-id`。

**请求**

```json
{
  "postId": 100,
  "content": "回复内容",
  "is_anonymous": false,
  "session_id": 1,
  "session_secret": "64位hex"
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `postId` | 是 | 整数，所属贴文 id |
| `content` | 是 | 字符串，最长 511，不能为空；会做文本审核 |
| `is_anonymous` | 否 | 默认 `false` |
| `session_id` / `session_secret` | 是 | 同 21b |

**响应** `201`（公开评论对象，**不含** `user_id`）

```json
{
  "is_hidden": false,
  "id": 55,
  "post_id": 100,
  "to_id": null,
  "reply_times": 0,
  "author": "当前显示名或null",
  "is_anonymous": false,
  "content": "回复内容",
  "created_at": "2026-09-29T10:05:00.000Z"
}
```

**错误**

| 状态码 | message / 说明 |
|---|---|
| 400 | `帖子已隐藏或不存在，无法回复` |
| 400 | `无效的发布请求标识` / 参数校验失败（`message` 为数组） |
| 401 | `MISSING_SESSION` / `SESSION_INVALID` |
| 403 | `ACCOUNT_BANNED` / `CONTENT_REJECTED`（见 [统一错误格式](#统一错误格式)） |
| 500 | `发布失败，请检查数据` |
| 503 | `内容审核服务暂不可用，请稍后重试` |

成功后：所属贴文 `reply_times` +1、`update_at` 刷新；若贴文作者不是回复者，会给作者写一条 `reply` 类系统消息（[系统消息 API](#系统消息-api)）。

---

### 23. GET /posts/idList

按条件列出贴文 **id**（仅 id 数组）。带 `search` 时走 Elasticsearch 全文检索。

**Query**

| 参数 | 说明 |
|---|---|
| `search` | 可选，全文检索关键词 |
| `author` | 可选，精确匹配落库 `author` 字符串 |
| `category` | 可选，品类精确匹配（`问答` \| `资料` \| `兴趣` \| `梗图`）；**`默认` 视为不限品类，返回全部**；空字符串视为未传 |
| `dateStart` / `dateEnd` | 可选，ISO 日期，按创建时间区间；**需同时传两个才生效**，只传一个忽略 |
| `offset` | 可选，分页偏移，默认 0 |
| `limit` | 可选，每页条数，上限 200；不传返回全部（无分页） |

不带 `offset` / `limit` 时返回全部 id，向后兼容。所有参数为 **AND** 组合。

**响应**

```json
[120, 119, 118]
```

无结果时为 `[]`。

**`search` 行为（Elasticsearch）**

- 索引名 `posts`；ES 节点地址硬编码在 `src/search/search.module.ts`（`http://localhost:9200`），暂无环境变量
- 检索字段：`title` / `content` / `author`，使用 `multi_match` 查询 + `fuzziness: AUTO`（容忍拼写错误）
- 发帖成功提交后自动写入 ES 索引；历史存量数据需 `syncES` 全量重建（路由 `GET /posts/syncES` 仅 `TEST_MODEL=true` 时开放，否则 404）。重建步骤：带 `TEST_MODEL=true` 重启应用 → `curl 'http://localhost:7300/node/posts/syncES'`（返回 `{message:"同步完成",total,hasErrors}`）→ 恢复正常重启。注意 syncES 只 upsert、不删除，DB 已删帖子的旧文档会残留在 ES（不影响结果，可选清理）
- 与其他条件为 **AND** 关系：先用 ES 得到候选 id 集合，再在 MySQL 叠加 `author` / 时间区间过滤；ES 无命中直接返回 `[]`
- `category` 带 `search` 时在 **ES 层**用 `term` 精确匹配 `category.keyword`（避免拉全量 id 再过滤）；不带 `search` 时在 MySQL 走 `idx_posts_category` 索引等值过滤；`category=默认` 两处均**不加过滤**（视为不限品类）
- 分页（`offset` / `limit`）在 MySQL 侧对最终 id 集合叠加 `skip` / `take`；排序仍为 `created_at` 倒序（MySQL 排序，**非** ES 相关度排序）
- 不带 `search` 时走纯 MySQL 查询

---

### 23b. GET /posts/idListv2

按条件列出贴文**元数据列表**（含分页信息）。查询参数与 [23. GET /posts/idList](#23-get-postsidlist) 完全一致（`search` / `author` / `category` / `dateStart` / `dateEnd` / `offset` / `limit`），组合逻辑相同（AND、`category=默认` 不限品类、ES/MySQL 双路径）。区别仅在返回结构：**v1 返回纯 id 数组，v2 返回对象列表 + total**。

**响应**

```json
{
  "total": 342,
  "offset": 0,
  "limit": 20,
  "items": [
    {
      "id": 100,
      "title": "标题",
      "author": "昵称或null（匿名）",
      "category": "问答",
      "reply_times": 2,
      "created_at": "2026-08-16T08:00:00.000Z",
      "update_at": "2026-08-16T08:00:00.000Z"
    }
  ]
}
```

- `total`：**分页前的完整命中数**（前端分页/展示总量用）
- `offset` / `limit`：回显请求值；未传 `limit` 时为 `null`（返回全部）
- 排序固定 `created_at` 倒序（与 v1 一致）；前端可用 `created_at` / `update_at` 自行排序
- **不返回 `user_id`**（隐私：匿名帖不泄露发帖人身份）

---

### 24. POST /posts/idListUpdate

批量查询贴文的 `update_at`（用于客户端增量刷新）。

**请求**：JSON 数组

```json
[100, 101, 102]
```

**响应**

```json
{
  "100": "2026-07-20T10:00:00.000Z",
  "101": "2026-07-19T08:00:00.000Z"
}
```

空数组 → `{}`。

---

### 25. GET /posts/idListByAuthor/:author

按落库 `author` 字符串查贴文列表（含 `id` / `title` / `update_at` / `category`）。

**响应**

```json
[
  { "id": 100, "title": "标题", "update_at": "...", "category": "默认" }
]
```

---

### 26. GET /posts/:id

获取单帖详情（含图片、附件；`comments` 为评论 id 列表）。

**响应示例**

```json
{
  "id": 100,
  "title": "标题",
  "content": "正文",
  "author": "当前显示名或null",
  "is_anonymous": false,
  "category": "默认",
  "reply_times": 2,
  "created_at": "...",
  "update_at": "...",
  "images": [
    { "id": 1, "post_id": 100, "file_name": "xxx.jpg", "created_at": "..." }
  ],
  "attachments": [
    {
      "id": 1,
      "post_id": 100,
      "file_name": "xxx.txt",
      "source_name": "原始名.txt",
      "created_at": "..."
    }
  ],
  "comments": [55, 56]
}
```

不返回贴文/图片/附件上的 `user_id`。

> `comments` 已剔除隐藏回复，并额外返回 `hidden_comment_ids`（隐藏回复 id 列表）。贴文本身被隐藏时返回 `{ "id": 100, "hidden": true }`，详见 [26b](#26b-get-postsv2id) 与 [隐藏内容字段](#隐藏内容字段)。

---

### 26b. GET /posts/v2/:id

获取单帖详情（App 端路由）。实现与 [26](#26-get-postsid) 完全一致，仅路径不同；新增客户端统一走本接口，便于服务端后续分流。

**响应（可见）**

```json
{
  "is_hidden": false,
  "id": 100,
  "title": "标题",
  "content": "正文",
  "author": "当前显示名或null",
  "is_anonymous": false,
  "category": "默认",
  "reply_times": 2,
  "created_at": "...",
  "update_at": "...",
  "images": [],
  "attachments": [],
  "comments": [55, 56],
  "hidden_comment_ids": [57]
}
```

**响应（贴文被隐藏）**

```json
{ "id": 100, "hidden": true }
```

| 字段 | 说明 |
|---|---|
| `hidden` | 仅贴文不可见时出现，固定 `true`；此时不返回正文、作者等字段 |
| `hidden_comment_ids` | 该贴下已隐藏的回复 id；`comments` 中不含这些 id |
| `is_hidden` | 实体字段，可见时固定 `false`；**不要**用它判断下架 |

---

### 27. GET /posts/comment/:id

获取单条评论（作者规则同贴文）。

**响应**

```json
{
  "id": 55,
  "post_id": 100,
  "to_id": null,
  "reply_times": 0,
  "author": "当前显示名或null",
  "is_anonymous": false,
  "content": "内容",
  "created_at": "..."
}
```

回复本身或其所属贴文被隐藏时，返回：

```json
{ "id": 55, "post_id": 100, "hidden": true }
```

---

### 27b. POST /posts/visibility

批量核对内容是否已不可见（举报下架 / 审核隐藏）。**无需 session**，供客户端刷新本地缓存时使用。单次最多 **200** 个 id。

**请求**

```json
{
  "post_ids": [100, 101],
  "comment_ids": [55, 56]
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `post_ids` | 是 | 整数数组，最多 200 项；可为空数组 |
| `comment_ids` | 是 | 整数数组，最多 200 项；可为空数组 |

> 两个字段都参与校验（未传会 400 `post_ids must be an array` 等），客户端应始终传数组。

**响应**

```json
{
  "hidden_posts": [101],
  "hidden_comments": [56]
}
```

| 字段 | 说明 |
|---|---|
| `hidden_posts` | 已隐藏的贴文 id |
| `hidden_comments` | 自身被隐藏、**或所属贴文被隐藏**的回复 id |

服务端只做两条查询：`posts.is_hidden = 1`、`comments.is_hidden = 1 OR 父帖 is_hidden = 1`。因此：

- 未列出的 id 表示「当前仍可见」；
- **已删除/不存在的 id 不会出现在结果里**（服务端不校验存在性），客户端若要区分「删除」需另行拉详情；
- 不返回原因、时间或举报数量。

---

### 隐藏内容字段

举报/审核下架后，读接口用以下两种形态表达不可见，客户端必须兼容：

| 接口 | 隐藏时的响应 | 说明 |
|---|---|---|
| `GET /posts/:id`、`GET /posts/v2/:id` | `{ "id": 100, "hidden": true }` | 无正文/作者；`comments` 等字段也不返回 |
| `GET /posts/comment/:id` | `{ "id": 55, "post_id": 100, "hidden": true }` | 回复自身隐藏，或所属贴文隐藏 |
| `POST /posts/idListUpdate` | `"101": { "id": 101, "hidden": true }` | 其余 id 仍返回值或 `update_at` |
| `POST /posts/visibility` | `hidden_posts` / `hidden_comments` | 批量核对 |

补充约定：

- 可见贴文/回复会带实体字段 `is_hidden: false`（服务端未剔除），**不要**把它当契约字段；判断下架只用 `hidden`。
- 被隐藏的回复不会再出现在贴文详情的 `comments` 中，其 id 收在 `hidden_comment_ids`。
- 已缓存的旧正文应被本地丢弃（客户端会把这些 id 记入本地隐藏集合）。

---

## 文件 API

### 28. POST /file-processor/upload

🔒 **multipart/form-data** 预上传。字段名 `file`（单文件），可选表单字段 `type`=`image`|`attachment`。

**鉴权（1.2.0 起收紧）**：

- 必须用 header `x-session-id` / `x-session-secret`。**不能**再把 `session_id` / `session_secret` 放进 multipart 表单：`UploadFileDto` 未声明这两个字段，全局 `forbidNonWhitelisted` 会返回 400。
- 可选 header `x-publish-id`（同一上传重试复用，见 [x-publish-id 约定](#x-publish-id-约定)）；服务端用它做审核去重。
- 该路由挂了 `SessionGuard` + `PublishGuard`：账号封禁期间上传直接 403。

限制：multer 层总大小硬上限 **8MB**；业务层 `type=image` ≤8MB、其他（含不传 `type`）≤3.5MB。扩展名白名单：

`asc` `txt` `log` `conf` `nfo` `me` `tsv` `ics` `vcs` `vcf` `c` `h` `cpp` `cxx` `py` `java` `prel` `pl` `lua` `yaml` `yml` `kt` `jpg` `jpeg` `png` `gif` `webp`

其中图片扩展名（`jpg/jpeg/png/gif/webp`）无论 `type` 传什么都会走图片审核；`type=image` 但扩展名不是图片 → 400。

**错误**

| 状态码 | message |
|---|---|
| 400 | `请选择文件` |
| 400 | `文件 'xxx' 格式不正确` |
| 400 | `文件过大` |
| 400 | `图片格式不正确` |
| 401 | `MISSING_SESSION` / `SESSION_INVALID` |
| 403 | `ACCOUNT_BANNED` / `CONTENT_REJECTED` |

> 超过 8MB 时由 multer 抛 `LIMIT_FILE_SIZE`，后端未做错误映射，**实际状态码/文案待确认**（可能 500）。

**响应**

```json
{
  "status": "success",
  "message": "文件xxx预存入完成",
  "originalName": "原名.jpg",
  "filename": "服务端生成文件名.jpg"
}
```

发帖时把 `filename` 填入 `uploaded[].filename`。

---

### 29. GET /file-processor/convert/:variant/\*path

将 `/var/www/img/` 下原图裁剪缩放并转为 WebP（带缓存）。当前仅支持 `variant=2webp`。

**示例**

```text
GET /node/file-processor/convert/2webp/photo/1.png
```

成功直接返回 **WebP 文件字节**（非 JSON）。原图不存在 → 404；不支持的 variant → 400。

---

## 版本 API

### 30. GET /versions/latest

获取最新版本记录。可选 query：`platform`。

**响应**（单条实体，字段为 camelCase）

```json
{
  "id": 1,
  "versionNumber": "1.2.0",
  "platform": "android",
  "title": "更新标题",
  "log": "更新日志",
  "description": "描述",
  "downloadUrl": "https://...",
  "releaseDate": "..."
}
```

---

### 31. GET /versions

获取版本列表（新→旧）。可选 query：`platform`。

**响应**：上表对象的数组。

---

## 其它

### 32. GET /

健康检查 / 占位。

**响应**：`Hello World!`（文本）

---

### 统一错误格式

所有接口的错误响应分三类：

**1）常规 HTTP 错误**（Nest 默认）

```json
{
  "statusCode": 401,
  "message": "MISSING_SESSION",
  "error": "Unauthorized"
}
```

**2）参数校验错误**（全局 `ValidationPipe`：`whitelist` + `transform` + `forbidNonWhitelisted`）

```json
{
  "statusCode": 400,
  "message": ["title must be a string", "property foo should not exist"],
  "error": "Bad Request"
}
```

多字段失败时 `message` 是**数组**；请求体中出现 DTO 未声明的字段（如把 `session_id` 放进私信/上传的 body）也会 400。

**3）内容安全 / 封禁错误**（`ContentSafetyService`，403，body **没有** `statusCode`）

```json
{
  "code": "CONTENT_REJECTED",
  "message": "内容安全策略命中：porn,abuse",
  "banned_until": null,
  "permanent": false
}
```

```json
{
  "code": "ACCOUNT_BANNED",
  "message": "账号已封禁，禁止一切发布行为，解禁时间：2026-10-01T12:00:00.000Z",
  "banned_until": "2026-10-01T12:00:00.000Z",
  "permanent": false
}
```

| 字段 | 说明 |
|---|---|
| `code` | `CONTENT_REJECTED`（本次内容未过审）或 `ACCOUNT_BANNED`（账号封禁中） |
| `message` | 拒绝原因 / 封禁提示（永久封禁时为「账号已永久封禁，禁止一切发布行为」） |
| `banned_until` | 解禁时间（ISO8601）；永久封禁为 `null`。可能残留**已过期**的历史时间，判断当前是否封禁请看 `code`，不要只看该字段 |
| `permanent` | 是否永久封禁 |

**新增接口涉及的错误码**

| 状态码 | 错误标识 / message | 出现位置 |
|---|---|---|
| 400 | 参数校验失败（`message` 为字符串数组） | 全部带 DTO 的接口 |
| 401 | `MISSING_SESSION` | 未携带 session 的受保护接口 |
| 401 | `SESSION_INVALID` | session 不存在 / secret 不匹配 |
| 403 | `ACCOUNT_BANNED` | 发帖、回复、上传、头像、改名、私信发送 |
| 403 | `CONTENT_REJECTED` | 同上（内容未过审） |
| 400 | `无效的发布请求标识` | `x-publish-id` 格式非法 |
| 404 | `会话不存在` / `用户不存在` / `消息不存在` / `帖子不存在` / `回复不存在` | 私信、系统消息、举报 |
| 429 | `发送太快，请稍后重试` / `头像上传过于频繁，请稍后重试` | 私信发送、头像上传 |
| 503 | `内容审核服务暂不可用，请稍后重试` 等 | 审核依赖不可用 / 超时 |

**违规累计与封禁（服务端策略，供客户端解释 403）**

- 每次审核拒绝 `consecutive_failures` +1；未处于处罚期的用户累计 **3 次**触发首次封禁 **1 天**，之后按 **7 天 → 30 天 → 永久** 升级。
- 已进入处罚等级（曾封禁过）的用户，**下一次**拒绝即升级，不再重新累计 3 次。
- 审核通过只清零连续失败计数，**不降**处罚等级；同一 `x-publish-id` / `client_message_id` 的重试只记一次。
- 封禁只限制「发布/上传/发私信」等写入，不影响阅读与收取。

---

### x-publish-id 约定

部分写接口挂了 `PublishGuard`，支持可选 header `x-publish-id`：

| 接口 | 是否校验 |
|---|---|
| `POST /posts/v2` | 是 |
| `POST /posts/v2/comment` | 是 |
| `POST /user/avatar` | 是 |
| `POST /user/rename` | 是 |
| `POST /file-processor/upload` | 是 |

其余接口（登录、私信发送、举报等）不挂 `PublishGuard`，传了也不会被校验。

规则（`src/moderation/publish.guard.ts`）：

- 缺省时服务端生成随机 UUID；一旦传入，必须匹配 `^[0-9a-f-]{36}$`（大小写不敏感，UUID 形状即可），否则 `400 无效的发布请求标识`。
- 值会小写化后作为本次请求的 `request_key`，用于**审核拒绝去重**：同一用户 + 同一场景 + 同一 key **上次被拒**时，重复请求直接复用原拒绝结论，不重复调用审核、也不重复累计违规。
- 注意只缓存**拒绝**结论，通过不缓存：同一 key 在通过后再次提交仍会重新审核并可能创建重复内容（因此它不是发帖幂等键）。
- 因此**同一次发布的重试必须复用同一个 key**；改动正文/图片后应换新 key（否则会拿到旧结论）。
- 它**不是发帖幂等键**：审核通过后重复提交仍会创建多条贴文/回复。私信的消息级幂等请用 `client_message_id`（[35](#35-post-messagesdmconversationsidmessages)）。
- 该 guard 同时会在进入业务前检查封禁状态，封禁中直接 403 `ACCOUNT_BANNED`。

---

## 私信 API

私信控制器前缀 `messages/dm`，全部接口挂 `SessionGuard`。

**鉴权**：必须用 header `x-session-id` / `x-session-secret`。这些 DTO 都**没有**声明 `session_id` / `session_secret`，全局 `forbidNonWhitelisted` 会把 body 里的 session 字段判为非法（400）。session 失效返回 401，客户端应清空该账号本地消息缓存并要求重新登录。

**分页**：会话列表每页最多 **30**，消息历史每页最多 **50**；`before_*` 与 `after_*` 不能同时传（400 `不能同时指定向前和向后游标`）。

**公共对象**

会话摘要（列表项，`GET /messages/dm/conversations`）：

| 字段 | 说明 |
|---|---|
| `id` | 会话 id |
| `peer_user_id` | 对方 `user_id` |
| `last_seq` | 会话最大消息序号（无消息为 0） |
| `updated_at` | 会话更新时间 |
| `peer` / `self` | 双方公开资料：`user_id`、`user_display_id`、`avatar_filename`、`avatar_url`（无头像为 `null`） |
| `pinned` / `muted` / `blocked` | 我这一侧的置顶 / 免打扰 / 拉黑 |
| `last_read_seq` | 我的已读游标 |
| `send_disabled` | 我的账号是否处于发布封禁（`ContentSafetyService.active`） |
| `banned_until` / `permanent` | 解禁时间 / 是否永久封禁 |
| `can_send` | 我能否发送：未被任一方拉黑且账号未封禁 |
| `unread_count` | 该会话未读数（只统计对方消息；**不**因免打扰归零，免打扰只在全局 `GET /messages/dm/unread` 的 `unread_count` 中排除） |
| `last_message` | 最近一条消息 `{content(截断 120 字), created_at}`；无消息为 `null` |
| `sync_hash` | 状态核对用 SHA-256（64 位 hex） |

会话详情（历史 / 偏好设置返回）：`peer`、`self`、`pinned`、`last_read_seq`、`muted`、`blocked`、`send_disabled`、`banned_until`、`permanent`、`can_send`（不含会话 id 与未读数）。

消息对象（`dm_messages` 行）：`id`、`conversation_id`、`seq`、`sender_id`、`client_message_id`、`content`、`created_at`。

---

### 33. GET /messages/dm/conversations

会话列表。默认按「置顶优先、id 倒序」；传 `after_id` 时改为 `id` 升序做增量补齐。

**Query**

| 参数 | 说明 |
|---|---|
| `before_id` | 可选，向前翻页：取该 id 之前（更旧）的会话 |
| `before_pinned` | 可选，`'0'` \| `'1'`，与 `before_id` 配合定位置顶分组边界 |
| `after_id` | 可选，增量：取 id 大于该值的会话（升序） |
| `after_time` | DTO 接受 ISO8601，但当前实现未使用（**待确认**是否为遗漏）；增量请用 `after_id` |

**响应**

```json
{
  "user_id": 7,
  "items": [
    {
      "id": 12,
      "peer_user_id": 9,
      "last_seq": 42,
      "status": "accepted",
      "requested_by": null,
      "requested_at": null,
      "accepted_at": null,
      "rejected_at": null,
      "is_requester": false,
      "updated_at": "2026-09-29T10:00:00.000Z",
      "peer": {
        "user_id": 9,
        "user_display_id": "对方",
        "avatar_filename": "0f0e...c1.jpg",
        "avatar_url": "https://tree.leisure.xin/resources/media/user-icon/0f0e...c1.jpg"
      },
      "self": { "user_id": 7, "user_display_id": "我", "avatar_filename": null, "avatar_url": null },
      "pinned": false,
      "last_read_seq": 40,
      "muted": false,
      "blocked": false,
      "send_disabled": false,
      "banned_until": null,
      "permanent": false,
      "can_send": true,
      "unread_count": 2,
      "last_message": { "content": "最近一条消息（最多 120 字）", "created_at": "2026-09-29T09:59:00.000Z" },
      "sync_hash": "64位hex"
    }
  ],
  "has_more": false,
  "next_after_id": 12,
  "next_before_id": null,
  "next_before_pinned": null
}
```

| 字段 | 说明 |
|---|---|
| `has_more` | 仅 `after_id` 增量时有意义：`true` 表示还有下一页，继续带 `after_id=next_after_id` |
| `status` | 私信请求状态：`pending` 待接受、`accepted` 已接受（可直接发送）、`rejected` 已拒绝（发起方 24 小时冷却） |
| `requested_by` | 发起请求的 `user_id`，`status` 为 `accepted` 的老会话为 `null` |
| `is_requester` | 当前用户是否是该请求的发起方，决定 UI 显示「等待对方接受」还是「同意/拒绝」 |
| `can_send` | 是否允许发送：`status != 'accepted'`、任一方拉黑、处罚期内均为 `false` |
| `next_after_id` | 本页最后一条 id（无结果时回显请求值） |
| `next_before_id` | 本页最后一条 id，可作为下一次 `before_id`；不足一页（没有更旧数据）为 `null` |
| `next_before_pinned` | 与 `next_before_id` 配套的分组值（`0`/`1`），没有更多为 `null` |

> 不带游标时按 `pinned DESC, id DESC` 倒序返回（最新在前），`next_after_id` 是**最旧**一条，不能直接当增量游标；增量请传 `after_id`（此时改为升序，`has_more` 才有意义）。

**错误**：400 `不能同时指定向前和向后游标`；401 `MISSING_SESSION` / `SESSION_INVALID`。

---

### 34. GET /messages/dm/conversations/:id/messages

会话消息历史。默认倒序（最新在前）；传 `after_seq` 时升序增量。

**Query**

| 参数 | 说明 |
|---|---|
| `before_seq` | 可选，加载更旧消息（`seq` 小于该值） |
| `after_seq` | 可选，增量补齐（`seq` 大于该值） |
| `after_time` | 可选，ISO8601；仅用于无结果时回填 `cutoff_time`，增量以 `after_seq` 为准 |

**响应**

```json
{
  "user_id": 7,
  "peer": { "user_id": 9, "user_display_id": "对方", "avatar_filename": null, "avatar_url": null },
  "self": { "user_id": 7, "user_display_id": "我", "avatar_filename": null, "avatar_url": null },
  "pinned": false,
  "last_read_seq": 40,
  "muted": false,
  "blocked": false,
  "send_disabled": false,
  "banned_until": null,
  "permanent": false,
  "can_send": true,
  "items": [
    {
      "id": 900,
      "conversation_id": 12,
      "seq": 42,
      "sender_id": 9,
      "client_message_id": "3f2c...9a",
      "content": "在吗",
      "created_at": "2026-09-29T10:00:00.000Z"
    }
  ],
  "has_more": false,
  "next_after_seq": 42,
  "cutoff_time": "2026-09-29T10:00:00.000Z",
  "next_before_seq": null
}
```

| 字段 | 说明 |
|---|---|
| `has_more` | 仅 `after_seq` 增量时有意义 |
| `next_after_seq` | 本页最后一条 `seq`（无结果回显请求值） |
| `cutoff_time` | 本页最后一条的 `created_at`；无结果时为 `after_time` |
| `next_before_seq` | 本页最后一条 `seq`，可作为下一次 `before_seq`；不足一页为 `null` |

> 默认倒序返回（最新在前），`next_after_seq`/`cutoff_time` 取的是**最旧**一条；增量必须传 `after_seq`（此时升序，`has_more` 才有意义）。

**错误**：400 `不能同时指定向前和向后游标`、404 `会话不存在`、401 session 相关。

---

### 35. POST /messages/dm/conversations/:id/messages

发送私信。文本先过审核，通过后才写库并投递给对方。

**请求**

```json
{
  "client_message_id": "3f2c8d1e-6b7a-4c2f-9d10-1a2b3c4d5e6f",
  "content": "在吗"
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `client_message_id` | 是 | **UUID v4**（`IsUUID('4')`），消息级幂等键；重试必须复用，客户端本地用它匹配「发送中/已确认」 |
| `content` | 是 | 1–2000 字（服务端 `trim` 后校验；空串 400） |

**响应** `201`（刚写入的消息对象）

```json
{
  "id": 901,
  "conversation_id": 12,
  "seq": 43,
  "sender_id": 7,
  "client_message_id": "3f2c8d1e-6b7a-4c2f-9d10-1a2b3c4d5e6f",
  "content": "在吗",
  "created_at": "2026-09-29T10:01:00.000Z"
}
```

**幂等规则**

- 同一 `sender_id + client_message_id` 重复提交：内容与会话一致 → 直接返回原消息（不重复投递、不重复计数）。
- 已成功发送的 UUID 用于**其他内容或会话** → 409 `消息标识已用于其他内容，请刷新后重试`（比较的是 `trim` 后的内容）。
- 审核拒绝会按 `client_message_id` 记一次；重试同一 UUID **不比对内容**，直接返回原拒绝结论（`CONTENT_REJECTED`，若已升级封禁则为 `ACCOUNT_BANNED`）。
- 审核通过并成功发送会清零「连续审核失败」计数；重放历史成功 UUID 不会清零。

**错误**

| 状态码 | message / 说明 |
|---|---|
| 400 | `请输入 1–2000 字的消息`、参数校验失败 |
| 401 | `MISSING_SESSION` / `SESSION_INVALID` |
| 403 | `当前无法向该用户发送私信`（任一方拉黑） |
| 403 | `ACCOUNT_BANNED` / `CONTENT_REJECTED`（body 带 `code`，见 [统一错误格式](#统一错误格式)） |
| 403 | `对方接受私信请求后才能发送消息`（发起方等待中）/ `请先接受对方的私信请求`（接收方未处理） |
| 404 | `会话不存在` |
| 409 | `消息标识已用于其他内容，请刷新后重试` / `会话消息数已达上限` |
| 429 | `发送太快，请稍后重试`（同一发送者跨会话 1 秒内只能发一条） |
| 503 | `私信审核超时，请稍后重试` / `审核服务不可用，请稍后重试`（或上游 moderation 返回的 `reason`）；**不**累计违规 |

> 当前后端只返回 `CONTENT_REJECTED` / `ACCOUNT_BANNED`；客户端 `dm_chat_page.dart` 仍兼容判断旧标识 `DM_SEND_DISABLED`，但服务端已不再返回。

---

### 36. POST /messages/dm/conversations

创建（或取回）与某用户的私信会话。会话按用户对归一化（`min(user)` / `max(user)`），因此双方重复调用只会得到一个会话。

**陌生私信规则（2026-10-20 起）**

- 新建会话一律是 `status = "pending"` 的**私信请求**：请求方先发出请求，接收方接受后才能互发消息。
- 请求**不带附言**；发起方在请求等待期间调用发送接口会得到 403。
- 双方之间已有 `accepted` 会话时（含 1.2.0 之前创建的老会话）直接复用，不会退回请求状态。
- 接收方拒绝后进入 `rejected`；同一请求方 **24 小时**内重复调用本接口返回 429，到期后可重新发起 `pending`。
- 请求被接受或拒绝都会实时推送给双方。

**请求**

```json
{ "peer_user_id": 9 }
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `peer_user_id` | 是 | 对方 `user_id`（1–2147483647） |

**响应**（新建与已存在均返回 `201`）

```json
{
  "user_id": 7,
  "conversation": {
    "id": 12,
    "peer_user_id": 9,
    "last_seq": 0,
    "status": "pending",
    "requested_by": 7,
    "requested_at": "2026-10-20T12:00:00.000Z",
    "accepted_at": null,
    "rejected_at": null,
    "is_requester": true,
    "can_send": false
  }
}
```

**错误**

| 状态码 | message |
|---|---|
| 400 | `不能给自己发送私信` |
| 401 | session 相关 |
| 403 | `当前无法向该用户发送私信`（任一方拉黑） |
| 404 | `用户不存在` |
| 429 | `请求过于频繁，请 24 小时后再试`（被拒绝后的冷却期内重复发起） |

> `POST /messages/dm/conversations/from-post` 用凭 `post_id` 找作者后走同一套创建逻辑，返回结构与本接口一致（作者匿名的贴文返回 404，不暴露身份）。

---

### 36.1 POST /messages/dm/conversations/:id/accept

接收方接受私信请求，会话转为 `accepted`，双方立即可发送。

**请求**：无 body。

**响应**

```json
{ "conversation": { "id": 12, "status": "accepted", "can_send": true } }
```

**错误**

| 状态码 | message |
|---|---|
| 400 | `该私信请求已失效`（不是 `pending`，例如已拒绝或已接受） |
| 403 | `不能接受自己发出的私信请求`（发起方不能自己接受） |
| 404 | `会话不存在`（非会话参与者同样返回 404） |

---

### 36.2 POST /messages/dm/conversations/:id/reject

接收方拒绝私信请求，会话转为 `rejected`；发起方 24 小时后可重新申请。

**请求**：无 body。

**响应**

```json
{ "conversation": { "id": 12, "status": "rejected", "can_send": false } }
```

**错误**：400 `该私信请求已失效`、403 `不能拒绝自己发出的私信请求`、404 `会话不存在`。

> 拒绝不删除历史数据；1.2.0 之前的会话默认为 `accepted`，不会被重新置为请求状态。

---

### 37. POST /messages/dm/conversations/:id/read

推进会话已读游标。服务端取 `max(旧值, min(last_read_seq, conversation.last_seq))`，**只前进不后退**。

**请求**

```json
{ "last_read_seq": 42 }
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `last_read_seq` | 是 | 已读到的消息 `seq`（0–4294967295）；服务端只前进不后退，传 0 不会清空或回退 |

**响应**：`{ "success": true }`

**错误**：400 参数校验、404 `会话不存在`、401 session 相关。

---

### 38. GET /messages/dm/conversations/:id/unread

单会话未读数。

**响应**

```json
{ "unread_count": 2, "muted": false, "blocked": false }
```

`unread_count` 只统计 `sender_id != 我` 且 `seq > last_read_seq` 的消息。

**错误**：404 `会话不存在`、401 session 相关。

---

### 39. GET /messages/dm/unread

全局未读汇总（**含系统消息未读**）。

**响应**

```json
{ "user_id": 7, "unread_count": 5, "total_unread_count": 9, "pending_request_count": 1 }
```

| 字段 | 说明 |
|---|---|
| `unread_count` | 私信未读（**不含**已免打扰会话）+ 系统消息未读 |
| `total_unread_count` | 私信未读（**含**免打扰会话）+ 系统消息未读 |
| `pending_request_count` | 待我处理的私信请求数（只统计 `requested_by <> 我` 的 `pending` 会话，不计入上面两个未读数） |

`systemCount` 来自 [44. GET /messages/system/summary](#44-get-messagessystemsummary) 的 `unread_count`。

---

### 40. POST /messages/dm/read-all

一键已读：把所有会话的 `last_read_seq` 推到各自 `last_seq`，同时把全部**可见**系统消息标记已读（同一事务）。

**响应**：`{ "success": true }`

> 事务提交后新产生的消息仍为未读；通知走实时事件，不保证送达。

---

### 41. GET /messages/dm/pinned

只返回我置顶的会话 id（避免重传正文），用于多设备发现「旧会话被置顶」。

**响应**

```json
{ "ids": [12, 18] }
```

---

### 42. POST /messages/dm/conversations/:id/preferences

设置置顶 / 免打扰 / 拉黑。三项至少传一项，否则 400 `请选择设置项`。

**请求**（可只传其中一项）

```json
{ "pinned": true, "muted": false, "blocked": false }
```

**响应**：会话详情对象（字段同 [34](#34-get-messagesdmconversationsidmessages) 的 `peer`…`can_send`）

```json
{
  "peer": { "user_id": 9, "user_display_id": "对方", "avatar_filename": null, "avatar_url": null },
  "self": { "user_id": 7, "user_display_id": "我", "avatar_filename": null, "avatar_url": null },
  "pinned": true,
  "last_read_seq": 42,
  "muted": false,
  "blocked": false,
  "send_disabled": false,
  "banned_until": null,
  "permanent": false,
  "can_send": true
}
```

**错误**：400 `请选择设置项`、404 `会话不存在`、401 session 相关。

---

### 43. POST /messages/dm/conversations/state

增量状态核对：客户端提交本地缓存的 `(id, sync_hash)`，服务端只返回**有变化**的会话；内容不可再访问的 id 放入 `removed_ids`。

**请求**

```json
{
  "known": [
    { "id": 12, "hash": "64位hex" },
    { "id": 18, "hash": "64位hex" }
  ]
}
```

| 字段 | 说明 |
|---|---|
| `known` | 最多 200 项；空数组直接返回空结果 |
| `known[].hash` | 上次响应的 `sync_hash`；首次可传 64 个 `0` 强制取回 |

**响应**

```json
{ "items": [], "removed_ids": [18] }
```

- `items`：变动后的完整会话摘要（含新 `sync_hash`）。
- `removed_ids`：不再属于我 / 已不存在的会话 id，客户端应删本地缓存。
- `sync_hash` 计算：`SHA-256(JSON.stringify(会话对象))`，计算时对象**不含** `sync_hash` 本身。

**错误**：400 参数校验（最多 200 项）、401 session 相关。

---

### 私信实时通知

长连接见 [附录 E](#附录-e-realtime--socketio)。服务端只推送「有变化」的信号，**不携带正文**；收到后仍需走 HTTP 拉取（HTTP 会重新校验成员资格）。

| 事件 | payload | 触发 |
|---|---|---|
| `dm.changed` | `{ "conversation_id": 12, "notify": true }` | 新私信、已读游标变化、置顶/免打扰/拉黑变化 |
| `system.changed` | `{}` | 新增系统消息 / 审核与举报通知 |

`conversation_id = 0` 表示「全部会话」（`read-all` 触发），收到后整体刷新会话列表。

`notify` 为 `false` 时只静默刷新、不弹本地通知：可能因为对端免打扰/拉黑，也可能是发给发送者本人的回执。事件鉴权失败会直接断开连接。

---

## 系统消息 API

控制器前缀 `messages/system`，全部接口挂 `SessionGuard`，鉴权同私信（**必须 header**，body 带 session 字段会 400）。

**可见性**：一条系统消息对用户可见的条件是

- `recipient_id = 我`，或
- `recipient_id IS NULL` 且 `category = announcement`（全体公告）。

**分类**

| `category` | 含义 | 典型来源 |
|---|---|---|
| `announcement` | 公告 | 管理员公告（`recipient_id` 为 `null`） |
| `moderation` | 审核与举报 | 内容未过审、账号封禁、举报处理结果、自动隐藏 |
| `reply` | 回复通知 | 我的贴文收到新回复 / 二次回复 |

**系统消息对象**

| 字段 | 说明 |
|---|---|
| `id` | 消息 id |
| `recipient_id` | 接收者；全体公告为 `null` |
| `category` | 三个分类之一 |
| `event_key` | 服务端去重键（如 `reply:55:7`、`report-result:9`） |
| `title` / `content` | 标题 / 正文（关联内容被隐藏后，正文会被替换为「原文不再展示」类文案） |
| `post_id` / `comment_id` | 关联贴文 / 回复，可为 `null` |
| `created_at` | 创建时间 |
| `is_read` | 当前用户是否已读 |
| `sync_hash` | 状态核对用 SHA-256 |

---

### 44. GET /messages/system/summary

分类未读摘要。

**响应**

```json
{
  "counts": { "announcement": 0, "moderation": 1, "reply": 2 },
  "unread_count": 3
}
```

`counts` 始终包含三个 key（无未读为 0）；`unread_count` 为三者之和。

---

### 45. GET /messages/system

分类列表。默认 `id` 倒序，每页最多 **30**；传 `after_id` 时升序增量。

**Query**

| 参数 | 必填 | 说明 |
|---|---|---|
| `category` | 是 | `announcement` \| `moderation` \| `reply`；缺失或非法 400 |
| `before_id` | 否 | 加载更旧消息 |
| `after_id` | 否 | 增量补齐 |
| `after_time` | 否 | ISO8601；仅用于无结果时回填 `cutoff_time` |

**响应**

```json
{
  "items": [
    {
      "id": 10,
      "recipient_id": 7,
      "category": "reply",
      "event_key": "reply:55:7",
      "title": "你的帖子收到新回复",
      "content": "《标题》收到新回复：\n内容",
      "post_id": 100,
      "comment_id": 55,
      "created_at": "2026-09-29T10:05:00.000Z",
      "is_read": false,
      "sync_hash": "64位hex"
    }
  ],
  "has_more": false,
  "next_after_id": 10,
  "cutoff_time": "2026-09-29T10:05:00.000Z",
  "next_before_id": null
}
```

| 字段 | 说明 |
|---|---|
| `has_more` | 仅 `after_id` 增量时有意义 |
| `next_after_id` | 本页最后一条 id（无结果回显请求值） |
| `cutoff_time` | 本页最后一条 `created_at`；无结果时为 `after_time` |
| `next_before_id` | 本页最后一条 id，可作为下一次 `before_id`；不足一页为 `null` |

> 默认按 `id` 倒序（最新在前），`next_after_id`/`cutoff_time` 取的是**最旧**一条；增量请传 `after_id`（此时升序，`has_more` 才有意义）。

**错误**：400 `不能同时指定向前和向后游标` / 参数校验、401 session 相关。

---

### 46. POST /messages/system/state

按分类做增量状态核对（语义同 [43](#43-post-messagesdmconversationsstate)）。

**请求**

```json
{
  "category": "reply",
  "known": [{ "id": 10, "hash": "64位hex" }]
}
```

| 字段 | 说明 |
|---|---|
| `category` | 必填，三个分类之一 |
| `known` | 最多 200 项；`hash` 为上次响应的 `sync_hash` |

**响应**

```json
{ "items": [], "removed_ids": [10] }
```

`removed_ids` 表示不可再访问（被删除、不再可见，或不属于该 `category`）的消息 id。

---

### 47. POST /messages/system/:id/read

标记单条系统消息已读（幂等，重复调用不报错）。

**响应**：`{ "success": true }`

**错误**：404 `消息不存在`（不存在或对我不可见）、401 session 相关。

---

## 举报 API

### 48. POST /posts/reports

举报贴文或回复。**须登录**；`SessionGuard` 只从 header 读 session（`ReportDto` 未声明 session 字段，body 带会被 400）。

**请求**

```json
{
  "target_type": "post",
  "target_id": 100,
  "reason": "垃圾广告"
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `target_type` | 是 | `post` \| `comment` |
| `target_id` | 是 | 目标 id；`comment` 时须为回复 id |
| `reason` | 是 | 1–500 字，服务端 `trim` 后校验 |

**响应**

```json
{ "duplicate": false, "hidden": true, "post_id": 100 }
```

| 字段 | 说明 |
|---|---|
| `duplicate` | 我此前是否已举报过同一目标（同一用户对同一目标只留一条记录） |
| `hidden` | 举报后目标是否已不可见（达到阈值自动隐藏，或本来就已隐藏） |
| `post_id` | 目标所属贴文 id（`target_type=post` 时即 `target_id`） |

**处理规则**

1. 目标不存在 → 404（`回复不存在` / `帖子不存在` / `内容不存在`）。
2. 目标本身或所属贴文**已隐藏** → 不新增记录，直接返回 `hidden: true`（`duplicate` 视此前是否举报过）。
3. 同一用户重复举报 → 不重复计数，返回 `duplicate: true`。
4. 同一目标累计 **3 名不同用户**举报 → 自动隐藏：
   - 贴文：`posts.is_hidden = 1`；回复：`comments.is_hidden = 1`，并刷新所属贴文 `update_at`；
   - 给每位举报人写 `moderation` 系统消息（标题「举报处理结果」）；
   - 给内容作者写 `moderation` 系统消息（标题「内容已自动隐藏」）；
   - 该内容此前产生的 `reply` 通知正文被替换为「关联内容已隐藏，原文不再展示。」
5. 自动隐藏**不代表人工审核结论**；当前没有申诉/撤销接口，也没有公开的管理员裁决接口。

**错误**

| 状态码 | message |
|---|---|
| 400 | `请填写 1–500 字举报原因`、参数校验失败 |
| 401 | `MISSING_SESSION` / `SESSION_INVALID` |
| 404 | `回复不存在` / `帖子不存在` / `内容不存在` |

---

## 头像 API

### 49. POST /user/avatar

上传并**同步**审核头像。审核通过才写库并返回正式地址；旧头像文件在成功后删除。

**请求**：`multipart/form-data`

| 部分 | 说明 |
|---|---|
| `file` | 必填，单个文件，字段名固定 `file`；**仅接受 512×512 JPEG**（客户端先裁剪） |
| header `x-session-id` / `x-session-secret` | 必填（`SessionGuard`） |
| header `x-publish-id` | 可选，审核去重键（见 [x-publish-id 约定](#x-publish-id-约定)） |

限制（`avatarUploadOptions`）：

- 文件大小 ≤ **5MB**；
- 只接受 1 个文件；**不接受额外表单字段**（`fields: 0`，多传字段会触发 multer 限制而失败，具体状态码待确认）；
- 必须是 JPEG（首字节 `FF D8 FF`）且宽高都等于 512，否则 400；
- 服务端会完整解码校验，损坏/截断图片同样 400；
- 每用户 **10 秒**内只能上传一次（Redis `avatar:upload:<user_id>`）。

**响应** `200`

```json
{ "avatar_url": "https://tree.leisure.xin/resources/media/user-icon/0f0e...c1.jpg" }
```

`avatar_url` 同时出现在 [7. POST /user/profile](#7-post-userprofile) 与私信的 `peer` / `self` 中；未上传或审核未通过为 `null`。

**错误**

| 状态码 | message / 说明 |
|---|---|
| 400 | `请选择头像图片` |
| 400 | `头像不能超过 5MB`（multer 的 5MB 上限通常先拦截，可能看不到这条） |
| 400 | `头像必须为裁剪后的 512×512 JPEG 图片` |
| 400 | `头像尺寸必须为 512×512，请在客户端重新裁剪` |
| 400 | `头像文件无效，请在客户端重新裁剪` |
| 400 | `无效的发布请求标识`（`x-publish-id` 格式非法） |
| 401 | `MISSING_SESSION` / `SESSION_INVALID` / `USER_NOT_FOUND` |
| 403 | `ACCOUNT_BANNED` / `CONTENT_REJECTED`（审核未通过；`code` 见统一错误格式） |
| 429 | `头像上传过于频繁，请稍后重试` |
| 503 | `头像审核超时，请稍后重试`（服务端 45 秒）/ `头像校验服务暂时不可用` / `内容审核服务暂不可用，请稍后重试` |

> 客户端 HTTP 超时按 **90 秒**设置（审核在请求内完成）。超过 5MB、多文件、额外字段会先被 multer 拦截（`LIMIT_FILE_SIZE` / `LIMIT_FILE_COUNT` / `LIMIT_FIELD_COUNT`），但后端未做错误映射，**实际状态码与响应体待确认**（可能 500，且不是上表的业务文案）。

---

## 绑定状态说明

绑定**只**在 `/user/login` 或 `/user/binding/create` 时创建或复活；**只**在 `/user/binding/delete`（及到期正式解绑）时删除。`/user/register` 不建绑。

| status | 含义 |
|---|---|
| `active` | 正常绑定 |
| `unbind_pending` | **当前登录本机**解绑等待中（**2 小时**）；期间仍可申请 session |
| `unbound` | 已解绑；不出现在列表；`TEST_MODEL=false` 时 2 天内不可通过 login / binding/create 再绑定同一对 |

主设备：`users.primary_device_id`（注册时第一台设备），**不可解绑**；可通过 `binding/primary-transfer` 申请迁移（2 天后生效，期间可取消）。

限额：每用户最多 5 台设备，每设备最多 3 个用户（`active` + `unbind_pending` 计入）。

| 规则 | 是否受 `TEST_MODEL` 影响 |
|---|---|
| 主设备不可解绑 | **否** |
| **本机** `binding/delete` → 等待 **2 小时**再 `unbound` | **否** |
| **其他非主设备** `binding/delete` → 立刻 `unbound` | 不适用 |
| `unbound` 后再 login / binding/create 的再绑定冷却（2 天） | **是**：`true` 关闭 / `false` 开启 |
| 切号后 `session:device_owner` 锁（2 天） | **否** |

在 `.env` 中配置再绑定冷却，例如测试：`TEST_MODEL=true`；正式：`TEST_MODEL=false`。修改后需重启服务。

---

## login / binding/create / session/create 对比

| | `POST /user/login` | `POST /user/binding/create` | `POST /user/session/create` |
|---|---|---|---|
| 用途 | 建绑 + 轮换 secret | 建绑 + 校验旧 secret | 拿 session / 切号 |
| 请求 | `user_token` + `fingerprint_hash` | + `device_secret` | `user_token` + `device_secret` + `fingerprint_hash` |
| 建绑 | 是 | 是 | 否（须已绑定） |
| 轮换 secret | **是** | **否** | 否 |
| 签发 session | 否 | 否 | **是** |
| `device_owner` 异用户锁 | 拒绝 | 拒绝 | 拒绝；切号成功则写入 2 天锁 |

注意：`login` 会改写该设备的 `device_secret_hash`，本机其他账户若仍用旧 secret 调 `session/create` / `binding/create` 会失败，需改用最新 secret 或再 `login`。

---

## 附录 A: 设备指纹结构

### 顶层

```typescript
{
  platform: "android" | "ios",
  android?: AndroidFingerprint,   // platform=android 时必填
  ios?: IosFingerprint            // 暂不支持
}
```

### AndroidFingerprint

| 分组 | 字段 | 类型 |
|---|---|---|
| `build` | `board` `bootloader` `brand` `device` `display` `fingerprint` `hardware` `host` `id` `manufacturer` `model` `product` `name` `tags` `type` | `string` |
| `version` | `baseOS?` `codename` `incremental` `release` `securityPatch?` | `string` |
| | `previewSdkInt?` `sdkInt` | `number` |
| `abi` | `supported32BitAbis` `supported64BitAbis` `supportedAbis` | `string[]` |
| `hardware` | `isPhysicalDevice` `isLowRamDevice` | `boolean` |
| | `freeDiskSize` `totalDiskSize` `physicalRamSize` `availableRamSize` | `number` |
| | `serialNumber` `systemFeatures` | `string` / `string[]` |

所有字段由客户端通过 `device_info_plus` 采集后原样提交，不要自行计算 hash。

### 示例

```json
{
  "platform": "android",
  "android": {
    "build": {
      "board": "kalama",
      "brand": "google",
      "device": "husky",
      "model": "Pixel 8 Pro",
      "manufacturer": "Google",
      "product": "husky",
      "fingerprint": "google/husky/husky:14/...",
      "hardware": "qcom",
      "host": "abfarm",
      "id": "AP2A.240605.024",
      "name": "husky",
      "type": "user",
      "tags": "release-keys",
      "bootloader": "gki",
      "display": "AP2A.240605.024"
    },
    "version": {
      "baseOS": "android",
      "codename": "REL",
      "incremental": "1234567",
      "release": "14",
      "sdkInt": 34,
      "securityPatch": "2024-06-05"
    },
    "abi": {
      "supported32BitAbis": [],
      "supported64BitAbis": ["arm64-v8a"],
      "supportedAbis": ["arm64-v8a"]
    },
    "hardware": {
      "isPhysicalDevice": true,
      "isLowRamDevice": false,
      "freeDiskSize": 100000000000,
      "totalDiskSize": 128000000000,
      "physicalRamSize": 12000000000,
      "availableRamSize": 5000000000,
      "serialNumber": "unknown",
      "systemFeatures": ["android.hardware.camera"]
    }
  }
}
```

---

## 附录 B: fingerprint_hash 计算方法

服务端计算，客户端不需要实现。

### 算法

```
fingerprint_hash = SHA-256(values.join('|'))
```

### 参与字段（Android）

```
build_board
build_bootloader
build_brand
build_device
build_hardware
build_host
build_manufacturer
build_model
build_product
build_tags
build_type
abi_supported_abis           → 数组 sort 后用 ',' join
abi_supported_32bit          → 数组 sort 后用 ',' join
abi_supported_64bit          → 数组 sort 后用 ',' join
hw_is_physical_device
hw_is_low_ram_device
hw_physical_ram_size
hw_total_disk_size
hw_serial_number             → 为 null / "unknown" / 空字符串时跳过
hw_system_features           → 数组 sort 后用 ',' join
```

### 伪代码

```
input = [
  build_board, build_bootloader, build_brand, build_device,
  build_hardware, build_host, build_manufacturer, build_model,
  build_product, build_tags, build_type,
  abi_supported_abis.sort().join(','),
  abi_supported_32bit.sort().join(','),
  abi_supported_64bit.sort().join(','),
  hw_is_physical_device,
  hw_is_low_ram_device,
  hw_physical_ram_size,
  hw_total_disk_size,
  // hw_serial_number 仅当非空且非 "unknown" 时加入
  hw_system_features.sort().join(','),
]

return SHA-256(input.join('|'))
```

所有值转为字符串（`null` / `undefined` → `""`），用 `|` 拼接，最终对拼接结果取 SHA-256。

### 参与字段（iOS，暂不支持注册）

```
ios_model, ios_model_name, ios_system_name, ios_localized_model,
ios_is_physical_device, ios_is_ios_app_on_mac, ios_identifier_for_vendor,
ios_physical_ram_size, ios_total_disk_size,
ios_sysname, ios_machine, ios_nodename
```

---

## 附录 C: 注册 / 登录流程

**新设备首次注册**

```
1. GET  /user/pow-challenge     → challenge_id, challenge
2. 计算 PoW nonce + 获取 Turnstile token
3. POST /user/check             → { registered: false }
4. POST /user/register          → user_token, device_secret（此时尚无绑定）
5. 保存 user_token, device_secret 到 Keystore/Keychain
6. POST /user/login { user_token, fingerprint_hash }
   → 创建绑定 + 新 device_secret（不签发 session）
7. 用 login 返回的 device_secret 覆盖本地旧值
8. POST /user/session/create    → session_id, session_secret
```

绑定生命周期：**仅** `/user/login` 或 `/user/binding/create` 创建（或复活）；**仅** `/user/binding/delete` 删除（主设备禁止 / 本机 2 小时 / 他机立刻）。

**已有账户登录到新设备（跨设备绑定）**

```
1. 旧设备 POST /user/binding/transfer-request  → 15 分钟窗口
2. 新设备 POST /user/login
   body: { user_token, fingerprint_hash }
   → 新 device_secret + binding
3. POST /user/session/create → session
```

超时未建绑 → `TRANSFER_REQUIRED`。本机已有该用户绑定则跳过步骤 1。  
新设备若已有有效 `device_secret`，可用 `binding/create` 代替 `login`（不轮换 secret）。

**本机已绑定账户再次 login（轮换 secret）**

```
1. POST /user/login { user_token, fingerprint_hash }
2. 保存新 device_secret
3. 需要 session 时再 POST /user/session/create
```

`TEST_MODEL=false` 且该 user↔device 在 2 天内刚 `unbound`、且无其他活绑定时，可能 `REBIND_COOLDOWN`。

**本机已有 secret，再绑另一账户（不轮换）**

```
1. （若跨设备）transfer-request
2. POST /user/binding/create { user_token, fingerprint_hash, device_secret }
3. POST /user/session/create（受 device_owner 切号锁约束）
```

**日常启动（已有绑定 + 本地已有 device_secret）**

```
1. POST /user/session/create    → session_id, session_secret
2. 后续请求带上 session_id + session_secret
```

若本地 secret 已因他人 `login` 轮换而失效 → 改走 `/user/login` 拿新 secret。

**手机号验证码注册 / 登录（推荐 iOS / 简化流程）**

```
注册：
1. POST /user/sms/send { phone, scene: 'register' }
2. 输入短信验证码
3. POST /user/sms/register { phone, code, user_display_id, device_finger_print }
   → user_token + device_secret（已同时建绑）
4. POST /user/session/create → session

登录：
1. POST /user/sms/send { phone, scene: 'login' }
2. 输入短信验证码
3. POST /user/sms/login { phone, code, fingerprint_hash }
   → session_id + session_secret + user_token
```

iOS 下同一指纹可注册多个用户；登录时通过 `(user_id, fingerprint_hash)` 定位该用户的设备。

**设备管理**

```
devices2user
  → binding/rename（立刻改 device_display_name）
  → binding/delete（主设备禁止；本机 2 小时；其他非主设备立刻 unbound）
  → binding/delete-cancel（仅取消本机 pending）
```

**用户切换（同一设备换账户）**

```
user2device → 取目标账户 user_token
  → 若本机尚无该账户绑定：login 或 binding/create（受 device_owner 约束）
  → POST /user/session/create（切号成功则写 2 天锁；锁期内不可再切异用户）
```

---

## 附录 D: Session 使用

受保护接口（发帖、上传、profile、绑定等）通过 `SessionGuard` 校验，请求 body 需附带（或 header `x-session-id` / `x-session-secret`）：

```json
{
  "session_id": 1,
  "session_secret": "...",
  "...": "其他业务字段"
}
```

Session 有效期 **3 天**，存 Redis：

| Key | Value |
|---|---|
| `session:{session_id}` | JSON：`{ session_secret_hash, user_id, device_id }` |
| `session:by_device:{device_id}` | 本机当前 `session_id`（同 TTL；新签发踢旧） |
| `session:device_owner:{device_id}` | JSON：`{ user_id, switched_at }`，TTL **2 天**（仅切号成功时写入；同用户续签不刷新） |

同一设备新签发 session 时会删除本机旧 `session:{id}`（一设备一有效 session）；同一用户可在多台设备同时有 session。  
同一用户/设备 24 小时内最多申请 **8** 次 session（防刷；仅 `session/create` 计入）。

映射约定：

- `devices2user` → 账户 → 设备列表（设备绑定页）
- `user2device` → 设备 → 账户列表（用户切换页）

通用 session 错误：`MISSING_SESSION` / `SESSION_INVALID`。

---

## 附录 E: Realtime / Socket.IO

与 HTTP **同端口**，用 Socket.IO 长连接接收服务端推送（解绑、本机旧 session 被顶掉）。对外若已 HTTPS 反代，客户端用 `https://` 即可走 WSS；Nest 本身仍明文监听，TLS 在反代终结。

### 连接

| 项 | 值 |
|---|---|
| URL | 与 API 同源：`https://<host>` 或直连 `http://<host>:7300` |
| path | `/node/socket.io`（与 `GLOBAL_PREFIX=node` 对齐） |
| 鉴权 | 握手 `auth`（推荐）或 query：`session_id` + `session_secret` |

```js
io('https://<host>', {
  path: '/node/socket.io',
  auth: { session_id: 1, session_secret: '...' },
});
```

成功后服务端校验 session（同 `session/validate`），连接加入房间 `device:{device_id}`（并 `user:{user_id}`）。鉴权失败则立即断开。

客户端应在 `session/create` 成功后 connect；主动登出或 session 失效后 disconnect。断线自动重连仅在仍持有有效 session 时开启。

### 服务端 → 客户端事件

#### `binding.unbound`

解绑踢 Redis session 之后推送（他机立刻解绑，或本机 2 小时到期）。payload：

```json
{
  "event": "binding.unbound",
  "user_id": 1,
  "device_id": 8,
  "binding_id": 12,
  "reason": "remote_unbind",
  "at": "2026-07-20T01:00:00.000Z",
  "actor_device_id": 5,
  "actor_device_display_name": "家里的手机",
  "actor_device_name": "Pixel 8 Pro",
  "actor_ip": "203.0.113.10",
  "actor_brand": "Google",
  "actor_model": "Pixel 8 Pro"
}
```

| 字段 | 含义 |
|---|---|
| `actor_device_id` | 发起解绑的设备 |
| `actor_device_display_name` | 该设备在本账户下的备注名 |
| `actor_device_name` | 设备名（无则回退型号） |
| `actor_ip` | 发起解绑时的请求 IP（反代后一般为真实客户端 IP） |
| `actor_brand` / `actor_model` | 来自该设备指纹 |

| `reason` | 含义 |
|---|---|
| `remote_unbind` | 他机立刻解绑 |
| `local_unbind_due` | 本机解绑等待期到期 |

推送后服务端会断开该设备上属于同一 `user_id` 的连接。

#### `session.invalidated`

本机再次 `session/create`（同用户续签或切号）顶掉旧 session 时推送：

```json
{
  "event": "session.invalidated",
  "user_id": 1,
  "device_id": 8,
  "reason": "replaced",
  "at": "2026-07-20T01:00:00.000Z"
}
```

| `reason` | 含义 |
|---|---|
| `replaced` | 本机新签发 session，旧凭证作废 |

推送后断开该设备上属于**旧** `user_id` 的连接。客户端清掉旧 session；若刚拿到新 session，用新凭证重新 connect。

#### `dm.changed`

私信有变化时推给相关用户（发送方/接收方，通常为会话双方；`1.2.0` 新增）。payload **不含正文**，仅提示客户端重新拉取：

```json
{
  "conversation_id": 12,
  "notify": true
}
```

| 字段 | 含义 |
|---|---|
| `conversation_id` | 发生变化的会话 id；`0` 表示全部会话（`read-all`） |
| `notify` | 是否允许本地通知；`false` 表示对方免打扰/拉黑等，只需静默刷新 |

触发：新私信、已读游标、置顶/免打扰/拉黑变化。每条推送前会重新校验 session，失败则断开连接。

#### `system.changed`

系统消息（公告/审核与举报/回复通知）有新增或变更时推送（`1.2.0` 新增）：

```json
{}
```

payload 为空；收到后重新请求 [44](#44-get-messagessystemsummary) / [45](#45-get-messagessystem) 即可。

> 这两个事件都只是「有变化」的信号：HTTP 会在返回前重新校验成员资格与可见性，客户端不要依赖 payload 更新正文。

### 客户端处理

1. 收到 `binding.unbound` → 清该账户本地 session，退回登录 / 账户列表。
2. 收到 `session.invalidated` → 清**旧** session；本机若已切到新账户，用**新**凭证重连 WS。
3. **不要只靠 WS**：离线时解绑/顶号只删 Redis；下次受保护 HTTP 仍会 `SESSION_INVALID`，须同样退出。
4. 离线设备无连接时推送为 no-op；靠 Redis 已删 session 兜底。

### 联调最小步骤

1. 设备：`session/create` → 连 WS。
2. 他机解绑该绑定 → 应收到 `binding.unbound` 并断连。
3. 同设备再 `session/create` → 旧连接应收到 `session.invalidated` 并断连；用新 session 再 connect。

### 连通性测试（`test.tick`）

连接鉴权成功后，向服务端 emit `test.start`，即可每秒收到递增数字；emit `test.stop` 或断连时停止。

```js
socket.on('connect', () => {
  socket.emit('test.start');
});

socket.on('test.tick', (payload) => {
  console.log(payload.n); // 1, 2, 3, ...
});

// 停止：socket.emit('test.stop');
```

payload 示例：

```json
{
  "event": "test.tick",
  "n": 3,
  "at": "2026-07-20T02:00:02.000Z"
}
```

### 多实例

当前按单进程内存房间实现。若以后 PM2 cluster / 多机，需加 `@socket.io/redis-adapter`；业务侧已集中在 `RealtimeService`，便于替换。

---

## 附录 F: 阿里云验证码 2.0

### 1. 功能与触发时机

阿里云验证码 2.0（无痕验证 / 智能验证）用于 `POST /user/registerV2`，替代 v1 的 Cloudflare Turnstile。

- 客户端接入阿里云验证码 2.0 SDK 获取 `captchaVerifyParam`。
- 注册时把该参数原样放在 `verification_captcha` 字段提交。
- 服务端通过 `CaptchaStrategy` 向阿里云 `VerifyIntelligentCaptcha` 接口二次校验。
- 校验通过后再校验 PoW，最后执行与 v1 相同的建号逻辑。

### 2. 环境变量

| 变量 | 必填 | 说明 |
|---|---|---|
| `ALIBABA_CLOUD_ACCESS_KEY_ID` | 是 | 阿里云 RAM 子账号 AccessKey ID |
| `ALIBABA_CLOUD_ACCESS_KEY_SECRET` | 是 | 阿里云 RAM 子账号 AccessKey Secret |
| `CAPTCHA_SCENE_ID` | 是 | 验证码 2.0 控制台创建的场景 ID |
| `CAPTCHA_ENDPOINT` | 否 | 默认 `captcha.cn-shanghai.aliyuncs.com` |

### 3. 阿里云控制台配置

1. 进入 [阿里云验证码 2.0 控制台](https://captcha.console.aliyun.com/)。
2. 创建场景：
   - 场景类型选择「无痕验证」或「智能验证」。
   - 记录场景 ID，填入 `CAPTCHA_SCENE_ID`。
3. 按客户端平台（Web / iOS / Android）接入官方 SDK，调用 `getToken()` 或等价方法拿到 `captchaVerifyParam`。
4. 在 RAM 控制台给子账号授权：至少包含 `captcha:VerifyIntelligentCaptcha` 权限。

### 4. 关键文件

| 路径 | 说明 |
|---|---|
| `src/user/verification/captcha.strategy.ts` | 核心策略类 |
| `src/user/verification/verification.service.ts` | 按 `method` 路由到具体策略 |
| `src/user/user.service.login.ts` | `registerV2` 业务入口 |
| `src/user/user.controller.ts` | `POST /user/registerV2` 路由 |
| `src/user/dto/register-v2.dto.ts` | DTO |

### 5. 特殊行为

- `captchaVerifyParam` **必须原样透传**，禁止修改。
- token **一次性**：复用或过期返回 `F008`；服务端**不缓存**，注册失败后客户端必须重新获取。
- 服务端**不调用 consume**：token 由阿里云侧一次性消费，注册成功只需 consume PoW。
- 缺配置时返回 `400 验证码服务未配置`；调用异常时返回 `400 验证码服务异常，请重试`，不会绕过验证。

| 阿里云 verifyCode | 返回给客户端 |
|---|---|
| `F008` | `验证码已使用或过期，请重新验证` |
| `F010` | `访问过于频繁，请稍后重试` |
| `F012` | `场景配置错误，请稍后重试` |
| 其他 | `验证码校验失败，请重试` |

---

## 附录 G: LLM 二次内容审核

### 1. 功能与触发时机

在阿里云内容审核（绿网）之后，增加一层 LLM 二次审核，用于发现规则引擎可能漏掉的违规内容。

触发接口：

- `POST /posts`：审核帖子标题 + 正文。
- `POST /file-processor/upload`（`type=image`）：审核上传图片。

`ModerationService` 内部固定顺序：

```text
阿里云审核 → 若未通过直接拦截
        ↓ 通过
LLM 二次审核 → 若未通过拦截
        ↓ 通过
放行（合并低置信度标签）
```

> 当前 `POST /posts/comment`（回复）**未**调用内容审核。

### 2. 环境变量

| 变量 | 必填 | 默认值 | 说明 |
|---|---|---|---|
| `SILICONFLOW_API_KEY` | 条件 | — | 若未单独配 `LLM_MODERATION_API_KEY`，则复用此 key |
| `LLM_MODERATION_ENABLED` | 否 | `true`（依赖 key 存在） | 显式 `false` 关闭 |
| `LLM_MODERATION_API_KEY` | 否 | 复用 `SILICONFLOW_API_KEY` | 审核专用 key |
| `LLM_MODERATION_BASE_URL` | 否 | `https://api.siliconflow.cn/v1` | 服务端点 |
| `LLM_MODERATION_TEXT_MODEL` | 否 | `Qwen/Qwen2.5-7B-Instruct` | 文本审核模型 |
| `LLM_MODERATION_IMAGE_MODEL` | 否 | `Qwen/Qwen3-VL-8B-Instruct` | 图片审核模型（需视觉能力） |
| `LLM_MODERATION_TIMEOUT_MS` | 否 | `15000` | 单次调用超时（毫秒） |

### 3. 服务侧配置

1. 在 [SiliconFlow 控制台](https://cloud.siliconflow.cn/) 创建 API Key，或切换到任意 OpenAI 兼容服务端点。
2. 所选模型需支持 `response_format: { type: 'json_object' }`。
3. 图片模型需为视觉模型。
4. 阿里云绿网侧仍需正常配置，因为 `ModerationService` 先走阿里云再走 LLM。

### 4. 关键文件

| 路径 | 说明 |
|---|---|
| `src/moderation/llm-moderation.service.ts` | LLM 审核核心服务 |
| `src/moderation/moderation.service.ts` | 组合阿里云 + LLM 审核 |
| `src/moderation/moderation.config.ts` | 阿里云审核阈值与拦截标签配置 |
| `src/moderation/moderation.types.ts` | 结果类型定义 |
| `src/posts/posts.service.ts` | 发帖文本审核调用点 |
| `src/file-processor/file-processor.service.ts` | 图片上传审核调用点 |

### 5. 提示词与返回格式

**文本审核**

系统提示词要求模型只输出 JSON：

```json
{"passed": true/false, "reason": "原因（中文）", "labels": ["违规标签"]}
```

**图片审核**

用户消息包含文字指令 + `image_url`，输出格式同文本。

**调用参数**

```json
{
  "model": "...",
  "messages": [...],
  "temperature": 0,
  "max_tokens": 256,
  "response_format": { "type": "json_object" }
}
```

### 6. 特殊行为与兜底

- **异常默认放行**：网络、超时、解析失败、服务不可用均视为 `passed: true`，不会阻塞业务。
- **未启用时放行**：缺少 API key 或 `LLM_MODERATION_ENABLED=false` 直接返回 `{ passed: true }`。
- **空内容放行**：空字符串文本不调用模型。
- **超大图跳过**：图片超过 2MB 时跳过 LLM 审核（控制成本）。
- **标签合并**：若阿里云与 LLM 都放行但存在低置信度标签，`ModerationService.combineResults()` 合并去重，仍放行但保留记录。
- **LLM 拦截信息**：`labels` 置信度固定为 `100`，`reason` 使用模型返回的中文原因。

---

## 附录 H: 阿里云短信认证服务

手机号登录/注册/换绑使用阿里云「号码认证服务 - 短信认证」（产品 `Dypnsapi`，接口 `SendSmsVerifyCode` / `CheckSmsVerifyCode`），而非独立短信服务（`Dysmsapi` / `SendSms`）。

### 1. 与短信服务（Dysmsapi）的区别

| 维度 | 短信认证服务（Dypnsapi） | 短信服务（Dysmsapi） |
|---|---|---|
| 产品入口 | [号码认证服务控制台](https://dypns.console.aliyun.com/) | [短信服务控制台](https://dysms.console.aliyun.com/) |
| 下发接口 | `SendSmsVerifyCode` | `SendSms` |
| 验证码生成 | 阿里云自动生成 | 业务侧生成 |
| 验证码存储/校验 | 阿里云负责 | 业务侧存储到 Redis 后自行校验 |
| 签名/模板 | 可使用系统赠送签名/模板，无需审核 | 必须自行申请签名和模板并审核 |
| 适用场景 | 手机号验证、登录 | 营销/通知/自定义模板短信 |

### 2. 环境变量

| 变量 | 必填 | 说明 |
|---|---|---|
| `ALIBABA_CLOUD_ACCESS_KEY_ID` | 是 | 阿里云 RAM 子账号 AccessKey ID |
| `ALIBABA_CLOUD_ACCESS_KEY_SECRET` | 是 | 阿里云 RAM 子账号 AccessKey Secret |
| `SMS_SIGN_NAME` | 是 | 短信签名；也可使用号码认证服务赠送签名 |
| `SMS_TEMPLATE_CODE` | 是 | 通用模板 CODE；未配置场景模板时回退使用 |
| `SMS_TEMPLATE_CODE_REGISTER` | 否 | 注册场景模板 CODE |
| `SMS_TEMPLATE_CODE_LOGIN` | 否 | 登录场景模板 CODE |
| `SMS_TEMPLATE_CODE_BIND` | 否 | 换绑场景模板 CODE |
| `SMS_ENDPOINT` | 否 | 默认 `dypnsapi.aliyuncs.com` |
| `SMS_VALID_TIME_S` | 否 | 验证码有效期（秒），默认 600 |
| `SMS_CODE_LENGTH` | 否 | 验证码位数，默认 6 |

### 3. 阿里云控制台配置

1. 进入 [号码认证服务控制台](https://dypns.console.aliyun.com/)。
2. 开通「短信认证」能力。
3. 在「短信认证参数配置」页面查看：
   - **赠送签名**：系统预置，可直接使用。
   - **赠送模板**：系统提供 5 个固定模板，CODE 分别为 `100001`（登录/注册）、`100002`（修改绑定手机号）、`100003`（重置密码）、`100004`（绑定新手机号）、`100005`（验证绑定手机号）。
4. 把赠送签名名称填入 `SMS_SIGN_NAME`，把对应模板 CODE 填入 `SMS_TEMPLATE_CODE_*`。
5. 为 RAM 子账号授权 `AliyunDypnsFullAccess`。

> 系统赠送签名必须搭配系统赠送模板使用；自定义签名/模板需要单独申请资质并审核。
>
> **占位符规范（实测确认）**：`templateParam` 中验证码以 `##code##` 占位
> （SDK 文档原文："The verification code is replaced with ##code##"），发送时由
> 阿里云替换为生成的验证码。注意不是 `${code}`——后者会被变量内容校验拒绝
>（报「模版变量code内容非法」）。赠送模板 100001 含 code/min 两个变量，
> 必须成对提供，缺任一会报「模板内容与模板参数是否匹配」/「xx内容非法」。

### 4. 关键文件

| 路径 | 说明 |
|---|---|
| `src/user/sms/aliyun-sms.sender.ts` | 阿里云短信认证发送/校验实现 |
| `src/user/sms/mock-sms.sender.ts` | 本地 Mock 实现（开发/测试） |
| `src/user/sms/sms.service.ts` | 业务层频率限制 + 错误码映射 |
| `src/user/user.module.ts` | `SMS_SENDER` 注入配置 |

### 5. 模板变量

调用 `SendSmsVerifyCode` 时，`templateParam` 固定传：

```json
{"code":"##code##"}
```

阿里云会自动把 `##code##` 替换为真实验证码。业务侧不再自己生成验证码。

### 6. 校验说明

`CheckSmsVerifyCode` 返回 `model.verifyResult`：

- `PASS`：校验通过。
- `UNKNOWN`：校验失败（验证码错误、过期、次数超限等）。

业务侧统一映射为 `SMS_CODE_INVALID` / `SMS_CODE_EXPIRED` / `SMS_CODE_ATTEMPTS_EXCEEDED`。

### 7. 开发/测试

若不想对接阿里云或暂无套餐包，可把 `src/user/user.module.ts` 中的 `SMS_SENDER` 改为 `MockSmsAuthSender`：

```ts
{
  provide: SMS_SENDER,
  useClass: MockSmsAuthSender,
}
```

验证码会打印在日志中，并存储在 Redis `sms:code:mock:{phone}:{scene}` 里。

---

## 环境变量

| 变量 | 说明 |
|---|---|
| `PORT` | 服务端口，默认 7300 |
| `GLOBAL_PREFIX` | 路由前缀，默认 `node` |
| `TEST_MODEL` | 仅控制「`unbound` 后再 login / binding/create」冷却：`true` 关闭 / `false` 开启。**不影响主设备保护、本机解绑 2 小时等待、切号锁** |
| `DB_HOST/PORT/NAME/USERNAME/PASSWORD` | MySQL 连接 |
| `REDIS_HOST/PORT/PASSWORD` | Redis 连接 |
| `TURNSTILE_SECRET_KEY` | Cloudflare Turnstile（v1 `register` 用） |
| `ALIBABA_CLOUD_ACCESS_KEY_ID` / `ALIBABA_CLOUD_ACCESS_KEY_SECRET` | 阿里云 AK/SK（内容审核与验证码 2.0 共用；RAM 子账号需授予对应权限） |
| `CAPTCHA_SCENE_ID` | 阿里云验证码 2.0 场景 ID（控制台「无痕验证」场景；`registerV2` 必填） |
| `CAPTCHA_ENDPOINT` | 可选，默认 `captcha.cn-shanghai.aliyuncs.com`（中国内地） |
| `SMS_SIGN_NAME` | 阿里云短信签名（手机号登录/注册/换绑用） |
| `SMS_TEMPLATE_CODE` | 通用短信模板 CODE；未配置场景模板时回退使用 |
| `SMS_TEMPLATE_CODE_REGISTER` | 可选，注册场景模板 CODE |
| `SMS_TEMPLATE_CODE_LOGIN` | 可选，登录场景模板 CODE |
| `SMS_TEMPLATE_CODE_BIND` | 可选，换绑场景模板 CODE |
| `SMS_ENDPOINT` | 可选，默认 `dypnsapi.aliyuncs.com` |
| `SMS_VALID_TIME_S` | 验证码有效期（秒），默认 600 |
| `SMS_CODE_LENGTH` | 验证码位数，默认 6 |
| `DEVICE_SECRET_HASH_KEY` | bcrypt pepper，用于 `device_secret` 加盐哈希 |
| `SILICONFLOW_API_KEY` | 硅基流动 API key（发帖 AI 自动分类用）；**不配置则跳过 AI 分类**，发帖默认「默认」 |
| `SILICONFLOW_BASE_URL` | 可选，默认 `https://api.siliconflow.cn/v1` |
| `SILICONFLOW_MODEL` | 可选，默认 `Qwen/Qwen2.5-VL-7B-Instruct`（支持识图，~0.15 元/百万 token 输入） |
| `AI_CLASSIFY_MAX_IMAGES` | 可选，发视觉模型的图片数上限，默认 4（控制成本） |
| `LLM_MODERATION_ENABLED` | 是否启用 LLM 二次审核，默认 `true`（依赖 key 存在才启用）；显式 `false` 关闭 |
| `LLM_MODERATION_API_KEY` | LLM 审核 API key，默认复用 `SILICONFLOW_API_KEY` |
| `LLM_MODERATION_BASE_URL` | 可选，默认 `https://api.siliconflow.cn/v1` |
| `LLM_MODERATION_TEXT_MODEL` | 文本审核模型，默认 `Qwen/Qwen2.5-7B-Instruct` |
| `LLM_MODERATION_IMAGE_MODEL` | 图片审核模型，默认 `Qwen/Qwen3-VL-8B-Instruct` |
| `LLM_MODERATION_TIMEOUT_MS` | LLM 审核超时（毫秒），默认 `15000` |
| `PUBLIC_MEDIA_BASE_URL` | 图片和头像公开基址，默认 `https://tree.leisure.xin/resources/media`；`avatar_url` = 该值 + `/user-icon/<uuid>.jpg` |
| `PUBLIC_FILES_BASE_URL` | 普通附件公开基址，默认 `https://tree.leisure.xin/resources/files` |
| `AVATAR_STORAGE_DIR` | 头像正式目录，默认 `/var/www/img/user-icon` |
| `AVATAR_REVIEW_DIR` | 头像送审临时目录，默认 `/var/www/img/pre-upload/avatar-review` |
| `LOG_DIR` | 日志文件目录，默认 `/var/www/logs` |
| `LOG_FILE` | 日志文件名，默认 `treehole-nest.log` |

`.env` 示例（测试）：

```env
TEST_MODEL=true
```

正式环境请设 `TEST_MODEL=false`（或不设为 `true`）。

Elasticsearch 节点地址暂**硬编码**在 `src/search/search.module.ts`（`http://localhost:9200`），未提供环境变量；本地需自行启动 ES 供全文搜索使用（见 [23. GET /posts/idList](#23-get-postsidlist)）。

---

## 数据库迁移

开发过程中 schema 有变更，需手动执行 `database/migrations/` 下脚本，例如：

```sql
-- 曾签发的全部 user_token（注册/重置时写入，全局唯一）
-- 见 database/migrations/20260719_create_user_token_history.sql
-- 需 GRANT SELECT, INSERT ON <DB>.user_token_history TO '<db_user>'@'localhost';
CREATE TABLE user_token_history (
  id INT NOT NULL AUTO_INCREMENT,
  user_id INT NOT NULL,
  user_token VARCHAR(128) NOT NULL,
  archived_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uk_user_token_history_token (user_token),
  KEY idx_user_token_history_user_id (user_id)
);

-- user_token 重置时间
-- 见 database/migrations/20260718_add_user_token_reset_at.sql

-- 绑定自定义显示名
ALTER TABLE user_device_binding
  ADD COLUMN device_display_name VARCHAR(100) NULL DEFAULT NULL
  AFTER status;

-- 主设备（注册第一台设备，不可解绑）
-- 见 database/migrations/20260720_add_user_primary_device_id.sql
ALTER TABLE users
  ADD COLUMN primary_device_id INT NULL DEFAULT NULL
  AFTER user_token_reset_at;

-- 主设备迁移申请：仅 Redis，无需建表。
-- 若曾加过 pending 列可删除：
-- ALTER TABLE users DROP COLUMN primary_device_pending_id, DROP COLUMN primary_transfer_requested_at;

-- 贴文 / 评论 / 媒体：发送用户（旧数据可为 NULL）
-- 见 database/migrations/20260720_add_posts_user_id.sql

-- 贴文 / 评论：匿名标记
-- 见 database/migrations/20260720_add_posts_is_anonymous.sql

-- 贴文：分类（问答 / 资料 / 兴趣 / 梗图；历史数据全部为「默认」）
-- 见 database/migrations/20260816_add_posts_category.sql
ALTER TABLE posts
  ADD COLUMN category VARCHAR(20) NOT NULL DEFAULT '默认' AFTER is_anonymous,
  ADD INDEX idx_posts_category (category);

-- 迁移后需以 TEST_MODEL=true 重启并调用 GET /posts/syncES 全量重建 ES 索引，
-- 否则历史贴文的 search+category 组合查不到（旧 ES 文档无 category 字段）。

-- 历史贴文分类回填（一次性数据脚本，模型逐条分类结果）：
-- 见 database/migrations/20260816_backfill_posts_model.sql
-- 规则：有图片→梗图；其余按内容语义判定 问答/资料/兴趣；未判定保持「默认」。
-- 执行后同样需重建 ES 索引（syncES），否则 ES 里的 category 为旧值。

-- 「梗图」重分类（历史回填时"有图一律梗图"过粗，部分实为教程/提问截图）：
-- 见 scripts/reclassify_meme.py：只读客户端，用硅基流动 Qwen3-VL 逐条识图判定，
-- 输出变更结果与可手动执行的 UPDATE SQL（不写库）。改完 MySQL 后需重建 ES 索引
-- （syncES）同步 category。用法：sudo python3 scripts/reclassify_meme.py [--limit N]

-- 手机号登录（新增 phone 字段、取消 fingerprint_hash 全局唯一索引）
-- 见 design-phone-login.md
ALTER TABLE users
  ADD COLUMN phone VARCHAR(20) NULL AFTER user_display_id,
  ADD UNIQUE KEY uk_users_phone (phone);

ALTER TABLE fingerprints DROP INDEX uk_fingerprints_hash;
-- 可选，提升按指纹查询性能：
-- ALTER TABLE fingerprints ADD INDEX idx_fingerprints_hash (fingerprint_hash);
```

历史迁移示例：

```sql
ALTER TABLE users CHANGE user_external_token user_token VARCHAR(128);
ALTER TABLE users DROP INDEX IF EXISTS idx_external_token;
ALTER TABLE users DROP INDEX IF EXISTS uk_external_token;
ALTER TABLE users ADD INDEX idx_user_token (user_token);
ALTER TABLE users ADD UNIQUE INDEX uk_user_token (user_token);

ALTER TABLE user_identifier_history CHANGE old_value value VARCHAR(255);
ALTER TABLE devices DROP COLUMN IF EXISTS unique_token;
```

**1.2.0 新增表结构**（按文件名顺序执行，均见 `database/migrations/`）：

```text
20260927_add_user_avatar.sql                  users.avatar_filename
20260928_create_dm_tables.sql                 私信会话 / 消息
20260928_create_message_preferences.sql       免打扰 / 拉黑（按 user+peer 存）
20260928_add_dm_read_cursor.sql               preferences.last_read_seq
20260928_add_pinned_and_system_inbox.sql      preferences.pinned + system_messages
20260928_add_dm_moderation.sql                dm_user_controls / dm_rejections
20260928_add_content_reports.sql              posts/comments.is_hidden + content_reports
20260928_generalize_user_safety.sql           重命名为 user_controls / user_violation_history + 处罚等级列
20260929_add_message_publish_lock.sql         message_publish_lock 单例（串行化消息发布）
```

除 `20260929`（`CREATE TABLE IF NOT EXISTS`）外均不可重复执行，重复执行会因列/表已存在而报错；MySQL DDL 非事务，失败后需按各文件头注释人工核对再继续。

---

## 开发

```bash
npm install
npm run start:dev    # 默认监听 7300
npm run build        # 生产编译
```

> 当前仓库已移除原有损坏的 `*.spec.ts` 文件，`npm test` 暂无可用用例。后续补充测试时建议从 `src/user/sms/*`、`src/user/user.service.login.ts` 等核心模块开始。
