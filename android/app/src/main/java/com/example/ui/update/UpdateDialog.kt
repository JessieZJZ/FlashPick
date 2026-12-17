package com.example.ui.update

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.example.ui.theme.ElectricCyan
import com.example.ui.theme.ErrorNeonRed
import com.example.ui.theme.NeonVolt
import com.example.ui.theme.ObsidianBorder
import com.example.ui.theme.ObsidianSurfaceContainer
import com.example.ui.theme.OnNeonVolt
import com.example.ui.theme.TextPrimary
import com.example.ui.theme.TextSecondary
import com.example.update.UpdatePrompt
import com.example.update.UpdateStage
import com.example.update.UpdateTexts
import com.example.update.UpdateViewModel

/** Shows the forced / suggested update dialog over the whole app when Remote Config asks for one. */
@Composable
fun UpdateGate(viewModel: UpdateViewModel = viewModel()) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { viewModel.onResume() }

    val prompt = state.prompt ?: return
    UpdateDialog(
        prompt = prompt,
        texts = state.texts,
        stage = state.stage,
        onUpdate = viewModel::onUpdateClick,
        onRetry = viewModel::onRetryClick,
        onOpenInBrowser = viewModel::onOpenInBrowserClick,
        onLater = viewModel::onLaterClick
    )
}

@Composable
private fun UpdateDialog(
    prompt: UpdatePrompt.Available,
    texts: UpdateTexts,
    stage: UpdateStage,
    onUpdate: () -> Unit,
    onRetry: () -> Unit,
    onOpenInBrowser: () -> Unit,
    onLater: () -> Unit
) {
    val canDismiss = !prompt.forced
    Dialog(
        onDismissRequest = { if (canDismiss) onLater() },
        properties = DialogProperties(
            dismissOnBackPress = canDismiss,
            dismissOnClickOutside = canDismiss,
            usePlatformDefaultWidth = false
        )
    ) {
        Surface(
            shape = RoundedCornerShape(24.dp),
            color = ObsidianSurfaceContainer,
            border = BorderStroke(1.dp, if (prompt.forced) NeonVolt.copy(alpha = 0.6f) else ObsidianBorder),
            modifier = Modifier
                .padding(horizontal = 28.dp)
                .widthIn(max = 420.dp)
                .testTag("update_dialog")
        ) {
            Column(
                modifier = Modifier.padding(horizontal = 22.dp, vertical = 22.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Text(
                    text = "UPDATE · v${prompt.targetVersion}",
                    style = MaterialTheme.typography.labelMedium,
                    color = if (prompt.forced) NeonVolt else ElectricCyan
                )
                Text(
                    text = if (prompt.forced) texts.forceTitle else texts.optionalTitle,
                    style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                    color = TextPrimary
                )
                Text(
                    text = if (prompt.forced) texts.forceMessage else texts.optionalMessage,
                    style = MaterialTheme.typography.bodyLarge,
                    color = TextSecondary,
                    modifier = Modifier
                        .heightIn(max = 260.dp)
                        .verticalScroll(rememberScrollState())
                )

                StageStatus(stage = stage, texts = texts)

                Spacer(modifier = Modifier.height(2.dp))
                Actions(
                    prompt = prompt,
                    texts = texts,
                    stage = stage,
                    onUpdate = onUpdate,
                    onRetry = onRetry,
                    onOpenInBrowser = onOpenInBrowser,
                    onLater = onLater
                )
            }
        }
    }
}

@Composable
private fun StageStatus(stage: UpdateStage, texts: UpdateTexts) {
    when (stage) {
        is UpdateStage.Downloading -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            val progress = stage.progress
            Text(
                text = if (progress != null) "${texts.downloading} ${(progress * 100).toInt()}%" else texts.downloading,
                style = MaterialTheme.typography.bodyMedium,
                color = TextPrimary
            )
            if (progress != null) {
                LinearProgressIndicator(
                    progress = { progress },
                    color = NeonVolt,
                    trackColor = ObsidianBorder,
                    modifier = Modifier.fillMaxWidth()
                )
            } else {
                LinearProgressIndicator(color = NeonVolt, trackColor = ObsidianBorder, modifier = Modifier.fillMaxWidth())
            }
        }
        UpdateStage.NeedsInstallPermission -> Text(
            text = texts.installPermissionHint,
            style = MaterialTheme.typography.bodyMedium,
            color = ElectricCyan
        )
        UpdateStage.Failed -> Text(
            text = texts.downloadFailed,
            style = MaterialTheme.typography.bodyMedium,
            color = ErrorNeonRed
        )
        UpdateStage.Idle, UpdateStage.ReadyToInstall -> Unit
    }
}

@Composable
private fun Actions(
    prompt: UpdatePrompt.Available,
    texts: UpdateTexts,
    stage: UpdateStage,
    onUpdate: () -> Unit,
    onRetry: () -> Unit,
    onOpenInBrowser: () -> Unit,
    onLater: () -> Unit
) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(6.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        if (prompt.downloadUrl.isNotEmpty()) {
            val (label, action) = when (stage) {
                UpdateStage.Failed -> texts.retryButton to onRetry
                UpdateStage.ReadyToInstall, UpdateStage.NeedsInstallPermission -> texts.installButton to onUpdate
                else -> texts.updateButton to onUpdate
            }
            Button(
                onClick = action,
                enabled = stage !is UpdateStage.Downloading,
                shape = RoundedCornerShape(14.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = NeonVolt,
                    contentColor = OnNeonVolt,
                    disabledContainerColor = NeonVolt.copy(alpha = 0.35f),
                    disabledContentColor = OnNeonVolt.copy(alpha = 0.6f)
                ),
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp)
                    .testTag("update_primary_button")
            ) {
                Text(text = label, style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold))
            }
            if (stage == UpdateStage.Failed) {
                TextButton(onClick = onOpenInBrowser, modifier = Modifier.fillMaxWidth()) {
                    Text(text = texts.browserButton, color = ElectricCyan, textAlign = TextAlign.Center)
                }
            }
        }
        if (!prompt.forced) {
            TextButton(
                onClick = onLater,
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("update_later_button")
            ) {
                Text(text = texts.laterButton, color = TextSecondary, textAlign = TextAlign.Center)
            }
        }
    }
}
