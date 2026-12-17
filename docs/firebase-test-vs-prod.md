# 测试与正式分开的 Firebase 项目

测试（Debug 包）和正式（Release 包）连接两个不同的 Firebase 项目：

| | 测试项目 | 正式项目 |
| --- | --- | --- |
| 用途 | 开发、模拟器和真机 E2E | 上架、给用户用的包 |
| 结算 | **不关联结算账号**（Spark 方案），Gemini 走免费额度 | 已关联结算（AI Studio 付费层级），按用量扣费 |
| Android 配置文件 | `android/app/src/debug/google-services.json` | `android/app/google-services.json` |
| iOS 配置文件 | `ios/FlashPick/GoogleService-Info-Dev.plist` | `ios/FlashPick/GoogleService-Info.plist` |
| iOS App Check 调试令牌 | `ios/FlashPick/AppCheckDebugToken.txt`（可选，见下文） | 不需要 |

这些文件都在 `.gitignore` 里，不入库。配置文件需要从各自项目的 Firebase 控制台下载。

## 为什么要分开

Gemini Developer API 的免费额度是按 Google Cloud 项目算的：项目一旦关联结算账号（AI Studio 里升到 Tier 1 及以上），就不再有免费额度，所有请求都要扣费；预付费余额为 0 时请求直接失败（`prepayment credits are depleted`），App 里显示「AI 识别暂时不可用」。把测试放到一个不关联结算的项目里，测试永远走免费额度，正式项目的费用和 Remote Config 也不会被测试干扰。

免费额度有每分钟 / 每天的请求上限（在 [AI Studio 的 Rate limit 页面](https://aistudio.google.com/rate-limit) 查看）。2026-12-17 实测：

- `gemini-4-hydrogen` 每个项目每天只有 20 次（`GenerateRequestsPerDayPerProjectPerModel-FreeTier`），而且额度用完前也经常挂起不返回。所以 **Debug 包不调用主模型**，直接用 `gemini-3.5-flash-lite`；Release 包仍是「`gemini-4-hydrogen` → `gemini-3.5-flash-lite`」。主模型只能用 Release 包在正式项目上测。
- `gemini-3.5-flash-lite` 高峰期会报 `429 Gemini Developer API is overloaded`（`GEMINI_DEVELOPER_OVERLOADED`），而且是在 HTTP 200 的流中途插入错误 JSON。Android SDK 会把它变成看不出原因的 `JsonDecodingException`，iOS SDK 报成 `internalError(BackendError 429)`，App 把这两种都当作临时性错误。Debug 包遇到时会隔 2 秒、4 秒最多再重试两次。

另外免费层的请求内容可能被 Google 用于改进产品，测试时不要用敏感照片。

## 各端怎么选配置

- **Android**：`google-services` 插件先找 `app/src/<构建类型>/google-services.json`，找不到才用 `app/google-services.json`。所以 Debug 包用测试项目，Release 包用正式项目，不需要改代码。如果 `src/debug/` 下没有文件，Debug 构建会退回正式项目，Gradle 会打印一条 `w: android/app/src/debug/google-services.json not found` 警告。Debug 包启动时 Logcat（tag `AppCheckInit`）会打印 `Firebase project: <项目 ID>`。
- **iOS**：Debug 构建优先读 `GoogleService-Info-Dev.plist`，没有才用 `GoogleService-Info.plist`，Xcode 控制台会打印 `[Firebase] project: <项目 ID> (test config)`。Release 构建通过 `EXCLUDED_SOURCE_FILE_NAMES` 把 Dev 文件排除在包外，只用正式配置。放好或删掉文件后要重新运行 `xcodegen generate`。

## 建测试项目（一次性）

1. [Firebase 控制台](https://console.firebase.google.com/) → 添加项目（例如 `flashpick-dev`），**不要升级到 Blaze、不要关联结算账号**。Google Analytics 可以不开。
2. 添加 Android 应用，包名 `com.aistudio.flashpick.kqzvxr`，下载 `google-services.json` 放到 `android/app/src/debug/`。
3. 添加 iOS 应用，Bundle ID `com.aistudio.flashpick.ios`，下载 `GoogleService-Info.plist`，**改名为 `GoogleService-Info-Dev.plist`** 放到 `ios/FlashPick/`，然后 `cd ios && xcodegen generate`。
4. 「AI Logic」→ 开始使用 → 选 **Gemini Developer API**（不要选 Vertex AI，它需要结算）。
5. 「App Check」→ 在每个应用的菜单里选「管理调试令牌」，加入测试设备的调试令牌（Android 通过启动 Intent 的 `FIREBASE_APPCHECK_DEBUG_TOKEN` 注入，iOS 从 Xcode 控制台日志里复制）。Debug 包只用调试提供方，如果控制台要求先注册提供方，Android 选 Play Integrity、iOS 选 App Attest 即可。之后在 App Check 的 API 列表里给 Firebase AI Logic 开启强制执行，与正式项目保持一致。
6. 需要测强制更新 / 建议更新时，在**测试项目**的 Remote Config 里配置参数（见 [`remote-config-update.md`](remote-config-update.md)），不要再动正式项目。

## App Check 调试令牌

测试项目对 Firebase AI Logic 强制执行 App Check，Debug 包用调试提供方，所以每台测试设备用的令牌都要在控制台「管理调试令牌」里注册过。

- **Android**：用启动 Intent 的 `FIREBASE_APPCHECK_DEBUG_TOKEN` extra 带一次已注册的令牌，App 会把它存下来，之后从桌面打开也能用。
- **iOS**：SDK 只认 `FIRAAppCheckDebugToken` 环境变量（Xcode 或 `devicectl` 启动时才有），否则会用每次安装随机生成的令牌，从桌面打开就会因为 App Check 失败而提示「AI 识别暂时不可用」。把已注册的令牌写进 `ios/FlashPick/AppCheckDebugToken.txt`（一行），重新 `xcodegen generate` 并构建，Debug 包启动时会自动使用它；Release 构建会排除这个文件。
