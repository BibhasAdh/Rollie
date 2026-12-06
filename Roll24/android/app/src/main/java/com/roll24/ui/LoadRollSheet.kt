package com.roll24.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.roll24.camera.RollViewModel
import com.roll24.data.FilmStock

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LoadRollSheet(model: RollViewModel, onDismiss: () -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    var dateStamp by rememberSaveable { mutableStateOf(true) }
    var stock by rememberSaveable { mutableStateOf(FilmStock.PORTRA_400) }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            Text("Load Film Roll", fontSize = 20.sp, fontWeight = FontWeight.Bold)
            LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                items(FilmStock.entries) { item -> Canister(item, selected = item == stock) { stock = item } }
            }
            Text(stock.displayName, fontSize = 18.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
            Text(stock.tagline, color = Color.Gray, fontSize = 13.sp, textAlign = TextAlign.Center)
            OutlinedTextField(
                value = name,
                onValueChange = { name = it },
                label = { Text("Roll name (optional)") },
                placeholder = { Text("Weekend Walk") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text("Analog date stamp", Modifier.weight(1f))
                Switch(checked = dateStamp, onCheckedChange = { dateStamp = it })
            }
            Text("Film and date stamp are locked until the roll is finished or rewound.", color = Color.Gray, fontSize = 12.sp)
            Button(
                onClick = { model.load(name, stock, dateStamp); onDismiss() },
                colors = ButtonDefaults.buttonColors(containerColor = Color(stock.accent), contentColor = Color.Black),
                modifier = Modifier.fillMaxWidth().height(54.dp),
            ) {
                Text("LOAD ROLL", fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
            }
        }
    }
}

@Composable
private fun Canister(stock: FilmStock, selected: Boolean, onSelect: () -> Unit) {
    val metal = Color(0xFF8A8A8A)
    Column(
        Modifier.alpha(if (selected) 1f else 0.5f).clickable(onClick = onSelect),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.size(36.dp, 14.dp).background(metal, RoundedCornerShape(3.dp)))
        Box(Modifier.size(108.dp, 14.dp).background(metal, RoundedCornerShape(5.dp)))
        Column(
            Modifier
                .width(102.dp)
                .height(140.dp)
                .background(Color(stock.secondary))
                .border(if (selected) 2.dp else 0.dp, Color(stock.accent)),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Box(Modifier.fillMaxWidth().height(10.dp).background(Color(stock.accent)))
            Text(
                stock.badgeLabel, color = Color.White, fontSize = 11.sp, textAlign = TextAlign.Center,
                fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace,
            )
            Text("${stock.iso}", color = Color(stock.accent), fontSize = 30.sp, fontWeight = FontWeight.Black)
            Text("24 EXP", color = Color.White.copy(alpha = 0.7f), fontSize = 10.sp, fontFamily = FontFamily.Monospace)
            Box(Modifier.fillMaxWidth().height(10.dp).background(Color(stock.accent)))
        }
        Box(Modifier.size(108.dp, 14.dp).background(metal, RoundedCornerShape(5.dp)))
    }
}
