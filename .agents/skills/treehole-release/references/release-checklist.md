# 项目发布约定

- Flutter root 是当前 Git 仓库 `pellx/treehole`，分支和 tag 以当次仓库核验为准。
- 生产服务器是已配置的 `ssh server`，公开域名为 `tree.leisure.xin`。家庭服务器 `ssh -p 400 www.leisure.xin` 只用于开发或辅助测试。
- APK 物理发布根目录是 `/opt/treehole/production/storage/flutter_app_version`，公开根地址是 `https://tree.leisure.xin/resources/releases/android/`。
- Android 发布目录使用 `v<version>/treehole-v<version>-<arm64-v8a|armeabi-v7a|x86_64|all>.apk`。禁止 `.apk.apk`，每个链接必须有文件。
- 图片公开地址归入 `/resources/media/`，普通附件公开地址归入 `/resources/files/`。生产物理目录继续由服务器配置映射，不在客户端写入物理路径。
- 应用 ID、签名、版本号和 build number 必须沿用当前仓库已核验的约定。未授权迁移时禁止换包名或签名。
- 使用 GitHub Actions 的 SSH secrets 发布 APK。必须固定主机公钥校验，不得在 Action 中关闭 `StrictHostKeyChecking`。
- 发布前在隔离测试服务器验证 Flutter analyze/test 和后端 tsc。无后端测试时明确记录缺少测试，不能冒称通过覆盖。
- 从干净提交构建三 ABI 与通用包。上传临时目录并校验 SHA256 后 rename 为 `v<version>`，已存在目标禁止覆盖。
- 确认公网四链接 200、大小和校验和正确后再更新网页链接。
- 旧版本表结构仍保留用于历史数据和回滚。新的 Android 发布不再通过 `versions` 表登记 APK，也不再更新 `download_url`。历史 SQL 只用于审计或明确的旧版本回滚，不能作为新发布流程。
- 回滚时保留旧版本目录，不删除已发布文件。移除版本、修改公开映射和恢复生产配置都需要明确授权。
