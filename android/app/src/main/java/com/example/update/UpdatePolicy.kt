package com.example.update

/** The update gate values for this platform, read from Firebase Remote Config. */
data class UpdateConfig(
    /** Versions below this must update; the dialog cannot be dismissed. Blank or "0" turns it off. */
    val minVersion: String = "",
    /** Versions below this are offered an update they can skip. Blank or "0" turns it off. */
    val latestVersion: String = "",
    /** Where the new APK is downloaded from. */
    val downloadUrl: String = "",
    /** Raw JSON of the dialog text, see [UpdateTexts.resolve]. */
    val textsJson: String = ""
)

sealed interface UpdatePrompt {
    data object None : UpdatePrompt

    data class Available(
        val forced: Boolean,
        /** The version the user is asked to update to, for the dialog text. */
        val targetVersion: String,
        val downloadUrl: String
    ) : UpdatePrompt
}

object UpdatePolicy {

    fun evaluate(currentVersion: String, config: UpdateConfig): UpdatePrompt {
        val min = config.minVersion.trim()
        val latest = config.latestVersion.trim()
        val url = config.downloadUrl.trim()

        val minSet = AppVersion.isSet(min)
        val latestSet = AppVersion.isSet(latest)
        // Name the newest version we know of, so a forced update also shows the recommended one.
        val target = when {
            minSet && latestSet -> if (AppVersion.compare(latest, min) >= 0) latest else min
            latestSet -> latest
            else -> min
        }

        return when {
            // Forced even without a download URL: it is the kill switch for this version.
            minSet && AppVersion.compare(currentVersion, min) < 0 ->
                UpdatePrompt.Available(forced = true, targetVersion = target, downloadUrl = url)
            // An optional update the user has no way to get is not worth showing.
            latestSet && url.isNotEmpty() && AppVersion.compare(currentVersion, latest) < 0 ->
                UpdatePrompt.Available(forced = false, targetVersion = target, downloadUrl = url)
            else -> UpdatePrompt.None
        }
    }
}
