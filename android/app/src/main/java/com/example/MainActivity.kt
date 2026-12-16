package com.example

import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.example.ai.configureAppCheck
import com.example.model.DecisionPhase
import com.example.ui.canvas.DecisionCanvasScreen
import com.example.ui.theme.FlashPickTheme
import com.example.ui.update.UpdateGate
import com.example.ui.viewfinder.CameraViewfinderScreen
import com.example.viewmodel.DecisionViewModel

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // STEP 1: Configure Firebase App Check with launch intent before any UI or ViewModels
        configureAppCheck(this, intent)

        // STEP 2: Enable full-bleed dark edge-to-edge display
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT)
        )

        setContent {
            FlashPickTheme {
                Box {
                    FlashPickApp()
                    // Forced / suggested update check, once per launch (Firebase Remote Config).
                    UpdateGate()
                }
            }
        }
    }
}

@Composable
fun FlashPickApp(
    viewModel: DecisionViewModel = viewModel()
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val context = LocalContext.current

    val isShowingCanvas = uiState.capturedBitmap != null && uiState.phase !is DecisionPhase.Viewfinder

    AnimatedContent(
        targetState = isShowingCanvas,
        transitionSpec = { fadeIn() togetherWith fadeOut() },
        label = "rootScreenTransition"
    ) { showCanvas ->
        if (showCanvas) {
            DecisionCanvasScreen(
                uiState = uiState,
                onBackToViewfinder = viewModel::returnToViewfinder,
                onSelectScenario = viewModel::selectScenario,
                onFocusCandidate = viewModel::focusCandidate,
                onClearFocus = viewModel::clearFocus,
                onAddManualCandidate = viewModel::addManualCandidateAt,
                onMoveCandidate = viewModel::moveCandidate,
                onResizeCandidate = viewModel::resizeCandidate,
                onRenameCandidate = viewModel::renameCandidate,
                onRemoveCandidate = viewModel::removeCandidate,
                onRetryAiDetection = viewModel::retryAiDetection,
                onSkipToManual = viewModel::skipScanningToManual,
                onClearCandidates = viewModel::clearCandidates,
                onStartDraw = viewModel::startRandomDraw,
                onReturnToEditFromLocked = viewModel::returnToEditFromLocked,
                onDismissError = viewModel::dismissError
            )
        } else {
            CameraViewfinderScreen(
                uiState = uiState,
                onSelectScenario = viewModel::selectScenario,
                onToggleFlash = viewModel::toggleFlash,
                onToggleCameraLens = viewModel::toggleCameraLens,
                onPhotoCaptured = viewModel::onPhotoCaptured,
                onCapturingChange = viewModel::setCapturingPhoto,
                onGalleryImagePicked = { uri ->
                    viewModel.onGalleryImageSelected(context, uri)
                },
                onDismissError = viewModel::dismissError,
                hasAutoRequestedPermission = uiState.hasAutoRequestedCameraPermission,
                onAutoRequestedPermission = viewModel::markCameraPermissionAutoRequested
            )
        }
    }
}
