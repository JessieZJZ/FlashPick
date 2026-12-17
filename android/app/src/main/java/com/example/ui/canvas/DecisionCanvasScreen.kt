package com.example.ui.canvas

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Casino
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DeleteSweep
import androidx.compose.material.icons.rounded.OpenWith
import androidx.compose.material.icons.rounded.PhotoCamera
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.TouchApp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.model.CandidateOption
import com.example.model.DecisionPhase
import com.example.model.DecisionUiState
import com.example.model.ResizeHandle
import com.example.model.ScenarioPreset
import com.example.ui.components.ScenarioRibbon

@Composable
fun DecisionCanvasScreen(
    uiState: DecisionUiState,
    onBackToViewfinder: () -> Unit,
    onSelectScenario: (ScenarioPreset) -> Unit,
    onFocusCandidate: (String) -> Unit,
    onClearFocus: () -> Unit,
    onAddManualCandidate: (nx: Float, ny: Float) -> Unit,
    onMoveCandidate: (id: String, deltaNx: Float, deltaNy: Float) -> Unit,
    onResizeCandidate: (id: String, handle: ResizeHandle, deltaNx: Float, deltaNy: Float) -> Unit,
    onRenameCandidate: (id: String, newLabel: String) -> Unit,
    onRemoveCandidate: (String) -> Unit,
    onRetryAiDetection: () -> Unit,
    onSkipToManual: () -> Unit,
    onClearCandidates: () -> Unit,
    onStartDraw: () -> Unit,
    onReturnToEditFromLocked: (focusId: String?) -> Unit,
    onDismissError: () -> Unit = {}
) {
    val haptic = LocalHapticFeedback.current
    var renamingCandidate by remember { mutableStateOf<CandidateOption?>(null) }

    BackHandler(onBack = onBackToViewfinder)

    LaunchedEffect(uiState.phase) {
        when (uiState.phase) {
            is DecisionPhase.Drawing -> {
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
            }
            is DecisionPhase.LockedResult -> {
                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
            }
            else -> Unit
        }
    }

    val bitmap = uiState.capturedBitmap ?: return

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
    ) {
        val isExpandedWidth = maxWidth >= 720.dp

        if (isExpandedWidth) {
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding()
                    .navigationBarsPadding()
            ) {
                Box(
                    modifier = Modifier
                        .weight(1.4f)
                        .fillMaxHeight()
                        .padding(16.dp)
                ) {
                    InteractiveDecisionCanvas(
                        bitmap = bitmap,
                        candidates = uiState.candidates,
                        focusedCandidateId = uiState.focusedCandidateId,
                        phase = uiState.phase,
                        onFocusCandidate = onFocusCandidate,
                        onClearFocus = onClearFocus,
                        onAddManualCandidate = onAddManualCandidate,
                        onMoveCandidate = onMoveCandidate,
                        onResizeCandidate = onResizeCandidate,
                        onRequestRename = { renamingCandidate = it },
                        onRemoveCandidate = onRemoveCandidate,
                        onReturnToEditFromLocked = onReturnToEditFromLocked,
                        modifier = Modifier.fillMaxSize()
                    )
                    // Overlaid on the canvas so the panel and the canvas keep their size
                    // when the message comes and goes.
                    AiErrorBanner(
                        uiState = uiState,
                        onRetryAiDetection = onRetryAiDetection,
                        onDismiss = onDismissError,
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(10.dp)
                    )
                }

                Surface(
                    color = MaterialTheme.colorScheme.surface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                    shape = RoundedCornerShape(topStart = 28.dp, bottomStart = 28.dp),
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(20.dp),
                        verticalArrangement = Arrangement.SpaceBetween
                    ) {
                        TopCanvasActionBar(
                            uiState = uiState,
                            onBackToViewfinder = onBackToViewfinder,
                            onRetryAiDetection = onRetryAiDetection,
                            onClearCandidates = onClearCandidates
                        )

                        Spacer(modifier = Modifier.height(12.dp))

                        ScenarioRibbon(
                            selectedScenario = uiState.selectedScenario,
                            onSelectScenario = onSelectScenario,
                            enabled = uiState.phase !is DecisionPhase.Drawing && uiState.phase !is DecisionPhase.Scanning,
                            modifier = Modifier.fillMaxWidth()
                        )

                        Spacer(modifier = Modifier.weight(1f))

                        DecisionControlDeck(
                            uiState = uiState,
                            onRetryAiDetection = onRetryAiDetection,
                            onSkipToManual = onSkipToManual,
                            onStartDraw = onStartDraw,
                            onBackToViewfinder = onBackToViewfinder
                        )
                    }
                }
            }
        } else {
            Column(
                modifier = Modifier.fillMaxSize()
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.94f))
                        .statusBarsPadding()
                        .padding(top = 8.dp, bottom = 10.dp)
                ) {
                    TopCanvasActionBar(
                        uiState = uiState,
                        onBackToViewfinder = onBackToViewfinder,
                        onRetryAiDetection = onRetryAiDetection,
                        onClearCandidates = onClearCandidates,
                        modifier = Modifier.padding(horizontal = 12.dp)
                    )

                    // Always laid out (disabled while busy) so the canvas below does not
                    // change height between phases.
                    Spacer(modifier = Modifier.height(8.dp))
                    ScenarioRibbon(
                        selectedScenario = uiState.selectedScenario,
                        onSelectScenario = onSelectScenario,
                        enabled = uiState.phase !is DecisionPhase.Drawing && uiState.phase !is DecisionPhase.Scanning,
                        modifier = Modifier.fillMaxWidth()
                    )
                }

                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(horizontal = 8.dp, vertical = 6.dp)
                ) {
                    InteractiveDecisionCanvas(
                        bitmap = bitmap,
                        candidates = uiState.candidates,
                        focusedCandidateId = uiState.focusedCandidateId,
                        phase = uiState.phase,
                        onFocusCandidate = onFocusCandidate,
                        onClearFocus = onClearFocus,
                        onAddManualCandidate = onAddManualCandidate,
                        onMoveCandidate = onMoveCandidate,
                        onResizeCandidate = onResizeCandidate,
                        onRequestRename = { renamingCandidate = it },
                        onRemoveCandidate = onRemoveCandidate,
                        onReturnToEditFromLocked = onReturnToEditFromLocked,
                        modifier = Modifier.fillMaxSize()
                    )
                    // Overlaid on the canvas so the panel and the canvas keep their size
                    // when the message comes and goes.
                    AiErrorBanner(
                        uiState = uiState,
                        onRetryAiDetection = onRetryAiDetection,
                        onDismiss = onDismissError,
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(10.dp)
                    )
                }

                Surface(
                    color = MaterialTheme.colorScheme.surface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline.copy(alpha = 0.8f)),
                    shape = RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .navigationBarsPadding()
                            .padding(horizontal = 20.dp, vertical = 16.dp)
                    ) {
                        DecisionControlDeck(
                            uiState = uiState,
                            onRetryAiDetection = onRetryAiDetection,
                            onSkipToManual = onSkipToManual,
                            onStartDraw = onStartDraw,
                            onBackToViewfinder = onBackToViewfinder
                        )
                    }
                }
            }
        }
    }

    // Neon Rename Dialog
    val editingTarget = renamingCandidate
    if (editingTarget != null) {
        RenameCandidateDialog(
            initialLabel = editingTarget.label,
            indexNumber = editingTarget.indexNumber,
            onDismiss = { renamingCandidate = null },
            onConfirm = { newName ->
                onRenameCandidate(editingTarget.id, newName)
                renamingCandidate = null
            }
        )
    }
}

