package one.aml.gallery

import android.Manifest
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.ArrayList
import java.util.LinkedHashSet

class MainActivity : FlutterFragmentActivity() {
    private var pendingWrite: MethodChannel.Result? = null
    private var pendingUris: List<Uri> = emptyList()
    private var pendingCode: Int = 0
    private var pendingKind: MediaStoreTrash.WriteKind? = null
    private var pendingFactory: ((List<Uri>) -> android.app.PendingIntent)? = null
    private var askedAllFiles = false
    private var firstRunInFlight = false
    private var pendingFirstRun: MethodChannel.Result? = null
    override fun onCreate(savedInstanceState: Bundle?) {
        GalleryEngine.get(this)
        super.onCreate(savedInstanceState)
        collectIncoming(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        collectIncoming(intent)
    }

    override fun getCachedEngineId(): String = GalleryEngine.ID

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        return GalleryEngine.get(this)
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onResume() {
        super.onResume()
        ensureFirstRunPermissions()
        OneDropP2p.onActivityResumed(this)
    }

    fun firstRunBusy(): Boolean = firstRunInFlight

    fun ensureFirstRunPermissions(result: MethodChannel.Result? = null) {
        if (result != null) pendingFirstRun = result
        if (firstRunInFlight) return
        val missing = missingFirstRunRuntime()
        if (missing.isEmpty()) {
            maybeRequestOverlay()
            completeFirstRun()
            return
        }
        firstRunInFlight = true
        ActivityCompat.requestPermissions(
            this,
            missing,
            FIRST_RUN_REQUEST,
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        DeviceBridge.bindActivity(this)
    }

    fun requestAirGrabOverlay(force: Boolean = false) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        if (Settings.canDrawOverlays(this)) {
            markOverlayAsked()
            return
        }
        if (!force && overlayAsked()) return
        markOverlayAsked()
        startActivity(
            Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:$packageName"),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }

    fun requestCameraPermission() {
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.CAMERA),
            AirGrabTracker.CAMERA_REQUEST,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == FIRST_RUN_REQUEST) {
            firstRunInFlight = false
            val cam = permissions.indexOf(Manifest.permission.CAMERA)
            if (cam >= 0) {
                AirGrabTracker.onPermission(
                    cam < grantResults.size &&
                        grantResults[cam] == PackageManager.PERMISSION_GRANTED,
                )
            }
            OneDropP2p.onPermissionResult()
            maybeRequestOverlay()
            completeFirstRun()
            return
        }
        if (requestCode == AirGrabTracker.CAMERA_REQUEST) {
            AirGrabTracker.onPermission(
                grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED,
            )
        }
        if (requestCode == OneDropP2p.PERMISSION_REQUEST) {
            OneDropP2p.onPermissionResult()
        }
    }

    fun requestListenNotifications() {
        if (Build.VERSION.SDK_INT < 33) return
        if (
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ActivityCompat.requestPermissions(
            this,
            arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
            NOTIFY_REQUEST,
        )
    }

    internal fun deviceName(): String {
        val fromSettings = try {
            Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME)
        } catch (_: Exception) {
            null
        }
        if (!fromSettings.isNullOrBlank()) return fromSettings.trim()
        val model = Build.MODEL?.trim().orEmpty()
        if (model.isNotEmpty()) return model
        return Build.MANUFACTURER?.trim().orEmpty()
    }

    internal fun isPackageInstalled(id: String): Boolean {
        return try {
            packageManager.getPackageInfo(id, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }

    internal fun shareTextToMessageMe(text: String, result: MethodChannel.Result) {
        if (!isPackageInstalled(MESSAGEME)) {
            result.error("missing", "MessageMe is not installed", null)
            return
        }
        if (text.isBlank()) {
            result.error("empty", "No album link", null)
            return
        }
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
            setPackage(MESSAGEME)
        }
        try {
            startActivity(intent)
            result.success(true)
        } catch (error: Exception) {
            result.error("share", error.message, null)
        }
    }

    internal fun shareToMessageMe(paths: List<String>, result: MethodChannel.Result) {
        if (!isPackageInstalled(MESSAGEME)) {
            result.error("missing", "MessageMe is not installed", null)
            return
        }
        try {
            val uris = ArrayList<Uri>()
            for (path in paths) {
                val file = File(path)
                if (!file.exists()) continue
                uris.add(
                    FileProvider.getUriForFile(
                        this,
                        "$packageName.fileprovider",
                        file,
                    ),
                )
            }
            if (uris.isEmpty()) {
                result.error("empty", "No files to share", null)
                return
            }
            val intent = if (uris.size == 1) {
                Intent(Intent.ACTION_SEND).apply {
                    type = mimeFor(uris.first())
                    putExtra(Intent.EXTRA_STREAM, uris.first())
                    clipData = ClipData.newUri(contentResolver, "media", uris.first())
                }
            } else {
                Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                    type = "*/*"
                    putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                    val clip = ClipData.newUri(contentResolver, "media", uris.first())
                    for (i in 1 until uris.size) {
                        clip.addItem(ClipData.Item(uris[i]))
                    }
                    clipData = clip
                }
            }
            intent.setPackage(MESSAGEME)
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            for (uri in uris) {
                grantUriPermission(
                    MESSAGEME,
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }
            startActivity(intent)
            result.success(true)
        } catch (error: Exception) {
            result.error("share", error.message, null)
        }
    }

    internal fun mediaStoreSize(uriString: String): Long {
        if (uriString.isBlank()) return 0L
        return try {
            val uri = Uri.parse(uriString)
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (!cursor.moveToFirst()) return@use 0L
                val idx = cursor.getColumnIndex(OpenableColumns.SIZE)
                if (idx < 0 || cursor.isNull(idx)) 0L else cursor.getLong(idx)
            } ?: 0L
        } catch (_: Exception) {
            0L
        }
    }

    /** Copy a MediaStore / content URI into cache so Dart can open a File. */
    internal fun copyContentUri(uriString: String, name: String): String? {
        if (uriString.isBlank()) return null
        return try {
            val uri = Uri.parse(uriString)
            val safe = name
                .ifBlank { "drop-${System.currentTimeMillis()}" }
                .replace(Regex("[\\\\/:*?\"<>|]"), "_")
            val out = File(cacheDir, "onedrop-src-$safe")
            contentResolver.openInputStream(uri)?.use { input ->
                out.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            if (!out.exists() || out.length() <= 0L) {
                out.delete()
                return null
            }
            out.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    fun takePendingDropImports(): List<Map<String, String>> {
        return DropImportStore.take()
    }

    private fun collectIncoming(intent: Intent?) {
        if (intent == null) return
        if (intent.action == ACTION_DROP_IMPORT) {
            DropImportStore.ingest(this, intent)
            return
        }
        val action = intent.action
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) {
            return
        }
        val uris = ArrayList<Uri>()
        when (action) {
            Intent.ACTION_SEND -> {
                intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)?.let(uris::add)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                    ?.let(uris::addAll)
            }
        }
        for (uri in uris) {
            val mime = mimeFor(uri)
            if (!mime.startsWith("image/") && !mime.startsWith("video/")) continue
            val name = displayName(uri) ?: "shared-${System.currentTimeMillis()}"
            val path = copyContentUri(uri.toString(), name) ?: continue
            DropImportStore.add(
                path,
                if (mime.startsWith("video/")) "video" else "image",
            )
        }
    }

    private fun displayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0) return cursor.getString(index)
                }
            }
        return uri.lastPathSegment
    }

    private fun mimeFor(uri: Uri): String {
        val type = contentResolver.getType(uri)
        return if (type.isNullOrBlank()) "*/*" else type
    }

    internal fun trashUris(
        raw: List<String>,
        videos: List<Boolean>,
        result: MethodChannel.Result,
    ) {
        startMediaWrite(
            uris = resolveUris(raw, videos),
            requestCode = TRASH_REQUEST,
            kind = MediaStoreTrash.WriteKind.TRASH,
            result = result,
        ) { MediaStore.createTrashRequest(contentResolver, ArrayList(it), true) }
    }

    internal fun restoreUris(
        raw: List<String>,
        videos: List<Boolean>,
        result: MethodChannel.Result,
    ) {
        startMediaWrite(
            uris = resolveUris(raw, videos),
            requestCode = RESTORE_REQUEST,
            kind = MediaStoreTrash.WriteKind.RESTORE,
            result = result,
        ) { MediaStore.createTrashRequest(contentResolver, ArrayList(it), false) }
    }

    internal fun deleteUris(
        raw: List<String>,
        videos: List<Boolean>,
        result: MethodChannel.Result,
    ) {
        startMediaWrite(
            uris = resolveUris(raw, videos),
            requestCode = DELETE_REQUEST,
            kind = MediaStoreTrash.WriteKind.DELETE,
            result = result,
        ) { MediaStore.createDeleteRequest(contentResolver, ArrayList(it)) }
    }

    @Deprecated("MediaStore pending intents still report through onActivityResult")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == ALL_FILES_REQUEST) {
            val kind = pendingKind
            if (kind != null && MediaStoreTrash.apply(contentResolver, pendingUris, kind)) {
                finishWrite(true)
                return
            }
            launchPendingIntent()
            return
        }
        if (
            requestCode == TRASH_REQUEST ||
            requestCode == RESTORE_REQUEST ||
            requestCode == DELETE_REQUEST
        ) {
            finishWrite(resultCode == RESULT_OK)
        }
    }

    private fun resolveUris(raw: List<String>, videos: List<Boolean>): List<Uri> {
        return raw.mapIndexedNotNull { index, value ->
            val video = index < videos.size && videos[index]
            MediaStoreTrash.resolve(value, video)
        }.distinct()
    }

    private fun startMediaWrite(
        uris: List<Uri>,
        requestCode: Int,
        kind: MediaStoreTrash.WriteKind,
        result: MethodChannel.Result,
        request: (List<Uri>) -> android.app.PendingIntent,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            result.error("unsupported", "MediaStore trash needs Android 11+", null)
            return
        }
        if (uris.isEmpty()) {
            result.success(false)
            return
        }
        if (pendingWrite != null) {
            result.error("busy", "A MediaStore write is already waiting", null)
            return
        }
        if (MediaStoreTrash.apply(contentResolver, uris, kind)) {
            result.success(true)
            DeviceBridge.mediaStoreWriteFinished(true)
            return
        }
        pendingWrite = result
        pendingUris = uris
        pendingCode = requestCode
        pendingKind = kind
        pendingFactory = request
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            !Environment.isExternalStorageManager() &&
            !askedAllFiles &&
            requestAllFilesAccess()
        ) {
            askedAllFiles = true
            return
        }
        launchPendingIntent()
    }

    private fun requestAllFilesAccess(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION)
            intent.data = Uri.parse("package:$packageName")
            startActivityForResult(intent, ALL_FILES_REQUEST)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun launchPendingIntent() {
        val factory = pendingFactory
        val result = pendingWrite
        if (factory == null || result == null) {
            finishWrite(false)
            return
        }
        try {
            val pending = factory(pendingUris)
            startIntentSenderForResult(
                pending.intentSender,
                pendingCode,
                null,
                0,
                0,
                0,
            )
        } catch (error: Exception) {
            pendingWrite = null
            pendingUris = emptyList()
            pendingFactory = null
            pendingKind = null
            result.error("mediaWrite", error.message, null)
        }
    }

    private fun finishWrite(ok: Boolean) {
        val pending = pendingWrite
        pendingWrite = null
        pendingUris = emptyList()
        pendingFactory = null
        pendingKind = null
        pending?.success(ok)
        DeviceBridge.mediaStoreWriteFinished(ok)
    }

    companion object {
        const val MESSAGEME = "one.aml.messageme"
        const val ONEDROP = "one.aml.onedrop"
        const val ACTION_DROP_IMPORT = "one.aml.gallery.action.DROP_IMPORT"
        const val EXTRA_PATHS = "paths"
        const val EXTRA_KINDS = "kinds"
        private const val TRASH_REQUEST = 71
        private const val NOTIFY_REQUEST = 72
        private const val RESTORE_REQUEST = 73
        private const val DELETE_REQUEST = 74
        private const val ALL_FILES_REQUEST = 76
        private const val FIRST_RUN_REQUEST = 77
        private         const val PREF_ASKED_OVERLAY = "askedOverlay"

        fun isOneDropInstalled(context: Context): Boolean {
            return try {
                context.packageManager.getPackageInfo(ONEDROP, 0)
                true
            } catch (_: PackageManager.NameNotFoundException) {
                false
            }
        }
    }

    private fun missingFirstRunRuntime(): Array<String> {
        return firstRunRuntimePermissions().filter {
            checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }.toTypedArray()
    }

    private fun firstRunRuntimePermissions(): List<String> {
        val out = LinkedHashSet<String>()
        out.add(Manifest.permission.CAMERA)
        out.addAll(OneDropP2p.neededPermissions())
        if (Build.VERSION.SDK_INT >= 33) {
            out.add(Manifest.permission.POST_NOTIFICATIONS)
            out.add(Manifest.permission.READ_MEDIA_IMAGES)
            out.add(Manifest.permission.READ_MEDIA_VIDEO)
        } else {
            out.add(Manifest.permission.READ_EXTERNAL_STORAGE)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            out.add(Manifest.permission.ACCESS_MEDIA_LOCATION)
        }
        return out.toList()
    }

    private fun maybeRequestOverlay() {
        requestAirGrabOverlay(force = false)
    }

    private fun completeFirstRun() {
        firstRunInFlight = false
        val pending = pendingFirstRun
        pendingFirstRun = null
        pending?.success(true)
    }

    private fun overlayPrefs() =
        getSharedPreferences(DeviceBridge.PREFS, Context.MODE_PRIVATE)

    private fun overlayAsked(): Boolean =
        overlayPrefs().getBoolean(PREF_ASKED_OVERLAY, false)

    private fun markOverlayAsked() {
        overlayPrefs().edit().putBoolean(PREF_ASKED_OVERLAY, true).apply()
    }
}
