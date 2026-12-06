/// 后端地址与联调开关。
///
/// 默认指向线上后端；联调时用 `--dart-define` 覆盖，不必改代码：
///
/// ```sh
/// # 指向测试后端并开启测试模式（跳过人机验证、可用调试面板造数）
/// flutter run --dart-define=API_BASE=http://192.168.1.10:7300 --dart-define=TEST_MODE=true
/// ```
library;

/// 后端站点地址（origin，不含路径）
const String kApiOrigin = String.fromEnvironment(
  'API_BASE',
  defaultValue: 'https://tree.leisure.xin',
);

/// 测试模式：登录页跳过人机验证，改用 [kTestCaptchaToken]。
///
/// 只有测试后端（`AUTH_TEST_MODE=true`）会接受这个令牌，线上后端照常校验。
const bool kTestMode = bool.fromEnvironment('TEST_MODE');

/// 测试模式下提交给后端的人机验证令牌（须与后端 `TEST_CAPTCHA_TOKEN` 一致）
const String kTestCaptchaToken = String.fromEnvironment(
  'TEST_CAPTCHA_TOKEN',
  defaultValue: 'treehole-test-captcha',
);

/// 测试后端 `/test/*` 的密钥（后端 `TEST_API_KEY`）；未设置则不带该请求头
const String kTestApiKey = String.fromEnvironment('TEST_API_KEY');
