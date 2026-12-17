# 闪选 (FlashPick) — Android

Kotlin + Jetpack Compose + CameraX + Firebase AI Logic。这是两端中的参考实现。

## 构建

在 Android Studio 中打开 **`android/` 目录**（不是仓库根目录），或在命令行中：

```bash
cd android
./gradlew :app:assembleDebug
```

需要 JDK 17 以上（已用 JDK 21 验证）。

### 签名文件

`app/build.gradle.kts` 中的 `signingConfigs` 是 AI Studio 要求保留的配置：

- Debug 构建读取 `android/debug.keystore`（已在 `.gitignore` 中忽略，AI Studio 会自动提供）。本地构建时可以直接用 Android SDK 默认的调试证书：
  ```bash
  cp ~/.android/debug.keystore android/debug.keystore
  ```
  注意：用本地证书打的包与手机上从 AI Studio 安装的版本签名不同，覆盖安装前需要先卸载原版本。
- Release 构建读取 `KEYSTORE_PATH`（默认 `android/my-upload-key.jks`）、`STORE_PASSWORD`、`KEY_PASSWORD` 环境变量。

### Firebase

`google-services.json` 不在仓库里（`googleServices.missing.passthrough=true`，缺失时只告警）。要在本地真正调用 AI，需要从 Firebase 控制台下载：正式项目的文件放到 `android/app/`（Release 包用），测试项目的文件放到 `android/app/src/debug/`（Debug 包用，走 Gemini 免费额度），见 [`docs/firebase-test-vs-prod.md`](../docs/firebase-test-vs-prod.md)。Debug 包使用 App Check Debug Provider，可通过启动 Intent 的 `FIREBASE_APPCHECK_DEBUG_TOKEN` extra 注入调试令牌。
