package com.example.update

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlin.coroutines.coroutineContext

/** Downloads an APK into the app's cache and hands it to the system installer. */
class ApkInstaller(context: Context) {

    private val appContext = context.applicationContext
    private val updatesDir = File(appContext.cacheDir, UPDATES_DIR)

    /**
     * Downloads [url] and checks that it is an APK of this app.
     * [onProgress] gets 0..1, or null while the size is unknown.
     */
    suspend fun download(url: String, version: String, onProgress: (Float?) -> Unit): File =
        withContext(Dispatchers.IO) {
            updatesDir.mkdirs()
            updatesDir.listFiles()?.forEach { it.delete() }
            val safeVersion = version.replace(Regex("[^0-9A-Za-z._-]"), "_").ifEmpty { "latest" }
            val target = File(updatesDir, "flashpick-$safeVersion.apk")
            val partial = File(updatesDir, "${target.name}.part")

            val connection = open(url)
            try {
                val total = connection.contentLengthLong
                onProgress(if (total > 0) 0f else null)
                connection.inputStream.use { input ->
                    partial.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var read = 0L
                        var lastReported = -1
                        while (true) {
                            coroutineContext.ensureActive()
                            val n = input.read(buffer)
                            if (n < 0) break
                            output.write(buffer, 0, n)
                            read += n
                            if (total > 0) {
                                val percent = (read * 100 / total).toInt()
                                if (percent != lastReported) {
                                    lastReported = percent
                                    onProgress((read.toFloat() / total).coerceIn(0f, 1f))
                                }
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                partial.delete()
                throw e
            } finally {
                connection.disconnect()
            }

            if (!partial.renameTo(target)) {
                partial.delete()
                throw IOException("Could not save the downloaded APK")
            }
            verify(target)
            target
        }

    /** HttpURLConnection does not follow http <-> https redirects, which CDNs often use. */
    private fun open(url: String): HttpURLConnection {
        var current = URL(url)
        repeat(MAX_REDIRECTS) {
            val connection = (current.openConnection() as HttpURLConnection).apply {
                connectTimeout = 15_000
                readTimeout = 30_000
                instanceFollowRedirects = false
            }
            when (val code = connection.responseCode) {
                in 200..299 -> return connection
                in 300..399 -> {
                    val location = connection.getHeaderField("Location")
                    connection.disconnect()
                    if (location.isNullOrBlank()) throw IOException("Redirect without Location")
                    current = URL(current, location)
                }
                else -> {
                    connection.disconnect()
                    throw IOException("HTTP $code")
                }
            }
        }
        throw IOException("Too many redirects")
    }

    @Suppress("DEPRECATION")
    private fun verify(apk: File) {
        val info = appContext.packageManager.getPackageArchiveInfo(apk.absolutePath, 0)
        if (info == null) {
            apk.delete()
            throw IOException("The downloaded file is not a valid APK")
        }
        if (info.packageName != appContext.packageName) {
            apk.delete()
            throw IOException("The APK is for ${info.packageName}, not ${appContext.packageName}")
        }
    }

    /** False on Android 8+ until the user lets this app install unknown apps. */
    fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || appContext.packageManager.canRequestPackageInstalls()

    fun openInstallPermissionSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${appContext.packageName}")
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        start(intent)
    }

    fun install(apk: File): Boolean {
        val uri = FileProvider.getUriForFile(appContext, "${appContext.packageName}$AUTHORITY_SUFFIX", apk)
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, APK_MIME)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        return start(intent)
    }

    fun openInBrowser(url: String): Boolean =
        start(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))

    private fun start(intent: Intent): Boolean = try {
        appContext.startActivity(intent)
        true
    } catch (e: ActivityNotFoundException) {
        Log.w(TAG, "No activity for $intent", e)
        false
    } catch (e: SecurityException) {
        Log.w(TAG, "Not allowed to start $intent", e)
        false
    }

    private companion object {
        const val TAG = "ApkInstaller"
        const val UPDATES_DIR = "updates"
        const val AUTHORITY_SUFFIX = ".updates.fileprovider"
        const val APK_MIME = "application/vnd.android.package-archive"
        const val MAX_REDIRECTS = 6
    }
}
