package com.roll24.camera

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.roll24.data.FilmExposure
import com.roll24.data.FilmRoll
import com.roll24.data.FilmStock
import com.roll24.data.ROLL_CAPACITY
import com.roll24.data.RollDatabase
import com.roll24.data.RollStatus
import com.roll24.data.RollStorage
import com.roll24.data.RollWithExposures
import com.roll24.processing.ContactSheet
import com.roll24.processing.FilmProcessor
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** All mutable UI state is read and written on the main thread. */
class RollViewModel(application: Application) : AndroidViewModel(application) {
    private val context = application.applicationContext
    private val dao = RollDatabase.get(application).rollDao()

    val engine = CameraEngine(context)
    val rolls = dao.observeAll().stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    var flash by mutableStateOf(FlashSetting.OFF)
    var cameraReady by mutableStateOf(false)
    var errorMessage by mutableStateOf<String?>(null)
    var isCapturing by mutableStateOf(false)
        private set
    var isDeveloping by mutableStateOf(false)
        private set
    var developedRollId by mutableStateOf<String?>(null)

    /** Frame numbers claimed by a shot, kept so the counter never lags behind the database. */
    private var reserved by mutableStateOf(emptyMap<String, Set<Int>>())
    private var inFlight by mutableIntStateOf(0)
    private val developing = mutableSetOf<String>()
    /** One frame is graded at a time to bound memory use. */
    private val processing = Mutex()

    init {
        viewModelScope.launch {
            dao.unfinished()
                .filter { it.roll.status == RollStatus.DEVELOPING || it.exposures.size >= ROLL_CAPACITY }
                .forEach { develop(it.roll.id) }
        }
    }

    private fun usedFrames(data: RollWithExposures): Set<Int> =
        data.exposures.map { it.frameNumber }.toSet() + reserved[data.roll.id].orEmpty()

    fun frameCount(data: RollWithExposures) = usedFrames(data).size

    fun canShoot(data: RollWithExposures) =
        cameraReady && !isCapturing && !isDeveloping &&
            data.roll.status == RollStatus.LOADED && frameCount(data) < ROLL_CAPACITY

    fun canRewind() = !isCapturing && !isDeveloping && inFlight == 0

    fun load(name: String, stock: FilmStock, dateStamp: Boolean) {
        viewModelScope.launch {
            dao.loadIfEmpty(FilmRoll(name = name.trim(), stockName = stock.name, dateStampEnabled = dateStamp))
            Haptics.shutter(context)
        }
    }

    private fun release(rollId: String, frame: Int) {
        reserved = reserved + (rollId to (reserved[rollId].orEmpty() - frame))
    }

    fun shoot(data: RollWithExposures) {
        if (!canShoot(data)) return
        val rollId = data.roll.id
        val used = usedFrames(data)
        val frame = (1..ROLL_CAPACITY).firstOrNull { it !in used } ?: return

        // Reserve the frame immediately so rapid taps can never pass 24.
        reserved = reserved + (rollId to (reserved[rollId].orEmpty() + frame))
        isCapturing = true
        inFlight++
        Haptics.shutter(context)
        val flashSetting = flash
        val raw = File(context.cacheDir, "raw_${rollId}_$frame.jpg")

        viewModelScope.launch {
            try {
                engine.takePicture(flashSetting, raw)
                val capturedAt = System.currentTimeMillis()
                isCapturing = false
                Haptics.tick(context)
                if (used.size + 1 >= ROLL_CAPACITY) isDeveloping = true

                processing.withLock {
                    val (fileName, thumbName) = FilmProcessor.process(
                        source = raw,
                        stock = data.roll.stock,
                        dateStamp = capturedAt.takeIf { data.roll.dateStampEnabled },
                        frameNumber = frame,
                        directory = RollStorage.directory(context, rollId),
                    )
                    dao.insertExposure(
                        FilmExposure(rollId, frame, capturedAt, fileName, thumbName, flashSetting == FlashSetting.ON),
                    )
                }
                if ((dao.get(rollId)?.exposures?.size ?: 0) >= ROLL_CAPACITY) develop(rollId)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Throwable) {
                release(rollId, frame)
                isDeveloping = developing.isNotEmpty()
                errorMessage = error.message ?: "The frame could not be captured."
            } finally {
                isCapturing = false
                inFlight--
                raw.delete()
            }
        }
    }

    private suspend fun develop(rollId: String) {
        val data = dao.get(rollId) ?: return
        if (data.roll.status == RollStatus.DEVELOPED || !developing.add(rollId)) return
        isDeveloping = true
        dao.markDeveloping(rollId)

        val started = System.currentTimeMillis()
        try {
            ContactSheet.render(context, data)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Throwable) {
            // The archive retries the sheet when the roll is opened.
            errorMessage = "Contact sheet failed: ${error.message}"
        }
        delay((2000 - (System.currentTimeMillis() - started)).coerceAtLeast(0))

        dao.markDeveloped(rollId, System.currentTimeMillis())
        reserved = reserved - rollId
        developing.remove(rollId)
        isDeveloping = developing.isNotEmpty()
        developedRollId = rollId
        Haptics.success(context)
    }

    /** Ends the roll early and saves its frames. An unexposed roll is simply unloaded. */
    fun rewind(data: RollWithExposures) {
        if (!canRewind()) return
        viewModelScope.launch {
            val current = dao.get(data.roll.id) ?: return@launch
            if (current.exposures.isEmpty()) delete(current.roll.id) else develop(current.roll.id)
        }
    }

    fun delete(rollId: String) {
        viewModelScope.launch {
            dao.delete(rollId)
            RollStorage.delete(context, rollId)
            reserved = reserved - rollId
        }
    }

    override fun onCleared() = engine.stop()
}
