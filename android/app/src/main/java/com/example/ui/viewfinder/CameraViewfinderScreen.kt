package com.example.ui.viewfinder

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.content.pm.PackageManager
import android.util.Log
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Cameraswitch
import androidx.compose.material.icons.rounded.FlashOff
import androidx.compose.material.icons.rounded.FlashOn
import androidx.compose.material.icons.rounded.PhotoCamera
import androidx.compose.material.icons.rounded.PhotoLibrary
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.core.app.ActivityCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.example.R
import com.example.model.DecisionUiState
import com.example.model.ScenarioPreset
import com.example.ui.components.ScenarioRibbon
import com.example.util.BitmapLoader
import java.util.concurrent.Executors

private const val TAG = "CameraViewfinder"

@Composable
fun CameraViewfinderScreen(
    uiState: DecisionUiState,
    onSelectScenario: (ScenarioPreset) -> Unit,
    onToggleFlash: () -> Unit,
    onToggleCameraLens: () -> Unit,
    onPhotoCaptured: (android.graphics.Bitmap) -> Unit,
    onCapturingChange: (Boolean) -> Unit,
    onGalleryImagePicked: (android.net.Uri) -> Unit,
    onDismissError: () -> Unit,
    hasAutoRequestedPermission: Boolean = false,
    onAutoRequestedPermission: () -> Unit = {}
) {
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current

    var hasCameraPermission by remember {
        mutableStateOf(
            ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
                PackageManager.PERMISSION_GRANTED
        )
    }
    var cameraBindFailed by remember { mutableStateOf(false) }
    // After a denial with no rationale the system dialog will not show again,
    // so the grant button has to send the user to the app's settings page.
    var permissionBlocked by remember { mutableStateOf(false) }
    // The lens CameraX actually bound. It can differ from uiState.isFrontCamera on
    // devices with a single camera, and mirroring/flash must follow the real lens.
    var boundIsFront by remember { mutableStateOf(false) }
    var canSwitchLens by remember { mutableStateOf(false) }

    val cameraPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { granted ->
        hasCameraPermission = granted
        if (granted) {
            cameraBindFailed = false
            permissionBlocked = false
        } else {
            val activity = context.findActivity()
            permissionBlocked = activity != null &&
                !ActivityCompat.shouldShowRequestPermissionRationale(activity, Manifest.permission.CAMERA)
        }
    }

    val requestOrOpenSettings: () -> Unit = {
        if (permissionBlocked) {
            context.startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", context.packageName, null)
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } else {
            cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    // Ask once per app session on first entry. The flag lives in the ViewModel so that
    // coming back from the canvas does not pop the system dialog again.
    LaunchedEffect(Unit) {
        if (!hasCameraPermission && !hasAutoRequestedPermission) {
            onAutoRequestedPermission()
            cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    val photoPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia()
    ) { uri ->
        if (uri != null) {
            onGalleryImagePicked(uri)
        }
    }

    val openPhotoPicker = {
        photoPickerLauncher.launch(
            PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
        )
    }

    val lifecycleOwner = LocalLifecycleOwner.current

    // Pick up a permission granted in system settings when the user comes back.
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                val granted = ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
                    PackageManager.PERMISSION_GRANTED
                if (granted && !hasCameraPermission) {
                    hasCameraPermission = true
                    cameraBindFailed = false
                    permissionBlocked = false
                }
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    val captureExecutor = remember { Executors.newSingleThreadExecutor() }

    DisposableEffect(Unit) {
        onDispose { captureExecutor.shutdown() }
    }

    val previewView = remember {
        PreviewView(context).apply {
            scaleType = PreviewView.ScaleType.FILL_CENTER
            implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        }
    }

    val imageCapture = remember {
        ImageCapture.Builder()
            .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
            .build()
    }

    val cameraReady = hasCameraPermission && !cameraBindFailed

    LaunchedEffect(cameraReady, uiState.isFrontCamera, uiState.isFlashEnabled) {
        if (!cameraReady) return@LaunchedEffect
        val cameraProviderFuture = ProcessCameraProvider.getInstance(context)
        cameraProviderFuture.addListener(
            {
                try {
                    val cameraProvider = cameraProviderFuture.get()
                    val preview = Preview.Builder().build().also {
                        it.surfaceProvider = previewView.surfaceProvider
                    }
                    val preferredSelector = if (uiState.isFrontCamera) {
                        CameraSelector.DEFAULT_FRONT_CAMERA
                    } else {
                        CameraSelector.DEFAULT_BACK_CAMERA
                    }
                    val selector = when {
                        cameraProvider.hasCamera(preferredSelector) -> preferredSelector
                        cameraProvider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA) ->
                            CameraSelector.DEFAULT_BACK_CAMERA
                        cameraProvider.hasCamera(CameraSelector.DEFAULT_FRONT_CAMERA) ->
                            CameraSelector.DEFAULT_FRONT_CAMERA
                        else -> {
                            cameraBindFailed = true
                            return@addListener
                        }
                    }
                    val isFront = selector == CameraSelector.DEFAULT_FRONT_CAMERA
                    boundIsFront = isFront
                    canSwitchLens = cameraProvider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA) &&
                        cameraProvider.hasCamera(CameraSelector.DEFAULT_FRONT_CAMERA)
                    imageCapture.flashMode = if (uiState.isFlashEnabled && !isFront) {
                        ImageCapture.FLASH_MODE_ON
                    } else {
                        ImageCapture.FLASH_MODE_OFF
                    }

                    cameraProvider.unbindAll()
                    cameraProvider.bindToLifecycle(
                        lifecycleOwner,
                        selector,
                        preview,
                        imageCapture
                    )
                } catch (e: Exception) {
                    Log.e(TAG, "CameraX binding failed", e)
                    cameraBindFailed = true
                }
            },
            ContextCompat.getMainExecutor(context)
        )
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
    ) {
        // 1. Live camera preview OR dark viewfinder backdrop (no separate home page)
        if (cameraReady) {
            AndroidView(
                factory = { previewView },
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.radialGradient(
                            colors = listOf(
                                MaterialTheme.colorScheme.surfaceContainer,
                                MaterialTheme.colorScheme.background
                            )
                        )
                    )
            )
        }

        // 2. Top & bottom atmospheric dark vignette gradients
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(150.dp)
                .align(Alignment.TopCenter)
                .background(
                    Brush.verticalGradient(
                        listOf(
                            Color.Black.copy(alpha = 0.78f),
                            Color.Transparent
                        )
                    )
                )
        )
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(270.dp)
                .align(Alignment.BottomCenter)
                .background(
                    Brush.verticalGradient(
                        listOf(
                            Color.Transparent,
                            Color.Black.copy(alpha = 0.88f),
                            Color.Black.copy(alpha = 0.96f)
                        )
                    )
                )
        )

        // 3. Tactical neon viewfinder frame reticle
        ViewfinderReticleOverlay(
            modifier = Modifier
                .fillMaxSize()
                .padding(top = 104.dp, bottom = 230.dp, start = 24.dp, end = 24.dp)
        )

        // Inline permission / camera-unavailable card directly inside viewfinder frame
        if (!cameraReady) {
            Surface(
                shape = RoundedCornerShape(22.dp),
                color = MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.92f),
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                modifier = Modifier
                    .align(Alignment.Center)
                    .padding(horizontal = 32.dp)
                    .widthIn(max = 380.dp)
            ) {
                Column(
                    modifier = Modifier.padding(20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.PhotoCamera,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.secondary,
                        modifier = Modifier.size(34.dp)
                    )
                    Text(
                        text = if (cameraBindFailed) {
                            stringResource(R.string.camera_unavailable_hint)
                        } else {
                            stringResource(R.string.permission_inline_title)
                        },
                        style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                        color = MaterialTheme.colorScheme.onSurface,
                        textAlign = TextAlign.Center
                    )
                    if (!cameraBindFailed) {
                        Text(
                            text = stringResource(R.string.permission_inline_body),
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            textAlign = TextAlign.Center
                        )
                        Button(
                            onClick = requestOrOpenSettings,
                            shape = RoundedCornerShape(14.dp),
                            colors = ButtonDefaults.buttonColors(
                                containerColor = MaterialTheme.colorScheme.primary,
                                contentColor = MaterialTheme.colorScheme.onPrimary
                            ),
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(48.dp)
                                .testTag("grant_camera_button")
                        ) {
                            Text(
                                text = stringResource(
                                    if (permissionBlocked) R.string.action_open_camera_settings
                                    else R.string.action_grant_camera
                                ),
                                fontWeight = FontWeight.Bold
                            )
                        }
                    }
                    OutlinedButton(
                        onClick = openPhotoPicker,
                        shape = RoundedCornerShape(14.dp),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.secondary),
                        colors = ButtonDefaults.outlinedButtonColors(
                            contentColor = MaterialTheme.colorScheme.secondary
                        ),
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(48.dp)
                            .testTag("fallback_gallery_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.PhotoLibrary,
                            contentDescription = null,
                            modifier = Modifier.size(18.dp)
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text(
                            text = stringResource(R.string.action_pick_from_album),
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                }
            }
        }

        // 4. Top HUD header
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.TopCenter)
                .statusBarsPadding()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            ViewfinderBrandBadge(hudCode = uiState.selectedScenario.hudCode)

            if (cameraReady && !boundIsFront) {
                Surface(
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.78f),
                    border = BorderStroke(
                        1.dp,
                        if (uiState.isFlashEnabled) MaterialTheme.colorScheme.primary
                        else MaterialTheme.colorScheme.outline
                    )
                ) {
                    IconButton(
                        onClick = onToggleFlash,
                        modifier = Modifier
                            .size(48.dp)
                            .testTag("flash_toggle_button")
                    ) {
                        Icon(
                            imageVector = if (uiState.isFlashEnabled) Icons.Rounded.FlashOn
                            else Icons.Rounded.FlashOff,
                            contentDescription = stringResource(R.string.action_toggle_flash),
                            tint = if (uiState.isFlashEnabled) MaterialTheme.colorScheme.primary
                            else MaterialTheme.colorScheme.onSurface
                        )
                    }
                }
            }
        }

        // 5. Bottom interactive HUD dock (always unified)
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(bottom = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Surface(
                shape = RoundedCornerShape(100.dp),
                color = MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.75f),
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline.copy(alpha = 0.6f)),
                modifier = Modifier.padding(horizontal = 20.dp)
            ) {
                Text(
                    text = stringResource(uiState.selectedScenario.hintRes),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.padding(horizontal = 14.dp, vertical = 6.dp)
                )
            }

            Spacer(modifier = Modifier.height(12.dp))

            ScenarioRibbon(
                selectedScenario = uiState.selectedScenario,
                onSelectScenario = onSelectScenario,
                modifier = Modifier.fillMaxWidth()
            )

            Spacer(modifier = Modifier.height(18.dp))

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .widthIn(max = 460.dp)
                    .padding(horizontal = 32.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Surface(
                    onClick = openPhotoPicker,
                    shape = RoundedCornerShape(18.dp),
                    color = MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.88f),
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                    modifier = Modifier
                        .size(56.dp)
                        .testTag("gallery_picker_button")
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = Icons.Rounded.PhotoLibrary,
                            contentDescription = stringResource(R.string.action_gallery),
                            tint = MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.size(26.dp)
                        )
                    }
                }

                NeonShutterButton(
                    enabled = cameraReady,
                    isCapturing = uiState.isCapturingPhoto,
                    onClick = {
                        if (!cameraReady || uiState.isCapturingPhoto) return@NeonShutterButton
                        onCapturingChange(true)
                        imageCapture.takePicture(
                            captureExecutor,
                            object : ImageCapture.OnImageCapturedCallback() {
                                override fun onCaptureSuccess(image: ImageProxy) {
                                    val bitmap = BitmapLoader.fromImageProxy(
                                        imageProxy = image,
                                        mirrorHorizontal = boundIsFront
                                    )
                                    image.close()
                                    ContextCompat.getMainExecutor(context).execute {
                                        if (bitmap != null) {
                                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                            onPhotoCaptured(bitmap)
                                        } else {
                                            onCapturingChange(false)
                                        }
                                    }
                                }

                                override fun onError(exception: ImageCaptureException) {
                                    Log.e(TAG, "Photo capture failed", exception)
                                    ContextCompat.getMainExecutor(context).execute {
                                        onCapturingChange(false)
                                    }
                                }
                            }
                        )
                    }
                )

                Surface(
                    onClick = { if (cameraReady && canSwitchLens) onToggleCameraLens() },
                    enabled = cameraReady && canSwitchLens,
                    shape = RoundedCornerShape(18.dp),
                    color = MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.88f),
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                    modifier = Modifier
                        .size(56.dp)
                        .testTag("switch_camera_button")
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = Icons.Rounded.Cameraswitch,
                            contentDescription = stringResource(R.string.action_switch_camera),
                            tint = if (cameraReady && canSwitchLens) MaterialTheme.colorScheme.onSurface
                            else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.45f),
                            modifier = Modifier.size(26.dp)
                        )
                    }
                }
            }
        }

        if (!uiState.aiErrorMessage.isNullOrBlank()) {
            Surface(
                onClick = onDismissError,
                shape = RoundedCornerShape(14.dp),
                color = MaterialTheme.colorScheme.errorContainer.copy(alpha = 0.94f),
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.error),
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(top = 64.dp, start = 16.dp, end = 16.dp)
            ) {
                Text(
                    text = uiState.aiErrorMessage,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onError,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)
                )
            }
        }
    }
}

