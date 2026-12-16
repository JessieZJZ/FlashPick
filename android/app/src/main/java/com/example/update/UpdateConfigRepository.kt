package com.example.update

import android.content.Context
import android.util.Log
import com.example.BuildConfig
import com.google.android.gms.tasks.Task
import com.google.firebase.FirebaseApp
import com.google.firebase.remoteconfig.FirebaseRemoteConfig
import com.google.firebase.remoteconfig.FirebaseRemoteConfigSettings
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

/** Remote Config parameter names. Keep in sync with docs/remote-config-update.md and the iOS app. */
object UpdateConfigKeys {
    const val MIN_VERSION = "android_min_version"
    const val LATEST_VERSION = "android_latest_version"
    const val APK_URL = "android_apk_url"
    const val DIALOG_TEXT = "update_dialog_text"
}

/**
 * Reads the update gate from Firebase Remote Config.
 *
 * Every read falls back to "no update", so a missing Firebase setup, no network or a
 * failed fetch never blocks the app.
 */
class UpdateConfigRepository(context: Context) {

    private val remoteConfig: FirebaseRemoteConfig? = try {
        if (FirebaseApp.getApps(context).isEmpty()) FirebaseApp.initializeApp(context)
        FirebaseRemoteConfig.getInstance().also { rc ->
            rc.setConfigSettingsAsync(
                FirebaseRemoteConfigSettings.Builder()
                    .setFetchTimeoutInSeconds(FETCH_TIMEOUT_SECONDS)
                    // Debug builds always hit the server so console changes show up at once.
                    .setMinimumFetchIntervalInSeconds(if (BuildConfig.DEBUG) 0 else MIN_FETCH_INTERVAL_SECONDS)
                    .build()
            )
            rc.setDefaultsAsync(
                mapOf(
                    UpdateConfigKeys.MIN_VERSION to "",
                    UpdateConfigKeys.LATEST_VERSION to "",
                    UpdateConfigKeys.APK_URL to "",
                    UpdateConfigKeys.DIALOG_TEXT to ""
                )
            )
        }
    } catch (e: Exception) {
        Log.w(TAG, "Remote Config unavailable, update check disabled.", e)
        null
    }

    /** The values activated by the last successful fetch (kept on disk), so a forced update also holds offline. */
    fun cached(): UpdateConfig = read()

    /**
     * Fetches the latest values; null when the fetch fails. It runs in the background, so it
     * waits for the fetch however long it takes: a slow network still updates the dialog of this
     * launch (e.g. a forced update that was turned off goes away) instead of only the next one.
     */
    suspend fun refresh(): UpdateConfig? {
        val rc = remoteConfig ?: return null
        val ok = rc.fetchAndActivate().awaitSuccess()
        if (!ok) Log.w(TAG, "Remote Config fetch failed; keeping cached values.")
        return if (ok) read() else null
    }

    private fun read(): UpdateConfig {
        val rc = remoteConfig ?: return UpdateConfig()
        return try {
            UpdateConfig(
                minVersion = rc.getString(UpdateConfigKeys.MIN_VERSION),
                latestVersion = rc.getString(UpdateConfigKeys.LATEST_VERSION),
                downloadUrl = rc.getString(UpdateConfigKeys.APK_URL),
                textsJson = rc.getString(UpdateConfigKeys.DIALOG_TEXT)
            )
        } catch (e: Exception) {
            Log.w(TAG, "Could not read Remote Config values.", e)
            UpdateConfig()
        }
    }

    private suspend fun Task<*>.awaitSuccess(): Boolean = suspendCancellableCoroutine { cont ->
        addOnCompleteListener { task ->
            if (!task.isSuccessful) Log.w(TAG, "Remote Config fetch error", task.exception)
            if (cont.isActive) cont.resume(task.isSuccessful)
        }
    }

    private companion object {
        const val TAG = "UpdateConfig"
        const val FETCH_TIMEOUT_SECONDS = 10L
        /** Release builds fetch at most every 5 minutes; launches in between use the cached values. */
        const val MIN_FETCH_INTERVAL_SECONDS = 300L
    }
}
