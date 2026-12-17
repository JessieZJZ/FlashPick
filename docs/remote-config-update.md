# 强制更新 / 建议更新（Firebase Remote Config）

两端 App 每次启动时读取 Firebase Remote Config，按「最低支持版本」和「最新版本」决定是否弹出更新弹窗：

| 情况 | 结果 |
| --- | --- |
| 当前版本 < `*_min_version` | **强制更新**：弹窗不能关闭，返回键、点空白处都无效，必须更新 |
| `*_min_version` ≤ 当前版本 < `*_latest_version` | **建议更新**：弹窗有「稍后再说」，点了之后本次启动不再弹，下次启动会再提示 |
| 当前版本 ≥ `*_latest_version`，或参数未配置 | 不弹窗 |

- **当前版本**：Android 取 `versionName`（`android/app/build.gradle.kts`），iOS 取 `MARKETING_VERSION`（`ios/project.yml`）。
- **版本比较**：按点分数字逐段比较，`1.2` = `1.2.0`，`1.10` > `1.9`，`-beta` 之类的后缀会被忽略。
- **不阻塞启动**：启动时先用上次拉取并缓存的值判断（所以断网时强制更新依然有效），同时在后台拉取最新值，拉到后再判断一次。拉取失败、超时（10 秒）、没有配置 Firebase 时都按「不更新」处理，App 正常使用。
- **生效时间**：Debug 包每次启动都会向服务器拉取；Release 包两次拉取至少间隔 5 分钟，所以控制台改完后最多 5 分钟、下次启动时生效。

## 参数一览

所有参数类型都选 **String**（`update_dialog_text` 可以选 **JSON**），默认值留空即可。

| 参数名 | 平台 | 示例 | 说明 |
| --- | --- | --- | --- |
| `android_min_version` | Android | `1.1` | 低于此版本强制更新。留空或 `0` 关闭 |
| `android_latest_version` | Android | `1.2` | 低于此版本建议更新。留空或 `0` 关闭 |
| `android_apk_url` | Android | `https://example.com/flashpick-1.2.apk` | 新版 APK 的直链下载地址 |
| `ios_min_version` | iOS | `1.1.0` | 低于此版本强制更新。留空或 `0` 关闭 |
| `ios_latest_version` | iOS | `1.2.0` | 低于此版本建议更新。留空或 `0` 关闭 |
| `ios_app_store_url` | iOS | `https://apps.apple.com/app/id1234567890` | App Store 页面地址 |
| `update_dialog_text` | 两端共用 | 见下文 | 弹窗文案（中英双语） |

注意：

- 建议更新必须配下载地址（`android_apk_url` / `ios_app_store_url`），否则不弹。强制更新即使没配地址也会弹（相当于「停用此版本」的开关），只是没有更新按钮。
- `*_latest_version` 一般 ≥ `*_min_version`。强制更新弹窗里显示的目标版本取两者中较高的那个。

## 弹窗文案 `update_dialog_text`

按设备语言选择：系统语言是中文（`zh-*`）用 `zh`，其他语言一律用 `en`。任何字段不填、整段不填、或 JSON 写错，都会用 App 内置的默认文案，不会出现空白弹窗。

文案里可以用两个占位符：`{version}` 会替换成目标版本号，`{current}` 会替换成用户当前安装的版本号。

```json
{
  "zh": {
    "force_title": "需要更新",
    "force_message": "当前版本 {current} 已停止支持，请更新到 {version} 后继续使用。",
    "optional_title": "发现新版本 {version}",
    "optional_message": "新版本已发布，建议更新以获得更好的体验。",
    "update_button": "立即更新",
    "later_button": "稍后再说",
    "downloading": "正在下载新版本…",
    "download_failed": "下载失败，请检查网络后重试。",
    "retry_button": "重试",
    "browser_button": "用浏览器下载",
    "install_button": "安装",
    "install_permission_hint": "请允许「闪选」安装应用，返回后会自动开始安装。"
  },
  "en": {
    "force_title": "Update required",
    "force_message": "Version {current} is no longer supported. Please update to {version} to keep using the app.",
    "optional_title": "Version {version} is available",
    "optional_message": "A new version is out. Update now for the best experience.",
    "update_button": "Update now",
    "later_button": "Not now",
    "downloading": "Downloading the update…",
    "download_failed": "Download failed. Check your connection and try again.",
    "retry_button": "Retry",
    "browser_button": "Download in browser",
    "install_button": "Install",
    "install_permission_hint": "Allow FlashPick to install apps. Installation starts when you come back."
  }
}
```

上面就是内置默认文案，只需要写想改的字段。`downloading` 之后的字段只有 Android 用到（下载进度、失败重试、安装权限提示）。

## 在 Firebase 控制台配置

> Debug 包读的是**测试项目**的 Remote Config，Release 包读正式项目（见 [`firebase-test-vs-prod.md`](firebase-test-vs-prod.md)）。用 Debug 包测试更新弹窗时，把参数配在测试项目里。

1. 打开 [Firebase 控制台](https://console.firebase.google.com/) → 选择 FlashPick 项目 → 左侧「运行 → Remote Config」（英文界面为 Run → Remote Config）。
2. 点「添加参数」，参数名填上表中的名字，数据类型选 String（文案可以选 JSON），在默认值里填写内容，保存。
3. 全部参数加好后，点右上角「**发布更改**」。不点发布不会生效。
4. 想撤销时，把版本号改成 `0` 或清空再发布；也可以在「更改历史记录」里回滚到之前的版本。

## Android：APK 下载与安装

点「立即更新」后，App 在应用内下载 `android_apk_url` 指向的 APK（显示进度），下载完成后调起系统安装界面：

- 第一次更新时，系统会要求允许「闪选」安装未知应用。App 会跳到对应的设置页，用户打开开关返回后自动继续安装。
- 下载完成后会校验文件确实是本 App 的 APK（包名一致），否则按下载失败处理。下载失败时可以「重试」或「用浏览器下载」。
- 强制更新时，即使用户在安装界面点了取消，弹窗也会留在原处，可以再次点「安装」。

发布新 APK 时请确认：

1. `versionCode` 比旧版大（否则系统拒绝安装），`versionName` 改成新的版本号（App 用它和 Remote Config 比较）。
2. 用与旧版**相同的签名**打包（否则系统提示签名冲突，无法覆盖安装）。
3. `android_apk_url` 是可以直接下载的 HTTPS 地址（支持跳转），不需要登录。

> 应用声明了 `REQUEST_INSTALL_PACKAGES` 权限。如果以后要上架 Google Play，Play 对这个权限有限制，需要改为跳转商店更新。

## iOS：跳转 App Store

点「立即更新」后打开 `ios_app_store_url`（会直接跳到 App Store App）。强制更新时弹窗不会消失，用户从 App Store 回来后仍然看到它，直到装上新版本。

## 测试建议

先在 Remote Config 里加一个条件（例如「平台 = Android」「应用版本 = 1.0」），或直接把 `*_latest_version` 设成比当前高的版本，用 Debug 包验证弹窗，确认无误后再调整 `*_min_version`。
