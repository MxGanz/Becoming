package io.github.mxganz.becoming

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException

class MainActivity : FlutterActivity() {
    private data class ImportRequest(val limit: Int, val result: MethodChannel.Result)
    private var pendingImport: ImportRequest? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "becoming/import")
            .setMethodCallHandler { call, result ->
                if (call.method != "pick") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pendingImport != null) {
                    result.error("busy", "A file picker is already open.", null)
                    return@setMethodCallHandler
                }
                val limit = call.argument<Int>("limit")
                if (limit == null || limit !in 1..(32 * 1024 * 1024)) {
                    result.error("invalid_limit", "Invalid import limit.", null)
                    return@setMethodCallHandler
                }
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    if (call.argument<Boolean>("photo") == true) {
                        type = "image/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/jpeg", "image/png"))
                    }
                }
                pendingImport = ImportRequest(limit, result)
                try {
                    startActivityForResult(intent, IMPORT_DOCUMENT)
                } catch (error: android.content.ActivityNotFoundException) {
                    pendingImport = null
                    result.error("picker_unavailable", "Could not open the file picker.", null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != IMPORT_DOCUMENT) return
        val request = pendingImport ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingImport = null
            request.result.success(null)
            return
        }

        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { source ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val count = source.read(buffer, 0, minOf(buffer.size, request.limit - output.size() + 1))
                        if (count == -1) break
                        if (count > request.limit - output.size()) throw ImportTooLarge()
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                } ?: throw IOException("Could not read the selected file.")
                finishImport { request.result.success(bytes) }
            } catch (error: ImportTooLarge) {
                finishImport { request.result.error("too_large", "The selected file exceeds the import limit.", null) }
            } catch (error: IOException) {
                finishImport { request.result.error("read_failed", "Could not read the selected file.", null) }
            } catch (error: SecurityException) {
                finishImport { request.result.error("read_failed", "Could not read the selected file.", null) }
            }
        }.start()
    }

    private fun finishImport(reply: () -> Unit) {
        runOnUiThread {
            pendingImport = null
            reply()
        }
    }

    private class ImportTooLarge : IOException()

    private companion object {
        const val IMPORT_DOCUMENT = 4578
    }
}
