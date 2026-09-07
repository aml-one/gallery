package one.aml.gallery

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Surface
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.FlutterJNI
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.embedding.engine.loader.FlutterLoader
import io.flutter.FlutterInjector
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.GeneratedPluginRegistrant
import java.lang.ref.WeakReference
import java.nio.ByteBuffer
import java.util.concurrent.Executors

object GalleryEngine {
    const val ID = "gallery"
    private const val TAG = "GalleryEngine"
    private const val RECOVER_MS = 2500L
    private val main = Handler(Looper.getMainLooper())
    private var lastRecoverAt = 0L

    @Synchronized
    fun get(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        cache.get(ID)?.let { existing ->
            if (nativeAlive(existing)) return existing
            Log.w(TAG, "cached engine JNI is gone — replacing")
            drop(existing)
        }
        val app = context.applicationContext
        val loader: FlutterLoader = FlutterInjector.instance().flutterLoader()
        if (!loader.initialized()) {
            loader.startInitialization(app)
            loader.ensureInitializationComplete(app, null)
        }
        val engine = FlutterEngine(app, loader, GuardedFlutterJni())
        engine.addEngineLifecycleListener(
            object : FlutterEngine.EngineLifecycleListener {
                override fun onPreEngineRestart() {}
                override fun onEngineWillDestroy() {
                    cache.remove(ID)
                }
            },
        )
        GeneratedPluginRegistrant.registerWith(engine)
        DeviceBridge.attach(engine, app)
        AirGrabTracker.attach(engine, app)
        OneDropP2p.attach(engine, app)
        if (!engine.dartExecutor.isExecutingDart) {
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint.createDefault(),
            )
        }
        cache.put(ID, engine)
        return engine
    }

    @Synchronized
    fun discard() {
        drop(FlutterEngineCache.getInstance().get(ID) ?: return)
    }

    fun noteDetached() {
        val cached = FlutterEngineCache.getInstance().get(ID) ?: return
        Log.w(TAG, "JNI detached while a FlutterView still thought it was attached")
        drop(cached)
        val activity = DeviceBridge.activity() ?: return
        if (activity.isFinishing || activity.isDestroyed) return
        val now = SystemClock.uptimeMillis()
        if (now - lastRecoverAt < RECOVER_MS) return
        lastRecoverAt = now
        main.post {
            if (!activity.isFinishing && !activity.isDestroyed) {
                activity.recreate()
            }
        }
    }

    private fun drop(engine: FlutterEngine) {
        FlutterEngineCache.getInstance().remove(ID)
        try {
            engine.destroy()
        } catch (error: Exception) {
            Log.w(TAG, "engine.destroy after JNI detach", error)
        }
    }

    private fun nativeAlive(engine: FlutterEngine): Boolean {
        return try {
            val field = FlutterEngine::class.java.getDeclaredField("flutterJNI")
            field.isAccessible = true
            val jni = field.get(engine) as FlutterJNI
            jni.isAttached
        } catch (_: Exception) {
            engine.dartExecutor.isExecutingDart
        }
    }
}

/**
 * USB unplug on HyperOS resizes the window after native has already detached.
 * FlutterView still thinks it is attached and [FlutterJNI.setViewportMetrics]
 * throws. Skip those calls instead of crashing.
 */
private class GuardedFlutterJni : FlutterJNI() {
    override fun setViewportMetrics(
        devicePixelRatio: Float,
        physicalWidth: Int,
        physicalHeight: Int,
        physicalPaddingTop: Int,
        physicalPaddingRight: Int,
        physicalPaddingBottom: Int,
        physicalPaddingLeft: Int,
        physicalViewInsetTop: Int,
        physicalViewInsetRight: Int,
        physicalViewInsetBottom: Int,
        physicalViewInsetLeft: Int,
        systemGestureInsetTop: Int,
        systemGestureInsetRight: Int,
        systemGestureInsetBottom: Int,
        systemGestureInsetLeft: Int,
        physicalTouchSlop: Int,
        displayFeaturesBounds: IntArray,
        displayFeaturesType: IntArray,
        displayFeaturesState: IntArray,
        minWidth: Int,
        maxWidth: Int,
        minHeight: Int,
        maxHeight: Int,
    ) {
        ifAlive("viewport") {
            super.setViewportMetrics(
                devicePixelRatio,
                physicalWidth,
                physicalHeight,
                physicalPaddingTop,
                physicalPaddingRight,
                physicalPaddingBottom,
                physicalPaddingLeft,
                physicalViewInsetTop,
                physicalViewInsetRight,
                physicalViewInsetBottom,
                physicalViewInsetLeft,
                systemGestureInsetTop,
                systemGestureInsetRight,
                systemGestureInsetBottom,
                systemGestureInsetLeft,
                physicalTouchSlop,
                displayFeaturesBounds,
                displayFeaturesType,
                displayFeaturesState,
                minWidth,
                maxWidth,
                minHeight,
                maxHeight,
            )
        }
    }