@Composable
private fun ViewfinderBrandBadge(hudCode: String) {
    val infiniteTransition = rememberInfiniteTransition(label = "liveDot")
    val dotAlpha by infiniteTransition.animateFloat(
        initialValue = 1f,
        targetValue = 0.25f,
        animationSpec = infiniteRepeatable(
            animation = tween(900, easing = LinearEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "dotAlpha"
    )

    Surface(
        shape = RoundedCornerShape(100.dp),
        color = MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.84f),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline)
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .clip(CircleShape)
                    .background(MaterialTheme.colorScheme.primary.copy(alpha = dotAlpha))
            )
            Spacer(modifier = Modifier.width(8.dp))
            Text(
                text = stringResource(R.string.app_name),
                style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                color = MaterialTheme.colorScheme.onSurface
            )
            Spacer(modifier = Modifier.width(8.dp))
            Text(
                text = "// $hudCode",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.secondary
            )
        }
    }
}

@Composable
private fun NeonShutterButton(
    enabled: Boolean,
    isCapturing: Boolean,
    onClick: () -> Unit
) {
    val primaryColor = if (enabled) {
        MaterialTheme.colorScheme.primary
    } else {
        MaterialTheme.colorScheme.outline
    }
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(80.dp)
            .clip(CircleShape)
            .border(width = 3.dp, color = primaryColor, shape = CircleShape)
            .clickable(
                enabled = enabled && !isCapturing,
                role = Role.Button,
                onClickLabel = stringResource(R.string.action_capture),
                onClick = onClick
            )
            .testTag("shutter_button")
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(62.dp)
                .clip(CircleShape)
                .background(primaryColor)
        ) {
            if (isCapturing) {
                CircularProgressIndicator(
                    color = MaterialTheme.colorScheme.onPrimary,
                    strokeWidth = 3.dp,
                    modifier = Modifier.size(26.dp)
                )
            } else {
                Icon(
                    imageVector = Icons.Rounded.PhotoCamera,
                    contentDescription = stringResource(R.string.action_capture),
                    tint = if (enabled) MaterialTheme.colorScheme.onPrimary
                    else MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(28.dp)
                )
            }
        }
    }
}

