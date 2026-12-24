package com.uscompanion.us_app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.util.Base64
import java.io.File
import java.io.FileOutputStream
import kotlin.math.min

/**
 * Renderer bitmap tajam untuk 4 Widget Layar Utama Android bergaya Love8:
 * 1. Lokasi Pasangan (peta minimalis bergaya referensi dengan sungai biru, taman mint, jalan emas, & halo GPS)
 * 2. Distance (kartu krem-mint pastel dengan jalur putus-putus, 2 pin tetes air, hati vektor, & foto bergaya stiker)
 * 3. Special Day (kartu kotak senja pastel lembut dengan angka hari besar & 2 foto profil)
 * 4. Pesan & Mood (kartu kotak lavender-pink lembut untuk sapaan/status singkat)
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
            val square = centerCropSquare(decoded, 200)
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
        sizePx: Int = 160,
        borderPx: Float = 8f,
        darkOutline: Boolean = false,
        showDot: Boolean = false,
        dotOnline: Boolean = false
    ): Bitmap {
        val pad = 8f
        val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val cx = sizePx / 2f
        val cy = sizePx / 2f
        val outerR = (sizePx / 2f) - pad
        val innerR = outerR - borderPx

        // Soft drop shadow
        val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x260F172A
            style = Paint.Style.FILL
        }
        canvas.drawCircle(cx, cy + 4f, outerR, shadowPaint)

        // Crisp white ring
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.FILL
        }
        canvas.drawCircle(cx, cy, outerR, borderPaint)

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

        if (source != null) {
            val diam = (innerR * 2f).toInt().coerceAtLeast(16)
            val scaled = centerCropSquare(source, diam)
            val shader = BitmapShader(scaled, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            val m = Matrix()
            m.setTranslate(cx - innerR, cy - innerR)
            shader.setLocalMatrix(m)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.shader = shader }
            canvas.drawCircle(cx, cy, innerR, paint)
            if (source != scaled) source.recycle()
            scaled.recycle()
        } else {
            val grad = if (isMale) {
                LinearGradient(0f, 0f, sizePx.toFloat(), sizePx.toFloat(), 0xFF60A5FA.toInt(), 0xFF2563EB.toInt(), Shader.TileMode.CLAMP)
            } else {
                LinearGradient(0f, 0f, sizePx.toFloat(), sizePx.toFloat(), 0xFFF472B6.toInt(), 0xFFEC4899.toInt(), Shader.TileMode.CLAMP)
            }
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = grad }
            canvas.drawCircle(cx, cy, innerR, bgPaint)

            val letter = initial.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "♥"
            val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = innerR * 0.88f
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
            }
            val y = cy - (textPaint.descent() + textPaint.ascent()) / 2f
            canvas.drawText(letter, cx, y, textPaint)
        }

        if (darkOutline) {
            val outlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0xFF1F2937.toInt()
                style = Paint.Style.STROKE
                strokeWidth = 3.5f
            }
            canvas.drawCircle(cx, cy, outerR, outlinePaint)
        }

        if (showDot) {
            val dotR = sizePx * 0.11f
            val dotCx = cx + outerR * 0.72f
            val dotCy = cy - outerR * 0.65f
            val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
            canvas.drawCircle(dotCx, dotCy, dotR + 3.5f, ringPaint)
            val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (dotOnline) 0xFF22C55E.toInt() else 0xFF94A3B8.toInt()
            }
            canvas.drawCircle(dotCx, dotCy, dotR, dotPaint)
        }
        return out
    }

    /**
     * Pin lokasi peta dengan foto profil asli di tengah (termasuk ujung lancip pin di bawah,
     * cincin aksen biru/pink, bayangan lembut, & titik status layar online/terkunci).
     */
    fun loadCenteredMapPinAvatar(
        context: Context,
        slot: Int,
        initial: String,
        isMale: Boolean,
        widthPx: Int = 200,
        heightPx: Int = 224,
        showDot: Boolean = false,
        dotOnline: Boolean = false
    ): Bitmap {
        val out = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val cx = widthPx / 2f
        val headR = widthPx * 0.36f
        val cy = headR + 18f
        val tipY = cy + headR + 24f

        // Soft ground shadow directly beneath pin tip
        val tipShadow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x330F172A
            style = Paint.Style.FILL
        }
        canvas.drawOval(
            RectF(cx - 24f, tipY - 6f, cx + 24f, tipY + 8f),
            tipShadow
        )

        // Pin drop shadow behind head + pointer
        val pinPath = Path().apply {
            addCircle(cx, cy, headR + 9f, Path.Direction.CW)
            moveTo(cx - headR * 0.52f, cy + headR * 0.72f)
            lineTo(cx, tipY)
            lineTo(cx + headR * 0.52f, cy + headR * 0.72f)
            close()
        }
        val shadowPath = Path(pinPath)
        shadowPath.offset(0f, 5f)
        val dropShadow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x260F172A
            style = Paint.Style.FILL
        }
        canvas.drawPath(shadowPath, dropShadow)

        // Outer crisp white teardrop pin shell
        val shellPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.FILL
        }
        canvas.drawPath(pinPath, shellPaint)

        // Subtle gender-accent colored border around the circular photo
        val accentColor = if (isMale) 0xFF3B82F6.toInt() else 0xFFEC4899.toInt()
        val ringStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = accentColor
            style = Paint.Style.STROKE
            strokeWidth = 5f
        }
        canvas.drawCircle(cx, cy, headR + 2f, ringStroke)

        val innerR = headR - 1f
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

        if (source != null) {
            val diam = (innerR * 2f).toInt().coerceAtLeast(16)
            val scaled = centerCropSquare(source, diam)
            val shader = BitmapShader(scaled, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            val m = Matrix()
            m.setTranslate(cx - innerR, cy - innerR)
            shader.setLocalMatrix(m)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.shader = shader }
            canvas.drawCircle(cx, cy, innerR, paint)
            if (source != scaled) source.recycle()
            scaled.recycle()
        } else {
            val grad = if (isMale) {
                LinearGradient(0f, 0f, widthPx.toFloat(), widthPx.toFloat(), 0xFF60A5FA.toInt(), 0xFF2563EB.toInt(), Shader.TileMode.CLAMP)
            } else {
                LinearGradient(0f, 0f, widthPx.toFloat(), widthPx.toFloat(), 0xFFF472B6.toInt(), 0xFFEC4899.toInt(), Shader.TileMode.CLAMP)
            }
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = grad }
            canvas.drawCircle(cx, cy, innerR, bgPaint)

            val letter = initial.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "♥"
            val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = innerR * 0.90f
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
            }
            val y = cy - (textPaint.descent() + textPaint.ascent()) / 2f
            canvas.drawText(letter, cx, y, textPaint)
        }

        if (showDot) {
            val dotR = 13f
            val dotCx = cx + headR * 0.78f
            val dotCy = cy - headR * 0.66f
            val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
            canvas.drawCircle(dotCx, dotCy, dotR + 4f, ringPaint)
            val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (dotOnline) 0xFF22C55E.toInt() else 0xFF94A3B8.toInt()
            }
            canvas.drawCircle(dotCx, dotCy, dotR, dotPaint)
        }
        return out
    }

    /** Ikon rumah/lokasi kecil bergaya Love8 di kiri atas widget Lokasi */
    fun renderPlaceBadgeIcon(isHomeLike: Boolean = true, sizePx: Int = 80): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val cx = sizePx / 2f
        val cy = sizePx / 2f

        // Soft circular shadow plate
        val plate = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xDDF1F5F9.toInt() }
        canvas.drawCircle(cx, cy, sizePx * 0.44f, plate)

        if (isHomeLike) {
            // Cute miniature house (coral roof + clean white body + blue door)
            val body = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
            canvas.drawRoundRect(
                RectF(sizePx * 0.25f, sizePx * 0.44f, sizePx * 0.75f, sizePx * 0.78f),
                6f, 6f, body
            )
            val door = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF93C5FD.toInt() }
            canvas.drawRoundRect(
                RectF(sizePx * 0.43f, sizePx * 0.56f, sizePx * 0.57f, sizePx * 0.78f),
                4f, 4f, door
            )
            val roof = Path().apply {
                moveTo(cx, sizePx * 0.20f)
                lineTo(sizePx * 0.82f, sizePx * 0.48f)
                lineTo(sizePx * 0.18f, sizePx * 0.48f)
                close()
            }
            val roofPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFEF6C57.toInt() }
            canvas.drawPath(roof, roofPaint)
        } else {
            // Crisp pink location teardrop pin
            val pinPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFEC4899.toInt() }
            drawTeardropPin(canvas, cx, sizePx * 0.50f, sizePx * 0.28f, pinPaint, Color.WHITE)
        }
        return bmp
    }

    /** Background peta minimalis bersih ala referensi "Location" Love8 */
    fun renderMapBackground(widthPx: Int = 680, heightPx: Int = 310): Bitmap {
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(0f, 0f, widthPx.toFloat(), heightPx.toFloat())
        val corner = 54f

        val clipPath = Path().apply { addRoundRect(rect, corner, corner, Path.Direction.CW) }
        canvas.save()
        canvas.clipPath(clipPath)

        // 1. Clean pale urban map base
        val basePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFF3F6F9.toInt() }
        canvas.drawRect(rect, basePaint)

        // 2. Soft sky-blue river/water shape on the left (persis referensi!)
        val waterPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFC7E2F7.toInt() }
        val waterPath = Path().apply {
            moveTo(0f, heightPx * 0.18f)
            quadTo(widthPx * 0.18f, heightPx * 0.48f, widthPx * 0.25f, heightPx.toFloat())
            lineTo(0f, heightPx.toFloat())
            close()
        }
        canvas.drawPath(waterPath, waterPaint)

        // 3. Soft mint-green park zone across top-center & top-right (persis referensi!)
        val parkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFD4EED8.toInt() }
        val parkPath = Path().apply {
            moveTo(widthPx * 0.24f, 0f)
            lineTo(widthPx.toFloat(), 0f)
            lineTo(widthPx.toFloat(), heightPx * 0.34f)
            quadTo(widthPx * 0.65f, heightPx * 0.55f, widthPx * 0.44f, heightPx * 0.92f)
            quadTo(widthPx * 0.32f, heightPx * 0.46f, widthPx * 0.24f, 0f)
            close()
        }
        canvas.drawPath(parkPath, parkPaint)

        // 4. Clean white secondary street grid on right/bottom-right
        val streetOutline = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFE2E8F0.toInt()
            strokeWidth = 13f
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        val streetFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            strokeWidth = 9f
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        val streets = listOf(
            floatArrayOf(widthPx * 0.46f, heightPx * 0.72f, widthPx.toFloat(), heightPx * 0.40f),
            floatArrayOf(widthPx * 0.58f, heightPx.toFloat(), widthPx * 0.98f, heightPx * 0.70f),
            floatArrayOf(widthPx * 0.72f, heightPx * 0.36f, widthPx * 0.88f, heightPx.toFloat()),
            floatArrayOf(widthPx * 0.08f, heightPx * 0.22f, widthPx * 0.36f, heightPx * 0.14f)
        )
        for (s in streets) {
            canvas.drawLine(s[0], s[1], s[2], s[3], streetOutline)
            canvas.drawLine(s[0], s[1], s[2], s[3], streetFill)
        }

        // 5. Golden-yellow double-lane curving highway (ikonik seperti referensi!)
        val highwayPath = Path().apply {
            moveTo(widthPx * 0.23f, -12f)
            cubicTo(
                widthPx * 0.28f, heightPx * 0.38f,
                widthPx * 0.38f, heightPx * 0.68f,
                widthPx * 0.50f, heightPx + 14f
            )
        }
        val hwOuter = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFEBC567.toInt()
            strokeWidth = 30f
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        val hwInner = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFEEBA8.toInt()
            strokeWidth = 22f
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        val hwDivider = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xAAEBC567.toInt()
            strokeWidth = 3f
            style = Paint.Style.STROKE
        }
        canvas.drawPath(highwayPath, hwOuter)
        canvas.drawPath(highwayPath, hwInner)
        canvas.drawPath(highwayPath, hwDivider)

        // 6. Soft translucent blue GPS radar halo CENTERED directly behind the partner pin!
        val haloCx = widthPx * 0.50f
        val haloCy = heightPx * 0.49f
        val haloOuter = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                haloCx, haloCy, heightPx * 0.46f,
                intArrayOf(0x4D60A5FA.toInt(), 0x2660A5FA.toInt(), 0x0060A5FA.toInt()),
                floatArrayOf(0f, 0.68f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawCircle(haloCx, haloCy, heightPx * 0.46f, haloOuter)
        val haloRing = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x553B82F6.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 2.5f
        }
        canvas.drawCircle(haloCx, haloCy, heightPx * 0.30f, haloRing)

        canvas.restore()

        // Crisp subtle border
        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFDCE5F0.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawRoundRect(RectF(1.5f, 1.5f, widthPx - 1.5f, heightPx - 1.5f), corner, corner, strokePaint)
        return bmp
    }

    /** Background kartu Distance (krem-mint pastel dengan jalur putus-putus, 2 pin tetes air, & hati vektor) */
    fun renderDistanceCardBackground(widthPx: Int = 680, heightPx: Int = 310): Bitmap {
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(0f, 0f, widthPx.toFloat(), heightPx.toFloat())
        val corner = 54f

        val clipPath = Path().apply { addRoundRect(rect, corner, corner, Path.Direction.CW) }
        canvas.save()
        canvas.clipPath(clipPath)

        val bg = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, widthPx.toFloat(), heightPx.toFloat(),
                intArrayOf(0xFFFEFCE8.toInt(), 0xFFFEF9C3.toInt(), 0xFFECFDF5.toInt()),
                floatArrayOf(0f, 0.48f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, bg)

        // Soft mint hills at bottom corners
        val hillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x88D9F99D.toInt() }
        canvas.drawCircle(widthPx * 0.14f, heightPx * 1.12f, heightPx * 0.56f, hillPaint)
        canvas.drawCircle(widthPx * 0.86f, heightPx * 1.15f, heightPx * 0.56f, hillPaint)

        // Subtle curved cream road arc in middle
        val roadBand = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xAAFFFFFF.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 56f
            strokeCap = Paint.Cap.ROUND
        }
        val hillArc = Path().apply {
            moveTo(widthPx * 0.16f, heightPx * 0.72f)
            quadTo(widthPx * 0.5f, heightPx * 0.34f, widthPx * 0.84f, heightPx * 0.72f)
        }
        canvas.drawPath(hillArc, roadBand)

        // Dotted coral path between the 2 teardrop pins
        val x1 = widthPx * 0.345f
        val x2 = widthPx * 0.655f
        val yPinTip = heightPx * 0.44f
        val dashPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFB7185.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 6.5f
            strokeCap = Paint.Cap.ROUND
            pathEffect = DashPathEffect(floatArrayOf(10f, 14f), 0f)
        }
        val dashArc = Path().apply {
            moveTo(x1 + 14f, yPinTip)
            quadTo(widthPx * 0.5f, yPinTip - 18f, x2 - 14f, yPinTip)
        }
        canvas.drawPath(dashArc, dashPaint)

        // 2 crisp teardrop pins (blue left, coral-pink right)
        val whiteFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        drawTeardropPin(canvas, x1, yPinTip - 16f, 20f, whiteFill, 0xFF38BDF8.toInt(), darkBorder = true)
        drawTeardropPin(canvas, x2, yPinTip - 16f, 20f, whiteFill, 0xFFFB7185.toInt(), darkBorder = true)

        // Cute coral vector heart centered above arc
        drawVectorHeart(canvas, widthPx * 0.5f, heightPx * 0.21f, 34f)

        canvas.restore()

        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFDE68A.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawRoundRect(RectF(1.5f, 1.5f, widthPx - 1.5f, heightPx - 1.5f), corner, corner, border)
        return bmp
    }

    /** Background kartu Message (silky periwinkle-lavender -> blush-pink) ala referensi */
    fun renderMessageBackground(sizePx: Int = 380): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(0f, 0f, sizePx.toFloat(), sizePx.toFloat())
        val corner = 66f

        val clipPath = Path().apply { addRoundRect(rect, corner, corner, Path.Direction.CW) }
        canvas.save()
        canvas.clipPath(clipPath)

        val bg = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, sizePx * 0.35f, sizePx.toFloat(),
                intArrayOf(0xFFB5A8F8.toInt(), 0xFFDABAF6.toInt(), 0xFFF3BBD9.toInt(), 0xFFC5B8FA.toInt()),
                floatArrayOf(0f, 0.38f, 0.70f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, bg)

        // Soft radiant glow in center
        val glow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                sizePx * 0.5f, sizePx * 0.45f, sizePx * 0.55f,
                intArrayOf(0x30FFFFFF, 0x00FFFFFF),
                floatArrayOf(0f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, glow)
        canvas.restore()

        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x4DFFFFFF.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawRoundRect(RectF(1.5f, 1.5f, sizePx - 1.5f, sizePx - 1.5f), corner, corner, border)
        return bmp
    }

    /** Background pastel romantis cerah & kontras tinggi untuk widget kotak Lama Bersama (2x2) */
    fun renderSquareBackground(sizePx: Int = 380): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(0f, 0f, sizePx.toFloat(), sizePx.toFloat())
        val corner = 66f

        val clipPath = Path().apply { addRoundRect(rect, corner, corner, Path.Direction.CW) }
        canvas.save()
        canvas.clipPath(clipPath)

        // Bright romantic blush-pink -> warm pearl -> soft lavender gradient
        val bg = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, sizePx.toFloat(), sizePx.toFloat(),
                intArrayOf(
                    0xFFFFF1F6.toInt(),
                    0xFFFCE7F3.toInt(),
                    0xFFF5EBFF.toInt()
                ),
                floatArrayOf(0f, 0.52f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, bg)

        // Soft decorative blush glows in corners
        val topGlow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                sizePx * 0.85f, sizePx * 0.14f, sizePx * 0.42f,
                intArrayOf(0x55F9A8D4.toInt(), 0x00F9A8D4.toInt()),
                floatArrayOf(0f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, topGlow)

        val bottomGlow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                sizePx * 0.16f, sizePx * 0.88f, sizePx * 0.48f,
                intArrayOf(0x4DC4B5FD.toInt(), 0x00C4B5FD.toInt()),
                floatArrayOf(0f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(rect, bottomGlow)

        // Subtle curved translucent white card arc behind bottom avatars & name pill
        val arcPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x70FFFFFF }
        val arcPath = Path().apply {
            moveTo(0f, sizePx * 0.66f)
            quadTo(sizePx * 0.50f, sizePx * 0.57f, sizePx.toFloat(), sizePx * 0.66f)
            lineTo(sizePx.toFloat(), sizePx.toFloat())
            lineTo(0f, sizePx.toFloat())
            close()
        }
        canvas.drawPath(arcPath, arcPaint)

        canvas.restore()

        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFBCFE8.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3.5f
        }
        canvas.drawRoundRect(RectF(1.75f, 1.75f, sizePx - 1.75f, sizePx - 1.75f), corner, corner, border)
        return bmp
    }

    private fun drawTeardropPin(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        r: Float,
        fillPaint: Paint,
        innerDotColor: Int,
        darkBorder: Boolean = false
    ) {
        val path = Path().apply {
            moveTo(cx, cy + r * 1.35f)
            cubicTo(cx - r * 1.1f, cy + r * 0.45f, cx - r, cy - r * 0.75f, cx, cy - r)
            cubicTo(cx + r, cy - r * 0.75f, cx + r * 1.1f, cy + r * 0.45f, cx, cy + r * 1.35f)
            close()
        }
        canvas.drawPath(path, fillPaint)
        if (darkBorder) {
            val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0xFF1F2937.toInt()
                style = Paint.Style.STROKE
                strokeWidth = 3f
            }
            canvas.drawPath(path, border)
        }
        val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = innerDotColor }
        canvas.drawCircle(cx, cy - r * 0.1f, r * 0.42f, dot)
    }

    private fun drawVectorHeart(canvas: Canvas, cx: Float, cy: Float, size: Float) {
        val path = Path().apply {
            moveTo(cx, cy + size * 0.65f)
            cubicTo(cx - size * 1.15f, cy + size * 0.05f, cx - size * 0.95f, cy - size * 0.85f, cx, cy - size * 0.25f)
            cubicTo(cx + size * 0.95f, cy - size * 0.85f, cx + size * 1.15f, cy + size * 0.05f, cx, cy + size * 0.65f)
            close()
        }
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFFB7185.toInt() }
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF1F2937.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3.2f
        }
        canvas.drawPath(path, fill)
        canvas.drawPath(path, stroke)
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
