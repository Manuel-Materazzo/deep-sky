package com.vectevo.deep_sky.platform.media

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Decodes a user-selected image URI, applies EXIF orientation, center-crops to 16:9,
 * scales to at most 1280x720, and re-encodes as a clean JPEG with all EXIF/GPS metadata
 * stripped (`S5-AND-01`, `S-05`, `ADR-0014`).
 */
object CountdownPhotoProcessor {

    private const val MAX_WIDTH = 1280
    private const val MAX_HEIGHT = 720
    private const val TARGET_ASPECT = 16.0 / 9.0
    private const val JPEG_QUALITY = 85

    fun processToExifStripped16x9Jpeg(context: Context, uri: Uri): ByteArray {
        val resolver = context.contentResolver

        val orientation = resolver.openInputStream(uri)?.use { stream ->
            runCatching {
                ExifInterface(stream).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL,
                )
            }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)
        } ?: ExifInterface.ORIENTATION_NORMAL

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { stream ->
            BitmapFactory.decodeStream(stream, null, bounds)
        } ?: throw IllegalStateException("Unable to open selected image.")

        val srcWidth = bounds.outWidth
        val srcHeight = bounds.outHeight
        if (srcWidth <= 0 || srcHeight <= 0) {
            throw IllegalArgumentException("Unsupported or corrupted image.")
        }

        val decodeOptions = BitmapFactory.Options().apply {
            inSampleSize = computeInSampleSize(srcWidth, srcHeight, MAX_WIDTH * 2, MAX_HEIGHT * 2)
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val decoded = resolver.openInputStream(uri)?.use { stream ->
            BitmapFactory.decodeStream(stream, null, decodeOptions)
        } ?: throw IllegalStateException("Failed to decode selected image.")

        var oriented = decoded
        try {
            oriented = applyExifOrientation(decoded, orientation)
            val cropped = centerCrop16x9(oriented)
            try {
                val scaled = scaleDownIfNeeded(cropped)
                try {
                    val out = ByteArrayOutputStream()
                    // Re-encoding a raw Bitmap to JPEG inherently drops all EXIF/GPS/XMP segments (S-05).
                    val ok = scaled.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)
                    if (!ok) {
                        throw IllegalStateException("JPEG compression failed.")
                    }
                    return out.toByteArray()
                } finally {
                    if (scaled !== cropped) {
                        scaled.recycle()
                    }
                }
            } finally {
                if (cropped !== oriented) {
                    cropped.recycle()
                }
            }
        } finally {
            if (oriented !== decoded) {
                oriented.recycle()
            }
            decoded.recycle()
        }
    }

    private fun computeInSampleSize(width: Int, height: Int, reqWidth: Int, reqHeight: Int): Int {
        var inSampleSize = 1
        while ((width / inSampleSize) > reqWidth || (height / inSampleSize) > reqHeight) {
            inSampleSize *= 2
        }
        return max(1, inSampleSize)
    }

    private fun applyExifOrientation(bitmap: Bitmap, orientation: Int): Bitmap {
        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                matrix.postRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.postRotate(270f)
                matrix.postScale(-1f, 1f)
            }
            else -> return bitmap
        }
        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
    }

    private fun centerCrop16x9(bitmap: Bitmap): Bitmap {
        val w = bitmap.width
        val h = bitmap.height
        val currentAspect = w.toDouble() / h.toDouble()
        if (kotlin.math.abs(currentAspect - TARGET_ASPECT) < 0.01) {
            return bitmap
        }
        val cropW: Int
        val cropH: Int
        if (currentAspect > TARGET_ASPECT) {
            cropH = h
            cropW = min(w, (h * TARGET_ASPECT).roundToInt().coerceAtLeast(1))
        } else {
            cropW = w
            cropH = min(h, (w / TARGET_ASPECT).roundToInt().coerceAtLeast(1))
        }
        val x = ((w - cropW) / 2).coerceAtLeast(0)
        val y = ((h - cropH) / 2).coerceAtLeast(0)
        return Bitmap.createBitmap(bitmap, x, y, cropW, cropH)
    }

    private fun scaleDownIfNeeded(bitmap: Bitmap): Bitmap {
        if (bitmap.width <= MAX_WIDTH && bitmap.height <= MAX_HEIGHT) {
            return bitmap
        }
        val ratio = min(
            MAX_WIDTH.toDouble() / bitmap.width.toDouble(),
            MAX_HEIGHT.toDouble() / bitmap.height.toDouble(),
        )
        val targetW = (bitmap.width * ratio).roundToInt().coerceAtLeast(1)
        val targetH = (bitmap.height * ratio).roundToInt().coerceAtLeast(1)
        return Bitmap.createScaledBitmap(bitmap, targetW, targetH, true)
    }
}
