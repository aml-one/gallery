package one.aml.gallery

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Size
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min

/**
 * Grid thumbs. Small cells and videos use the OEM MediaStore cache
 * ([ContentResolver.loadThumbnail] / MINI_KIND). Featured stills sample
 * the original (JPEG/HEIC). If that fails, the MINI cache still fills
 * the 2×2 Recents tile instead of leaving it blank.
 */
object ThumbLoader {
    private val pool = Executors.newFixedThreadPool(3)
    private const val videoMax = 512
    private const val stillMax = 1440
    private const val oemStillMax = 512

    fun loadAsync(
        context: Context,
        id: String,
        video: Boolean,
        size: Int,
        onDone: (ByteArray?) -> Unit,
    ) {
        pool.execute {
            onDone(runCatching { load(context, id, video, size) }.getOrNull())
        }
    }

    fun load(context: Context, id: String, video: Boolean, size: Int): ByteArray? {
        val uri = uriFor(id, video) ?: return null
        val max = if (video) videoMax else stillMax
        val side = size.coerceIn(64, max)
        val bitmap = decode(context, uri, id, video, side) ?: return null
        return toJpeg(bitmap, if (side > oemStillMax) 90 else 85)
    }

    private fun decode(
        context: Context,
        uri: Uri,
        id: String,
        video: Boolean,
        side: Int,
    ): Bitmap? {
        if (!video && side > oemStillMax) {
            fromOriginal(context, uri, side)?.let { return it }
        }
        return oemThumb(context, uri, id, video, side.coerceAtMost(oemStillMax))
    }

    private fun oemThumb(
        context: Context,
        uri: Uri,
        id: String,
        video: Boolean,
        side: Int,
    ): Bitmap? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            runCatching {
                context.contentResolver.loadThumbnail(uri, Size(side, side), null)
            }.getOrNull()
        } else {
            legacyMini(context, id, video)
        }
    }

    /** Shortest side ≈ [side], so BoxFit.cover on a square cell stays sharp. */
    private fun fromOriginal(context: Context, uri: Uri, side: Int): Bitmap? {
        val raw = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            imageDecoder(context, uri, side)
        } else {
            sampledJpeg(context, uri, side)
        } ?: return null
        return downscale(raw, side)
    }

    private fun imageDecoder(context: Context, uri: Uri, side: Int): Bitmap? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return null
        return runCatching {
            val source = ImageDecoder.createSource(context.contentResolver, uri)
            ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE)
                decoder.setMemorySizePolicy(ImageDecoder.MEMORY_POLICY_LOW_RAM)
                val w = info.size.width
                val h = info.size.height
                val short = min(w, h).coerceAtLeast(1)
                val sample = sampleSize(short, side)
                if (sample > 1) decoder.setTargetSampleSize(sample)
                if (short > side) {
                    val scale = short.toFloat() / side
                    decoder.setTargetSize(
                        max(1, (w / scale).toInt()),
                        max(1, (h / scale).toInt()),
                    )
                }
            }
        }.getOrNull()?.let(::software)
    }

    private fun sampledJpeg(context: Context, uri: Uri, side: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, bounds)
        } ?: return null
        val short = min(bounds.outWidth, bounds.outHeight).coerceAtLeast(1)
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sampleSize(short, side)
        }
        return context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, opts)
        }
    }

    private fun downscale(src: Bitmap, side: Int): Bitmap {
        val soft = software(src)
        val short = min(soft.width, soft.height).coerceAtLeast(1)
        if (short <= side * 5 / 4) return soft
        val scale = side.toFloat() / short
        val w = max(1, (soft.width * scale).toInt())
        val h = max(1, (soft.height * scale).toInt())
        val scaled = runCatching {
            Bitmap.createScaledBitmap(soft, w, h, true)
        }.getOrNull() ?: return soft
        if (scaled != soft && !soft.isRecycled) soft.recycle()
        return software(scaled)
    }

    private fun software(src: Bitmap): Bitmap {
        if (Build.VERSION.SDK_INT < 26) return src
        if (src.config != Bitmap.Config.HARDWARE) return src
        val copy = runCatching {
            src.copy(Bitmap.Config.ARGB_8888, false)
        }.getOrNull() ?: return src
        if (!src.isRecycled) src.recycle()
        return copy
    }

    private fun toJpeg(bitmap: Bitmap, quality: Int): ByteArray? {
        val soft = software(bitmap)
        val bytes = ByteArrayOutputStream(64 * 1024)
        val ok = runCatching {
            soft.compress(Bitmap.CompressFormat.JPEG, quality, bytes)
        }.getOrDefault(false)
        if (!soft.isRecycled) soft.recycle()
        if (!ok) return null
        val out = bytes.toByteArray()
        return if (out.isEmpty()) null else out
    }

    private fun sampleSize(sourceShort: Int, want: Int): Int {
        var size = 1
        var dim = sourceShort
        while (dim / 2 >= want) {
            dim /= 2
            size *= 2
        }
        return size.coerceAtLeast(1)
    }

    private fun uriFor(id: String, video: Boolean): Uri? {
        if (id.startsWith("content:")) return Uri.parse(id)
        val mediaId = id.toLongOrNull() ?: return null
        val base = if (video) {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }
        return ContentUris.withAppendedId(base, mediaId)
    }

    @Suppress("DEPRECATION")
    private fun legacyMini(context: Context, id: String, video: Boolean): Bitmap? {
        val mediaId = id.toLongOrNull() ?: return null
        val cr = context.contentResolver
        return if (video) {
            MediaStore.Video.Thumbnails.getThumbnail(
                cr,
                mediaId,
                MediaStore.Video.Thumbnails.MINI_KIND,
                null,
            )
        } else {
            MediaStore.Images.Thumbnails.getThumbnail(
                cr,
                mediaId,
                MediaStore.Images.Thumbnails.MINI_KIND,
                null,
            )
        }
    }
}
