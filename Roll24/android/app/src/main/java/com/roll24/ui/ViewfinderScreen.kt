package com.roll24.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.view.PreviewView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FlashAuto
import androidx.compose.material.icons.filled.FlashOff
import androidx.compose.material.icons.filled.FlashOn
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.roll24.camera.FlashSetting
import com.roll24.camera.RollViewModel
import com.roll24.data.FilmStock
import com.roll24.data.ROLL_CAPACITY
import com.roll24.data.RollStatus
import com.roll24.data.RollWithExposures
import java.util.Locale

@Composable
fun ViewfinderScreen(model: RollViewModel, rolls: List<RollWithExposures>) {
    val active = rolls.firstOrNull { it.roll.status != RollStatus.DEVELOPED }
    var showLoad by remember { mutableStateOf(false) }
    var showRewind by remember { mutableStateOf(false) }

    Column(
        Modifier.fillMaxSize().padding(horizontal = 18.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        TopBar(model, active, onRewind = { showRewind = true })
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
            Box(
                Modifier
                    .aspectRatio(3f / 4f)
                    .clip(RoundedCornerShape(18.dp))
                    .background(Color.Black)
                    .border(3.dp, Color(0xFF383838), RoundedCornerShape(18.dp)),
                contentAlignment = Alignment.Center,
            ) {
                CameraWindow(model)
                if (active == null) EmptyChamber(onLoad = { showLoad = true })
                // Shutter blackout while the frame is being exposed.
                if (model.isCapturing) Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.9f)))
            }
        }
        BottomBar(model, active)
    }

    if (showLoad) LoadRollSheet(model, onDismiss = { showLoad = false })

    if (showRewind && active != null) {
        AlertDialog(
            onDismissRequest = { showRewind = false },
            title = { Text("Rewind & Save Unfinished Roll?") },
            text = {
                Text(
                    if (active.exposures.isEmpty()) "No frames have been shot, so the film will just be unloaded."
                    else "The frames shot so far will be developed and saved to the Archive. You can't add more to this roll.",
                )
            },
            confirmButton = {
                TextButton(onClick = { showRewind = false; model.rewind(active) }) { Text("Rewind & Save") }
            },
            dismissButton = { TextButton(onClick = { showRewind = false }) { Text("Keep Shooting") } },
        )
    }

    model.errorMessage?.let { message ->
        AlertDialog(
            onDismissRequest = { model.errorMessage = null },
            title = { Text("Camera") },
            text = { Text(message) },
            confirmButton = { TextButton(onClick = { model.errorMessage = null }) { Text("OK") } },
        )
    }
}

@Composable
private fun TopBar(model: RollViewModel, active: RollWithExposures?, onRewind: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        CanisterBadge(active?.roll?.stock)
        Spacer(Modifier.weight(1f))
        val flash = model.flash
        IconButton(onClick = { model.flash = flash.next }) {
            Icon(
                when (flash) {
                    FlashSetting.OFF -> Icons.Filled.FlashOff
                    FlashSetting.AUTO -> Icons.Filled.FlashAuto
                    FlashSetting.ON -> Icons.Filled.FlashOn
                },
                contentDescription = "Flash ${flash.name}",
                tint = if (flash == FlashSetting.OFF) Color.Gray else Color.Yellow,
            )
        }
        if (active != null) {
            Box {
                IconButton(onClick = { menu = true }, enabled = model.canRewind()) {
                    Icon(Icons.Filled.MoreVert, contentDescription = "Roll options")
                }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    DropdownMenuItem(
                        text = { Text("Rewind & Save Unfinished Roll") },
                        onClick = { menu = false; onRewind() },
                    )
                }
            }
        }
    }
}

