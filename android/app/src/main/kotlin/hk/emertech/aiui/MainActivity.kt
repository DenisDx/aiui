package hk.emertech.aiui

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Hosts the Dart `aiui/file_picker` platform contract.
 *
 * `openConfig` / `openAttachment` copy the chosen document to the app cache
 * and return its absolute path; cancelling returns `null`. `saveConfig` writes
 * the supplied text to the user-chosen document and returns `true`; cancelling
 * returns `false`. The Dart side treats both cancellations as ordinary
 * no-change outcomes, never as errors.
 */
class MainActivity : FlutterActivity() {
    private var pendingOpen: MethodChannel.Result? = null
    private var pendingSave: MethodChannel.Result? = null
    private var pendingSaveText: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "aiui/file_picker",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openConfig" -> openDocument(REQUEST_OPEN_CONFIG, result)
                "openAttachment" -> openDocument(REQUEST_OPEN_ATTACHMENT, result)
                "saveConfig" -> {
                    val name = call.argument<String>("name")
                    val text = call.argument<String>("text")
                    if (text == null) {
                        result.error("invalid_argument", "saveConfig needs text", null)
                        return@setMethodCallHandler
                    }
                    saveDocument(name, text, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun openDocument(requestCode: Int, result: MethodChannel.Result) {
        if (pendingOpen != null) {
            result.error("busy", "another open dialog is already active", null)
            return
        }
        pendingOpen = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            startActivityForResult(intent, requestCode)
        } catch (error: Exception) {
            pendingOpen = null
            result.error("picker_unavailable", error.message, null)
        }
    }

    private fun saveDocument(
        suggestedName: String?,
        text: String,
        result: MethodChannel.Result,
    ) {
        if (pendingSave != null) {
            result.error("busy", "another save dialog is already active", null)
            return
        }
        pendingSave = result
        pendingSaveText = text
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/json"
            putExtra(
                Intent.EXTRA_TITLE,
                suggestedName ?: "aiui-settings.json5",
            )
        }
        try {
            startActivityForResult(intent, REQUEST_SAVE_CONFIG)
        } catch (error: Exception) {
            pendingSave = null
            pendingSaveText = null
            result.error("picker_unavailable", error.message, null)
        }
    }

    @Deprecated("FlutterActivity does not expose the Activity Result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            REQUEST_OPEN_CONFIG, REQUEST_OPEN_ATTACHMENT -> {
                val result = pendingOpen ?: return
                pendingOpen = null
                if (resultCode != Activity.RESULT_OK) {
                    result.success(null)
                    return
                }
                val uri = data?.data
                if (uri == null) {
                    result.success(null)
                    return
                }
                val path = copyToCache(uri)
                if (path == null) {
                    result.error("read_failed", "the selected file could not be read", null)
                } else {
                    result.success(path)
                }
            }
            REQUEST_SAVE_CONFIG -> {
                val result = pendingSave ?: return
                val text = pendingSaveText
                pendingSave = null
                pendingSaveText = null
                if (resultCode != Activity.RESULT_OK || text == null) {
                    result.success(false)
                    return
                }
                val uri = data?.data
                if (uri == null) {
                    result.success(false)
                    return
                }
                try {
                    contentResolver.openOutputStream(uri)?.use { stream ->
                        stream.write(text.toByteArray(Charsets.UTF_8))
                    } ?: throw IllegalStateException("no output stream")
                    result.success(true)
                } catch (error: Exception) {
                    result.error("write_failed", error.message, null)
                }
            }
        }
    }

    /** Copies [uri] into the cache and returns a file path Dart can read. */
    private fun copyToCache(uri: Uri): String? {
        val name = displayName(uri) ?: "picked"
        val safeName = name.substringAfterLast('/').substringAfterLast('\\')
        val file = File(
            cacheDir,
            "picker_${System.currentTimeMillis()}_$safeName",
        )
        return try {
            contentResolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            file.absolutePath
        } catch (error: Exception) {
            file.delete()
            null
        }
    }

    private fun displayName(uri: Uri): String? {
        if (uri.scheme != "content") return uri.lastPathSegment
        return try {
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && cursor.moveToFirst()) cursor.getString(index) else null
            }
        } catch (error: Exception) {
            null
        }
    }

    companion object {
        private const val REQUEST_OPEN_CONFIG = 0x4A11
        private const val REQUEST_OPEN_ATTACHMENT = 0x4A12
        private const val REQUEST_SAVE_CONFIG = 0x4A13
    }
}
