package com.example.viewmodel

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.util.Log
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.example.ai.VisionDetectionRepository
import com.example.model.CandidateOption
import com.example.model.DecisionPhase
import com.example.model.DecisionUiState
import com.example.model.NormalizedBox
import com.example.model.ResizeHandle
import com.example.model.ScenarioPreset
import com.example.util.BitmapLoader
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.security.SecureRandom
import java.util.UUID

private const val TAG = "DecisionViewModel"
private const val MIN_BOX_SPAN = 0.035f

class DecisionViewModel(
    private val repository: VisionDetectionRepository = VisionDetectionRepository()
) : ViewModel() {

    private val secureRandom = SecureRandom()

    private val _uiState = MutableStateFlow(DecisionUiState())
    val uiState: StateFlow<DecisionUiState> = _uiState.asStateFlow()

    private var activeDetectionJob: Job? = null
    private var activeDrawJob: Job? = null

    fun selectScenario(scenario: ScenarioPreset) {
        val previous = _uiState.value.selectedScenario
        _uiState.update { it.copy(selectedScenario = scenario) }
        val currentState = _uiState.value
        if (previous != scenario &&
            currentState.capturedBitmap != null &&
            (currentState.phase is DecisionPhase.ReadyToDraw || currentState.phase is DecisionPhase.LockedResult)
        ) {
            runAiDetection(currentState.capturedBitmap, scenario)
        }
    }

    fun toggleFlash() {
        _uiState.update { it.copy(isFlashEnabled = !it.isFlashEnabled) }
    }

    fun toggleCameraLens() {
        _uiState.update { it.copy(isFrontCamera = !it.isFrontCamera, isFlashEnabled = false) }
    }

    fun markCameraPermissionAutoRequested() {
        _uiState.update { it.copy(hasAutoRequestedCameraPermission = true) }
    }

    fun setCapturingPhoto(capturing: Boolean) {
        _uiState.update { it.copy(isCapturingPhoto = capturing) }
    }

    fun onPhotoCaptured(bitmap: Bitmap) {
        _uiState.update {
            it.copy(
                capturedBitmap = bitmap,
                candidates = emptyList(),
                focusedCandidateId = null,
                aiErrorMessage = null,
                isCapturingPhoto = false,
                phase = DecisionPhase.Scanning
            )
        }
        runAiDetection(bitmap, _uiState.value.selectedScenario)
    }

    fun onGalleryImageSelected(context: Context, uri: Uri) {
        activeDetectionJob?.cancel()
        activeDrawJob?.cancel()
        viewModelScope.launch {
            _uiState.update {
                it.copy(
                    isCapturingPhoto = true,
                    aiErrorMessage = null
                )
            }
            val bitmap = BitmapLoader.loadFromUri(context, uri)
            if (bitmap != null) {
                onPhotoCaptured(bitmap)
            } else {
                _uiState.update {
                    it.copy(
                        isCapturingPhoto = false,
                        aiErrorMessage = "无法读取所选图片，请换一张再试。"
                    )
                }
            }
        }
    }

    fun retryAiDetection() {
        val bitmap = _uiState.value.capturedBitmap ?: return
        runAiDetection(bitmap, _uiState.value.selectedScenario)
    }

    fun skipScanningToManual() {
        activeDetectionJob?.cancel()
        _uiState.update {
            it.copy(
                phase = DecisionPhase.ReadyToDraw,
                focusedCandidateId = null,
                aiErrorMessage = null
            )
        }
    }

    private fun runAiDetection(bitmap: Bitmap, scenario: ScenarioPreset) {
        activeDetectionJob?.cancel()
        activeDrawJob?.cancel()
        activeDetectionJob = viewModelScope.launch {
            _uiState.update {
                it.copy(
                    phase = DecisionPhase.Scanning,
                    focusedCandidateId = null,
                    aiErrorMessage = null
                )
            }
            try {
                val detected = repository.detectCandidates(bitmap, scenario)
                if (detected.isEmpty()) {
                    _uiState.update {
                        it.copy(
                            candidates = emptyList(),
                            focusedCandidateId = null,
                            phase = DecisionPhase.ReadyToDraw,
                            aiErrorMessage = "未自动识别到明显候选项，请直接点击图片空白处手动标点。"
                        )
                    }
                } else {
                    _uiState.update {
                        it.copy(
                            candidates = detected,
                            focusedCandidateId = null,
                            phase = DecisionPhase.ReadyToDraw,
                            aiErrorMessage = null
                        )
                    }
                }
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "AI detection timed out", e)
                _uiState.update {
                    it.copy(
                        phase = DecisionPhase.ReadyToDraw,
                        focusedCandidateId = null,
                        aiErrorMessage = "AI 识别超时，可点击重试，或直接轻点图片手动标点。"
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "AI detection failed", e)
                _uiState.update {
                    it.copy(
                        phase = DecisionPhase.ReadyToDraw,
                        focusedCandidateId = null,
                        aiErrorMessage = friendlyAiErrorMessage(e)
                    )
                }
            }
        }
    }

    fun focusCandidate(candidateId: String?) {
        val current = _uiState.value
        if (current.phase !is DecisionPhase.ReadyToDraw) return
        if (current.focusedCandidateId == candidateId) return
        _uiState.update { it.copy(focusedCandidateId = candidateId) }
    }

    fun clearFocus() {
        if (_uiState.value.focusedCandidateId != null) {
            _uiState.update { it.copy(focusedCandidateId = null) }
        }
    }

    fun addManualCandidateAt(centerX: Float, centerY: Float) {
        val current = _uiState.value
        if (current.phase !is DecisionPhase.ReadyToDraw) return

        val clampedX = centerX.coerceIn(0.02f, 0.98f)
        val clampedY = centerY.coerceIn(0.02f, 0.98f)
        val halfW = 0.08f
        val halfH = 0.08f
        val left = (clampedX - halfW).coerceIn(0f, 1f - halfW * 2f)
        val top = (clampedY - halfH).coerceIn(0f, 1f - halfH * 2f)
        val right = (left + halfW * 2f).coerceAtMost(1f)
        val bottom = (top + halfH * 2f).coerceAtMost(1f)

        val nextNum = current.candidates.size + 1
        val newId = UUID.randomUUID().toString()
        val newOption = CandidateOption(
            id = newId,
            indexNumber = nextNum,
            label = manualLabel(nextNum),
            box = NormalizedBox(left = left, top = top, right = right, bottom = bottom),
            isManual = true
        )

        _uiState.update {
            it.copy(
                candidates = current.candidates + newOption,
                focusedCandidateId = newId,
                aiErrorMessage = null
            )
        }
    }

    fun moveCandidate(candidateId: String, deltaNx: Float, deltaNy: Float) {
        val current = _uiState.value
        if (current.phase !is DecisionPhase.ReadyToDraw) return

        val updated = current.candidates.map { option ->
            if (option.id != candidateId) {
                option
            } else {
                val b = option.box
                val w = b.width
                val h = b.height
                val newLeft = (b.left + deltaNx).coerceIn(0f, (1f - w).coerceAtLeast(0f))
                val newTop = (b.top + deltaNy).coerceIn(0f, (1f - h).coerceAtLeast(0f))
                option.copy(
                    box = NormalizedBox(
                        left = newLeft,
                        top = newTop,
                        right = (newLeft + w).coerceAtMost(1f),
                        bottom = (newTop + h).coerceAtMost(1f)
                    )
                )
            }
        }
        _uiState.update {
            it.copy(
                candidates = updated,
                focusedCandidateId = candidateId
            )
        }
    }

    fun resizeCandidate(
        candidateId: String,
        handle: ResizeHandle,
        deltaNx: Float,
        deltaNy: Float
    ) {
        val current = _uiState.value
        if (current.phase !is DecisionPhase.ReadyToDraw) return

        val updated = current.candidates.map { option ->
            if (option.id != candidateId) {
                option
            } else {
                val b = option.box
                var left = b.left
                var top = b.top
                var right = b.right
                var bottom = b.bottom

                when (handle) {
                    ResizeHandle.TOP_LEFT -> {
                        left = (left + deltaNx).coerceIn(0f, right - MIN_BOX_SPAN)
                        top = (top + deltaNy).coerceIn(0f, bottom - MIN_BOX_SPAN)
                    }
                    ResizeHandle.TOP -> {
                        top = (top + deltaNy).coerceIn(0f, bottom - MIN_BOX_SPAN)
                    }
                    ResizeHandle.TOP_RIGHT -> {
                        right = (right + deltaNx).coerceIn(left + MIN_BOX_SPAN, 1f)
                        top = (top + deltaNy).coerceIn(0f, bottom - MIN_BOX_SPAN)
                    }
                    ResizeHandle.RIGHT -> {
                        right = (right + deltaNx).coerceIn(left + MIN_BOX_SPAN, 1f)
                    }
                    ResizeHandle.BOTTOM_RIGHT -> {
                        right = (right + deltaNx).coerceIn(left + MIN_BOX_SPAN, 1f)
                        bottom = (bottom + deltaNy).coerceIn(top + MIN_BOX_SPAN, 1f)
                    }
                    ResizeHandle.BOTTOM -> {
                        bottom = (bottom + deltaNy).coerceIn(top + MIN_BOX_SPAN, 1f)
                    }
                    ResizeHandle.BOTTOM_LEFT -> {
                        left = (left + deltaNx).coerceIn(0f, right - MIN_BOX_SPAN)
                        bottom = (bottom + deltaNy).coerceIn(top + MIN_BOX_SPAN, 1f)
                    }
                    ResizeHandle.LEFT -> {
                        left = (left + deltaNx).coerceIn(0f, right - MIN_BOX_SPAN)
                    }
                }

                option.copy(
                    box = NormalizedBox(
                        left = left,
                        top = top,
                        right = right,
                        bottom = bottom
                    )
                )
            }
        }
        _uiState.update {
            it.copy(
                candidates = updated,
                focusedCandidateId = candidateId
            )
        }
    }

    fun renameCandidate(candidateId: String, newLabel: String) {
        val trimmed = newLabel.trim()
        if (trimmed.isEmpty()) return
        _uiState.update { state ->
            state.copy(
                candidates = state.candidates.map { option ->
                    if (option.id == candidateId) option.copy(label = trimmed) else option
                }
            )
        }
    }

    fun removeCandidate(candidateId: String) {
        val current = _uiState.value
        if (current.phase !is DecisionPhase.ReadyToDraw) return

        val updated = current.candidates
            .filterNot { it.id == candidateId }
            .mapIndexed { idx, option ->
                val newIndex = idx + 1
                // Default manual labels carry their number; keep it in step with the
                // badge after a delete. Renamed labels are left alone.
                val label = if (option.isManual && DEFAULT_MANUAL_LABEL.matches(option.label)) {
                    manualLabel(newIndex)
                } else {
                    option.label
                }
                option.copy(indexNumber = newIndex, label = label)
            }

        val nextFocused = if (current.focusedCandidateId == candidateId) null else current.focusedCandidateId
        _uiState.update {
            it.copy(
                candidates = updated,
                focusedCandidateId = nextFocused
            )
        }
    }

    fun clearCandidates() {
        val current = _uiState.value
        if (current.phase !is DecisionPhase.ReadyToDraw && current.phase !is DecisionPhase.LockedResult) {
            return
        }
        _uiState.update {
            it.copy(
                candidates = emptyList(),
                focusedCandidateId = null,
                phase = DecisionPhase.ReadyToDraw
            )
        }
    }

    fun startRandomDraw() {
        val candidates = _uiState.value.candidates
        if (candidates.size < 2) return

        activeDrawJob?.cancel()
        _uiState.update { it.copy(focusedCandidateId = null) }

        activeDrawJob = viewModelScope.launch {
            val totalOptions = candidates.size
            val winnerIndex = secureRandom.nextInt(totalOptions)
            val totalHops = (16 + secureRandom.nextInt(7)).coerceAtLeast(totalOptions + 6)

            val sequence = ArrayList<Int>(totalHops)
            var previousIndex = -1
            for (step in 0 until totalHops - 1) {
                var nextIdx = secureRandom.nextInt(totalOptions)
                if (nextIdx == previousIndex) {
                    nextIdx = (nextIdx + 1 + secureRandom.nextInt((totalOptions - 1).coerceAtLeast(1))) % totalOptions
                }
                if (step == totalHops - 2 && nextIdx == winnerIndex) {
                    nextIdx = (winnerIndex + 1) % totalOptions
                }
                sequence.add(nextIdx)
                previousIndex = nextIdx
            }
            sequence.add(winnerIndex)

            for ((stepIdx, candidateIdx) in sequence.withIndex()) {
                _uiState.update {
                    it.copy(phase = DecisionPhase.Drawing(activeIndex = candidateIdx, stepTick = stepIdx + 1))
                }
                val progress = stepIdx.toFloat() / (sequence.size - 1).coerceAtLeast(1).toFloat()
                val easedDelayMs = (55f + 295f * progress * progress * progress).toLong()
                delay(easedDelayMs)
            }

            delay(140L)

            val winner = candidates[winnerIndex]
            _uiState.update {
                it.copy(phase = DecisionPhase.LockedResult(winnerId = winner.id))
            }
        }
    }

    fun returnToEditFromLocked(focusId: String? = null) {
        activeDrawJob?.cancel()
        _uiState.update {
            it.copy(
                phase = DecisionPhase.ReadyToDraw,
                focusedCandidateId = focusId
            )
        }
    }

    fun returnToViewfinder() {
        activeDetectionJob?.cancel()
        activeDrawJob?.cancel()
        _uiState.update {
            it.copy(
                capturedBitmap = null,
                candidates = emptyList(),
                focusedCandidateId = null,
                phase = DecisionPhase.Viewfinder,
                aiErrorMessage = null,
                isCapturingPhoto = false
            )
        }
    }

    fun dismissError() {
        _uiState.update { it.copy(aiErrorMessage = null) }
    }
}

private val DEFAULT_MANUAL_LABEL = Regex("^手动点位 #\\d+$")

private fun manualLabel(index: Int): String = "手动点位 #$index"

/**
 * Maps a detection failure to short Chinese copy. Raw exception text is English and
 * technical (for example "Default FirebaseApp is not initialized"), so it is only logged.
 */
private fun friendlyAiErrorMessage(e: Throwable): String {
    val chain = generateSequence(e) { it.cause?.takeIf { cause -> cause !== it } }.toList()
    val text = chain.joinToString(" ") { it.message.orEmpty() }.lowercase()
    return when {
        "firebaseapp is not initialized" in text || "google_app_id" in text ->
            "未找到 Firebase 配置，AI 识别不可用，可直接点击图片手动标点。"
        chain.any { it is java.net.UnknownHostException || it is java.net.ConnectException } ->
            "网络连接不可用，AI 识别失败。请检查网络后重试，或直接点击图片手动标点。"
        chain.any { it is java.io.IOException } ->
            "网络不稳定，AI 识别失败。可点击重试，或直接点击图片手动标点。"
        else -> "AI 识别暂时不可用，您可直接点击图片手动标记候选项。"
    }
}