@Composable
private fun CanisterBadge(stock: FilmStock?) {
    Row(
        Modifier
            .height(42.dp)
            .clip(RoundedCornerShape(9.dp))
            .background(stock?.let { Color(it.secondary).copy(alpha = 0.55f) } ?: Color(0xFF1A1A1A))
            .border(1.5.dp, Color(0xFF4D4D4D), RoundedCornerShape(9.dp))
            .padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(Modifier.size(8.dp, 28.dp).background(stock?.let { Color(it.accent) } ?: Color.DarkGray))
        Text(
            stock?.let { "${it.badgeLabel} • 25MM • LOCKED" } ?: "EMPTY",
            color = if (stock == null) Color.Gray else Color.White,
            fontSize = 11.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace, maxLines = 1,
        )
        if (stock != null) Icon(Icons.Filled.Lock, null, Modifier.size(12.dp), tint = Color.Gray)
    }
}

@Composable
private fun CameraWindow(model: RollViewModel) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    var granted by remember {
        mutableStateOf(
            ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED,
        )
    }
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted = it }
    LaunchedEffect(Unit) { if (!granted) request.launch(Manifest.permission.CAMERA) }

    if (!granted) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text("Camera access is off.", color = Color.White)
            OutlinedButton(onClick = {
                context.startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)),
                )
            }) { Text("Open Settings") }
        }
        return
    }

    val view = remember { PreviewView(context).apply { scaleType = PreviewView.ScaleType.FILL_CENTER } }
    LaunchedEffect(owner) {
        try {
            model.engine.start(owner, view)
            model.cameraReady = true
        } catch (error: Exception) {
            model.errorMessage = "No camera available: ${error.message}"
        }
    }
    DisposableEffect(owner) {
        onDispose {
            model.cameraReady = false
            model.engine.stop()
        }
    }
    AndroidView(factory = { view }, modifier = Modifier.fillMaxSize())
    // Tap to focus only; there is deliberately no zoom gesture.
    Box(
        Modifier.fillMaxSize().pointerInput(Unit) {
            detectTapGestures { model.engine.focus(view.meteringPointFactory.createPoint(it.x, it.y)) }
        },
    )
}

@Composable
private fun EmptyChamber(onLoad: () -> Unit) {
    Column(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.82f)),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Text(
            "NO FILM LOADED",
            color = Color.White.copy(alpha = 0.75f), fontSize = 22.sp, letterSpacing = 3.sp,
            fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace,
        )
        Spacer(Modifier.height(20.dp))
        Button(onClick = onLoad) { Text("Load Film Roll", fontFamily = FontFamily.Monospace) }
    }
}

@Composable
private fun BottomBar(model: RollViewModel, active: RollWithExposures?) {
    val count = active?.let { model.frameCount(it) } ?: 0
    val enabled = active != null && model.canShoot(active)

    Row(Modifier.fillMaxWidth().height(92.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f)) {
            Column(
                Modifier
                    .background(Color.Black, RoundedCornerShape(8.dp))
                    .border(2.dp, Color(0xFF404040), RoundedCornerShape(8.dp))
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    String.format(Locale.US, "%02d / %d", count, ROLL_CAPACITY),
                    color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace,
                )
                Text("EXPOSURES", color = Color.Gray, fontSize = 8.sp, fontFamily = FontFamily.Monospace)
            }
        }

        val interaction = remember { MutableInteractionSource() }
        val pressed by interaction.collectIsPressedAsState()
        Box(
            Modifier
                .size(88.dp)
                .alpha(if (enabled) 1f else 0.6f)
                .background(Color(0xFF777777), CircleShape)
                .clickable(interaction, indication = null, enabled = enabled) { active?.let(model::shoot) }
                .semantics { contentDescription = if (active == null) "No film loaded" else "Shutter" },
            contentAlignment = Alignment.Center,
        ) {
            Box(
                Modifier
                    .size(70.dp)
                    .scale(if (pressed) 0.92f else 1f)
                    .background(if (enabled) Color(0xFFDB3824) else Color(0xFF4D4D4D), CircleShape),
            )
        }

        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
            if (active?.roll?.dateStampEnabled == true) {
                Text(
                    "DATE\nSTAMP", color = Orange, fontSize = 10.sp,
                    fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace, modifier = Modifier.width(44.dp),
                )
            }
        }
    }
}
