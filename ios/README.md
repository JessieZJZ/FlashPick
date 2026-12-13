# 闪选 (FlashPick) — iOS 原生 SwiftUI 版本

本目录包含与 Android 版《闪选》功能 1:1 对齐的原生 iOS（SwiftUI + AVFoundation + PhotosUI + Firebase AI Logic）完整源码与工程配置。

## 功能特性
- **启动直达暗色霓虹取景器**：原生 `AVFoundation` 实时取景、闪光灯切换、前后摄翻转与系统 `PhotosPicker` 零权限相册选图。
- **五大场景预设**：自由识别、刮刮乐、吃什么、选穿搭、选包包，针对性优化 AI 框选效果。
- **Firebase AI Logic 视觉识别**：使用 `gemini-4-hydrogen`（自动降级 `gemini-3.5-flash-lite`）结构化 JSON 输出归一化坐标。
- **专业级交互画布**：
  - 点击任意标框聚焦置顶；直接按住任意标框即可聚焦并跟手平移；
  - 聚焦态显示 8 向控制点，支持**非等比（non-keepRatio）**自由调节宽高；
  - 点击聚焦框外空白处失焦，无聚焦时点击空白处新增手动标框；
  - 点击标签文字弹窗编辑名称（超长自动省略号显示、自动贴边防裁切），仅点击标签右侧 `×` 删除；
  - 小物体自适应细边框与外扩锁定框，绝不遮挡实物本身。
- **霓虹选框减速跳动锁定**：搭配 iOS `UIImpactFeedbackGenerator` 触感引擎，结果页精简为「再抽一次」与「拍下一张」（轻点画布可无缝回到编辑态）。

## 如何在 Mac / Xcode 中运行

### 方式一：使用 XcodeGen 一键生成 `.xcodeproj`（推荐）
1. 在 AI Studio 右上角菜单点击 **Push to GitHub** 将整个仓库推送到您的 GitHub，并在 Mac 上 `git clone`。
2. 在 Mac 终端安装并运行 XcodeGen：
   ```bash
   brew install xcodegen
   cd ios
   xcodegen generate
   open FlashPick.xcodeproj
   ```
3. 前往 [Firebase 控制台](https://console.firebase.google.com/)，在您的项目中添加一个 iOS 应用（Bundle ID 填写 `com.aistudio.flashpick.ios`），下载 `GoogleService-Info.plist` 并拖入 Xcode 的 `FlashPick` 目录中。
4. 在真机或 iOS 17+ 模拟器中点击 **Run (⌘R)** 即可运行（Debug 模式自动启用 App Check Debug Provider，控制台打印 Debug Token 后可在 Firebase 控制台注册测试）。

### 方式二：手动新建 Xcode 工程导入源码
1. 在 Xcode 中选择 `File -> New -> Project -> iOS App`（Interface 选 SwiftUI，部署目标选 iOS 17.0+）。
2. 将 `ios/FlashPick/` 下的所有 `.swift` 文件拖入工程，合并 `Info.plist` 中的相机权限说明 (`NSCameraUsageDescription`)。
3. 在 `Package Dependencies` 中添加 `https://github.com/firebase/firebase-ios-sdk`（勾选 `FirebaseCore`、`FirebaseAppCheck`、`FirebaseAI`）。
4. 拖入 `GoogleService-Info.plist` 并运行。