@Composable
private fun RenameCandidateDialog(
    initialLabel: String,
    indexNumber: Int,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit
) {
    var draft by remember(initialLabel) { mutableStateOf(initialLabel) }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = MaterialTheme.colorScheme.surfaceContainer,
        titleContentColor = MaterialTheme.colorScheme.onSurface,
        textContentColor = MaterialTheme.colorScheme.onSurfaceVariant,
        shape = RoundedCornerShape(22.dp),
        title = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Surface(
                    shape = RoundedCornerShape(8.dp),
                    color = MaterialTheme.colorScheme.primary
                ) {
                    Text(
                        text = "#$indexNumber",
                        style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.Bold),
                        color = MaterialTheme.colorScheme.onPrimary,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                    )
                }
                Spacer(modifier = Modifier.width(10.dp))
                Text(
                    text = stringResource(R.string.dialog_rename_title),
                    style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold)
                )
            }
        },
        text = {
            OutlinedTextField(
                value = draft,
                onValueChange = { draft = it },
                singleLine = true,
                placeholder = { Text(stringResource(R.string.dialog_rename_placeholder)) },
                trailingIcon = {
                    if (draft.isNotEmpty()) {
                        IconButton(onClick = { draft = "" }) {
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                },
                colors = OutlinedTextFieldDefaults.colors(
                    focusedBorderColor = MaterialTheme.colorScheme.primary,
                    unfocusedBorderColor = MaterialTheme.colorScheme.outline,
                    cursorColor = MaterialTheme.colorScheme.primary,
                    focusedTextColor = MaterialTheme.colorScheme.onSurface,
                    unfocusedTextColor = MaterialTheme.colorScheme.onSurface
                ),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(
                    onDone = {
                        if (draft.isNotBlank()) onConfirm(draft)
                    }
                ),
                modifier = Modifier
                    .fillMaxWidth()
                    // Hardware / emulator Enter does not always map to the IME action.
                    .onPreviewKeyEvent { event ->
                        if (event.key == Key.Enter && event.type == KeyEventType.KeyUp) {
                            if (draft.isNotBlank()) onConfirm(draft)
                            true
                        } else {
                            event.key == Key.Enter
                        }
                    }
                    .testTag("rename_candidate_input")
            )
        },
        confirmButton = {
            Button(
                onClick = { if (draft.isNotBlank()) onConfirm(draft) },
                enabled = draft.isNotBlank(),
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.primary,
                    contentColor = MaterialTheme.colorScheme.onPrimary
                ),
                modifier = Modifier.testTag("rename_candidate_confirm")
            ) {
                Text(
                    text = stringResource(R.string.dialog_confirm),
                    fontWeight = FontWeight.Bold
                )
            }
        },
        dismissButton = {
            TextButton(
                onClick = onDismiss,
                modifier = Modifier.testTag("rename_candidate_cancel")
            ) {
                Text(
                    text = stringResource(R.string.dialog_cancel),
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    )
}

@Composable
private fun TopCanvasActionBar(
    uiState: DecisionUiState,
    onBackToViewfinder: () -> Unit,
    onRetryAiDetection: () -> Unit,
    onClearCandidates: () -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Surface(
            onClick = onBackToViewfinder,
            shape = CircleShape,
            color = MaterialTheme.colorScheme.surfaceContainer,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
            modifier = Modifier
                .size(48.dp)
                .testTag("back_to_camera_button")
        ) {
            Box(contentAlignment = Alignment.Center) {
                Icon(
                    imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                    contentDescription = stringResource(R.string.action_back_to_camera),
                    tint = MaterialTheme.colorScheme.onSurface
                )
            }
        }

        Surface(
            shape = RoundedCornerShape(100.dp),
            color = MaterialTheme.colorScheme.surfaceContainer,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline)
        ) {
            Text(
                text = when (uiState.phase) {
                    is DecisionPhase.Scanning -> "SCANNING // ${uiState.selectedScenario.hudCode}"
                    is DecisionPhase.Drawing -> "LOCKING // ${uiState.candidates.size} ITEMS"
                    is DecisionPhase.LockedResult -> "TARGET LOCKED"
                    else -> stringResource(R.string.status_candidates_count, uiState.candidates.size)
                },
                style = MaterialTheme.typography.labelMedium,
                color = when (uiState.phase) {
                    is DecisionPhase.LockedResult, is DecisionPhase.Drawing -> MaterialTheme.colorScheme.primary
                    else -> MaterialTheme.colorScheme.secondary
                },
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp)
            )
        }

        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            if (uiState.phase is DecisionPhase.ReadyToDraw) {
                IconButton(
                    onClick = onRetryAiDetection,
                    modifier = Modifier
                        .size(48.dp)
                        .testTag("rescan_icon_button")
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = stringResource(R.string.action_rescan),
                        tint = MaterialTheme.colorScheme.secondary
                    )
                }
                if (uiState.candidates.isNotEmpty()) {
                    IconButton(
                        onClick = onClearCandidates,
                        modifier = Modifier
                            .size(48.dp)
                            .testTag("clear_candidates_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.DeleteSweep,
                            contentDescription = stringResource(R.string.action_clear_candidates),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            } else {
                Spacer(modifier = Modifier.size(48.dp))
            }
        }
    }
}

