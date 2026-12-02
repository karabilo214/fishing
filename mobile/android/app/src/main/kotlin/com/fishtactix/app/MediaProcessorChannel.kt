package com.fishtactix.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorSpace
import android.graphics.Matrix
import android.graphics.Paint
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.exifinterface.media.ExifInterface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Fresh encoding never copies EXIF, GPS, XMP, IPTC or camera comments. */
class MediaProcessorChannel(messenger: BinaryMessenger, private val context: Context) {
    companion object { private val executor = Executors.newSingleThreadExecutor() }
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, "com.fishtactix.app/media").setMethodCallHandler { call, result ->
            if (call.method != "process") {
                result.notImplemented()
            } else {
                val args = call.arguments as? Map<*, *>
                executor.execute {
                    var stage = "input"
                    try {
                        val output = process(args ?: error("Invalid input")) { stage = it }
                        main.post { result.success(output) }
                    } catch (_: Throwable) {
                        // Do not log paths, metadata, image bytes or native exception text.
                        main.post { result.error("media_processing_$stage", "Image processing failed", null) }
                    }
                }
            }
        }
    }

    private fun process(args: Map<*, *>, stage: (String) -> Unit): Map<String, Any> {
        stage("private_path")
        val input = File(args["input"] as String).canonicalFile
        val output = File(args["output_directory"] as String).canonicalFile
        val root = File(context.filesDir, "private-media").canonicalPath + File.separator
        require(input.path.startsWith(root) && output.path.startsWith(root) && input.isFile)
        val edge = (args["edge"] as Number).toInt()
        val target = (args["target_bytes"] as Number).toInt()
        val quality = (args["initial_quality"] as Number).toInt()
        val floor = (args["floor_quality"] as Number).toInt()
        require(edge in 1..4096 && target > 0 && floor in 1..100 && quality in floor..100)
        output.mkdirs()
        stage("decode_bounds")
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(input.path, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0)
        if (bounds.outMimeType == "image/heif" || bounds.outMimeType == "image/heic") {
            require(Build.VERSION.SDK_INT >= 28)
        }
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2L) >= edge) sample *= 2
        val options = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
            inPreferredColorSpace = ColorSpace.get(ColorSpace.Named.SRGB)
        }
        stage("decode_pixels")
        val decoded = BitmapFactory.decodeFile(input.path, options) ?: error("Unsupported image")
        try {
            stage("orientation")
            val orientation = ExifInterface(input.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            val matrix = Matrix().apply {
                when (orientation) {
                    ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> setScale(-1f, 1f)
                    ExifInterface.ORIENTATION_ROTATE_180 -> setRotate(180f)
                    ExifInterface.ORIENTATION_FLIP_VERTICAL -> setScale(1f, -1f)
                    ExifInterface.ORIENTATION_TRANSPOSE -> { setRotate(90f); postScale(-1f, 1f) }
                    ExifInterface.ORIENTATION_ROTATE_90 -> setRotate(90f)
                    ExifInterface.ORIENTATION_TRANSVERSE -> { setRotate(-90f); postScale(-1f, 1f) }
                    ExifInterface.ORIENTATION_ROTATE_270 -> setRotate(-90f)
                }
            }
            val oriented = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
            try {
                stage("resize")
                val normalized = resizeSrgb(oriented, edge)
                try {
                    val thumb = resizeSrgb(normalized, 320)
                    try {
                        stage("encode")
                        return mapOf(
                            "processed" to encode(normalized, File(output, "processed.part"), target, quality, floor),
                            "thumbnail" to encode(thumb, File(output, "thumbnail.part"), 50 * 1024, 88, 80),
                        )
                    } finally { thumb.recycle() }
                } finally { normalized.recycle() }
            } finally { if (oriented !== decoded) oriented.recycle() }
        } finally { decoded.recycle() }
    }

    private fun resizeSrgb(input: Bitmap, edge: Int): Bitmap {
        val scale = min(1.0, edge.toDouble() / max(input.width, input.height))
        val width = max(1, (input.width * scale).roundToInt())
        val height = max(1, (input.height * scale).roundToInt())
        val output = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888, input.hasAlpha(), ColorSpace.get(ColorSpace.Named.SRGB))
        Canvas(output).drawBitmap(input, null, android.graphics.Rect(0, 0, width, height), Paint(Paint.FILTER_BITMAP_FLAG))
        return output
    }

    /** Only called on our fresh sRGB encoder output, never on the source file. */
    private fun stripFreshJpegMetadata(file: File) {
        val bytes = file.readBytes()
        require(bytes.size >= 4 && (bytes[0].toInt() and 255) == 255 &&
            (bytes[1].toInt() and 255) == 216)
        val clean = ByteArrayOutputStream(bytes.size)
        clean.write(bytes, 0, 2)
        var offset = 2
        while (offset < bytes.size) {
            val start = offset
            require((bytes[offset++].toInt() and 255) == 255)
            while (offset < bytes.size && (bytes[offset].toInt() and 255) == 255) offset++
            require(offset < bytes.size)
            val marker = bytes[offset++].toInt() and 255
            if (marker == 218 || marker == 217) {
                // Entropy-coded scan bytes are copied verbatim, including EOI.
                clean.write(bytes, start, bytes.size - start)
                FileOutputStream(file).use { clean.writeTo(it); it.fd.sync() }
                return
            }
            require(offset + 2 <= bytes.size)
            val length = ((bytes[offset].toInt() and 255) shl 8) or
                (bytes[offset + 1].toInt() and 255)
            require(length >= 2 && offset + length <= bytes.size)
            // Fresh sRGB pixels do not need ICC; retain only JFIF/Adobe framing.
            val metadata = marker in 224..239 && marker != 224 && marker != 238 || marker == 254
            if (!metadata) clean.write(bytes, start, offset + length - start)
            offset += length
        }
        error("Invalid fresh JPEG container")
    }

    /** Remove ancillary metadata from fresh WebP while retaining alpha pixels. */
    private fun stripFreshWebpMetadata(file: File) {
        val bytes = file.readBytes()
        require(bytes.size >= 12 && String(bytes, 0, 4, Charsets.US_ASCII) == "RIFF" &&
            String(bytes, 8, 4, Charsets.US_ASCII) == "WEBP")
        val chunks = ByteArrayOutputStream(bytes.size)
        var offset = 12
        while (offset + 8 <= bytes.size) {
            val kind = String(bytes, offset, 4, Charsets.US_ASCII)
            val size = (0..3).fold(0L) { value, index ->
                value or ((bytes[offset + 4 + index].toLong() and 255L) shl (index * 8))
            }
            val end = offset.toLong() + 8 + size + (size % 2)
            require(end <= bytes.size && size <= Int.MAX_VALUE)
            if (kind in setOf("VP8 ", "VP8L", "VP8X", "ALPH")) {
                val chunk = bytes.copyOfRange(offset, end.toInt())
                if (kind == "VP8X") {
                    require(size >= 10)
                    // Clear ICC/EXIF/XMP flags only; preserve alpha and canvas.
                    chunk[8] = (chunk[8].toInt() and 0xD3).toByte()
                }
                chunks.write(chunk)
            } else {
                require(kind in setOf("ICCP", "EXIF", "XMP "))
            }
            offset = end.toInt()
        }
        require(offset == bytes.size)
        val payload = chunks.toByteArray()
        val riffSize = payload.size.toLong() + 4
        FileOutputStream(file).use {
            it.write("RIFF".toByteArray(Charsets.US_ASCII))
            for (index in 0..3) it.write(((riffSize shr (index * 8)) and 255).toInt())
            it.write("WEBP".toByteArray(Charsets.US_ASCII))
            it.write(payload)
            it.fd.sync()
        }
    }

    private fun encode(bitmap: Bitmap, destination: File, target: Int, initial: Int, floor: Int): Map<String, Any> {
        val alpha = bitmap.hasAlpha()
        @Suppress("DEPRECATION")
        val format = if (!alpha) Bitmap.CompressFormat.JPEG else if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY else Bitmap.CompressFormat.WEBP
        var quality = initial
        while (true) {
            FileOutputStream(destination).use { require(bitmap.compress(format, quality, it)); it.fd.sync() }
            if (alpha) stripFreshWebpMetadata(destination) else stripFreshJpegMetadata(destination)
            if (destination.length() <= target || quality <= floor) break
            quality = max(floor, quality - 2)
        }
        return mapOf("path" to destination.path, "mime" to if (alpha) "image/webp" else "image/jpeg", "width" to bitmap.width, "height" to bitmap.height, "target_met" to (destination.length() <= target))
    }
}
