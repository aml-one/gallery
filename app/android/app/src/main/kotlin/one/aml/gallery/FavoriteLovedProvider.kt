package one.aml.gallery

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.util.Base64
import org.json.JSONArray

/**
 * OneDrop reads Gallery Loved the same way Recents does: local loved /
 * unloved ids (SharedPreferences) plus the MediaStore flag on the phone.
 *
 * Only [MainActivity.ONEDROP] may query. Ids are MediaStore `_ID` strings.
 */
class FavoriteLovedProvider : ContentProvider() {
    override fun onCreate(): Boolean = true

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? {
        if (callingPackage != MainActivity.ONEDROP) return null
        val ctx = context ?: return null
        val loved = readIds(ctx, LOVED_KEY).toMutableSet()
        val unloved = readIds(ctx, UNLOVED_KEY)
        loved.removeAll(unloved)
        val cursor = MatrixCursor(COLUMNS)
        for (id in loved) {
            cursor.addRow(arrayOf(id, 1))
        }
        for (id in unloved) {
            cursor.addRow(arrayOf(id, 0))
        }
        return cursor
    }

    override fun getType(uri: Uri): String =
        "vnd.android.cursor.dir/vnd.one.aml.gallery.favorite"

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = 0

    companion object {
        const val AUTHORITY = "one.aml.gallery.favorites"
        val CONTENT_URI: Uri = Uri.parse("content://$AUTHORITY/loved")
        private val COLUMNS = arrayOf("id", "loved")
        private const val LOVED_KEY = "flutter.gallery.favorite_loved"
        private const val UNLOVED_KEY = "flutter.gallery.favorite_unloved"
        private const val PREFS = "FlutterSharedPreferences"
        private const val LIST_IDENTIFIER = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu"
        private const val JSON_LIST_IDENTIFIER = LIST_IDENTIFIER + "!"

        fun readIds(context: Context, key: String): List<String> {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            prefs.getStringSet(key, null)?.let { return it.filter { id -> id.isNotBlank() } }
            val raw = prefs.getString(key, null) ?: return emptyList()
            return decodeList(raw)
        }

        fun decodeList(raw: String): List<String> {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return emptyList()
            return try {
                when {
                    trimmed.startsWith(JSON_LIST_IDENTIFIER) ->
                        jsonIds(trimmed.substring(JSON_LIST_IDENTIFIER.length))
                    trimmed.startsWith("[") -> jsonIds(trimmed)
                    trimmed.startsWith(LIST_IDENTIFIER) -> {
                        val payload = trimmed.substring(LIST_IDENTIFIER.length)
                        if (payload.startsWith("[")) {
                            jsonIds(payload)
                        } else {
                            val decoded = String(
                                Base64.decode(payload, Base64.DEFAULT),
                                Charsets.UTF_8,
                            )
                            if (decoded.trim().startsWith("[")) jsonIds(decoded) else emptyList()
                        }
                    }
                    else -> emptyList()
                }
            } catch (_: Exception) {
                emptyList()
            }
        }

        private fun jsonIds(raw: String): List<String> {
            val arr = JSONArray(raw.trim())
            return (0 until arr.length()).mapNotNull { index ->
                arr.optString(index).trim().ifEmpty { null }
            }
        }
    }
}
