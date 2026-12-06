package com.roll24.processing

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import com.roll24.data.RollStorage
import com.roll24.data.RollWithExposures
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** 4×6 inch sheet (3600×5400) with four frames on each of six film strips. */
object ContactSheet {

    suspend fun render(context: Context, data: RollWithExposures) = withContext(Dispatchers.Default) {
        val width = 3600
        val height = 5400
        val margin = 120f
        val headerHeight = 430f
        val stripWidth = width - margin * 2
        val stripHeight = 770f
        val stripGap = 36f
        val cellWidth = stripWidth / 4
        val band = 92f

        val amber = Color.rgb(242, 168, 56)
        val stock = data.roll.stock
        val frames = data.exposures.associateBy { it.frameNumber }

        val sheet = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(sheet)
        canvas.drawColor(Color.rgb(18, 16, 16))
        val fill = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

        fun text(value: String, left: Float, top: Float, boxWidth: Float, size: Float, color: Int, bold: Boolean = true) {
            val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = Typeface.create(Typeface.MONOSPACE, if (bold) Typeface.BOLD else Typeface.NORMAL)
                textSize = size
                this.color = color
                textAlign = Paint.Align.CENTER
            }
            val fitted = TextUtils.ellipsize(value, paint, boxWidth, TextUtils.TruncateAt.END).toString()
            canvas.drawText(fitted, left + boxWidth / 2, top - paint.ascent(), paint)
        }

        text(data.roll.title.uppercase(), margin, 90f, stripWidth, 110f, Color.rgb(237, 237, 237))
        text("${stock.edgePrint}  •  ${data.exposures.size} EXP  •  ISO ${stock.iso}", margin, 245f, stripWidth, 52f, amber)
        text(data.dateRange.uppercase(), margin, 325f, stripWidth, 42f, Color.rgb(158, 158, 158), bold = false)

        for (row in 0 until 6) {
            val top = headerHeight + row * (stripHeight + stripGap)
            fill.color = Color.rgb(8, 6, 6)
            canvas.drawRoundRect(margin, top, margin + stripWidth, top + stripHeight, 10f, 10f, fill)

            // Sprocket holes along both long edges of the strip.
            fill.color = Color.rgb(59, 54, 48)
            var x = margin + 22
            while (x + 38 < margin + stripWidth) {
                for (y in floatArrayOf(top + 12, top + stripHeight - 44)) {
                    canvas.drawRoundRect(x, y, x + 38, y + 32, 8f, 8f, fill)
                }
                x += 75
            }

            for (column in 0 until 4) {
                val number = row * 4 + column + 1
                val left = margin + column * cellWidth + 18
                val window = RectF(left, top + band, left + cellWidth - 36, top + stripHeight - band)
                fill.color = Color.rgb(14, 14, 14)
                canvas.drawRect(window, fill)

                frames[number]?.let { exposure ->
                    val file = RollStorage.file(context, data.roll.id, exposure.fileName)
                    decodeSampled(file.path, 900)?.let { image ->
                        val scale = min(window.width() / image.width, window.height() / image.height)
                        val w = image.width * scale
                        val h = image.height * scale
                        val target = RectF(
                            window.centerX() - w / 2, window.centerY() - h / 2,
                            window.centerX() + w / 2, window.centerY() + h / 2,
                        )
                        canvas.drawBitmap(image, null, target, fill)
                        image.recycle()
                    }
                }

                text(String.format(Locale.US, "▸ %02d", number), window.left, top + 50, window.width(), 30f, amber)
                text(stock.edgePrint, window.left, window.bottom + 6, window.width(), 26f, amber)
            }
        }

        text("ROLL24  •  DEVELOPED ON DEVICE", margin, height - 100f, stripWidth, 34f, Color.rgb(115, 115, 115))

        val directory = RollStorage.directory(context, data.roll.id).apply { mkdirs() }
        FilmProcessor.writeJpeg(sheet, java.io.File(directory, RollStorage.CONTACT_SHEET), 92)
        sheet.recycle()
    }

    /** Downsampled decode for files that are already upright. */
    fun decodeSampled(path: String, maxPixel: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0) return null
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxPixel) sample *= 2
        return BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
    }
}
