package com.roll24.ui

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.roll24.camera.RollViewModel
import com.roll24.data.ROLL_CAPACITY
import com.roll24.data.RollStatus
import com.roll24.data.RollStorage
import com.roll24.data.RollWithExposures
import com.roll24.export.Exporter
import com.roll24.processing.ContactSheet
import java.io.File
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Decodes a downsampled image off the main thread. */
@Composable
private fun FileImage(file: File, maxPixel: Int, modifier: Modifier = Modifier) {
    val image by produceState<ImageBitmap?>(null, file.path, file.lastModified()) {
        value = withContext(Dispatchers.IO) { ContactSheet.decodeSampled(file.path, maxPixel)?.asImageBitmap() }
    }
    val loaded = image
    if (loaded == null) {
        Box(modifier.background(Color(0xFF1A1A1A)))
    } else {
        Image(loaded, contentDescription = null, modifier = modifier, contentScale = ContentScale.Fit)
    }
}

/** Returns a function that saves files to the gallery and reports the result. */
@Composable
private fun rememberSaver(): (List<Pair<File, String>>, String) -> Unit {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    return { files, success ->
        scope.launch {
            val message = try {
                Exporter.saveToGallery(context, files)
                success
            } catch (error: Exception) {
                "Save failed: ${error.message}"
            }
            Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
        }
    }
}

@Composable
fun ArchiveScreen(model: RollViewModel, rolls: List<RollWithExposures>) {
    val context = LocalContext.current
    // Unfinished rolls are never listed, so nothing can be peeked at.
    val developed = rolls.filter { it.roll.status == RollStatus.DEVELOPED }.sortedByDescending { it.roll.completedAt }
    var openId by rememberSaveable { mutableStateOf<String?>(null) }
    var deleteId by remember { mutableStateOf<String?>(null) }
    val open = developed.firstOrNull { it.roll.id == openId }

    if (open != null) {
        BackHandler { openId = null }
        RollDetail(open, onBack = { openId = null })
        return
    }

    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp)) {
        Text("Lightbox", fontSize = 32.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(vertical = 12.dp))
        if (developed.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("Nothing developed yet.\nPhotos appear after a roll is finished or rewound.", color = Color.Gray)
            }
        } else {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                items(developed, key = { it.roll.id }) { data ->
                    Row(
                        Modifier.fillMaxWidth().clickable { openId = data.roll.id },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        FileImage(
                            RollStorage.file(context, data.roll.id, RollStorage.CONTACT_SHEET), 400,
                            Modifier.width(64.dp).aspectRatio(2f / 3f),
                        )
                        Column(Modifier.weight(1f).padding(start = 14.dp)) {
                            Text(data.roll.title, fontWeight = FontWeight.Bold)
                            Text(
                                data.roll.stock.badgeLabel, color = Color(data.roll.stock.accent),
                                fontSize = 12.sp, fontFamily = FontFamily.Monospace,
                            )
                            Text(data.dateRange, color = Color.Gray, fontSize = 12.sp)
                        }
                        IconButton(onClick = { deleteId = data.roll.id }) { Icon(Icons.Filled.Delete, "Delete roll") }
                    }
                }
            }
        }
    }

    deleteId?.let { id ->
        AlertDialog(
            onDismissRequest = { deleteId = null },
            title = { Text("Delete this roll?") },
            text = { Text("Its frames and contact sheet are removed from Roll24. Copies saved to the gallery are kept.") },
            confirmButton = { TextButton(onClick = { model.delete(id); deleteId = null }) { Text("Delete") } },
            dismissButton = { TextButton(onClick = { deleteId = null }) { Text("Cancel") } },
        )
    }
}

