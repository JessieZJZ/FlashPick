package com.example.ui.canvas

import android.graphics.Bitmap
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.model.CandidateOption
import com.example.model.DecisionPhase
import com.example.model.NormalizedBox
import com.example.model.ResizeHandle
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private sealed interface ActiveDragMode {
    data class Move(val candidateId: String) : ActiveDragMode
    data class Resize(val candidateId: String, val handle: ResizeHandle) : ActiveDragMode
    data object EmptySpace : ActiveDragMode
}

private data class AdaptiveFrameMetrics(
    val bracketStrokePx: Float,
    val hairlineStrokePx: Float,
    val glowStrokePx: Float,
    val bracketLengthPx: Float,
    val cornerRadiusPx: Float,
    val outwardPadPx: Float
)

private fun computeFitRect(
    containerWidth: Float,
    containerHeight: Float,
    imageWidth: Float,
    imageHeight: Float
): Rect {
    if (containerWidth <= 0f || containerHeight <= 0f || imageWidth <= 0f || imageHeight <= 0f) {
        return Rect.Zero
    }
    val scale = min(containerWidth / imageWidth, containerHeight / imageHeight)
    val fittedW = imageWidth * scale
    val fittedH = imageHeight * scale
    val left = (containerWidth - fittedW) * 0.5f
    val top = (containerHeight - fittedH) * 0.5f
    return Rect(left = left, top = top, right = left + fittedW, bottom = top + fittedH)
}

private fun lerpFloat(start: Float, stop: Float, fraction: Float): Float {
    val t = fraction.coerceIn(0f, 1f)
    return start + (stop - start) * t
}

private fun DrawScope.computeAdaptiveMetrics(
    rect: Rect,
    emphasis: Boolean
): AdaptiveFrameMetrics {
    val minSideDp = min(rect.width, rect.height) / density
    // Smoothly scale stroke thickness from ultra-crisp thin lines on tiny objects (< 48dp)
    // to bold neon strokes on large objects (>= 110dp) so small items are never covered.
    val sizeFactor = ((minSideDp - 22f) / 88f).coerceIn(0f, 1f)

    val bracketStrokeDp = if (emphasis) {
        lerpFloat(1.35f, 3.2f, sizeFactor)
    } else {
        lerpFloat(1.1f, 2.2f, sizeFactor)
    }
    val hairlineStrokeDp = if (emphasis) {
        lerpFloat(0.75f, 1.35f, sizeFactor)
    } else {
        lerpFloat(0.65f, 1.0f, sizeFactor)
    }
    val glowStrokeDp = lerpFloat(1.8f, 4.2f, sizeFactor)
    val maxBracketPx = min(rect.width, rect.height) * if (minSideDp < 44f) 0.28f else 0.36f
    val targetBracketPx = lerpFloat(6f, 22f, sizeFactor).dp.toPx()
    val cornerRadiusDp = lerpFloat(4f, 10f, sizeFactor)
    // For tiny highlighted objects, push the frame slightly outward so the object itself stays 100% clear
    val outwardPadDp = if (emphasis) lerpFloat(3.5f, 1.0f, sizeFactor) else 0f

    return AdaptiveFrameMetrics(
        bracketStrokePx = bracketStrokeDp.dp.toPx(),
        hairlineStrokePx = hairlineStrokeDp.dp.toPx(),
        glowStrokePx = glowStrokeDp.dp.toPx(),
        bracketLengthPx = min(targetBracketPx, maxBracketPx.coerceAtLeast(3.dp.toPx())),
        cornerRadiusPx = cornerRadiusDp.dp.toPx(),
        outwardPadPx = outwardPadDp.dp.toPx()
    )
}

private fun Rect.expandClamped(pad: Float, bounds: Rect): Rect {
    if (pad <= 0f) return this
    return Rect(
        left = (left - pad).coerceAtLeast(bounds.left),
        top = (top - pad).coerceAtLeast(bounds.top),
        right = (right + pad).coerceAtMost(bounds.right),
        bottom = (bottom + pad).coerceAtMost(bounds.bottom)
    )
}