    override fun onSurfaceCreated(surface: Surface) {
        ifAlive("surfaceCreated") { super.onSurfaceCreated(surface) }
    }

    override fun onSurfaceWindowChanged(surface: Surface) {
        ifAlive("surfaceWindow") { super.onSurfaceWindowChanged(surface) }
    }

    override fun onSurfaceChanged(width: Int, height: Int) {
        ifAlive("surfaceChanged") { super.onSurfaceChanged(width, height) }
    }

    override fun onSurfaceDestroyed() {
        ifAlive("surfaceDestroyed") { super.onSurfaceDestroyed() }
    }

    override fun dispatchPointerDataPacket(buffer: ByteBuffer, position: Int) {
        ifAlive("pointer") { super.dispatchPointerDataPacket(buffer, position) }
    }

    private fun ifAlive(what: String, block: () -> Unit) {
        if (!isAttached) {
            Log.w("GalleryEngine", "skip $what: FlutterJNI not attached")
            GalleryEngine.noteDetached()
            return
        }
        try {
            block()
        } catch (error: RuntimeException) {
            if (error.message?.contains("not attached to native") == true) {
                Log.w("GalleryEngine", "skip $what after JNI detach", error)
                GalleryEngine.noteDetached()
                return
            }
            throw error
        }
    }
}

object DeviceBridge {
    const val CHANNEL = "one.aml.gallery/device"
    const val PREFS = "onedrop_listen"
    const val PREF_ENABLED = "enabled"

    private var activity: WeakReference<MainActivity>? = null
    private var app: Context? = null
    private var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()

