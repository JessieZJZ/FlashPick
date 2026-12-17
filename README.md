# 闪选 (FlashPick)

选择困难症 AI 视觉决策助手：拍照或从相册选图，AI 自动框选画面中的候选项，再用霓虹选框跳动减速的方式随机锁定最终选择。

仓库里是同一个 App 的两个原生工程，功能一一对应：

| 平台 | 目录 | 技术栈 | 说明 |
| --- | --- | --- | --- |
| Android | [`android/`](android/) | Kotlin · Jetpack Compose · CameraX · Firebase AI Logic | **参考实现**，iOS 行为以它为准 |
| iOS | [`ios/`](ios/) | Swift · SwiftUI · AVFoundation · PhotosUI · Firebase AI Logic | 由 XcodeGen 从 `project.yml` 生成工程 |

## 目录结构

```
FlashPick/
├── android/                 # 独立的 Gradle 工程（在 Android Studio 中直接打开此目录）
│   ├── app/                 # 应用模块 (com.example / applicationId com.aistudio.flashpick.kqzvxr)
│   ├── gradle/              # Wrapper 与版本目录 libs.versions.toml
│   ├── build.gradle.kts
│   ├── settings.gradle.kts
│   ├── gradle.properties
│   └── .env.example         # Secrets Gradle Plugin 读取的默认配置
├── ios/                     # 独立的 iOS 工程
│   ├── project.yml          # XcodeGen 工程描述（.xcodeproj 为生成物，不入库）
│   └── FlashPick/
│       ├── Models/ ViewModels/ Services/ Views/ Theme/ Utilities/
│       └── Resources/       # Assets.xcassets（App 图标）与字体
├── docs/
│   └── aistudio-attachments/ # 设计过程中在 AI Studio 里上传的参考截图
└── metadata.json            # AI Studio 应用元数据
```

两端共用同一套设计资源：App 图标来自 `android/app/src/main/res/drawable/img_app_icon_foreground_*.jpg`，字体（Space Grotesk、JetBrains Mono）在两个工程里各存一份，因为 Gradle 和 Xcode 都要求资源位于各自工程目录内。

## 快速开始

- Android：见 [`android/README.md`](android/README.md)
- iOS：见 [`ios/README.md`](ios/README.md)

两端都通过 Firebase AI Logic 调用 Gemini（主模型 `gemini-4-hydrogen` 超时 10 秒或遇到临时性错误时自动降级到 `gemini-3.5-flash-lite`，降级后超时 15 秒；Debug 包连免费测试项目，只用 `gemini-3.5-flash-lite`，过载时最多再重试两次），并启用 Firebase App Check，不需要在客户端放 Gemini API Key。

Debug 包和 Release 包连接两个不同的 Firebase 项目：测试项目不关联结算、走 Gemini 免费额度，正式项目走付费额度。配置方法见 [`docs/firebase-test-vs-prod.md`](docs/firebase-test-vs-prod.md)。

## 强制更新 / 建议更新

两端每次启动都会读取 Firebase Remote Config 判断是否需要更新（低于最低版本强制更新，低于最新版本建议更新，文案中英双语可在后台配置；Android 应用内下载 APK 安装，iOS 跳转 App Store）。参数和控制台操作见 [`docs/remote-config-update.md`](docs/remote-config-update.md)。