private fun hitTestResizeHandle(
    touch: Offset,
    focusedRect: Rect,
    hitRadiusPx: Float,
    minSideForEdgeHandlesPx: Float
): ResizeHandle? {
    val handles = mutableListOf(
        ResizeHandle.TOP_LEFT to Offset(focusedRect.left, focusedRect.top),
        ResizeHandle.TOP_RIGHT to Offset(focusedRect.right, focusedRect.top),
        ResizeHandle.BOTTOM_RIGHT to Offset(focusedRect.right, focusedRect.bottom),
        ResizeHandle.BOTTOM_LEFT to Offset(focusedRect.left, focusedRect.bottom)
    )
    if (focusedRect.width >= minSideForEdgeHandlesPx) {
        handles.add(ResizeHandle.TOP to Offset(focusedRect.center.x, focusedRect.top))
        handles.add(ResizeHandle.BOTTOM to Offset(focusedRect.center.x, focusedRect.bottom))
    }
    if (focusedRect.height >= minSideForEdgeHandlesPx) {
        handles.add(ResizeHandle.LEFT to Offset(focusedRect.left, focusedRect.center.y))
        handles.add(ResizeHandle.RIGHT to Offset(focusedRect.right, focusedRect.center.y))
    }
    return handles
        .map { (handle, pos) -> handle to hypot(touch.x - pos.x, touch.y - pos.y) }
        .filter { (_, dist) -> dist <= hitRadiusPx }
        .minByOrNull { (_, dist) -> dist }
        ?.first
}

private fun hitTestCandidateBox(
    touch: Offset,
    candidates: List<CandidateOption>,
    focusedCandidateId: String?,
    imageRect: Rect,
    minTouchSlopPx: Float
): CandidateOption? {
    val matches = candidates.mapNotNull { option ->
        val rect = mapBoxToScreen(option.box, imageRect)
        // Give tiny boxes a slight outward touch slop so small objects are still easy to grab
        val extraX = ((minTouchSlopPx - rect.width) * 0.5f).coerceAtLeast(4f)
        val extraY = ((minTouchSlopPx - rect.height) * 0.5f).coerceAtLeast(4f)
        val hitRect = Rect(
            left = rect.left - extraX,
            top = rect.top - extraY,
            right = rect.right + extraX,
            bottom = rect.bottom + extraY
        )
        if (hitRect.contains(touch)) option to rect else null
    }
    if (matches.isEmpty()) return null
    // Prefer currently focused box if overlapping; otherwise prefer smallest box (so nested small items win)
    matches.firstOrNull { it.first.id == focusedCandidateId }?.let { return it.first }
    return matches.minByOrNull { (_, rect) -> rect.width * rect.height }?.first
}

