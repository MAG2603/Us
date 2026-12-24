package com.uscompanion.us_app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.util.Base64
import java.io.File
import java.io.FileOutputStream
import kotlin.math.min

/**
 * Renderer bitmap tajam untuk 3 Widget Layar Utama Android bergaya Love8:
 * - Foto profil asli pasangan dipotong bulat rapi dengan bingkai putih (tanpa maskot aneh),
 *   dengan fallback inisial pastel yang bersih jika belum memasang foto.
 * - Background kartu pastel lembut & aksen peta vektor halus untuk widget lokasi/jarak.
 */
object UsWidgetRenderer {
    private const val AVATAR_FILE_1 = "us_widget_avatar_1.png"
    private const val AVATAR_FILE_2 = "us_widget_avatar_2.png"
    private const val KEY_AVATAR_HASH_1 = "widget_avatar_hash_1"
    private const val KEY_AVATAR_HASH_2 = "widget_avatar_hash_2"

    fun saveAvatarIfChanged(context: Context, slot: Int, rawDataUrlOrEmpty: String?) {
        val prefs = context.getSharedPreferences(
            UsPersistentLocationService.PREFS_NAME,
            Context.MODE_PRIVATE
        )
        val fileName = if (slot == 1) AVATAR_FILE_1 else AVATAR_FILE_2
        val hashKey = if (slot == 1) KEY_AVATAR_HASH_1 else KEY_AVATAR_HASH_2
        val outFile = File(context.filesDir, fileName)

        if (rawDataUrlOrEmpty.isNullOrBlank()) {
            if (outFile.exists()) outFile.delete()
            prefs.edit().remove(hashKey).apply()
            return
        }
        val newHash = rawDataUrlOrEmpty.hashCode()
        if (prefs.getInt(hashKey, 0) == newHash && outFile.exists()) {
            return
        }
        try {
            val base64Part = if (rawDataUrlOrEmpty.contains("base64,")) {
                rawDataUrlOrEmpty.substringAfter("base64,")
            } else {
                return
            }
            val bytes = Base64.decode(base64Part, Base64.DEFAULT)
            val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return
            val square = centerCropSquare(decoded, 180)
            FileOutputStream(outFile).use { fos ->
                square.compress(Bitmap.CompressFormat.PNG, 95, fos)
            }
            if (decoded != square) decoded.recycle()
            square.recycle()
            prefs.edit().putInt(hashKey, newHash).apply()
        } catch (_: Exception) {}
    }

    fun loadCircularAvatar(
        context: Context,
        slot: Int,
        initial: String,
        isMale: Boolean,
        sizePx: Int = 144,
        borderPx: Float = 7f,
        showDot: Boolean = false,
        dotOnline: Boolean = false
    ): Bitmap {
        val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val radius = sizePx / 2f
        val innerRadius = radius - borderPx

        val file = File(context.filesDir, if (slot == 1) AVATAR_FILE_1 else AVATAR_FILE_2)
        val source = if (file.exists()) {
            try {
                BitmapFactory.decodeFile(file.absolutePath)
            } catch (_: Exception) {
                null
            }
        } else {
            null
        }

        // White border ring
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.FILL
        }
        canvas.drawCircle(radius, radius, radius - 1f, borderPaint)

        if (source != null) {
            val scaled = centerCropSquare(source, (innerRadius * 2f).toInt().coerceAtLeast(16))
            val shader = BitmapShader(scaled, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            val m = Matrix()
            m.setTranslate(borderPx, borderPx)
            shader.setLocalMatrix(m)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.shader = shader }
            canvas.drawCircle(radius, radius, innerRadius, paint)
            if (source != scaled) source.recycle()
            scaled.recycle()
        } else {
            val grad = if (isMale) {
                LinearGradient(0f, 0f, sizePx.toFloat(), sizePx.toFloat(), 0xFF3B82F6.toInt(), 0xFF2563EB.toInt(), Shader.TileMode.CLAMP)
            } else {
                LinearGradient(0f, 0f, sizePx.toFloat(), sizePx.toFloat(), 0xFFF472B6.toInt(), 0xFFEC4899.toInt(), Shader.TileMode.CLAMP)
            }
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = grad }
            canvas.drawCircle(radius, radius, innerRadius, bgPaint)

