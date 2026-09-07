package one.aml.gallery

import android.content.Context
import android.content.Intent
import android.net.Uri
import java.io.File
import java.util.ArrayList
import java.util.HashMap

/** Queue of files OneDrop (or the share sheet) handed Gallery to import. */
object DropImportStore {
    private val lock = Any()
    private val pending = ArrayList<HashMap<String, String>>()

    fun add(path: String, kind: String) {
        if (path.isBlank()) return
        synchronized(lock) {
            pending.add(hashMapOf("path" to path, "kind" to kind.ifBlank { "image" }))
        }
    }

    fun take(): List<Map<String, String>> {
        synchronized(lock) {
            val copy = pending.toList()
            pending.clear()
            return copy
        }
    }

    fun ingest(context: Context, intent: Intent?) {
        if (intent == null) return
        if (intent.action != MainActivity.ACTION_DROP_IMPORT) return
        val kinds = intent.getStringArrayExtra(MainActivity.EXTRA_KINDS) ?: emptyArray()
        val uris = intent.getStringArrayExtra(EXTRA_URIS)?.mapNotNull { raw ->
            runCatching { Uri.parse(raw) }.getOrNull()
        }.orEmpty().toMutableList()
        intent.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i).uri?.let(uris::add)
            }
        }
        for (i in uris.indices) {
            val uri = uris[i]
            if (uri.authority != ONEDROP_FILE_PROVIDER) continue
            val kind = kinds.getOrNull(i) ?: guessKind(context, uri)
            val copied = copyUri(context, uri) ?: continue
            add(copied.absolutePath, kind)
        }
    }

    private fun guessKind(context: Context, uri: Uri): String {
        val type = context.contentResolver.getType(uri) ?: return "image"
        return if (type.startsWith("video/")) "video" else "image"
    }

    private fun copyUri(context: Context, uri: Uri): File? {
        return try {
            val name = uri.lastPathSegment
                ?.substringAfterLast('/')
                ?.ifBlank { null }
                ?: "drop-${System.currentTimeMillis()}"
            val safe = name.replace(Regex("[\\\\/:*?\"<>|]"), "_")
            val out = File(importDir(context), "onedrop-$safe")
            context.contentResolver.openInputStream(uri)?.use { input ->
                out.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            if (!out.exists() || out.length() <= 0L) {
                out.delete()
                return null
            }
            out
        } catch (_: Exception) {
            null
        }
    }

    private fun importDir(context: Context): File {
        val dir = File(context.cacheDir, "drop-import")
        dir.mkdirs()
        return dir
    }

    const val EXTRA_URIS = "uris"
    private const val ONEDROP_FILE_PROVIDER = "one.aml.onedrop.fileprovider"
}