@Composable
private fun DecisionControlDeck(
    uiState: DecisionUiState,
    onRetryAiDetection: () -> Unit,
    onSkipToManual: () -> Unit,
    onStartDraw: () -> Unit,
    onBackToViewfinder: () -> Unit
) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        AnimatedContent(
            targetState = uiState.phase::class,
            label = "controlDeckTransition"
        ) { _ ->
            when (val phase = uiState.phase) {
                is DecisionPhase.Scanning -> {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier.weight(1f)
                        ) {
                            CircularProgressIndicator(
                                color = MaterialTheme.colorScheme.secondary,
                                strokeWidth = 3.dp,
                                modifier = Modifier.size(26.dp)
                            )
                            Spacer(modifier = Modifier.width(12.dp))
                            Column {
                                Text(
                                    text = stringResource(R.string.status_scanning_title),
                                    style = MaterialTheme.typography.titleMedium,
                                    color = MaterialTheme.colorScheme.onSurface
                                )
                                Text(
                                    text = stringResource(R.string.status_scanning_subtitle),
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }

                        OutlinedButton(
                            onClick = onSkipToManual,
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                            modifier = Modifier.testTag("skip_to_manual_button")
                        ) {
                            Text(
                                text = stringResource(R.string.action_skip_to_manual),
                                style = MaterialTheme.typography.labelLarge,
                                color = MaterialTheme.colorScheme.onSurface
                            )
                        }
                    }
                }

                is DecisionPhase.ReadyToDraw -> {
                    val readyCount = uiState.candidates.size
                    val canDraw = readyCount >= 2
                    val hasFocus = uiState.focusedCandidateId != null

                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Icon(
                                imageVector = if (hasFocus) Icons.Rounded.OpenWith else Icons.Rounded.TouchApp,
                                contentDescription = null,
                                tint = if (hasFocus) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.secondary,
                                modifier = Modifier.size(16.dp)
                            )
                            Text(
                                text = when {
                                    hasFocus -> stringResource(R.string.status_focused_hint)
                                    canDraw -> stringResource(R.string.status_ready_hint)
                                    else -> stringResource(R.string.status_need_more, (2 - readyCount).coerceAtLeast(1))
                                },
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }

                        Button(
                            onClick = onStartDraw,
                            enabled = canDraw,
                            shape = RoundedCornerShape(18.dp),
                            colors = ButtonDefaults.buttonColors(
                                containerColor = MaterialTheme.colorScheme.primary,
                                contentColor = MaterialTheme.colorScheme.onPrimary,
                                disabledContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                                disabledContentColor = MaterialTheme.colorScheme.onSurfaceVariant
                            ),
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(56.dp)
                                .testTag("start_draw_button")
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Casino,
                                contentDescription = null,
                                modifier = Modifier.size(22.dp)
                            )
                            Spacer(modifier = Modifier.width(8.dp))
                            Text(
                                text = stringResource(R.string.action_start_draw),
                                style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold)
                            )
                        }
                    }
                }

                is DecisionPhase.Drawing -> {
                    val activeItem = uiState.candidates.getOrNull(phase.activeIndex)
                    Surface(
                        shape = RoundedCornerShape(18.dp),
                        color = MaterialTheme.colorScheme.surfaceContainerHigh,
                        border = BorderStroke(1.5.dp, MaterialTheme.colorScheme.primary),
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(60.dp)
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(horizontal = 18.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Icon(
                                    imageVector = Icons.Rounded.AutoAwesome,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.primary,
                                    modifier = Modifier.size(22.dp)
                                )
                                Spacer(modifier = Modifier.width(10.dp))
                                Text(
                                    text = stringResource(R.string.action_drawing),
                                    style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                                    color = MaterialTheme.colorScheme.primary
                                )
                            }
                            if (activeItem != null) {
                                Text(
                                    text = "#${activeItem.indexNumber} ${activeItem.label}",
                                    style = MaterialTheme.typography.labelLarge,
                                    color = MaterialTheme.colorScheme.onSurface,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                    }
                }

                is DecisionPhase.LockedResult -> {
                    val winner = uiState.winnerCandidate
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        if (winner != null) {
                            Surface(
                                shape = RoundedCornerShape(16.dp),
                                color = MaterialTheme.colorScheme.primary.copy(alpha = 0.12f),
                                border = BorderStroke(1.5.dp, MaterialTheme.colorScheme.primary),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Surface(
                                        shape = RoundedCornerShape(10.dp),
                                        color = MaterialTheme.colorScheme.primary
                                    ) {
                                        Text(
                                            text = "#${winner.indexNumber}",
                                            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                                            color = MaterialTheme.colorScheme.onPrimary,
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)
                                        )
                                    }
                                    Spacer(modifier = Modifier.width(12.dp))
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = stringResource(R.string.status_locked_prefix),
                                            style = MaterialTheme.typography.labelMedium,
                                            color = MaterialTheme.colorScheme.primary
                                        )
                                        Text(
                                            text = winner.label,
                                            style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                                            color = MaterialTheme.colorScheme.onSurface,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                }
                            }
                        }

                        // Streamlined result bar: Redraw + Next Photo (no '微调候选' button)
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Button(
                                onClick = onStartDraw,
                                shape = RoundedCornerShape(16.dp),
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = MaterialTheme.colorScheme.primary,
                                    contentColor = MaterialTheme.colorScheme.onPrimary
                                ),
                                modifier = Modifier
                                    .weight(1f)
                                    .height(54.dp)
                                    .testTag("redraw_button")
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Casino,
                                    contentDescription = null,
                                    modifier = Modifier.size(20.dp)
                                )
                                Spacer(modifier = Modifier.width(8.dp))
                                Text(
                                    text = stringResource(R.string.action_redraw),
                                    style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold)
                                )
                            }

                            OutlinedButton(
                                onClick = onBackToViewfinder,
                                shape = RoundedCornerShape(16.dp),
                                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                                colors = ButtonDefaults.outlinedButtonColors(
                                    contentColor = MaterialTheme.colorScheme.onSurface
                                ),
                                modifier = Modifier
                                    .height(54.dp)
                                    .testTag("next_photo_button")
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.PhotoCamera,
                                    contentDescription = stringResource(R.string.action_next_photo),
                                    modifier = Modifier.size(20.dp)
                                )
                                Spacer(modifier = Modifier.width(6.dp))
                                Text(
                                    text = stringResource(R.string.action_next_photo),
                                    style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold)
                                )
                            }
                        }
                    }
                }

                is DecisionPhase.Viewfinder -> Unit
            }
        }
    }
}

