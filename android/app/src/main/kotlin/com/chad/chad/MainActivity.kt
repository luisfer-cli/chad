package com.chad.chad

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var pendingExport: Pair<File, MethodChannel.Result>? = null
    private val exportRequest = 7315

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chad/workspace_documents")
            .setMethodCallHandler { call, result ->
                if (call.method != "savePgn") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pendingExport != null) {
                    result.error("busy", "An export is already open", null)
                    return@setMethodCallHandler
                }
                val file = call.argument<String>("path")?.let { runCatching { File(it).canonicalFile }.getOrNull() }
                val name = call.argument<String>("name")
                if (file == null || name == null || !file.isFile ||
                    !file.path.startsWith(File(applicationInfo.dataDir).canonicalPath + File.separator) ||
                    file.parentFile?.name?.startsWith(".pgn-export-") != true) {
                    result.error("source", "Invalid staged PGN", null)
                    return@setMethodCallHandler
                }
                pendingExport = file to result
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "application/x-chess-pgn"
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, exportRequest)
                } catch (_: Exception) {
                    pendingExport = null
                    result.error("picker", "No document picker is available", null)
                }
            }
    }

    @Deprecated("Uses the Android document picker via FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != exportRequest) return
        val (source, reply) = pendingExport ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingExport = null
            reply.success(false)
            return
        }
        Thread {
            val written = runCatching {
                contentResolver.openOutputStream(uri, "w").let { target ->
                    requireNotNull(target).use { output -> source.inputStream().use { it.copyTo(output) } }
                }
            }
            runOnUiThread {
                pendingExport = null
                if (written.isSuccess) reply.success(true)
                else reply.error("write", "Could not write the PGN document", null)
            }
        }.start()
    }
}