@Composable
fun InteractiveDecisionCanvas(
    bitmap: Bitmap,
    candidates: List<CandidateOption>,
    focusedCandidateId: String?,
    phase: DecisionPhase,
    onFocusCandidate: (String) -> Unit,
    onClearFocus: () -> Unit,
    onAddManualCandidate: (nx: Float, ny: Float) -> Unit,
    onMoveCandidate: (id: String, deltaNx: Float, deltaNy: Float) -> Unit,
    onResizeCandidate: (id: String, handle: ResizeHandle, deltaNx: Float, deltaNy: Float) -> Unit,
    onRequestRename: (CandidateOption) -> Unit,
    onRemoveCandidate: (String) -> Unit,
    onReturnToEditFromLocked: (focusId: String?) -> Unit,
    modifier: Modifier = Modifier
) {
    val imageBitmap = remember(bitmap) { bitmap.asImageBitmap() }
    val density = LocalDensity.current

    val primaryNeon = MaterialTheme.colorScheme.primary
    val secondaryCyan = MaterialTheme.colorScheme.secondary
    val tertiaryMagenta = MaterialTheme.colorScheme.tertiary

    val tagWidths = remember { mutableStateMapOf<String, Int>() }
    val compactTagWidths = remember { mutableStateMapOf<String, Int>() }

    val infiniteTransition = rememberInfiniteTransition(label = "canvasEffects")
    val scanProgress by infiniteTransition.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 1750, easing = LinearEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "scanLine"
    )
    val pulseProgress by infiniteTransition.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 1200, easing = FastOutSlowInEasing),
            repeatMode = RepeatMode.Restart
        ),
        label = "lockPulse"
    )

    BoxWithConstraints(
        modifier = modifier,
        contentAlignment = Alignment.Center
    ) {
        val containerWidthPx = with(density) { maxWidth.toPx() }
        val containerHeightPx = with(density) { maxHeight.toPx() }

        val imageRect = remember(containerWidthPx, containerHeightPx, bitmap.width, bitmap.height) {
            computeFitRect(
                containerWidth = containerWidthPx,
                containerHeight = containerHeightPx,
                imageWidth = bitmap.width.toFloat(),
                imageHeight = bitmap.height.toFloat()
            )
        }

        // Latest references for interruption-free continuous drag/resize gestures
        val latestCandidates by rememberUpdatedState(candidates)
        val latestFocusedId by rememberUpdatedState(focusedCandidateId)
        val latestPhase by rememberUpdatedState(phase)
        val latestImageRect by rememberUpdatedState(imageRect)
        val handleHitRadiusPx = with(density) { 22.dp.toPx() }
        val minBoxTouchPx = with(density) { 36.dp.toPx() }
        val edgeHandleMinSpanPx = with(density) { 36.dp.toPx() }

        // Render focused candidate last so it sits visually on top of overlapping neighbors
        val orderedCandidates = remember(candidates, focusedCandidateId) {
            if (focusedCandidateId == null) {
                candidates
            } else {
                val focused = candidates.filter { it.id == focusedCandidateId }
                val others = candidates.filterNot { it.id == focusedCandidateId }
                others + focused
            }
        }

        Box(modifier = Modifier.fillMaxSize()) {
            // 1. Captured or uploaded photo
            Image(
                bitmap = imageBitmap,
                contentDescription = stringResource(R.string.app_name),
                contentScale = ContentScale.Fit,
                modifier = Modifier.fillMaxSize()
            )

            // 2. Unified Pointer Gesture Layer + Vector Neon Frame Canvas
            Canvas(
                modifier = Modifier
                    .fillMaxSize()
                    .pointerInput(Unit) {
                        val slop = viewConfiguration.touchSlop
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = true)
                            val currentPhase = latestPhase
                            val rect = latestImageRect
                            if (rect.width <= 0f || rect.height <= 0f) return@awaitEachGesture

                            if (currentPhase is DecisionPhase.LockedResult) {
                                // Tapping anywhere on the locked photo seamlessly returns to editing
                                var moved = false
                                var totalDrag = Offset.Zero
                                while (true) {
                                    val event = awaitPointerEvent()
                                    val change = event.changes.firstOrNull { it.id == down.id } ?: break
                                    if (!change.pressed) break
                                    totalDrag += change.positionChange()
                                    if (totalDrag.getDistance() > slop) moved = true
                                }
                                if (!moved && rect.contains(down.position)) {
                                    val hit = hitTestCandidateBox(
                                        touch = down.position,
                                        candidates = latestCandidates,
                                        focusedCandidateId = null,
                                        imageRect = rect,
                                        minTouchSlopPx = minBoxTouchPx
                                    )
                                    onReturnToEditFromLocked(hit?.id)
                                }
                                return@awaitEachGesture
                            }

                            if (currentPhase !is DecisionPhase.ReadyToDraw) return@awaitEachGesture

                            val currentCandidates = latestCandidates
                            val currentFocusedId = latestFocusedId

                            // Determine gesture target with strict priority:
                            // 1) Focused box's 8 free-resize handles
                            // 2) Any candidate box body (auto-focus + direct drag)
                            // 3) Empty canvas space (unfocus if focused, else add manual box)
                            val focusedOption = currentFocusedId?.let { id ->
                                currentCandidates.firstOrNull { it.id == id }
                            }
                            val hitHandle = focusedOption?.let { opt ->
                                hitTestResizeHandle(
                                    touch = down.position,
                                    focusedRect = mapBoxToScreen(opt.box, rect),
                                    hitRadiusPx = handleHitRadiusPx,
                                    minSideForEdgeHandlesPx = edgeHandleMinSpanPx
                                )
                            }

                            val mode: ActiveDragMode = when {
                                focusedOption != null && hitHandle != null -> {
                                    ActiveDragMode.Resize(focusedOption.id, hitHandle)
                                }
                                else -> {
                                    val hitBox = hitTestCandidateBox(
                                        touch = down.position,
                                        candidates = currentCandidates,
                                        focusedCandidateId = currentFocusedId,
                                        imageRect = rect,
                                        minTouchSlopPx = minBoxTouchPx
                                    )
                                    if (hitBox != null) {
                                        onFocusCandidate(hitBox.id)
                                        ActiveDragMode.Move(hitBox.id)
                                    } else {
                                        ActiveDragMode.EmptySpace
                                    }
                                }
                            }

                            var dragging = false
                            var accumulated = Offset.Zero

                            while (true) {
                                val event = awaitPointerEvent()
                                val change = event.changes.firstOrNull { it.id == down.id } ?: break
                                if (!change.pressed) {
                                    break
                                }
                                val delta = change.positionChange()
                                if (delta != Offset.Zero) {
                                    accumulated += delta
                                    if (!dragging && accumulated.getDistance() > slop) {
                                        dragging = true
                                    }
                                    if (dragging) {
                                        val dnx = delta.x / rect.width
                                        val dny = delta.y / rect.height
                                        when (mode) {
                                            is ActiveDragMode.Move -> {
                                                change.consume()
                                                onMoveCandidate(mode.candidateId, dnx, dny)
                                            }
                                            is ActiveDragMode.Resize -> {
                                                change.consume()
                                                onResizeCandidate(mode.candidateId, mode.handle, dnx, dny)
                                            }
                                            is ActiveDragMode.EmptySpace -> Unit
                                        }
                                    }
                                }
                            }

                            // Handle tap release when finger did not drag
                            if (!dragging && mode is ActiveDragMode.EmptySpace) {
                                if (currentFocusedId != null) {
                                    onClearFocus()
                                } else if (rect.contains(down.position)) {
                                    val nx = ((down.position.x - rect.left) / rect.width).coerceIn(0f, 1f)
                                    val ny = ((down.position.y - rect.top) / rect.height).coerceIn(0f, 1f)
                                    onAddManualCandidate(nx, ny)
                                }
                            }
                        }
                    }
            ) {
                if (imageRect.width <= 0f || imageRect.height <= 0f) return@Canvas

                when (phase) {
                    is DecisionPhase.Scanning -> {
                        drawScanningOverlay(
                            imageRect = imageRect,
                            progress = scanProgress,
                            laserColor = secondaryCyan
                        )
                    }

                    is DecisionPhase.ReadyToDraw -> {
                        orderedCandidates.forEach { option ->
                            val rect = mapBoxToScreen(option.box, imageRect)
                            val isFocused = option.id == focusedCandidateId
                            val metrics = computeAdaptiveMetrics(rect, emphasis = isFocused)
                            val drawRect = if (isFocused) {
                                rect.expandClamped(metrics.outwardPadPx * 0.5f, imageRect)
                            } else {
                                rect
                            }

                            drawAdaptiveCandidateFrame(
                                rect = drawRect,
                                color = if (isFocused) primaryNeon else secondaryCyan,
                                fillAlpha = if (isFocused) 0.08f else 0.05f,
                                metrics = metrics,
                                glow = isFocused
                            )

                            if (isFocused) {
                                drawResizeHandles(
                                    rect = rect,
                                    accentColor = primaryNeon,
                                    minSideForEdgeHandlesPx = edgeHandleMinSpanPx
                                )
                            }
                        }
                    }

                    is DecisionPhase.Drawing -> {
                        drawRect(
                            color = Color.Black.copy(alpha = 0.34f),
                            topLeft = imageRect.topLeft,
                            size = imageRect.size
                        )
                        candidates.forEachIndexed { idx, option ->
                            val rect = mapBoxToScreen(option.box, imageRect)
                            val isActive = idx == phase.activeIndex
                            val metrics = computeAdaptiveMetrics(rect, emphasis = isActive)
                            val drawRect = if (isActive) {
                                rect.expandClamped(metrics.outwardPadPx, imageRect)
                            } else {
                                rect
                            }
                            drawAdaptiveCandidateFrame(
                                rect = drawRect,
                                color = if (isActive) primaryNeon else secondaryCyan.copy(alpha = 0.3f),
                                fillAlpha = if (isActive) 0.10f else 0.02f,
                                metrics = metrics,
                                glow = isActive
                            )
                        }
                    }

                    is DecisionPhase.LockedResult -> {
                        val winner = candidates.firstOrNull { it.id == phase.winnerId }
                        if (winner != null) {
                            val rawWinnerRect = mapBoxToScreen(winner.box, imageRect)
                            val metrics = computeAdaptiveMetrics(rawWinnerRect, emphasis = true)
                            // Expand cutout & frame outward slightly so small objects are 100% unobstructed
                            val displayRect = rawWinnerRect.expandClamped(metrics.outwardPadPx, imageRect)

                            val scrimColor = Color.Black.copy(alpha = 0.64f)
                            if (displayRect.top > imageRect.top) {
                                drawRect(
                                    color = scrimColor,
                                    topLeft = imageRect.topLeft,
                                    size = Size(imageRect.width, displayRect.top - imageRect.top)
                                )
                            }
                            if (displayRect.bottom < imageRect.bottom) {
                                drawRect(
                                    color = scrimColor,
                                    topLeft = Offset(imageRect.left, displayRect.bottom),
                                    size = Size(imageRect.width, imageRect.bottom - displayRect.bottom)
                                )
                            }
                            if (displayRect.left > imageRect.left) {
                                drawRect(
                                    color = scrimColor,
                                    topLeft = Offset(imageRect.left, displayRect.top),
                                    size = Size(displayRect.left - imageRect.left, displayRect.height)
                                )
                            }
                            if (displayRect.right < imageRect.right) {
                                drawRect(
                                    color = scrimColor,
                                    topLeft = Offset(displayRect.right, displayRect.top),
                                    size = Size(imageRect.right - displayRect.right, displayRect.height)
                                )
                            }

                            // Outward pulsing ring strictly outside the display frame
                            val pulseBaseOffset = metrics.bracketStrokePx + 2.dp.toPx()
                            val pulseExpand = pulseBaseOffset + pulseProgress * 14.dp.toPx()
                            val pulseAlpha = (1f - pulseProgress) * 0.8f
                            drawRoundRect(
                                color = tertiaryMagenta.copy(alpha = pulseAlpha),
                                topLeft = Offset(
                                    displayRect.left - pulseExpand,
                                    displayRect.top - pulseExpand
                                ),
                                size = Size(
                                    displayRect.width + pulseExpand * 2f,
                                    displayRect.height + pulseExpand * 2f
                                ),
                                cornerRadius = CornerRadius(
                                    metrics.cornerRadiusPx + 4.dp.toPx(),
                                    metrics.cornerRadiusPx + 4.dp.toPx()
                                ),
                                style = Stroke(width = min(2.dp.toPx(), metrics.bracketStrokePx))
                            )

                            drawAdaptiveCandidateFrame(
                                rect = displayRect,
                                color = primaryNeon,
                                fillAlpha = 0.02f,
                                metrics = metrics,
                                glow = true
                            )
                        }
                    }

                    is DecisionPhase.Viewfinder -> Unit
                }
            }

            // 3. Interactive Tag Chips Layer (Edit name on text tap, remove ONLY on '×' tap)
            if (imageRect.width > 0f && imageRect.height > 0f) {
                when (phase) {
                    is DecisionPhase.ReadyToDraw -> {
                        val placements = layoutCandidateTags(
                            candidates = candidates,
                            focusedCandidateId = focusedCandidateId,
                            imageRect = imageRect,
                            containerWidthPx = containerWidthPx,
                            containerHeightPx = containerHeightPx,
                            fullWidths = tagWidths,
                            compactWidths = compactTagWidths,
                            defaultFullWidthPx = with(density) { 128.dp.toPx() },
                            defaultCompactWidthPx = with(density) { 34.dp.toPx() },
                            tagHeightPx = with(density) { 30.dp.toPx() },
                            marginPx = with(density) { 6.dp.toPx() },
                            gapPx = with(density) { 6.dp.toPx() },
                            insetPx = with(density) { 3.dp.toPx() }
                        )

                        orderedCandidates.forEach { option ->
                            val isFocused = option.id == focusedCandidateId
                            val placement = placements[option.id] ?: return@forEach
                            val tagX = placement.x
                            val tagY = placement.y

                            val accent = if (isFocused) primaryNeon else secondaryCyan
                            val bgColor = if (isFocused) Color(0xF5111827) else Color(0xE00B101B)

                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = bgColor,
                                shadowElevation = if (isFocused) 6.dp else 0.dp,
                                border = BorderStroke(
                                    width = if (isFocused) 1.5.dp else 1.dp,
                                    color = accent.copy(alpha = if (isFocused) 1f else 0.85f)
                                ),
                                modifier = Modifier
                                    .offset { IntOffset(tagX, tagY) }
                                    .onSizeChanged {
                                        if (placement.compact) {
                                            compactTagWidths[option.id] = it.width
                                        } else {
                                            tagWidths[option.id] = it.width
                                        }
                                    }
                            ) {
                                if (placement.compact) {
                                    // Collides with a neighbour: show only the number. Tapping it
                                    // focuses the item, which brings back the full tag.
                                    Text(
                                        text = "#${option.indexNumber}",
                                        style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
                                        color = accent,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(10.dp))
                                            .clickable { onFocusCandidate(option.id) }
                                            .padding(horizontal = 7.dp, vertical = 5.dp)
                                            .testTag("candidate_tag_compact_${option.indexNumber}")
                                    )
                                    return@Surface
                                }
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    modifier = Modifier.padding(start = 7.dp, end = 3.dp, top = 2.dp, bottom = 2.dp)
                                ) {
                                    // Clickable label portion -> opens Rename dialog
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(6.dp))
                                            .clickable {
                                                onFocusCandidate(option.id)
                                                onRequestRename(option)
                                            }
                                            .padding(horizontal = 2.dp, vertical = 3.dp)
                                            .testTag("candidate_tag_label_${option.indexNumber}")
                                    ) {
                                        Text(
                                            text = "#${option.indexNumber}",
                                            style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
                                            color = accent
                                        )
                                        Spacer(modifier = Modifier.width(4.dp))
                                        Text(
                                            text = option.label,
                                            style = MaterialTheme.typography.labelSmall,
                                            color = Color.White,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.widthIn(max = 104.dp)
                                        )
                                        if (isFocused) {
                                            Spacer(modifier = Modifier.width(3.dp))
                                            Icon(
                                                imageVector = Icons.Rounded.Edit,
                                                contentDescription = stringResource(R.string.action_rename_candidate),
                                                tint = accent.copy(alpha = 0.9f),
                                                modifier = Modifier.size(11.dp)
                                            )
                                        }
                                    }

                                    Spacer(modifier = Modifier.width(3.dp))

                                    // Independent '×' delete button
                                    Box(
                                        contentAlignment = Alignment.Center,
                                        modifier = Modifier
                                            .size(24.dp)
                                            .clip(CircleShape)
                                            .background(Color.White.copy(alpha = 0.10f))
                                            .clickable { onRemoveCandidate(option.id) }
                                            .testTag("candidate_tag_delete_${option.indexNumber}")
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.Close,
                                            contentDescription = stringResource(R.string.action_delete_candidate),
                                            tint = Color.White.copy(alpha = 0.9f),
                                            modifier = Modifier.size(13.dp)
                                        )
                                    }
                                }
                            }
                        }
                    }

                    is DecisionPhase.Drawing -> {
                        val active = candidates.getOrNull(phase.activeIndex)
                        if (active != null) {
                            val rect = mapBoxToScreen(active.box, imageRect)
                            val measuredW = tagWidths["drawing"] ?: with(density) { 150.dp.toPx() }.roundToInt()
                            val tagX = rect.left.roundToInt()
                                .coerceIn(10, (containerWidthPx.roundToInt() - measuredW - 10).coerceAtLeast(10))
                            val tagY = (rect.top - with(density) { 32.dp.toPx() }).roundToInt()
                                .coerceAtLeast(10)

                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = primaryNeon,
                                modifier = Modifier
                                    .offset { IntOffset(tagX, tagY) }
                                    .onSizeChanged { tagWidths["drawing"] = it.width }
                            ) {
                                Text(
                                    text = "#${active.indexNumber} ${active.label}",
                                    style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.Bold),
                                    color = MaterialTheme.colorScheme.onPrimary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier
                                        .widthIn(max = 160.dp)
                                        .padding(horizontal = 10.dp, vertical = 4.dp)
                                )
                            }
                        }
                    }

                    is DecisionPhase.LockedResult -> {
                        val winner = candidates.firstOrNull { it.id == phase.winnerId }
                        if (winner != null) {
                            val rect = mapBoxToScreen(winner.box, imageRect)
                            val pillHeightPx = with(density) { 40.dp.toPx() }
                            val measuredW = tagWidths["winner"] ?: with(density) { 186.dp.toPx() }.roundToInt()
                            val placeAbove = (rect.top - pillHeightPx - 18f) >= 8f
                            val pillY = if (placeAbove) {
                                (rect.top - pillHeightPx - 14f).roundToInt()
                            } else {
                                (rect.bottom + 14f).roundToInt()
                                    .coerceAtMost((containerHeightPx - pillHeightPx - 8f).roundToInt().coerceAtLeast(8))
                            }
                            val pillX = (rect.center.x - measuredW * 0.5f).roundToInt()
                                .coerceIn(10, (containerWidthPx.roundToInt() - measuredW - 10).coerceAtLeast(10))

                            Surface(
                                shape = RoundedCornerShape(14.dp),
                                color = primaryNeon,
                                shadowElevation = 10.dp,
                                border = BorderStroke(1.5.dp, Color.White.copy(alpha = 0.85f)),
                                modifier = Modifier
                                    .offset { IntOffset(pillX, pillY) }
                                    .onSizeChanged { tagWidths["winner"] = it.width }
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.AutoAwesome,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.onPrimary,
                                        modifier = Modifier.size(16.dp)
                                    )
                                    Spacer(modifier = Modifier.width(6.dp))
                                    Text(
                                        text = "${stringResource(R.string.status_locked_prefix)} ${winner.label}",
                                        style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold),
                                        color = MaterialTheme.colorScheme.onPrimary,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.widthIn(max = 200.dp)
                                    )
                                }
                            }
                        }
                    }

                    else -> Unit
                }
            }
        }
    }
}