@Composable
private fun AiErrorBanner(
    uiState: DecisionUiState,
    onRetryAiDetection: () -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier
) {
    val message = uiState.aiErrorMessage
    if (message.isNullOrBlank() || uiState.phase !is DecisionPhase.ReadyToDraw) return
    Surface(
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.errorContainer.copy(alpha = 0.95f),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.error.copy(alpha = 0.7f)),
        shadowElevation = 6.dp,
        modifier = modifier
            .widthIn(max = 560.dp)
            .fillMaxWidth()
            .testTag("ai_error_banner")
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 12.dp, top = 4.dp, bottom = 4.dp, end = 2.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = message,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onError,
                modifier = Modifier.weight(1f)
            )
            TextButton(
                onClick = onRetryAiDetection,
                modifier = Modifier.testTag("retry_ai_button")
            ) {
                Text(
                    text = stringResource(R.string.action_retry_ai),
                    color = MaterialTheme.colorScheme.primary,
                    fontWeight = FontWeight.Bold
                )
            }
            IconButton(
                onClick = onDismiss,
                modifier = Modifier
                    .size(36.dp)
                    .testTag("dismiss_ai_error_button")
            ) {
                Icon(
                    imageVector = Icons.Rounded.Close,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onError,
                    modifier = Modifier.size(18.dp)
                )
            }
        }
    }
}
