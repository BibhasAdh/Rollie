package com.roll24.processing

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Typeface
import androidx.exifinterface.media.ExifInterface
import com.roll24.data.FilmLook
import com.roll24.data.FilmStep
import com.roll24.data.FilmStock
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.random.Random
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val MAX_DIMENSION = 3024
private const val LR = 0.2126f
private const val LG = 0.7152f
private const val LB = 0.0722f

/** Planar float image in gamma-encoded sRGB, the same working space as the iOS pipeline. */
private class Planes(val width: Int, val height: Int) {
    val r = FloatArray(width * height)
    val g = FloatArray(width * height)
    val b = FloatArray(width * height)
}

private fun Float.unit() = if (this < 0f) 0f else if (this > 1f) 1f else this

/** Splits [0, count) across the Default dispatcher. */
private suspend fun parallel(count: Int, block: (Int, Int) -> Unit) = coroutineScope {
    val workers = Runtime.getRuntime().availableProcessors()
    val chunk = max(1, (count + workers - 1) / workers)
    for (start in 0 until count step chunk) {
        launch(Dispatchers.Default) { block(start, min(count, start + chunk)) }
    }
}

object FilmProcessor {

    /** Grades a captured JPEG and writes the full frame and thumbnail into [directory]. */
    suspend fun process(
        source: File,
        stock: FilmStock,
        dateStamp: Long?,
        frameNumber: Int,
        directory: File,
    ): Pair<String, String> = withContext(Dispatchers.Default) {
        val upright = decodeUpright(source)
        val image = toPlanes(upright)
        upright.recycle()
        apply(stock.look, image)
        val output = toBitmap(image)
        dateStamp?.let { drawDateStamp(output, it) }

        directory.mkdirs()
        val fileName = String.format(Locale.US, "frame_%02d.jpg", frameNumber)
        val thumbName = String.format(Locale.US, "thumb_%02d.jpg", frameNumber)
        writeJpeg(output, File(directory, fileName), 92)
        val scale = 480f / max(output.width, output.height)
        val thumb = Bitmap.createScaledBitmap(
            output, (output.width * scale).roundToInt(), (output.height * scale).roundToInt(), true,
        )
        writeJpeg(thumb, File(directory, thumbName), 85)
        thumb.recycle()
        output.recycle()
        fileName to thumbName
    }