            val letter = initial.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "♥"
            val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = sizePx * 0.42f
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
            }
            val y = radius - (textPaint.descent() + textPaint.ascent()) / 2f
            canvas.drawText(letter, radius, y, textPaint)
        }

        if (showDot) {
            val dotR = sizePx * 0.14f
            val dotCx = sizePx - dotR - 2f
            val dotCy = sizePx - dotR - 2f
            val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
            canvas.drawCircle(dotCx, dotCy, dotR + 3.5f, ringPaint)
            val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (dotOnline) 0xFF16A34A.toInt() else 0xFF94A3B8.toInt()
            }
            canvas.drawCircle(dotCx, dotCy, dotR, dotPaint)
        }
        return out
    }

    /** Background kartu Distance (krem-mint pastel dengan jalur putus-putus & 2 pin) ala referensi */
    fun renderDistanceCardBackground(widthPx: Int = 660, heightPx: Int = 300): Bitmap {
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(0f, 0f, widthPx.toFloat(), heightPx.toFloat())
        val corner = 52f

        val clipPath = Path().apply { addRoundRect(rect, corner, corner, Path.Direction.CW) }
        canvas.save()
        canvas.clipPath(clipPath)

        val bg = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, widthPx.toFloat(), heightPx.toFloat(),
                intArrayOf(0xFFFEF9C3.toInt(), 0xFFFFFBEB.toInt(), 0xFFECFDF5.toInt()),
                floatArrayOf(0f, 0.5f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, bg)

        // Subtle curved hill band
        val hillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x55FFFFFF.toInt() }
        val hill = Path().apply {
            moveTo(0f, heightPx * 0.62f)
            quadTo(widthPx * 0.5f, heightPx * 0.42f, widthPx.toFloat(), heightPx * 0.66f)
            lineTo(widthPx.toFloat(), heightPx.toFloat())
            lineTo(0f, heightPx.toFloat())
            close()
        }
        canvas.drawPath(hill, hillPaint)

        // Dotted coral arc between two pin positions
        val x1 = widthPx * 0.34f
        val x2 = widthPx * 0.66f
        val yBase = heightPx * 0.38f
        val dashPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFB7185.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 6f
            strokeCap = Paint.Cap.ROUND
            pathEffect = android.graphics.DashPathEffect(floatArrayOf(12f, 14f), 0f)
        }
        val arcPath = Path().apply {
            moveTo(x1, yBase)
            quadTo(widthPx * 0.5f, heightPx * 0.25f, x2, yBase)
        }
        canvas.drawPath(arcPath, dashPaint)

        // Left blue pin dot
        drawMiniPin(canvas, x1, yBase, 0xFF2563EB.toInt())
        // Right pink pin dot
        drawMiniPin(canvas, x2, yBase, 0xFFEC4899.toInt())

        // Tiny center heart badge
        val heartBg = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFFB7185.toInt() }
        val heartStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF1F2937.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        val hx = widthPx * 0.5f
        val hy = heightPx * 0.22f
        canvas.drawCircle(hx, hy, 24f, heartBg)
        canvas.drawCircle(hx, hy, 24f, heartStroke)
        val heartText = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 26f
            textAlign = Paint.Align.CENTER
        }
        canvas.drawText("♥", hx, hy - (heartText.descent() + heartText.ascent()) / 2f, heartText)

        canvas.restore()

        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFDE68A.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawRoundRect(RectF(1.5f, 1.5f, widthPx - 1.5f, heightPx - 1.5f), corner, corner, border)
        return bmp
    }

    private fun drawMiniPin(canvas: Canvas, cx: Float, cy: Float, innerColor: Int) {
        val outer = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF1E293B.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        val inner = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = innerColor }
        canvas.drawCircle(cx, cy, 16f, outer)
        canvas.drawCircle(cx, cy, 16f, border)
        canvas.drawCircle(cx, cy, 8f, inner)
    }

    /** Background kartu Message (lavender → pink gradient) ala referensi */
    fun renderMessageBackground(sizePx: Int = 360): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(0f, 0f, sizePx.toFloat(), sizePx.toFloat())
        val corner = 60f

        val bg = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, sizePx.toFloat(), sizePx.toFloat(),
                intArrayOf(0xFFA78BFA.toInt(), 0xFFC084FC.toInt(), 0xFFF9A8D4.toInt()),
                floatArrayOf(0f, 0.55f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRoundRect(rect, corner, corner, bg)

        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x44FFFFFF.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawRoundRect(RectF(1.5f, 1.5f, sizePx - 1.5f, sizePx - 1.5f), corner, corner, border)
        return bmp
    }

    /** Background peta pastel ala widget Location/Distance Love8 */
    fun renderMapBackground(widthPx: Int = 660, heightPx: Int = 300): Bitmap {
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(0f, 0f, widthPx.toFloat(), heightPx.toFloat())
        val corner = 46f

        val clipPath = Path().apply { addRoundRect(rect, corner, corner, Path.Direction.CW) }
        canvas.save()
        canvas.clipPath(clipPath)

        // Base map sea/land tint
        val basePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, widthPx.toFloat(), heightPx.toFloat(),
                0xFFEEF5F9.toInt(), 0xFFE6F1EC.toInt(), Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, basePaint)

        // Soft green park blobs
        val parkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFD8EFD6.toInt() }
        canvas.drawCircle(widthPx * 0.18f, heightPx * 0.25f, heightPx * 0.58f, parkPaint)
        canvas.drawCircle(widthPx * 0.88f, heightPx * 0.78f, heightPx * 0.65f, parkPaint)

        // Subtle secondary white roads
        val minorRoad = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x99FFFFFF.toInt()
            strokeWidth = 10f
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        canvas.drawLine(0f, heightPx * 0.72f, widthPx * 0.55f, heightPx * 0.15f, minorRoad)
        canvas.drawLine(widthPx * 0.48f, heightPx.toFloat(), widthPx * 0.92f, 0f, minorRoad)

        // Warm pastel main road (seperti peta Love8)
        val mainRoadBorder = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFF5D89B.toInt()
            strokeWidth = 24f
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        val mainRoadFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFCEBC3.toInt()
            strokeWidth = 18f
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        val roadPath = Path().apply {
            moveTo(widthPx * 0.24f, -10f)
            quadTo(widthPx * 0.34f, heightPx * 0.55f, widthPx * 0.62f, heightPx + 12f)
        }
        canvas.drawPath(roadPath, mainRoadBorder)
        canvas.drawPath(roadPath, mainRoadFill)

        // Subtle blush readability veil on right/center
        val veilPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, widthPx.toFloat(), 0f,
                0x22FFFFFF.toInt(), 0x55FFF5FA.toInt(), Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, veilPaint)
        canvas.restore()

        // Crisp border
        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFDCE6F2.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawRoundRect(RectF(1.5f, 1.5f, widthPx - 1.5f, heightPx - 1.5f), corner, corner, strokePaint)
        return bmp
    }

    /** Background pastel lavender-pink ala widget Special days Love8 */
    fun renderLoveDaysBackground(widthPx: Int = 660, heightPx: Int = 220): Bitmap {
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(0f, 0f, widthPx.toFloat(), heightPx.toFloat())
        val corner = 46f

        val clipPath = Path().apply { addRoundRect(rect, corner, corner, Path.Direction.CW) }
        canvas.save()
        canvas.clipPath(clipPath)

        val bg = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, widthPx.toFloat(), heightPx.toFloat(),
                intArrayOf(0xFFF6ECFF.toInt(), 0xFFFDE7F3.toInt(), 0xFFFCE4EC.toInt()),
                floatArrayOf(0f, 0.55f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, bg)

        // Soft translucent circles / heart halo on the right
        val glow = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x55FFFFFF.toInt() }
        canvas.drawCircle(widthPx * 0.78f, heightPx * 0.50f, heightPx * 0.62f, glow)
        val glowStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x44EC4899.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 5f
        }
        canvas.drawCircle(widthPx * 0.78f, heightPx * 0.50f, heightPx * 0.50f, glowStroke)
        canvas.restore()

        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFF5D0FE.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawRoundRect(RectF(1.5f, 1.5f, widthPx - 1.5f, heightPx - 1.5f), corner, corner, border)
        return bmp
    }

    /** Background pastel lembut untuk widget kotak 2x2 */
    fun renderSquareBackground(sizePx: Int = 360): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(0f, 0f, sizePx.toFloat(), sizePx.toFloat())
        val corner = 54f

        val clipPath = Path().apply { addRoundRect(rect, corner, corner, Path.Direction.CW) }
        canvas.save()
        canvas.clipPath(clipPath)

        val bg = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, sizePx.toFloat(), sizePx.toFloat(),
                intArrayOf(0xFFFFEFF6.toInt(), 0xFFF4F6FF.toInt(), 0xFFFFEBF4.toInt()),
                floatArrayOf(0f, 0.5f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, bg)

        val halo = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x66FFFFFF.toInt() }
        canvas.drawCircle(sizePx * 0.5f, sizePx * 0.36f, sizePx * 0.36f, halo)
        canvas.restore()

        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFBCFE8.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawRoundRect(RectF(1.5f, 1.5f, sizePx - 1.5f, sizePx - 1.5f), corner, corner, border)
        return bmp
    }

    private fun centerCropSquare(src: Bitmap, size: Int): Bitmap {
        val s = min(src.width, src.height)
        val x = (src.width - s) / 2
        val y = (src.height - s) / 2
        val cropped = Bitmap.createBitmap(src, x, y, s, s)
        val scaled = Bitmap.createScaledBitmap(cropped, size, size, true)
        if (cropped != src && cropped != scaled) cropped.recycle()
        return scaled
    }
}