@Composable
private fun RollDetail(data: RollWithExposures, onBack: () -> Unit) {
    val context = LocalContext.current
    val save = rememberSaver()
    val exposures = data.sortedExposures
    val sheet = RollStorage.file(context, data.roll.id, RollStorage.CONTACT_SHEET)
    var sheetReady by remember(data.roll.id) { mutableStateOf(sheet.exists()) }
    var lightbox by rememberSaveable { mutableStateOf<Int?>(null) }

    LaunchedEffect(data.roll.id) {
        if (!sheetReady) {
            try {
                ContactSheet.render(context, data)
                sheetReady = true
            } catch (error: Exception) {
                Toast.makeText(context, "Could not render the contact sheet", Toast.LENGTH_SHORT).show()
            }
        }
    }

    fun exportName(file: String) = "Roll24_${data.roll.id.take(8)}_$file"

    LazyColumn(
        Modifier.fillMaxSize().padding(horizontal = 10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
                Text(data.roll.title, fontSize = 20.sp, fontWeight = FontWeight.Bold)
            }
            Text(
                "${data.roll.stock.edgePrint}  •  ${data.dateRange}",
                color = Color(data.roll.stock.accent), fontSize = 12.sp, fontFamily = FontFamily.Monospace,
            )
        }
        items(exposures.withIndex().chunked(4)) { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                row.forEach { (index, exposure) ->
                    Column(
                        Modifier.weight(1f).clickable { lightbox = index },
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        FileImage(
                            RollStorage.file(context, data.roll.id, exposure.thumbFileName), 480,
                            Modifier.fillMaxWidth().aspectRatio(3f / 4f),
                        )
                        Text(
                            String.format(Locale.US, "%02d", exposure.frameNumber),
                            color = Orange, fontSize = 10.sp, fontFamily = FontFamily.Monospace,
                        )
                    }
                }
                repeat(4 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
        item {
            Column(Modifier.padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (sheetReady) {
                    FileImage(sheet, 1500, Modifier.fillMaxWidth().aspectRatio(2f / 3f))
                    Button(
                        onClick = { save(listOf(sheet to exportName("contact_sheet.jpg")), "Contact sheet saved") },
                        modifier = Modifier.fillMaxWidth(),
                    ) { Text("Save Contact Sheet") }
                    OutlinedButton(onClick = { Exporter.share(context, sheet) }, modifier = Modifier.fillMaxWidth()) {
                        Text("Share Contact Sheet")
                    }
                } else {
                    Text("Printing contact sheet…", color = Color.Gray)
                }
                OutlinedButton(
                    onClick = {
                        val files = exposures.map {
                            RollStorage.file(context, data.roll.id, it.fileName) to exportName(it.fileName)
                        }
                        save(files, "All frames saved")
                    },
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("Export All ${exposures.size.coerceAtMost(ROLL_CAPACITY)} to Photos") }
            }
        }
    }

    lightbox?.let { start -> Lightbox(data, start, onClose = { lightbox = null }) }
}

@Composable
private fun Lightbox(data: RollWithExposures, start: Int, onClose: () -> Unit) {
    val context = LocalContext.current
    val save = rememberSaver()
    val exposures = data.sortedExposures
    val pager = rememberPagerState(initialPage = start) { exposures.size }
    val current = exposures.getOrNull(pager.currentPage) ?: return
    val file = RollStorage.file(context, data.roll.id, current.fileName)

    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxSize().background(Color.Black).safeDrawingPadding()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onClose) { Icon(Icons.Filled.Close, "Close", tint = Color.White) }
                Text(
                    String.format(Locale.US, "▸ %02d  %s", current.frameNumber, data.roll.stock.badgeLabel),
                    color = Orange, fontFamily = FontFamily.Monospace, modifier = Modifier.weight(1f),
                )
                IconButton(onClick = { Exporter.share(context, file) }) {
                    Icon(Icons.Filled.Share, "Share", tint = Color.White)
                }
            }
            HorizontalPager(state = pager, modifier = Modifier.weight(1f)) { page ->
                FileImage(RollStorage.file(context, data.roll.id, exposures[page].fileName), 2400, Modifier.fillMaxSize())
            }
            Button(
                onClick = { save(listOf(file to "Roll24_${data.roll.id.take(8)}_${current.fileName}"), "Frame saved") },
                modifier = Modifier.align(Alignment.CenterHorizontally).padding(12.dp),
            ) { Text("Save to Photos") }
        }
    }
}
