# iOS TestFlight 发布

`.github/workflows/ios.yml` 使用 `macos-26` 构建 IPA。手动运行时填写 `1.2.0` 形式的版本号，发布 tag 使用 `v1.2.0` 形式。tag 必须与 `pubspec.yaml` 中的 `version` 完全一致，build number 使用同一行中的 `+` 后数字。

## GitHub Secrets

仓库需要配置以下 secrets。

- `GITHUB_DEPLOY_KEY`，此仓库 Deploy Key 对应的 SSH 私钥，只用于 Actions checkout。建议在 GitHub 仓库的 Settings → Deploy keys 中配置为只读。
- `LOCAL_DART_CONTENT`，完整的 `lib/config/local.dart` 内容
- `APPLE_TEAM_ID`，Apple Developer Team ID
- `IOS_P12_BASE64`，用于 App Store Distribution 的 `.p12` 文件，以 base64 保存
- `IOS_P12_PASSWORD`，`.p12` 密码
- `IOS_MOBILE_PROVISION_BASE64`，App Store 类型 provisioning profile，以 base64 保存
- `APPLE_KEY_ID`，App Store Connect API Key ID
- `APPLE_ISSUER_ID`，App Store Connect API Issuer ID
- `APPLE_API_KEY_P8`，下载的 `AuthKey_<key-id>.p8` 文件原文，保留 PEM 头尾和换行

API Key 至少需要能上传构建的权限，建议在 App Store Connect 中使用 `App Manager` 角色。证书必须匹配 `GU8ZX5Y628`，profile 必须对应 `com.pellx.treehole` 和 ExportOptions.plist 中的 profile 名称 `260812`。

工作流会先校验 pubspec、tag、Team ID、Xcode 版本、profile 和 IPA 元数据，再上传 artifact 和 TestFlight。IPA artifact 保留 14 天。上传步骤使用 `Apple-Actions/upload-testflight-build@v5` 的 `AppStoreAPI` backend，避免依赖 runner 上未预装的 Transporter。工作流结束时会删除临时 keychain、证书文件、profile 和 App Store Connect 私钥目录。

仓库 checkout 使用 `GITHUB_DEPLOY_KEY`。TestFlight 上传使用 App Store Connect API Key，二者用途分开。Deploy Key 不能代替 App Store Connect API Key，也不能调用 GitHub Release API。

## 发布前检查

1. 确认 `pubspec.yaml` 已更新到目标 `MAJOR.MINOR.PATCH+BUILD`。
2. 确认 App Store Connect 中已有对应版本记录，且 build number 尚未使用。
3. 确认 `APPLE_API_KEY_P8` 是原始 `.p8` 内容，不是 base64 文本。
4. 先用 `workflow_dispatch` 做一次目标版本验证，再创建对应的 `vMAJOR.MINOR.PATCH` tag。
