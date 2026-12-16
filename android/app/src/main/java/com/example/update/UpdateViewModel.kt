package com.example.update

import android.app.Application
import android.util.Log
import androidx.core.os.ConfigurationCompat
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.example.BuildConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.io.File

sealed interface UpdateStage {
    data object Idle : UpdateStage
    /** [progress] is 0..1, or null while the download size is unknown. */
    data class Downloading(val progress: Float?) : UpdateStage
    /** Waiting for the user to allow installing unknown apps in system settings. */
    data object NeedsInstallPermission : UpdateStage
    /** The installer was opened; the user may have backed out of it, so they can open it again. */
    data object ReadyToInstall : UpdateStage
    data object Failed : UpdateStage
}

data class UpdateUiState(
    /** The update to show, or null when there is no dialog. */
    val prompt: UpdatePrompt.Available? = null,
    val texts: UpdateTexts = UpdateTexts.ZH,
    val stage: UpdateStage = UpdateStage.Idle
)

/**
 * Checks the update gate once per app launch: first with the values cached by the last
 * fetch, then again once a fresh fetch finishes. Neither step blocks the UI.
 */
class UpdateViewModel(application: Application) : AndroidViewModel(application) {

    private val repository = UpdateConfigRepository(application)
    private val installer = ApkInstaller(application)
    private val currentVersion: String = BuildConfig.VERSION_NAME

    private val _uiState = MutableStateFlow(UpdateUiState())
    val uiState: StateFlow<UpdateUiState> = _uiState.asStateFlow()

    private var skippedOptionalUpdate = false
    private var downloadJob: Job? = null
    private var downloadedApk: File? = null

    init {
        apply(repository.cached())
        viewModelScope.launch {
            repository.refresh()?.let(::apply)
        }
    }

    private fun apply(config: UpdateConfig) {
        val prompt = UpdatePolicy.evaluate(currentVersion, config)
        val shown = (prompt as? UpdatePrompt.Available)?.takeUnless { !it.forced && skippedOptionalUpdate }
        val previous = _uiState.value.prompt

        if (shown == null || shown.targetVersion != previous?.targetVersion || shown.downloadUrl != previous?.downloadUrl) {
            // A different (or no) update than before: anything downloaded so far no longer applies.
            downloadJob?.cancel()
            downloadedApk = null
            _uiState.update { it.copy(stage = UpdateStage.Idle) }
        }

        val language = ConfigurationCompat.getLocales(getApplication<Application>().resources.configuration)[0]
            ?.language.orEmpty()
        val texts = UpdateTexts.resolve(
            json = config.textsJson,
            deviceLanguage = language,
            version = shown?.targetVersion.orEmpty(),
            current = currentVersion
        )
        _uiState.update { it.copy(prompt = shown, texts = texts) }
    }

    fun onUpdateClick() {
        val prompt = _uiState.value.prompt ?: return
        if (prompt.downloadUrl.isEmpty()) return
        when (_uiState.value.stage) {
            is UpdateStage.Downloading -> Unit
            else -> downloadedApk?.takeIf { it.exists() }?.let(::install) ?: startDownload(prompt)
        }
    }

    fun onRetryClick() {
        val prompt = _uiState.value.prompt ?: return
        downloadedApk = null
        startDownload(prompt)
    }

    fun onOpenInBrowserClick() {
        val url = _uiState.value.prompt?.downloadUrl.orEmpty()
        if (url.isNotEmpty()) installer.openInBrowser(url)
    }

    fun onLaterClick() {
        val prompt = _uiState.value.prompt ?: return
        if (prompt.forced) return
        skippedOptionalUpdate = true
        downloadJob?.cancel()
        _uiState.update { it.copy(prompt = null, stage = UpdateStage.Idle) }
    }

    /** Called when the app comes back to the foreground, e.g. from the install permission screen. */
    fun onResume() {
        if (_uiState.value.stage == UpdateStage.NeedsInstallPermission && installer.canInstall()) {
            downloadedApk?.takeIf { it.exists() }?.let(::install)
        }
    }

    private fun startDownload(prompt: UpdatePrompt.Available) {
        downloadJob?.cancel()
        _uiState.update { it.copy(stage = UpdateStage.Downloading(null)) }
        downloadJob = viewModelScope.launch {
            try {
                val apk = installer.download(prompt.downloadUrl, prompt.targetVersion) { progress ->
                    _uiState.update { state ->
                        if (state.stage is UpdateStage.Downloading) state.copy(stage = UpdateStage.Downloading(progress))
                        else state
                    }
                }
                downloadedApk = apk
                install(apk)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "APK download failed", e)
                _uiState.update { it.copy(stage = UpdateStage.Failed) }
            }
        }
    }

    private fun install(apk: File) {
        if (!installer.canInstall()) {
            _uiState.update { it.copy(stage = UpdateStage.NeedsInstallPermission) }
            installer.openInstallPermissionSettings()
            return
        }
        val opened = installer.install(apk)
        _uiState.update { it.copy(stage = if (opened) UpdateStage.ReadyToInstall else UpdateStage.Failed) }
    }

    private companion object {
        const val TAG = "UpdateViewModel"
    }
}
