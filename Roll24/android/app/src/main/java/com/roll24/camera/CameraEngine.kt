package com.roll24.camera

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.OrientationEventListener
import android.view.Surface
import androidx.camera.core.CameraControl
import androidx.camera.core.CameraSelector
import androidx.camera.core.ExperimentalZeroShutterLag
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.MeteringPoint
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import java.io.File
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.coroutines.suspendCoroutine

enum class FlashSetting(val mode: Int) {
    OFF(ImageCapture.FLASH_MODE_OFF),
    AUTO(ImageCapture.FLASH_MODE_AUTO),
    ON(ImageCapture.FLASH_MODE_ON);

    val next: FlashSetting get() = entries[(ordinal + 1) % entries.size]
}

/** CameraX wrapper locked to the 1x primary camera. All methods are called on the main thread. */
class CameraEngine(private val context: Context) {
    private var provider: ProcessCameraProvider? = null
    private var control: CameraControl? = null
    private var capture: ImageCapture? = null
    private var wanted = false

    private val orientation = object : OrientationEventListener(context) {
        override fun onOrientationChanged(degrees: Int) {
            if (degrees == ORIENTATION_UNKNOWN) return
            // Keeps landscape shots landscape although the UI is portrait-only.
            capture?.targetRotation = when (degrees) {
                in 45 until 135 -> Surface.ROTATION_270
                in 135 until 225 -> Surface.ROTATION_180
                in 225 until 315 -> Surface.ROTATION_90
                else -> Surface.ROTATION_0
            }
        }
    }

    @androidx.annotation.OptIn(ExperimentalZeroShutterLag::class)
    suspend fun start(owner: LifecycleOwner, view: PreviewView) {
        wanted = true
        val cameraProvider = provider ?: suspendCoroutine { continuation ->
            val future = ProcessCameraProvider.getInstance(context)
            future.addListener({
                try {
                    continuation.resume(future.get())
                } catch (error: Exception) {
                    continuation.resumeWithException(error)
                }
            }, ContextCompat.getMainExecutor(context))
        }
        provider = cameraProvider
        if (!wanted) return

        val ratio = ResolutionSelector.Builder()
            .setAspectRatioStrategy(AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY)
            .build()
        val preview = Preview.Builder().setResolutionSelector(ratio).build()
        preview.setSurfaceProvider(view.surfaceProvider)
        // CameraX falls back to minimum latency automatically when flash is AUTO or ON.
        val imageCapture = ImageCapture.Builder()
            .setCaptureMode(ImageCapture.CAPTURE_MODE_ZERO_SHUTTER_LAG)
            .setResolutionSelector(ratio)
            .build()

        cameraProvider.unbindAll()
        val camera = cameraProvider.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, preview, imageCapture)
        camera.cameraControl.setZoomRatio(1.0f)
        control = camera.cameraControl
        capture = imageCapture
        orientation.enable()
    }

    fun stop() {
        wanted = false
        orientation.disable()
        provider?.unbindAll()
        control = null
        capture = null
    }

    fun focus(point: MeteringPoint) {
        control?.startFocusAndMetering(FocusMeteringAction.Builder(point).build())
    }

    suspend fun takePicture(flash: FlashSetting, output: File) {
        val imageCapture = checkNotNull(capture) { "The camera is not ready." }
        imageCapture.flashMode = flash.mode
        suspendCoroutine { continuation ->
            imageCapture.takePicture(
                ImageCapture.OutputFileOptions.Builder(output).build(),
                ContextCompat.getMainExecutor(context),
                object : ImageCapture.OnImageSavedCallback {
                    override fun onImageSaved(results: ImageCapture.OutputFileResults) = continuation.resume(Unit)
                    override fun onError(exception: ImageCaptureException) = continuation.resumeWithException(exception)
                },
            )
        }
    }
}

object Haptics {
    private fun vibrate(context: Context, effect: Int) {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(VibratorManager::class.java).defaultVibrator
        } else {
            context.getSystemService(Vibrator::class.java)
        }
        vibrator.vibrate(VibrationEffect.createPredefined(effect))
    }

    fun shutter(context: Context) = vibrate(context, VibrationEffect.EFFECT_HEAVY_CLICK)
    fun tick(context: Context) = vibrate(context, VibrationEffect.EFFECT_TICK)
    fun success(context: Context) = vibrate(context, VibrationEffect.EFFECT_DOUBLE_CLICK)
}
