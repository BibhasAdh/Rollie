package com.roll24.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.roll24.camera.RollViewModel

val Orange = Color(0xFFFF9F0A)
val Chassis = Color(0xFF0E0E0E)

@Composable
fun Roll24Root(model: RollViewModel) {
    MaterialTheme(
        colorScheme = darkColorScheme(primary = Orange, onPrimary = Color.Black, background = Chassis, surface = Chassis),
    ) {
        var tab by rememberSaveable { mutableIntStateOf(0) }
        val rolls by model.rolls.collectAsStateWithLifecycle()

        LaunchedEffect(model.developedRollId) {
            if (model.developedRollId != null) {
                tab = 1
                model.developedRollId = null
            }
        }

        Box(Modifier.fillMaxSize()) {
            Scaffold(
                containerColor = Chassis,
                bottomBar = {
                    NavigationBar {
                        NavigationBarItem(
                            selected = tab == 0, onClick = { tab = 0 },
                            icon = { Icon(Icons.Filled.CameraAlt, null) }, label = { Text("Camera") },
                        )
                        NavigationBarItem(
                            selected = tab == 1, onClick = { tab = 1 },
                            icon = { Icon(Icons.Filled.GridView, null) }, label = { Text("Archive") },
                        )
                    }
                },
            ) { insets ->
                // The Scaffold insets keep the HUD clear of the status bar and camera cutout.
                Box(Modifier.padding(insets).fillMaxSize()) {
                    if (tab == 0) ViewfinderScreen(model, rolls) else ArchiveScreen(model, rolls)
                }
            }
            if (model.isDeveloping) DevelopingOverlay()
        }
    }
}

@Composable
private fun DevelopingOverlay() {
    val progress = remember { androidx.compose.animation.core.Animatable(0f) }
    LaunchedEffect(Unit) {
        progress.animateTo(1f, androidx.compose.animation.core.tween(durationMillis = 2000))
    }
    val red = Color(0xFFFF594D)
    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .background(Brush.verticalGradient(listOf(Color.Red.copy(alpha = 0.45f), Color.Transparent)))
            // Swallow touches while the roll develops.
            .pointerInput(Unit) {
                awaitPointerEventScope { while (true) awaitPointerEvent().changes.forEach { it.consume() } }
            },
        contentAlignment = Alignment.Center,
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(24.dp)) {
            Text(
                "DEVELOPING ROLL...",
                color = red, fontSize = 20.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace,
            )
            LinearProgressIndicator(progress = { progress.value }, color = red, modifier = Modifier.width(220.dp))
        }
    }
}