@Composable
private fun ViewfinderReticleOverlay(modifier: Modifier = Modifier) {
    val primary = MaterialTheme.colorScheme.primary
    val cyan = MaterialTheme.colorScheme.secondary

    Canvas(modifier = modifier) {
        val cornerLen = 30.dp.toPx()
        val strokeWidth = 3.dp.toPx()
        val w = size.width
        val h = size.height

        drawLine(primary, Offset(0f, 0f), Offset(cornerLen, 0f), strokeWidth, StrokeCap.Round)
        drawLine(primary, Offset(0f, 0f), Offset(0f, cornerLen), strokeWidth, StrokeCap.Round)

        drawLine(primary, Offset(w, 0f), Offset(w - cornerLen, 0f), strokeWidth, StrokeCap.Round)
        drawLine(primary, Offset(w, 0f), Offset(w, cornerLen), strokeWidth, StrokeCap.Round)

        drawLine(primary, Offset(0f, h), Offset(cornerLen, h), strokeWidth, StrokeCap.Round)
        drawLine(primary, Offset(0f, h), Offset(0f, h - cornerLen), strokeWidth, StrokeCap.Round)

        drawLine(primary, Offset(w, h), Offset(w - cornerLen, h), strokeWidth, StrokeCap.Round)
        drawLine(primary, Offset(w, h), Offset(w, h - cornerLen), strokeWidth, StrokeCap.Round)

        val cx = w / 2f
        val cy = h / 2f
        val crossSize = 10.dp.toPx()
        val crossStroke = 1.5.dp.toPx()
        drawLine(
            cyan.copy(alpha = 0.5f),
            Offset(cx - crossSize, cy),
            Offset(cx + crossSize, cy),
            crossStroke
        )
        drawLine(
            cyan.copy(alpha = 0.5f),
            Offset(cx, cy - crossSize),
            Offset(cx, cy + crossSize),
            crossStroke
        )
    }
}

private fun Context.findActivity(): Activity? {
    var current: Context? = this
    while (current is ContextWrapper) {
        if (current is Activity) return current
        current = current.baseContext
    }
    return null
}
