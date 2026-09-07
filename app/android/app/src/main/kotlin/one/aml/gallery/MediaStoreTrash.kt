package one.aml.gallery

import android.content.ContentUris
import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import java.util.concurrent.TimeUnit

/**
 * Phone Recently deleted = MediaStore IS_TRASHED (Android 11+) plus common
 * OEM recycle folders (HyperOS / Xiaomi Gallery). Default MediaStore queries
 * hide those rows unless [MediaStore.QUERY_ARG_MATCH_TRASHED] is set.
 */
object MediaStoreTrash {
    private val imageUri: Uri = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
    private val videoUri: Uri = MediaStore.Video.Media.EXTERNAL_CONTENT_URI
    private val filesUri: Uri = MediaStore.Files.getContentUri("external")

    fun resolve(raw: String, video: Boolean): Uri? {
        val value = raw.trim()
        if (value.isEmpty()) return null
        if (value.startsWith("content://", ignoreCase = true)) {
            return runCatching { Uri.parse(value) }.getOrNull()
        }
        val id = value.toLongOrNull() ?: return null
        val base = if (video) videoUri else imageUri
        return ContentUris.withAppendedId(base, id)
    }

    fun list(context: Context): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        val seen = HashSet<Long>()
        val rows = ArrayList<Map<String, Any?>>()
        collect(context, imageUri, video = false, match = MediaStore.MATCH_ONLY, seen = seen, rows = rows)
        collect(context, videoUri, video = true, match = MediaStore.MATCH_ONLY, seen = seen, rows = rows)
        collectFiles(context, MediaStore.MATCH_ONLY, seen, rows)
        collect(
            context,
            imageUri,
            video = false,
            match = MediaStore.MATCH_INCLUDE,
            extraWhere = recycleWhere(),
            seen = seen,
            rows = rows,
        )
        collect(
            context,
            videoUri,
            video = true,
            match = MediaStore.MATCH_INCLUDE,
            extraWhere = recycleWhere(),
            seen = seen,
            rows = rows,
        )
        rows.sortByDescending { it["deletedAtMs"] as? Long ?: 0L }
        return rows
    }

    private fun recycleWhere(): String {
        val path = MediaStore.MediaColumns.RELATIVE_PATH
        val name = MediaStore.MediaColumns.DISPLAY_NAME
        return """
            LOWER($path) LIKE '%recycle%'
            OR LOWER($path) LIKE '%globaltrash%'
            OR LOWER($path) LIKE '%.trashed%'
            OR LOWER($path) LIKE '%recentlydeleted%'
            OR LOWER($path) LIKE '%recently_deleted%'
            OR $name LIKE '.trashed-%'
        """.trimIndent()
    }

    private fun collect(
        context: Context,
        uri: Uri,
        video: Boolean,
        match: Int,
        seen: MutableSet<Long>,
        rows: MutableList<Map<String, Any?>>,
        extraWhere: String? = null,
    ) {
        val args = Bundle().apply {
            putInt(MediaStore.QUERY_ARG_MATCH_TRASHED, match)
            putString(ContentResolver.QUERY_ARG_SQL_SORT_ORDER, "${MediaStore.MediaColumns.DATE_MODIFIED} DESC")
            if (!extraWhere.isNullOrBlank()) {
                putString(ContentResolver.QUERY_ARG_SQL_SELECTION, extraWhere)
            }
        }
        val tried = projection(video)
        if (!read(context, uri, tried, args, video, seen, rows)) {
            val slim = tried.filter { it != MediaStore.MediaColumns.DATE_EXPIRES }.toTypedArray()
            read(context, uri, slim, args, video, seen, rows)
        }
    }

    private fun read(
        context: Context,
        uri: Uri,
        projection: Array<String>,
        args: Bundle,
        video: Boolean,
        seen: MutableSet<Long>,
        rows: MutableList<Map<String, Any?>>,
    ): Boolean {
        return try {
            context.contentResolver.query(uri, projection, args, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
                val nameIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
                val widthIdx = cursor.getColumnIndex(MediaStore.MediaColumns.WIDTH)
                val heightIdx = cursor.getColumnIndex(MediaStore.MediaColumns.HEIGHT)
                val modifiedIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
                val expiresIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_EXPIRES)
                val durationIdx = if (video) {
                    cursor.getColumnIndex(MediaStore.Video.Media.DURATION)
                } else {
                    -1
                }
                while (cursor.moveToNext()) {
                    val id = cursor.getLong(idIdx)
                    if (!seen.add(id)) continue
                    val expiresSec = if (expiresIdx >= 0 && !cursor.isNull(expiresIdx)) {
                        cursor.getLong(expiresIdx)
                    } else {
                        0L
                    }
                    val modifiedSec = if (modifiedIdx >= 0 && !cursor.isNull(modifiedIdx)) {
                        cursor.getLong(modifiedIdx)
                    } else {
                        0L
                    }
                    val durationMs = if (durationIdx >= 0 && !cursor.isNull(durationIdx)) {
                        cursor.getLong(durationIdx)
                    } else {
                        0L
                    }
                    rows.add(
                        mapOf(
                            "id" to id.toString(),
                            "uri" to ContentUris.withAppendedId(uri, id).toString(),
                            "name" to cursor.string(nameIdx).ifBlank { id.toString() },
                            "video" to video,
                            "width" to cursor.intOrZero(widthIdx),
                            "height" to cursor.intOrZero(heightIdx),
                            "durationMs" to durationMs,
                            "deletedAtMs" to deletedAtMs(expiresSec, modifiedSec),
                        ),
                    )
                }
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun collectFiles(
        context: Context,
        match: Int,
        seen: MutableSet<Long>,
        rows: MutableList<Map<String, Any?>>,
    ) {
        val projection = arrayOf(
            MediaStore.Files.FileColumns._ID,
            MediaStore.Files.FileColumns.DISPLAY_NAME,
            MediaStore.Files.FileColumns.WIDTH,
            MediaStore.Files.FileColumns.HEIGHT,
            MediaStore.Files.FileColumns.DATE_MODIFIED,
            MediaStore.Files.FileColumns.DATE_EXPIRES,
            MediaStore.Files.FileColumns.DURATION,
            MediaStore.Files.FileColumns.MEDIA_TYPE,
        )
        val args = Bundle().apply {
            putInt(MediaStore.QUERY_ARG_MATCH_TRASHED, match)
            putString(
                ContentResolver.QUERY_ARG_SQL_SELECTION,
                "${MediaStore.Files.FileColumns.MEDIA_TYPE}=? OR ${MediaStore.Files.FileColumns.MEDIA_TYPE}=?",
            )
            putStringArray(
                ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS,
                arrayOf(
                    MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),
                    MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString(),
                ),
            )
            putString(
                ContentResolver.QUERY_ARG_SQL_SORT_ORDER,
                "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC",
            )
        }
        try {
            context.contentResolver.query(filesUri, projection, args, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns._ID)
                val nameIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DISPLAY_NAME)
                val widthIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.WIDTH)
                val heightIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.HEIGHT)
                val modifiedIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATE_MODIFIED)
                val expiresIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATE_EXPIRES)
                val durationIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DURATION)
                val typeIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.MEDIA_TYPE)
                while (cursor.moveToNext()) {
                    val id = cursor.getLong(idIdx)
                    if (!seen.add(id)) continue
                    val video = typeIdx >= 0 &&
                        cursor.getInt(typeIdx) == MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO
                    val base = if (video) videoUri else imageUri
                    val expiresSec = if (expiresIdx >= 0 && !cursor.isNull(expiresIdx)) {
                        cursor.getLong(expiresIdx)
                    } else {
                        0L
                    }
                    val modifiedSec = if (modifiedIdx >= 0 && !cursor.isNull(modifiedIdx)) {
                        cursor.getLong(modifiedIdx)
                    } else {
                        0L
                    }
                    rows.add(
                        mapOf(
                            "id" to id.toString(),
                            "uri" to ContentUris.withAppendedId(base, id).toString(),
                            "name" to cursor.string(nameIdx).ifBlank { id.toString() },
                            "video" to video,
                            "width" to cursor.intOrZero(widthIdx),
                            "height" to cursor.intOrZero(heightIdx),
                            "durationMs" to cursor.longOrZero(durationIdx),
                            "deletedAtMs" to deletedAtMs(expiresSec, modifiedSec),
                        ),
                    )
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun projection(video: Boolean): Array<String> {
        val cols = mutableListOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.WIDTH,
            MediaStore.MediaColumns.HEIGHT,
            MediaStore.MediaColumns.DATE_MODIFIED,
            MediaStore.MediaColumns.DATE_EXPIRES,
            MediaStore.MediaColumns.RELATIVE_PATH,
        )
        if (video) cols.add(MediaStore.Video.Media.DURATION)
        return cols.toTypedArray()
    }

    private fun deletedAtMs(expiresSec: Long, modifiedSec: Long): Long {
        if (expiresSec > 0L) {
            val restored = expiresSec - TimeUnit.DAYS.toSeconds(30)
            if (restored > 0L) return TimeUnit.SECONDS.toMillis(restored)
        }
        if (modifiedSec > 0L) return TimeUnit.SECONDS.toMillis(modifiedSec)
        return System.currentTimeMillis()
    }

    private fun android.database.Cursor.string(index: Int): String {
        if (index < 0 || isNull(index)) return ""
        return getString(index).orEmpty()
    }

    private fun android.database.Cursor.intOrZero(index: Int): Int {
        if (index < 0 || isNull(index)) return 0
        return getInt(index)
    }

    private fun android.database.Cursor.longOrZero(index: Int): Long {
        if (index < 0 || isNull(index)) return 0L
        return getLong(index)
    }

    enum class WriteKind { TRASH, RESTORE, DELETE }

    /**
     * Honor's Allow dialog is [MediaStore.createTrashRequest]. Apps with
     * all-files access can set [MediaStore.MediaColumns.IS_TRASHED] directly.
     */
    fun apply(
        resolver: ContentResolver,
        uris: List<Uri>,
        kind: WriteKind,
    ): Boolean {
        if (uris.isEmpty()) return false
        return when (kind) {
            WriteKind.TRASH -> setTrashed(resolver, uris, true)
            WriteKind.RESTORE -> setTrashed(resolver, uris, false)
            WriteKind.DELETE -> delete(resolver, uris)
        }
    }

    fun setFavorite(
        resolver: ContentResolver,
        uris: List<Uri>,
        favorite: Boolean,
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || uris.isEmpty()) {
            return false
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.IS_FAVORITE, if (favorite) 1 else 0)
        }
        return updateAll(resolver, uris, values)
    }

    private fun setTrashed(
        resolver: ContentResolver,
        uris: List<Uri>,
        trash: Boolean,
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        val expires = System.currentTimeMillis() / 1000L + TimeUnit.DAYS.toSeconds(30)
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.IS_TRASHED, if (trash) 1 else 0)
            if (trash) {
                put(MediaStore.MediaColumns.DATE_EXPIRES, expires)
            } else {
                putNull(MediaStore.MediaColumns.DATE_EXPIRES)
            }
        }
        return updateAll(resolver, uris, values)
    }

    private fun delete(resolver: ContentResolver, uris: List<Uri>): Boolean {
        var ok = 0
        for (uri in uris) {
            try {
                if (resolver.delete(uri, null, null) > 0) ok++
            } catch (_: Exception) {
                return false
            }
        }
        return ok == uris.size
    }

    private fun updateAll(
        resolver: ContentResolver,
        uris: List<Uri>,
        values: ContentValues,
    ): Boolean {
        var ok = 0
        for (uri in uris) {
            try {
                if (resolver.update(uri, values, null, null) > 0) ok++
            } catch (_: Exception) {
                return false
            }
        }
        return ok == uris.size
    }
}