private fun mapBoxToScreen(box: NormalizedBox, imageRect: Rect): Rect {
    return Rect(
        left = imageRect.left + box.left * imageRect.width,
        top = imageRect.top + box.top * imageRect.height,
        right = imageRect.left + box.right * imageRect.width,
        bottom = imageRect.top + box.bottom * imageRect.height
    )
}

private fun DrawScope.drawScanningOverlay(
    imageRect: Rect,
    progress: Float,
    laserColor: Color
) {
    val scanY = imageRect.top + imageRect.height * progress
    val bandHeight = min(84.dp.toPx(), imageRect.height * 0.28f)

    drawRect(
        color = Color.Black.copy(alpha = 0.25f),
        topLeft = imageRect.topLeft,
        size = imageRect.size
    )

    drawRect(
        brush = Brush.verticalGradient(
            colors = listOf(
                Color.Transparent,
                laserColor.copy(alpha = 0.34f),
                Color.Transparent
            ),
            startY = (scanY - bandHeight * 0.5f).coerceAtLeast(imageRect.top),
            endY = (scanY + bandHeight * 0.5f).coerceAtMost(imageRect.bottom)
        ),
        topLeft = Offset(imageRect.left, (scanY - bandHeight * 0.5f).coerceAtLeast(imageRect.top)),
        size = Size(
            imageRect.width,
            bandHeight.coerceAtMost(imageRect.bottom - imageRect.top)
        )
    )

    drawLine(
        color = laserColor,
        start = Offset(imageRect.left, scanY),
        end = Offset(imageRect.right, scanY),
        strokeWidth = 2.5.dp.toPx(),
        cap = StrokeCap.Round
    )
}