    /** Writes through a temporary file so a half-written image is never left behind. */
    fun writeJpeg(bitmap: Bitmap, file: File, quality: Int) {
        val temp = File(file.parentFile, file.name + ".tmp")
        temp.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.JPEG, quality, it)) }
        check(temp.renameTo(file))
    }

    /** Bakes EXIF orientation into the pixels and limits the long edge. */
    private fun decodeUpright(file: File): Bitmap {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        val longEdge = max(bounds.outWidth, bounds.outHeight)
        var sample = 1
        while (longEdge / (sample * 2) >= MAX_DIMENSION) sample *= 2

        val options = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val decoded = checkNotNull(BitmapFactory.decodeFile(file.path, options)) { "Could not decode the frame." }

        val exif = ExifInterface(file)
        val scale = min(1f, MAX_DIMENSION.toFloat() / max(decoded.width, decoded.height))
        val matrix = Matrix().apply {
            postScale(scale, scale)
            if (exif.isFlipped) postScale(-1f, 1f)
            postRotate(exif.rotationDegrees.toFloat())
        }
        val result = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
        if (result !== decoded) decoded.recycle()
        return result
    }

    private suspend fun toPlanes(bitmap: Bitmap): Planes {
        val image = Planes(bitmap.width, bitmap.height)
        val pixels = IntArray(image.width * image.height)
        bitmap.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
        parallel(pixels.size) { from, to ->
            for (i in from until to) {
                val p = pixels[i]
                image.r[i] = Color.red(p) / 255f
                image.g[i] = Color.green(p) / 255f
                image.b[i] = Color.blue(p) / 255f
            }
        }
        return image
    }

    private suspend fun toBitmap(image: Planes): Bitmap {
        val pixels = IntArray(image.width * image.height)
        parallel(pixels.size) { from, to ->
            for (i in from until to) {
                pixels[i] = Color.rgb(
                    (image.r[i].unit() * 255f + 0.5f).toInt(),
                    (image.g[i].unit() * 255f + 0.5f).toInt(),
                    (image.b[i].unit() * 255f + 0.5f).toInt(),
                )
            }
        }
        val bitmap = Bitmap.createBitmap(image.width, image.height, Bitmap.Config.ARGB_8888)
        bitmap.setPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
        return bitmap
    }

    // region Pipeline

    private suspend fun apply(look: FilmLook, image: Planes) {
        for (step in look.steps) {
            when (step) {
                is FilmStep.ToneCurve -> toneCurve(image, step.y)
                is FilmStep.ColorMatrix -> colorMatrix(image, step)
                is FilmStep.ColorControls -> colorControls(image, step)
                is FilmStep.Temperature -> temperature(image, step)
                is FilmStep.Halation -> halation(image, step)
                is FilmStep.SharpenLuminance -> sharpen(image, step)
            }
        }
        grain(image, look.grainIntensity)
        vignette(image, look.vignetteIntensity, look.vignetteRadius)
    }

    /** Monotone cubic spline through the five control points, sampled into a lookup table. */
    private suspend fun toneCurve(image: Planes, points: FloatArray) {
        val segments = points.size - 1
        val h = 1f / segments
        val slopes = FloatArray(segments) { (points[it + 1] - points[it]) / h }
        fun tangent(i: Int): Float = when (i) {
            0 -> slopes[0]
            segments -> slopes[segments - 1]
            else -> {
                val a = slopes[i - 1]
                val b = slopes[i]
                if (a * b <= 0f) 0f else 2f * a * b / (a + b)
            }
        }
        val table = FloatArray(4096) { index ->
            val x = index / 4095f
            val i = min(segments - 1, (x / h).toInt())
            val t = (x - i * h) / h
            val t2 = t * t
            val t3 = t2 * t
            ((2 * t3 - 3 * t2 + 1) * points[i] + (t3 - 2 * t2 + t) * h * tangent(i) +
                (-2 * t3 + 3 * t2) * points[i + 1] + (t3 - t2) * h * tangent(i + 1)).unit()
        }
        parallel(image.r.size) { from, to ->
            for (i in from until to) {
                image.r[i] = table[(image.r[i].unit() * 4095f).toInt()]
                image.g[i] = table[(image.g[i].unit() * 4095f).toInt()]
                image.b[i] = table[(image.b[i].unit() * 4095f).toInt()]
            }
        }
    }

    private suspend fun colorMatrix(image: Planes, m: FilmStep.ColorMatrix) {
        parallel(image.r.size) { from, to ->
            for (i in from until to) {
                val r = image.r[i]
                val g = image.g[i]
                val b = image.b[i]
                image.r[i] = (m.r[0] * r + m.r[1] * g + m.r[2] * b + m.bias[0]).unit()
                image.g[i] = (m.g[0] * r + m.g[1] * g + m.g[2] * b + m.bias[1]).unit()
                image.b[i] = (m.b[0] * r + m.b[1] * g + m.b[2] * b + m.bias[2]).unit()
            }
        }
    }

    private suspend fun colorControls(image: Planes, c: FilmStep.ColorControls) {
        fun adjust(value: Float, luma: Float): Float {
            val saturated = luma + (value - luma) * c.saturation
            return ((saturated + c.brightness - 0.5f) * c.contrast + 0.5f).unit()
        }
        parallel(image.r.size) { from, to ->
            for (i in from until to) {
                val luma = LR * image.r[i] + LG * image.g[i] + LB * image.b[i]
                image.r[i] = adjust(image.r[i], luma)
                image.g[i] = adjust(image.g[i], luma)
                image.b[i] = adjust(image.b[i], luma)
            }
        }
    }

    /** Bradford adaptation from the given neutral to 6500 K, approximating CITemperatureAndTint. */
    private suspend fun temperature(image: Planes, step: FilmStep.Temperature) {
        val m = adaptationMatrix(step.kelvin.toDouble(), step.tint.toDouble())
        val linear = FloatArray(4096) {
            val c = it / 4095.0
            (if (c <= 0.04045) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)).toFloat()
        }
        val gamma = FloatArray(4096) {
            val c = it / 4095.0
            (if (c <= 0.0031308) c * 12.92 else 1.055 * c.pow(1 / 2.4) - 0.055).toFloat()
        }
        fun encode(value: Float) = gamma[(value.unit() * 4095f).toInt()]
        parallel(image.r.size) { from, to ->
            for (i in from until to) {
                val r = linear[(image.r[i].unit() * 4095f).toInt()]
                val g = linear[(image.g[i].unit() * 4095f).toInt()]
                val b = linear[(image.b[i].unit() * 4095f).toInt()]
                image.r[i] = encode(m[0] * r + m[1] * g + m[2] * b)
                image.g[i] = encode(m[3] * r + m[4] * g + m[5] * b)
                image.b[i] = encode(m[6] * r + m[7] * g + m[8] * b)
            }
        }
    }

    private fun adaptationMatrix(kelvin: Double, tint: Double): FloatArray {
        fun whitePoint(t: Double, tintValue: Double): DoubleArray {
            // Planckian locus approximation, then an offset in CIE 1960 (u, v) for tint.
            val u = (0.860117757 + 1.54118254e-4 * t + 1.28641212e-7 * t * t) /
                (1 + 8.42420235e-4 * t + 7.08145163e-7 * t * t)
            val v = (0.317398726 + 4.22806245e-5 * t + 4.20481691e-8 * t * t) /
                (1 - 2.89741816e-5 * t + 1.61456053e-7 * t * t) - tintValue / 3000.0
            val d = 2 * u - 8 * v + 4
            val x = 3 * u / d
            val y = 2 * v / d
            return doubleArrayOf(x / y, 1.0, (1 - x - y) / y)
        }

        fun multiply(a: DoubleArray, b: DoubleArray) = DoubleArray(9) { i ->
            val row = i / 3
            val column = i % 3
            (0..2).sumOf { a[row * 3 + it] * b[it * 3 + column] }
        }

        fun transform(m: DoubleArray, p: DoubleArray) =
            DoubleArray(3) { m[it * 3] * p[0] + m[it * 3 + 1] * p[1] + m[it * 3 + 2] * p[2] }

        val toXyz = doubleArrayOf(0.4124, 0.3576, 0.1805, 0.2126, 0.7152, 0.0722, 0.0193, 0.1192, 0.9505)
        val toRgb = doubleArrayOf(3.2406, -1.5372, -0.4986, -0.9689, 1.8758, 0.0415, 0.0557, -0.2040, 1.0570)
        val bradford = doubleArrayOf(0.8951, 0.2664, -0.1614, -0.7502, 1.7135, 0.0367, 0.0389, -0.0685, 1.0296)
        val inverse = doubleArrayOf(0.9870, -0.1471, 0.1600, 0.4323, 0.5184, 0.0493, -0.0085, 0.0400, 0.9685)

        val source = transform(bradford, whitePoint(kelvin, tint))
        val target = transform(bradford, whitePoint(6500.0, 0.0))
        val scale = doubleArrayOf(
            target[0] / source[0], 0.0, 0.0,
            0.0, target[1] / source[1], 0.0,
            0.0, 0.0, target[2] / source[2],
        )
        val result = multiply(toRgb, multiply(inverse, multiply(scale, multiply(bradford, toXyz))))
        return FloatArray(9) { result[it].toFloat() }
    }

    /** Separable Gaussian with edges clamped. */
    private suspend fun blur(data: FloatArray, width: Int, height: Int, sigma: Float): FloatArray {
        val radius = max(1, ceil(sigma * 3).toInt())
        val kernel = FloatArray(radius * 2 + 1) {
            val x = (it - radius).toFloat()
            exp(-x * x / (2 * sigma * sigma))
        }
        val sum = kernel.sum()
        for (i in kernel.indices) kernel[i] /= sum

        val horizontal = FloatArray(data.size)
        parallel(height) { from, to ->
            for (y in from until to) for (x in 0 until width) {
                var total = 0f
                for (k in kernel.indices) {
                    total += kernel[k] * data[y * width + (x + k - radius).coerceIn(0, width - 1)]
                }
                horizontal[y * width + x] = total
            }
        }
        val result = FloatArray(data.size)
        parallel(height) { from, to ->
            for (y in from until to) for (x in 0 until width) {
                var total = 0f
                for (k in kernel.indices) {
                    total += kernel[k] * horizontal[(y + k - radius).coerceIn(0, height - 1) * width + x]
                }
                result[y * width + x] = total
            }
        }
        return result
    }

    /** Red-orange glow around highlights, screened back over the image. */
    private suspend fun halation(image: Planes, step: FilmStep.Halation) {
        // The blur is very wide, so it is computed at quarter resolution.
        val factor = 4
        val w = max(1, image.width / factor)
        val h = max(1, image.height / factor)
        val mask = FloatArray(w * h)
        parallel(h) { from, to ->
            for (y in from until to) for (x in 0 until w) {
                var bright = 0
                for (dy in 0 until factor) for (dx in 0 until factor) {
                    val i = min(image.height - 1, y * factor + dy) * image.width + min(image.width - 1, x * factor + dx)
                    if (LR * image.r[i] + LG * image.g[i] + LB * image.b[i] > step.threshold) bright++
                }
                mask[y * w + x] = bright / (factor * factor).toFloat()
            }
        }
        val glow = blur(mask, w, h, image.width * 0.012f / factor)

        parallel(image.height) { from, to ->
            for (y in from until to) {
                val sy = ((y + 0.5f) / factor - 0.5f).coerceIn(0f, h - 1f)
                val y0 = sy.toInt()
                val y1 = min(h - 1, y0 + 1)
                for (x in 0 until image.width) {
                    val sx = ((x + 0.5f) / factor - 0.5f).coerceIn(0f, w - 1f)
                    val x0 = sx.toInt()
                    val x1 = min(w - 1, x0 + 1)
                    val top = glow[y0 * w + x0] + (glow[y0 * w + x1] - glow[y0 * w + x0]) * (sx - x0)
                    val bottom = glow[y1 * w + x0] + (glow[y1 * w + x1] - glow[y1 * w + x0]) * (sx - x0)
                    val value = (top + (bottom - top) * (sy - y0)) * step.opacity
                    val i = y * image.width + x
                    image.r[i] = 1f - (1f - image.r[i]) * (1f - value)
                    image.g[i] = 1f - (1f - image.g[i]) * (1f - value * 0.22f)
                    image.b[i] = 1f - (1f - image.b[i]) * (1f - value * 0.05f)
                }
            }
        }
    }

    private suspend fun sharpen(image: Planes, step: FilmStep.SharpenLuminance) {
        val luma = FloatArray(image.r.size) { LR * image.r[it] + LG * image.g[it] + LB * image.b[it] }
        val soft = blur(luma, image.width, image.height, step.radius)
        parallel(luma.size) { from, to ->
            for (i in from until to) {
                val delta = (luma[i] - soft[i]) * step.sharpness
                image.r[i] = (image.r[i] + delta).unit()
                image.g[i] = (image.g[i] + delta).unit()
                image.b[i] = (image.b[i] + delta).unit()
            }
        }
    }

    /** Softened monochrome noise overlaid at the stock's intensity. */
    private suspend fun grain(image: Planes, intensity: Float) {
        val random = Random(System.nanoTime())
        val noise = FloatArray(image.r.size) {
            LR * random.nextFloat() + LG * random.nextFloat() + LB * random.nextFloat()
        }
        val soft = blur(noise, image.width, image.height, 0.65f)
        fun overlay(base: Float, top: Float): Float {
            val blended = if (base < 0.5f) 2f * base * top else 1f - 2f * (1f - base) * (1f - top)
            return base + (blended - base) * intensity
        }
        parallel(soft.size) { from, to ->
            for (i in from until to) {
                image.r[i] = overlay(image.r[i], soft[i])
                image.g[i] = overlay(image.g[i], soft[i])
                image.b[i] = overlay(image.b[i], soft[i])
            }
        }
    }

    /** Smooth corner falloff approximating CIVignette. */
    private suspend fun vignette(image: Planes, intensity: Float, radius: Float) {
        val cx = image.width / 2f
        val cy = image.height / 2f
        val halfDiagonal = hypot(cx, cy)
        val start = 1f - radius / 2f
        parallel(image.height) { from, to ->
            for (y in from until to) for (x in 0 until image.width) {
                val t = ((hypot(x - cx, y - cy) / halfDiagonal - start) / (1.15f - start)).unit()
                val factor = 1f - intensity * 0.8f * t * t * (3f - 2f * t)
                val i = y * image.width + x
                image.r[i] *= factor
                image.g[i] *= factor
                image.b[i] *= factor
            }
        }
    }

    // endregion

    private fun drawDateStamp(bitmap: Bitmap, time: Long) {
        val text = SimpleDateFormat("''yy MM dd", Locale.US).format(Date(time))
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            textSize = bitmap.height * 0.026f
            color = Color.argb(235, 255, 87, 20)
            setShadowLayer(4f, 0f, 0f, Color.argb(166, 255, 51, 0))
        }
        val x = bitmap.width - paint.measureText(text) - bitmap.width * 0.045f
        val y = bitmap.height - bitmap.height * 0.045f - paint.descent()
        Canvas(bitmap).drawText(text, x, y, paint)
    }
}
