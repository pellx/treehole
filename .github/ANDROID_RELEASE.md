# Android APK 发布

`.github/workflows/android-release.yml` 负责构建、校验和发布 Android APK。tag 发布通过 SSH 把完整版本目录传到生产服务器，不依赖对象存储凭据。

## 发布产物

推送 `vMAJOR.MINOR.PATCH` tag 时，工作流会构建四个 APK，并使用固定文件名保存到同一版本目录。

```text
treehole-v<version>-arm64-v8a.apk
treehole-v<version>-armeabi-v7a.apk
treehole-v<version>-x86_64.apk
treehole-v<version>-all.apk
version.json
SHA256SUMS
```

生产服务器的物理发布根目录是 `/opt/treehole/production/storage/flutter_app_version`。公开 URL 统一使用 `/resources/releases/android/`，例如 `v1.2.0` 的 ARM64 下载地址如下。

```text
https://tree.leisure.xin/resources/releases/android/v1.2.0/treehole-v1.2.0-arm64-v8a.apk
```

网页固定使用稳定入口 `https://tree.leisure.xin/resources/releases/android/latest/treehole-arm64-v8a.apk`。其他架构对应 `treehole-armeabi-v7a.apk`、`treehole-x86_64.apk` 和 `treehole-all.apk`。

工作流不会覆盖已存在的版本目录。文件先上传到同一发布根目录下的临时目录，完成摘要校验后再通过同文件系统改名进入 `v<version>` 目录。

## 版本清单

每个版本在仓库中有一个只包含发布元数据的清单，例如 `release-manifests/v1.2.0.json`。清单中的 `version`、`build` 必须分别等于 `pubspec.yaml` 的 marketing version 和 build number。tag 发布时，tag 还必须严格等于 `v<version>`。

Action 会把清单复制为 `version.json`，再补充以下字段。

- `schema`
- `download_directory`
- `files`，包含文件名、大小和 SHA-256
- `generated_at`

APK 下载地址由固定发布根地址、版本目录和标准文件名组成，版本记录不需要保存某个 APK 的直接链接。

## 触发规则

- `workflow_dispatch` 只生成并上传 GitHub Actions artifact，不会上传生产服务器，也不会创建或更新 GitHub Release。
- 推送 `v<version>` tag 时，先生成 artifact，再通过 SSH 发布到生产服务器，完成公网验证后发布 GitHub Release。手动选择 tag 也只生成 artifact。

GitHub Release 需要工作流的 `github.token` 和 `contents: write`。它与服务器上传使用的 SSH 私钥没有关系。

## GitHub Secrets

### checkout 和 Android 签名

- `LOCAL_DART_CONTENT`，与 iOS 共用的客户端验证码配置文件内容。仅可包含允许打入安装包的配置。
- `GITHUB_DEPLOY_KEY`，仓库 Deploy Key 对应的 SSH 私钥。工作流 checkout 使用它，并固定 `persist-credentials: false`。
- `ANDROID_KEYSTORE_BASE64`，发布用 `.jks` 或 `.keystore` 文件的 base64 内容。
- `ANDROID_STORE_PASSWORD`，keystore 密码。
- `ANDROID_KEY_ALIAS`，发布密钥别名。
- `ANDROID_KEY_PASSWORD`，发布密钥密码。

### 生产服务器发布

- `APK_SSH_HOST`
- `APK_SSH_PORT`，可以留空并使用 22
- `APK_SSH_USER`
- `APK_SSH_PRIVATE_KEY`
- `APK_SSH_KNOWN_HOSTS`，预先核对过的主机公钥，不能在 Action 中关闭主机校验
- `APK_REMOTE_ROOT`，生产环境填写 `/opt/treehole/production/storage/flutter_app_version`
- `APK_PUBLIC_BASE_URL`，生产环境填写 `https://tree.leisure.xin/resources/releases/android`

这些值只存在于 GitHub Actions 环境中。私钥和主机公钥不能写入仓库。

## 版本更新地址

客户端沿用版本接口返回的版本目录。新的目录发布模式使用以下规则。

```text
<固定发布根地址>/v<version>/treehole-v<version>-<abi>.apk
```

当版本记录的 `download_url` 为空时，Flutter 客户端会使用 `ApiConfig.apkReleaseBase` 和版本号推导目录与文件名。Android 设备按 `arm64-v8a`、`armeabi-v7a`、`x86_64` 选择分包，无法识别时使用 `all.apk`。历史记录如果保存了某个 `.apk` 的完整地址，客户端仍会直接使用它。

`version.json` 和 APK 位于同一版本目录。`/versions` 接口扫描生产发布根目录，数据库表结构保持不变。

## 发布前检查

1. 同步修改 `pubspec.yaml` 和 `VersionInfo.currentVersion`，递增 build number，核对清单中的 `release_date`。
2. 创建对应的 `release-manifests/v<version>.json`，不要写入私钥、token、验证码或真实账号信息。
3. 在 GitHub Actions 中手动运行 workflow，确认四个 APK、`version.json` 和 `SHA256SUMS` artifact 生成成功。
4. 确认 SSH secrets 已配置，`APK_REMOTE_ROOT` 指向生产服务器的 APK 物理目录。
5. 推送对应 tag，例如 `v1.2.0`。
6. 检查 Actions、GitHub Release、生产版本目录和四个公开下载地址的 SHA-256。

## 服务器与故障恢复

服务器接收 APK 后，生产静态资源服务通过 `/resources/releases/android/` 提供读取。版本目录使用 `/v<version>/`，网页下载入口使用稳定的 `/latest/`。图片和头像使用 `/resources/media/`，公开附件使用 `/resources/files/`。后端应用仍通过 `/node` 提供 API。

Runner 会在上传前生成 `SHA256SUMS`。服务器端先校验全部文件，再把临时目录原子改名为版本目录，并用固定文件名更新物理 `latest` 目录。版本目录已存在时工作流停止，不覆盖旧版本。

如果服务器发布已经完成而 GitHub Release 失败，先核对生产目录和公开 URL 的摘要，再使用原 artifact 补传 GitHub Release。整次重跑会因目标版本已存在停止。

