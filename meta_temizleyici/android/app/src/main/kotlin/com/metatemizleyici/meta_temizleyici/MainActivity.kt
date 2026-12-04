package com.metatemizleyici.meta_temizleyici

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Diğer uygulamalardan paylaşılan metni (Instagram bağlantısı) ve
 * fotoğraf/videoları Flutter tarafına iletir. Paylaşılan içerik
 * uygulamanın önbellek klasörüne kopyalanır, orijinale dokunulmaz.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "meta_temizleyici/share"
    private var channel: MethodChannel? = null
    private var pending: Map<String, Any?>? = null
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "getInitialShare") {
                    val intent = intent
                    if (intent == null || !isShare(intent)) {
                        result.success(null)
                    } else {
                        setIntent(Intent(Intent.ACTION_MAIN))
                        readShare(intent) { result.success(it) }
                    }
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (isShare(intent)) {
            readShare(intent) { channel?.invokeMethod("onShare", it) }
        }
    }

    private fun isShare(i: Intent) =
        i.action == Intent.ACTION_SEND || i.action == Intent.ACTION_SEND_MULTIPLE

    private fun readShare(intent: Intent, done: (Map<String, Any?>) -> Unit) {
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        val uris = mutableListOf<Uri>()
        if (intent.action == Intent.ACTION_SEND) {
            streamExtra(intent)?.let { uris.add(it) }
        } else {
            streamListExtra(intent)?.let { uris.addAll(it) }
        }
        io.execute {
            val dir = File(cacheDir, "shared").apply { mkdirs() }
            val files = uris.mapNotNull { uri -> copyToCache(uri, dir) }
            main.post { done(mapOf("text" to text, "files" to files)) }
        }
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(i: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else i.getParcelableExtra(Intent.EXTRA_STREAM)

    @Suppress("DEPRECATION")
    private fun streamListExtra(i: Intent): List<Uri>? =
        if (Build.VERSION.SDK_INT >= 33) i.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else i.getParcelableArrayListExtra(Intent.EXTRA_STREAM)

    private fun copyToCache(uri: Uri, dir: File): String? = try {
        var name = "paylasilan_${System.currentTimeMillis()}"
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst() && !c.isNull(0)) name = c.getString(0)
        }
        name = name.replace(Regex("[/\\\\]"), "_")
        var out = File(dir, name)
        var n = 1
        while (out.exists()) out = File(dir, "${n++}_$name")
        contentResolver.openInputStream(uri)?.use { input ->
            out.outputStream().use { input.copyTo(it) }
        }
        out.absolutePath
    } catch (e: Exception) {
        null
    }
}