private fun DrawScope.drawAdaptiveCandidateFrame(
    rect: Rect,
    color: Color,
    fillAlpha: Float,
    metrics: AdaptiveFrameMetrics,
    glow: Boolean
) {
    val cornerRad = CornerRadius(metrics.cornerRadiusPx, metrics.cornerRadiusPx)

    if (glow) {
        // Place subtle outer glow strictly outside the object bounds so small objects stay clear
        val glowOutset = metrics.glowStrokePx * 0.65f
        drawRoundRect(
            color = color.copy(alpha = 0.24f),
            topLeft = Offset(rect.left - glowOutset, rect.top - glowOutset),
            size = Size(rect.width + glowOutset * 2f, rect.height + glowOutset * 2f),
            cornerRadius = CornerRadius(
                metrics.cornerRadiusPx + glowOutset,
                metrics.cornerRadiusPx + glowOutset
            ),
            style = Stroke(width = metrics.glowStrokePx)
        )
    }

    if (fillAlpha > 0.005f) {
        drawRoundRect(
            color = color.copy(alpha = fillAlpha),
            topLeft = rect.topLeft,
            size = rect.size,
            cornerRadius = cornerRad
        )
    }

    // Crisp continuous perimeter hairline
    drawRoundRect(
        color = color.copy(alpha = if (glow) 0.82f else 0.50f),
        topLeft = rect.topLeft,
        size = rect.size,
        cornerRadius = cornerRad,
        style = Stroke(width = metrics.hairlineStrokePx)
    )

    val l = rect.left
    val t = rect.top
    val r = rect.right
    val b = rect.bottom
    val len = metrics.bracketLengthPx
    val sw = metrics.bracketStrokePx

    // Four tactical corner brackets
    drawLine(color, Offset(l, t), Offset(l + len, t), sw, StrokeCap.Round)
    drawLine(color, Offset(l, t), Offset(l, t + len), sw, StrokeCap.Round)

    drawLine(color, Offset(r, t), Offset(r - len, t), sw, StrokeCap.Round)
    drawLine(color, Offset(r, t), Offset(r, t + len), sw, StrokeCap.Round)

    drawLine(color, Offset(l, b), Offset(l + len, b), sw, StrokeCap.Round)
    drawLine(color, Offset(l, b), Offset(l, b - len), sw, StrokeCap.Round)

    drawLine(color, Offset(r, b), Offset(r - len, b), sw, StrokeCap.Round)
    drawLine(color, Offset(r, b), Offset(r, b - len), sw, StrokeCap.Round)
}

