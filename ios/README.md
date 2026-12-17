# 闪选 (FlashPick) — iOS 原生 SwiftUI 版本

与 [`android/`](../android/) 版功能一一对应的原生 iOS 实现（SwiftUI + AVFoundation + PhotosUI + Firebase AI Logic）。行为以 Android 版为准，修改功能时请两端同步。

## 功能特性
- **启动直达暗色霓虹取景器**：`AVFoundation` 实时取景、闪光灯、前后摄切换（前摄照片与预览一致做镜像），系统 `PhotosPicker` 免权限选图。
- **五大场景预设**：自由识别、刮刮乐、吃什么、选穿搭、选包包，分别使用针对性的识别指令。
- **Firebase AI Logic 视觉识别**：`gemini-4-hydrogen` 10 秒超时或遇到临时性错误（429/503/504、过载、配额等）时自动降级到 `gemini-3.5-flash-lite`（15 秒超时）；Debug 构建连免费测试项目，只用 `gemini-3.5-flash-lite`，遇到临时性错误最多再重试两次；App Check、400/401/403 等非临时错误不降级，直接提示。
- **交互画布**：点框聚焦并跟手拖动，聚焦态 8 向控制点非等比缩放，点空白处失焦或新增手动标框，点标签改名、点 `×` 删除，标签按实际宽度贴边不被裁切；宽屏（≥720pt，iPad / 横屏）为左画布右面板布局。
- **霓虹选框减速跳动锁定**：扫描光束与锁定脉冲动画、触感反馈，结果页「再抽一次」「拍下一张」，轻点画布回到编辑态。

## 如何运行

需要 Xcode 16 以上、iOS 17+ 设备或模拟器。

1. 安装 XcodeGen 并生成工程（`.xcodeproj` 是生成物，不入库）：
   ```bash
   brew install xcodegen
   cd ios
   xcodegen generate
   open FlashPick.xcodeproj
   ```
   首次打开时 Xcode 会拉取 Firebase Apple SDK（13.3.0 及以上的 13.x，`ThinkingConfig(thinkingLevel:)` 需要该版本）。
2. 在 [Firebase 控制台](https://console.firebase.google.com/) 为同一个项目添加 iOS 应用（Bundle ID `com.aistudio.flashpick.ios`），下载 `GoogleService-Info.plist` 放到 `ios/FlashPick/`（已被 `.gitignore` 忽略），然后重新运行 `xcodegen generate`。
   Debug 构建优先使用测试项目（不关联结算、走 Gemini 免费额度）的配置：把测试项目的 plist 改名为 `GoogleService-Info-Dev.plist` 放在同一目录，Release 构建会自动排除它，见 [`docs/firebase-test-vs-prod.md`](../docs/firebase-test-vs-prod.md)。
   没有这个文件时 App 仍可运行，识别会直接提示「未找到 Firebase 配置」，可以手动标点抽选。
3. 选择真机或模拟器后 **Run (⌘R)**。Debug 构建使用 App Check Debug Provider，控制台会打印调试令牌，在 Firebase 控制台注册后即可调用。
   Release 构建使用 App Attest，需要在 Apple Developer 后台为该 App ID 开启 App Attest 能力。

## 目录

```
ios/
├── project.yml                 # XcodeGen 工程描述
└── FlashPick/
    ├── FlashPickApp.swift      # 入口、Firebase / App Check 初始化
    ├── Models/                 # 场景预设、候选项、阶段状态
    ├── ViewModels/             # DecisionViewModel（对应 Android DecisionViewModel）
    ├── Services/               # VisionDetectionService（对应 VisionDetectionRepository）
    ├── Utilities/              # ImageNormalizer（对应 BitmapLoader）
    ├── Views/                  # 取景器、决策画布、场景选择条
    ├── Theme/                  # 颜色与字体
    └── Resources/              # Assets.xcassets、Fonts/
```
