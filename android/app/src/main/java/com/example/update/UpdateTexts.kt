package com.example.update

import org.json.JSONObject

/**
 * All text shown by the update dialog, in one language.
 *
 * Built-in Chinese and English defaults are used for anything the Remote Config
 * parameter `update_dialog_text` leaves out, so a missing, partial or broken value
 * never leaves the dialog empty. `{version}` and `{current}` in any text are replaced
 * with the target and installed versions.
 */
data class UpdateTexts(
    val forceTitle: String,
    val forceMessage: String,
    val optionalTitle: String,
    val optionalMessage: String,
    val updateButton: String,
    val laterButton: String,
    val downloading: String,
    val downloadFailed: String,
    val retryButton: String,
    val browserButton: String,
    val installButton: String,
    val installPermissionHint: String
) {
    companion object {
        val ZH = UpdateTexts(
            forceTitle = "需要更新",
            forceMessage = "当前版本 {current} 已停止支持，请更新到 {version} 后继续使用。",
            optionalTitle = "发现新版本 {version}",
            optionalMessage = "新版本已发布，建议更新以获得更好的体验。",
            updateButton = "立即更新",
            laterButton = "稍后再说",
            downloading = "正在下载新版本…",
            downloadFailed = "下载失败，请检查网络后重试。",
            retryButton = "重试",
            browserButton = "用浏览器下载",
            installButton = "安装",
            installPermissionHint = "请允许「闪选」安装应用，返回后会自动开始安装。"
        )

        val EN = UpdateTexts(
            forceTitle = "Update required",
            forceMessage = "Version {current} is no longer supported. Please update to {version} to keep using the app.",
            optionalTitle = "Version {version} is available",
            optionalMessage = "A new version is out. Update now for the best experience.",
            updateButton = "Update now",
            laterButton = "Not now",
            downloading = "Downloading the update…",
            downloadFailed = "Download failed. Check your connection and try again.",
            retryButton = "Retry",
            browserButton = "Download in browser",
            installButton = "Install",
            installPermissionHint = "Allow FlashPick to install apps. Installation starts when you come back."
        )

        /** Chinese for any zh-* device language, English otherwise. */
        fun languageKey(deviceLanguage: String): String =
            if (deviceLanguage.lowercase().startsWith("zh")) "zh" else "en"

        fun resolve(json: String, deviceLanguage: String, version: String, current: String): UpdateTexts {
            val key = languageKey(deviceLanguage)
            val base = if (key == "zh") ZH else EN
            val remote = runCatching { JSONObject(json).optJSONObject(key) }.getOrNull()

            fun pick(field: String, fallback: String): String {
                val value = remote?.optString(field, "")?.trim().orEmpty()
                return (value.ifEmpty { fallback })
                    .replace("{version}", version)
                    .replace("{current}", current)
            }

            return UpdateTexts(
                forceTitle = pick("force_title", base.forceTitle),
                forceMessage = pick("force_message", base.forceMessage),
                optionalTitle = pick("optional_title", base.optionalTitle),
                optionalMessage = pick("optional_message", base.optionalMessage),
                updateButton = pick("update_button", base.updateButton),
                laterButton = pick("later_button", base.laterButton),
                downloading = pick("downloading", base.downloading),
                downloadFailed = pick("download_failed", base.downloadFailed),
                retryButton = pick("retry_button", base.retryButton),
                browserButton = pick("browser_button", base.browserButton),
                installButton = pick("install_button", base.installButton),
                installPermissionHint = pick("install_permission_hint", base.installPermissionHint)
            )
        }
    }
}