private fun DrawScope.drawResizeHandles(
    rect: Rect,
    accentColor: Color,
    minSideForEdgeHandlesPx: Float
) {
    val minSideDp = min(rect.width, rect.height) / density
    val cornerRadiusPx = if (minSideDp < 44f) 3.8.dp.toPx() else 5.dp.toPx()
    val strokePx = 1.6.dp.toPx()

    val corners = listOf(
        Offset(rect.left, rect.top),
        Offset(rect.right, rect.top),
        Offset(rect.right, rect.bottom),
        Offset(rect.left, rect.bottom)
    )
    corners.forEach { center ->
        drawCircle(color = Color(0xFF090B10), radius = cornerRadiusPx + strokePx * 0.5f, center = center)
        drawCircle(color = Color.White, radius = cornerRadiusPx, center = center)
        drawCircle(color = accentColor, radius = cornerRadiusPx, center = center, style = Stroke(width = strokePx))
    }

    // Independent horizontal & vertical edge midpoint bars for non-keepRatio single-axis resizing
    val barLong = 12.dp.toPx()
    val barShort = 4.dp.toPx()
    if (rect.width >= minSideForEdgeHandlesPx) {
        listOf(rect.top, rect.bottom).forEach { y ->
            val topLeft = Offset(rect.center.x - barLong * 0.5f, y - barShort * 0.5f)
            val barSize = Size(barLong, barShort)
            drawRoundRect(color = Color.White, topLeft = topLeft, size = barSize, cornerRadius = CornerRadius(4f, 4f))
            drawRoundRect(
                color = accentColor,
                topLeft = topLeft,
                size = barSize,
                cornerRadius = CornerRadius(4f, 4f),
                style = Stroke(width = 1.2.dp.toPx())
            )
        }
    }
    if (rect.height >= minSideForEdgeHandlesPx) {
        listOf(rect.left, rect.right).forEach { x ->
            val topLeft = Offset(x - barShort * 0.5f, rect.center.y - barLong * 0.5f)
            val barSize = Size(barShort, barLong)
            drawRoundRect(color = Color.White, topLeft = topLeft, size = barSize, cornerRadius = CornerRadius(4f, 4f))
            drawRoundRect(
                color = accentColor,
                topLeft = topLeft,
                size = barSize,
                cornerRadius = CornerRadius(4f, 4f),
                style = Stroke(width = 1.2.dp.toPx())
            )
        }
    }
}