    fun attach(engine: FlutterEngine, app: Context) {
        this.app = app.applicationContext
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel?.setMethodCallHandler { call, result ->
            val host = activity?.get()
            when (call.method) {
                "getSdkInt" -> result.success(Build.VERSION.SDK_INT)
                "getDeviceName" -> result.success(host?.deviceName() ?: "")
                "getManufacturer" ->
                    result.success(Build.MANUFACTURER?.trim().orEmpty())
                "isMessageMeInstalled" ->
                    result.success(host?.isPackageInstalled(MainActivity.MESSAGEME) ?: false)
                "isOneDropInstalled" -> {
                    val ctx = this.app ?: host
                    result.success(
                        ctx != null && MainActivity.isOneDropInstalled(ctx),
                    )
                }
                "listOneDropPeers" ->
                    result.success(listOneDropPeers(this.app ?: host))
                "takePendingDropImports" ->
                    result.success(host?.takePendingDropImports() ?: emptyList<Map<String, String>>())
                "shareToMessageMe" -> {
                    if (host == null) {
                        result.error("no_activity", "Gallery is not open", null)
                        return@setMethodCallHandler
                    }
                    host.shareToMessageMe(
                        call.argument<List<String>>("paths").orEmpty(),
                        result,
                    )
                }
                "shareTextToMessageMe" -> {
                    if (host == null) {
                        result.error("no_activity", "Gallery is not open", null)
                        return@setMethodCallHandler
                    }
                    host.shareTextToMessageMe(
                        call.argument<String>("text").orEmpty(),
                        result,
                    )
                }
                "listTrashedMedia" -> {
                    val ctx = this.app ?: host
                    if (ctx == null) {
                        result.error("no_context", "Cannot list trash", null)
                        return@setMethodCallHandler
                    }
                    io.execute {
                        val rows = runCatching { MediaStoreTrash.list(ctx) }.getOrElse { emptyList() }
                        main.post { result.success(rows) }
                    }
                }
                "listRecentsMedia" -> {
                    val ctx = this.app ?: host
                    if (ctx == null) {
                        result.error("no_context", "Cannot list Recents", null)
                        return@setMethodCallHandler
                    }
                    io.execute {
                        val rows = runCatching { MediaStoreRecents.list(ctx) }.getOrElse { emptyList() }
                        main.post { result.success(rows) }
                    }
                }
                "trashUris" -> {
                    if (host == null) {
                        result.error("no_activity", "Gallery is not open", null)
                        return@setMethodCallHandler
                    }
                    host.trashUris(
                        strings(call.argument("uris")),
                        bools(call.argument("videos")),
                        result,
                    )
                }
                "restoreUris" -> {
                    if (host == null) {
                        result.error("no_activity", "Gallery is not open", null)
                        return@setMethodCallHandler
                    }
                    host.restoreUris(
                        strings(call.argument("uris")),
                        bools(call.argument("videos")),
                        result,
                    )
                }
                "deleteUris" -> {
                    if (host == null) {
                        result.error("no_activity", "Gallery is not open", null)
                        return@setMethodCallHandler
                    }
                    host.deleteUris(
                        strings(call.argument("uris")),
                        bools(call.argument("videos")),
                        result,
                    )
                }
                "setFavoriteUris" -> {
                    val ctx = this.app ?: host
                    if (ctx == null) {
                        result.error("no_context", "Cannot favorite", null)
                        return@setMethodCallHandler
                    }
                    val favorite = call.argument<Boolean>("favorite") ?: false
                    val refs = strings(call.argument("uris"))
                    val videos = bools(call.argument("videos"))
                    io.execute {
                        val uris = refs.mapIndexedNotNull { index, value ->
                            val video = index < videos.size && videos[index]
                            MediaStoreTrash.resolve(value, video)
                        }.distinct()
                        val ok = MediaStoreTrash.setFavorite(
                            ctx.contentResolver,
                            uris,
                            favorite,
                        )
                        main.post { result.success(ok) }
                    }
                }
                "mediaStoreSize" -> {
                    val uri = call.argument<String>("uri").orEmpty()
                    result.success(host?.mediaStoreSize(uri) ?: 0L)
                }
                "copyContentUri" -> {
                    val uri = call.argument<String>("uri").orEmpty()
                    val name = call.argument<String>("name").orEmpty()
                    io.execute {
                        val path = host?.copyContentUri(uri, name)
                        main.post { result.success(path) }
                    }
                }
                "loadThumbnail" -> {
                    val ctx = this.app ?: host
                    if (ctx == null) {
                        result.error("no_context", "Cannot load thumbnail", null)
                        return@setMethodCallHandler
                    }
                    val id = call.argument<String>("id").orEmpty()
                    val video = call.argument<Boolean>("video") ?: false
                    val size = call.argument<Int>("size") ?: 384
                    ThumbLoader.loadAsync(ctx, id, video, size) { bytes ->
                        main.post { result.success(bytes) }
                    }
                }
                "startOneDropListen" -> {
                    val ctx = this.app ?: host
                    if (ctx == null) {
                        result.error("no_context", "Cannot start OneDrop listen", null)
                        return@setMethodCallHandler
                    }
                    if (MainActivity.isOneDropInstalled(ctx)) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    setListenEnabled(ctx, true)
                    host?.requestListenNotifications()
                    OneDropListenService.start(ctx)
                    result.success(true)
                }
                "stopOneDropListen" -> {
                    val ctx = this.app ?: host
                    if (ctx != null) {
                        setListenEnabled(ctx, false)
                        OneDropListenService.stop(ctx)
                    }
                    result.success(true)
                }
                "notifyIncomingDrop" -> {
                    val ctx = this.app ?: host
                    if (ctx == null) {
                        result.error("no_context", "Cannot notify", null)
                        return@setMethodCallHandler
                    }
                    OneDropListenService.notifyIncoming(
                        ctx,
                        call.argument<String>("offerId").orEmpty(),
                        call.argument<String>("peerName").orEmpty(),
                        call.argument<String>("summary").orEmpty(),
                    )
                    result.success(true)
                }
                "cancelIncomingDrop" -> {
                    val ctx = this.app ?: host
                    if (ctx != null) {
                        OneDropListenService.cancelIncoming(
                            ctx,
                            call.argument<String>("offerId").orEmpty(),
                        )
                    }
                    result.success(true)
                }
                "notifyDropReceived" -> {
                    val ctx = this.app ?: host
                    if (ctx != null) {
                        OneDropListenService.notifyReceived(
                            ctx,
                            call.argument<String>("message").orEmpty(),
                        )
                    }
                    result.success(true)
                }
                "notifyAirGrabCatch" -> {
                    val ctx = this.app ?: host
                    if (ctx != null) {
                        OneDropListenService.notifyAirGrabCatch(
                            ctx,
                            call.argument<String>("message").orEmpty(),
                            call.argument<Boolean>("locked") ?: false,
                        )
                    }
                    result.success(true)
                }
                "setAirGrabCatchLocked" -> {
                    val ctx = this.app ?: host
                    if (ctx != null) {
                        OneDropListenService.setAirGrabCatchLocked(
                            ctx,
                            call.argument<Boolean>("locked") ?: false,
                        )
                    }
                    result.success(true)
                }
                "hideAirGrabCatch" -> {
                    val ctx = this.app ?: host
                    if (ctx != null) {
                        OneDropListenService.hideAirGrabCatch(ctx)
                    }
                    result.success(true)
                }
                "requestAirGrabOverlay" -> {
                    host?.requestAirGrabOverlay(
                        call.argument<Boolean>("force") ?: false,
                    )
                    result.success(true)
                }
                "ensureFirstRunPermissions" -> {
                    if (host == null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    host.ensureFirstRunPermissions(result)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun bindActivity(activity: MainActivity) {
        this.activity = WeakReference(activity)
    }

    fun activity(): MainActivity? = activity?.get()

    fun setListenEnabled(context: Context, enabled: Boolean) {
        context.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(PREF_ENABLED, enabled)
            .apply()
    }

    fun listenEnabled(context: Context): Boolean {
        return context.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean(PREF_ENABLED, false)
    }

    fun mediaStoreWriteFinished(ok: Boolean) {
        main.post {
            invoke("mediaStoreWriteFinished", ok)
        }
    }

    private fun strings(raw: Any?): List<String> {
        val list = raw as? List<*> ?: return emptyList()
        return list.mapNotNull { it as? String }
    }

    private fun bools(raw: Any?): List<Boolean> {
        val list = raw as? List<*> ?: return emptyList()
        return list.map { it == true }
    }

    fun decideDrop(offerId: String, accept: Boolean) {
        main.post {
            invoke(
                "decideDrop",
                mapOf("offerId" to offerId, "accept" to accept),
            )
        }
    }

    private fun invoke(method: String, arguments: Any?) {
        try {
            channel?.invokeMethod(method, arguments)
        } catch (error: RuntimeException) {
            if (error.message?.contains("not attached to native") == true) {
                GalleryEngine.noteDetached()
                return
            }
            throw error
        }
    }

    fun openGallery(context: Context) {
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        context.startActivity(intent)
    }

    fun listOneDropPeers(ctx: Context?): List<Map<String, Any>> {
        if (ctx == null || !MainActivity.isOneDropInstalled(ctx)) return emptyList()
        val uri = Uri.parse("content://one.aml.onedrop.peers/nearby")
        return try {
            ctx.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndex("id")
                val nameIdx = cursor.getColumnIndex("name")
                val hostIdx = cursor.getColumnIndex("host")
                val portIdx = cursor.getColumnIndex("port")
                if (idIdx < 0 || hostIdx < 0 || portIdx < 0) return@use emptyList()
                val rows = ArrayList<Map<String, Any>>()
                while (cursor.moveToNext()) {
                    val id = cursor.getString(idIdx) ?: continue
                    val host = cursor.getString(hostIdx) ?: continue
                    val port = cursor.getInt(portIdx)
                    if (id.isBlank() || host.isBlank() || port <= 0) continue
                    rows.add(
                        mapOf(
                            "id" to id,
                            "name" to (if (nameIdx >= 0) cursor.getString(nameIdx) ?: "" else ""),
                            "host" to host,
                            "port" to port,
                        ),
                    )
                }
                rows
            } ?: emptyList()
        } catch (_: Exception) {
            emptyList()
        }
    }
}
