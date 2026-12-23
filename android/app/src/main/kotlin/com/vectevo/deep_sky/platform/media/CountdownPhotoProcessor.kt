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
    private const val LOCK_MAX_WIDTH = 1440
    private const val LOCK_MAX_HEIGHT = 3200
    private const val LOCK_JPEG_QUALITY = 88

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
        val boundsStream = resolver.openInputStream(uri)
            ?: throw IllegalStateException("Unable to open selected image.")
        boundsStream.use { stream ->
            // Returns null by design when inJustDecodeBounds is true.
            BitmapFactory.decodeStream(stream, null, bounds)
        }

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

    /**
     * Decodes a user-selected image URI, applies EXIF orientation, center-crops to match the
     * target portrait lock-screen dimensions (capped at 1440x3200), and re-encodes as a clean
     * JPEG with all EXIF/GPS/XMP metadata stripped (`S5b-AND-01`, `S-05`, `ADR-0015`).
     */
    fun processToExifStrippedLockScreenJpeg(
        context: Context,
        uri: Uri,
        targetWidth: Int,
        targetHeight: Int,
    ): ByteArray {
        val safeTargetW = targetWidth.coerceIn(720, LOCK_MAX_WIDTH)
        val safeTargetH = targetHeight.coerceIn(1280, LOCK_MAX_HEIGHT)
        val targetAspect = safeTargetW.toDouble() / safeTargetH.toDouble()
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
        val boundsStream = resolver.openInputStream(uri)
            ?: throw IllegalStateException("Unable to open selected image.")
        boundsStream.use { stream ->
            // Returns null by design when inJustDecodeBounds is true.
            BitmapFactory.decodeStream(stream, null, bounds)
        }

        val srcWidth = bounds.outWidth
        val srcHeight = bounds.outHeight
        if (srcWidth <= 0 || srcHeight <= 0) {
            throw IllegalArgumentException("Unsupported or corrupted image.")
        }

        val decodeOptions = BitmapFactory.Options().apply {
            inSampleSize = computeInSampleSize(srcWidth, srcHeight, safeTargetW * 2, safeTargetH * 2)
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val decoded = resolver.openInputStream(uri)?.use { stream ->
            BitmapFactory.decodeStream(stream, null, decodeOptions)
        } ?: throw IllegalStateException("Failed to decode selected image.")

        var oriented = decoded
        try {
            oriented = applyExifOrientation(decoded, orientation)
            val cropped = centerCropToAspect(oriented, targetAspect)
            try {
                val scaled = scaleDownToBounds(cropped, safeTargetW, safeTargetH)
                try {
                    val out = ByteArrayOutputStream()
                    // Re-encoding a raw Bitmap to JPEG inherently drops all EXIF/GPS/XMP segments (S-05).
                    val ok = scaled.compress(Bitmap.CompressFormat.JPEG, LOCK_JPEG_QUALITY, out)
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

    /**
     * Decodes a user-selected image URI, applies EXIF orientation, scales to at most
     * `maxDimension x maxDimension`, and re-encodes as a clean PNG with all EXIF/GPS
     * metadata stripped (`S6-AND-01`, `S-05`, `ADR-0016`).
     */
    fun processToExifStrippedSquarePng(
        context: Context,
        uri: Uri,
        maxDimension: Int = 512,
    ): ByteArray {
        val safeMax = maxDimension.coerceIn(128, 1024)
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
        val boundsStream = resolver.openInputStream(uri)
            ?: throw IllegalStateException("Unable to open selected image.")
        boundsStream.use { stream ->
            BitmapFactory.decodeStream(stream, null, bounds)
        }
        val srcWidth = bounds.outWidth
        val srcHeight = bounds.outHeight
        if (srcWidth <= 0 || srcHeight <= 0) {
            throw IllegalArgumentException("Unsupported or corrupted image.")
        }

        val decodeOptions = BitmapFactory.Options().apply {
            inSampleSize = computeInSampleSize(srcWidth, srcHeight, safeMax * 2, safeMax * 2)
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val decoded = resolver.openInputStream(uri)?.use { stream ->
            BitmapFactory.decodeStream(stream, null, decodeOptions)
        } ?: throw IllegalStateException("Failed to decode selected image.")

        var oriented = decoded
        try {
            oriented = applyExifOrientation(decoded, orientation)
            val scaled = scaleDownToBounds(oriented, safeMax, safeMax)
            try {
                val out = ByteArrayOutputStream()
                if (!scaled.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                    throw IllegalStateException("PNG compression failed.")
                }
                return out.toByteArray()
            } finally {
                if (scaled !== oriented) {
                    scaled.recycle()
                }
            }
        } finally {
            if (oriented !== decoded) {
                oriented.recycle()
            }
            decoded.recycle()
        }
    }

    /**
     * Produces a lightweight preview JPEG (`<= 360x640`) for the Flutter Settings live preview card.
     */
    fun createPreviewJpeg(
        rawJpeg: ByteArray,
        maxWidth: Int = 360,
        maxHeight: Int = 640,
    ): ByteArray {
        val decoded = BitmapFactory.decodeByteArray(rawJpeg, 0, rawJpeg.size)
            ?: throw IllegalArgumentException("Unable to decode lock-screen base image.")
        try {
            val scaled = scaleDownToBounds(decoded, maxWidth, maxHeight)
            try {
                val out = ByteArrayOutputStream()
                if (!scaled.compress(Bitmap.CompressFormat.JPEG, 82, out)) {
                    throw IllegalStateException("Preview JPEG compression failed.")
                }
                return out.toByteArray()
            } finally {
                if (scaled !== decoded) {
                    scaled.recycle()
                }
            }
        } finally {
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

    private fun centerCrop16x9(bitmap: Bitmap): Bitmap =
        centerCropToAspect(bitmap, TARGET_ASPECT)

    private fun centerCropToAspect(bitmap: Bitmap, targetAspect: Double): Bitmap {
        val w = bitmap.width
        val h = bitmap.height
        val currentAspect = w.toDouble() / h.toDouble()
        if (kotlin.math.abs(currentAspect - targetAspect) < 0.01) {
            return bitmap
        }
        val cropW: Int
        val cropH: Int
        if (currentAspect > targetAspect) {
            cropH = h
            cropW = min(w, (h * targetAspect).roundToInt().coerceAtLeast(1))
        } else {
            cropW = w
            cropH = min(h, (w / targetAspect).roundToInt().coerceAtLeast(1))
        }
        val x = ((w - cropW) / 2).coerceAtLeast(0)
        val y = ((h - cropH) / 2).coerceAtLeast(0)
        return Bitmap.createBitmap(bitmap, x, y, cropW, cropH)
    }

    private fun scaleDownIfNeeded(bitmap: Bitmap): Bitmap =
        scaleDownToBounds(bitmap, MAX_WIDTH, MAX_HEIGHT)

    private fun scaleDownToBounds(bitmap: Bitmap, maxW: Int, maxH: Int): Bitmap {
        if (bitmap.width <= maxW && bitmap.height <= maxH) {
            return bitmap
        }
        val ratio = min(
            maxW.toDouble() / bitmap.width.toDouble(),
            maxH.toDouble() / bitmap.height.toDouble(),
        )
        val targetW = (bitmap.width * ratio).roundToInt().coerceAtLeast(1)
        val targetH = (bitmap.height * ratio).roundToInt().coerceAtLeast(1)
        return Bitmap.createScaledBitmap(bitmap, targetW, targetH, true)
    }
}