private data class TagPlacement(val x: Int, val y: Int, val compact: Boolean)

/**
 * Places one tag per candidate without overlap where possible. The focused candidate goes
 * first, then the rest in number order. Each tag tries a full chip above, then below its box;
 * if both collide with tags already placed it falls back to a small "#n" badge (above, below,
 * then inside the box's top-left corner). Only the inside-corner badge may still overlap.
 */
private fun layoutCandidateTags(
    candidates: List<CandidateOption>,
    focusedCandidateId: String?,
    imageRect: Rect,
    containerWidthPx: Float,
    containerHeightPx: Float,
    fullWidths: Map<String, Int>,
    compactWidths: Map<String, Int>,
    defaultFullWidthPx: Float,
    defaultCompactWidthPx: Float,
    tagHeightPx: Float,
    marginPx: Float,
    gapPx: Float,
    insetPx: Float
): Map<String, TagPlacement> {
    val placed = mutableListOf<Rect>()
    val result = HashMap<String, TagPlacement>(candidates.size)
    val priority = candidates.sortedBy { if (it.id == focusedCandidateId) 0 else 1 }

    fun clampX(x: Float, width: Float): Float {
        val maxX = (containerWidthPx - width - marginPx).coerceAtLeast(marginPx)
        return x.coerceIn(marginPx, maxX)
    }

    fun clampY(y: Float): Float {
        val maxY = (containerHeightPx - tagHeightPx - marginPx).coerceAtLeast(marginPx)
        return y.coerceIn(marginPx, maxY)
    }

    fun candidatesFor(box: Rect, width: Float): List<Rect> {
        val x = clampX(box.left, width)
        val above = box.top - tagHeightPx - gapPx
        val below = box.bottom + gapPx
        return buildList {
            if (above >= marginPx) add(Rect(x, above, x + width, above + tagHeightPx))
            if (below + tagHeightPx <= containerHeightPx - marginPx) {
                add(Rect(x, below, x + width, below + tagHeightPx))
            }
        }
    }

    fun Rect.hitsAny(): Boolean = placed.any { it.overlaps(this) }

    // Corners and centre of the box, for the small badge.
    fun badgeSpotsInside(box: Rect, width: Float): List<Rect> {
        val left = box.left + insetPx
        val right = box.right - width - insetPx
        val top = box.top + insetPx
        val bottom = box.bottom - tagHeightPx - insetPx
        val centreX = box.center.x - width / 2f
        val centreY = box.center.y - tagHeightPx / 2f
        return listOf(
            left to top, right to top, left to bottom, right to bottom, centreX to centreY
        ).map { (x, y) ->
            val cx = clampX(x, width)
            val cy = clampY(y)
            Rect(cx, cy, cx + width, cy + tagHeightPx)
        }
    }

    priority.forEach { option ->
        val box = mapBoxToScreen(option.box, imageRect)
        val isFocused = option.id == focusedCandidateId
        val fullW = fullWidths[option.id]?.toFloat() ?: defaultFullWidthPx
        val compactW = compactWidths[option.id]?.toFloat() ?: defaultCompactWidthPx

        fun insideSpot(width: Float): Rect {
            val x = clampX(box.left + insetPx, width)
            val y = clampY(box.top + insetPx)
            return Rect(x, y, x + width, y + tagHeightPx)
        }

        // Inside the box is the last full-size spot, used when the box leaves no room
        // above or below it (for example a box that fills the photo).
        val fullSpots = candidatesFor(box, fullW) + insideSpot(fullW)
        var chosen: Rect? = fullSpots.firstOrNull { !it.hitsAny() }
        var compact = false
        if (chosen == null && isFocused) {
            // The focused tag is placed first, so this only guards odd sizes.
            chosen = fullSpots.first()
        }
        if (chosen == null) {
            compact = true
            val spots = candidatesFor(box, compactW) + badgeSpotsInside(box, compactW)
            // Prefer a free spot; when every spot is taken, the one that covers the least.
            chosen = spots.firstOrNull { !it.hitsAny() }
                ?: spots.minBy { spot -> placed.sumOf { it.overlapArea(spot).toDouble() } }
        }
        placed += chosen
        result[option.id] = TagPlacement(
            x = chosen.left.roundToInt(),
            y = clampY(chosen.top).roundToInt(),
            compact = compact
        )
    }
    return result
}

private fun Rect.overlapArea(other: Rect): Float {
    val w = min(right, other.right) - max(left, other.left)
    val h = min(bottom, other.bottom) - max(top, other.top)
    return if (w > 0f && h > 0f) w * h else 0f
}
