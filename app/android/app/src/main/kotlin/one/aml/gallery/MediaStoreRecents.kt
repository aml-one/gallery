package one.aml.gallery

import android.content.ContentUris
import android.content.ContentResolver
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import kotlin.math.max

/**
 * Recents from [MediaStore.Images] and [MediaStore.Video] only.
 *
 * photo_manager lists [MediaStore.Files] (`external`). Honor/MagicOS often
 * returns zero rows there even when the Images and Video tables are full,
 * so Recents stayed on "Nothing here yet".
 */
object MediaStoreRecents {
    private val imageUri: Uri = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
    private val videoUri: Uri = MediaStore.Video.Media.EXTERNAL_CONTENT_URI

    fun list(context: Context): List<Map<String, Any?>> {
        val rows = ArrayList<Map<String, Any?>>(256)
        collect(context, imageUri, video = false, rows)
        collect(context, videoUri, video = true, rows)
        rows.sortByDescending { it["createdAtMs"] as? Long ?: 0L }
        return rows
    }

    private fun collect(
        context: Context,
        uri: Uri,
        video: Boolean,
        rows: MutableList<Map<String, Any?>>,
    ) {
        val projection = projection(video)
        if (!read(context, uri, projection, video, rows, useBundle = true) ||
            !hadRowsFor(uri, rows)
        ) {
            read(context, uri, projection, video, rows, useBundle = false)
        }
        if (!hadRowsFor(uri, rows)) {
            val slim = slimProjection(video)
            read(context, uri, slim, video, rows, useBundle = false)
        }
    }

    private fun hadRowsFor(uri: Uri, rows: List<Map<String, Any?>>): Boolean {
        val prefix = uri.toString()
        return rows.any { (it["uri"] as? String)?.startsWith(prefix) == true }
    }

    private fun projection(video: Boolean): Array<String> {
        val cols = arrayListOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.DATE_ADDED,
            MediaStore.MediaColumns.DATE_TAKEN,
            MediaStore.MediaColumns.WIDTH,
            MediaStore.MediaColumns.HEIGHT,
            MediaStore.MediaColumns.ORIENTATION,
            MediaStore.MediaColumns.RELATIVE_PATH,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            cols.add(MediaStore.MediaColumns.IS_FAVORITE)
        }
        if (video) cols.add(MediaStore.Video.Media.DURATION)
        return cols.toTypedArray()
    }

    private fun slimProjection(video: Boolean): Array<String> {
        val cols = arrayListOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.DATE_ADDED,
            MediaStore.MediaColumns.WIDTH,
            MediaStore.MediaColumns.HEIGHT,
        )
        if (video) cols.add(MediaStore.Video.Media.DURATION)
        return cols.toTypedArray()
    }

    private fun read(
        context: Context,
        uri: Uri,
        projection: Array<String>,
        video: Boolean,
        rows: MutableList<Map<String, Any?>>,
        useBundle: Boolean,
    ): Boolean {
        val sort = "${MediaStore.MediaColumns.DATE_ADDED} DESC"
        return try {
            val cursor = if (useBundle && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val args = Bundle().apply {
                    putString(ContentResolver.QUERY_ARG_SQL_SORT_ORDER, sort)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        putInt(MediaStore.QUERY_ARG_MATCH_TRASHED, MediaStore.MATCH_EXCLUDE)
                    }
                }
                context.contentResolver.query(uri, projection, args, null)
            } else {
                context.contentResolver.query(uri, projection, null, null, sort)
            }
            cursor?.use { drain(it, uri, video, rows) }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun drain(
        cursor: Cursor,
        uri: Uri,
        video: Boolean,
        rows: MutableList<Map<String, Any?>>,
    ) {
        val idIdx = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
        val nameIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
        val addedIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED)
        val takenIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_TAKEN)
        val widthIdx = cursor.getColumnIndex(MediaStore.MediaColumns.WIDTH)
        val heightIdx = cursor.getColumnIndex(MediaStore.MediaColumns.HEIGHT)
        val orientationIdx = cursor.getColumnIndex(MediaStore.MediaColumns.ORIENTATION)
        val pathIdx = cursor.getColumnIndex(MediaStore.MediaColumns.RELATIVE_PATH)
        val favoriteIdx = cursor.getColumnIndex(MediaStore.MediaColumns.IS_FAVORITE)
        val durationIdx = if (video) {
            cursor.getColumnIndex(MediaStore.Video.Media.DURATION)
        } else {
            -1
        }
        while (cursor.moveToNext()) {
            val id = cursor.getLong(idIdx)
            val addedSec = cursor.longOrZero(addedIdx)
            val taken = cursor.longOrZero(takenIdx)
            rows.add(
                mapOf(
                    "id" to id.toString(),
                    "uri" to ContentUris.withAppendedId(uri, id).toString(),
                    "name" to cursor.stringOr(nameIdx, id.toString()),
                    "video" to video,
                    "width" to cursor.intOrZero(widthIdx),
                    "height" to cursor.intOrZero(heightIdx),
                    "orientation" to cursor.intOrZero(orientationIdx),
                    "relativePath" to cursor.stringOr(pathIdx, ""),
                    "durationMs" to cursor.longOrZero(durationIdx),
                    "createdAtMs" to createdAtMs(taken, addedSec),
                    "favorite" to (favoriteIdx >= 0 && cursor.intOrZero(favoriteIdx) == 1),
                ),
            )
        }
    }

    private fun createdAtMs(taken: Long, addedSec: Long): Long {
        val takenMs = when {
            taken <= 0L -> 0L
            taken < 10_000_000_000L -> taken * 1000L
            else -> taken
        }
        val addedMs = when {
            addedSec <= 0L -> 0L
            addedSec < 10_000_000_000L -> addedSec * 1000L
            else -> addedSec
        }
        return max(takenMs, addedMs)
    }

    private fun Cursor.intOrZero(index: Int): Int {
        if (index < 0 || isNull(index)) return 0
        return getInt(index)
    }

    private fun Cursor.longOrZero(index: Int): Long {
        if (index < 0 || isNull(index)) return 0L
        return getLong(index)
    }

    private fun Cursor.stringOr(index: Int, fallback: String): String {
        if (index < 0 || isNull(index)) return fallback
        return getString(index)?.trim().orEmpty().ifBlank { fallback }
    }
}
