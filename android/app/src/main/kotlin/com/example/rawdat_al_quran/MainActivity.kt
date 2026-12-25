package com.example.rawdat_al_quran

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import android.util.Base64
import android.content.ComponentName
import android.content.pm.PackageManager

class MainActivity : FlutterActivity() {
    private val channelName = "rawdat_al_quran/file_access"
    private val seasonalChannelName = "rawdat_al_quran/seasonal_icon"
    private var pendingResult: MethodChannel.Result? = null
    private var pendingContent: String? = null
    private var pendingMode: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, seasonalChannelName).setMethodCallHandler { call, result ->
            if (call.method != "setSeasonalIcon") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val alias = when (call.argument<String>("logo")) {
                "ramadan" -> ".RamadanLauncher"
                "eid" -> ".EidLauncher"
                else -> ".NormalLauncher"
            }
            val aliases = listOf(".NormalLauncher", ".RamadanLauncher", ".EidLauncher")
            val packageManager = packageManager
            val target = ComponentName(this, "$packageName$alias")
            packageManager.setComponentEnabledSetting(target, PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
            aliases.filter { it != alias }.forEach {
                packageManager.setComponentEnabledSetting(ComponentName(this, "$packageName$it"), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
            }
            result.success(true)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            if (pendingResult != null) {
                result.error("BUSY", "عملية ملف أخرى قيد التنفيذ", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "saveBackup" -> {
                    pendingContent = call.argument<String>("content")
                    pendingMode = "save"
                    pendingResult = result
                    startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/json"
                        putExtra(Intent.EXTRA_TITLE, call.argument<String>("suggestedName") ?: "rawdat_backup.json")
                    }, 4101)
                }
                "saveBytes" -> {
                    pendingContent = call.argument<String>("bytesBase64")
                    pendingMode = "saveBytes"
                    pendingResult = result
                    startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = call.argument<String>("mimeType") ?: "application/octet-stream"
                        putExtra(Intent.EXTRA_TITLE, call.argument<String>("suggestedName") ?: "document")
                    }, 4104)
                }
                "openBackup" -> {
                    pendingMode = "open"
                    pendingResult = result
                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/json"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "*/*"))
                    }, 4102)
                }
                "openDocument" -> {
                    pendingMode = "document"
                    pendingResult = result
                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }, 4103)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val result = pendingResult ?: return
        pendingResult = null
        val mode = pendingMode
        pendingMode = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            pendingContent = null
            result.success(null)
            return
        }
        try {
            val uri: Uri = data.data!!
            if (mode == "save" || mode == "saveBytes") {
                val outputBytes = if (mode == "saveBytes") Base64.decode(pendingContent.orEmpty(), Base64.DEFAULT) else pendingContent.orEmpty().toByteArray(Charsets.UTF_8)
                contentResolver.openOutputStream(uri)?.use { output ->
                    output.write(outputBytes)
                } ?: throw IOException("تعذر فتح الملف للكتابة")
                result.success(true)
            } else if (mode == "document") {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val dataBytes = input.readBytes()
                    if (dataBytes.size > 10 * 1024 * 1024) throw IOException("حجم الملف أكبر من الحد المسموح")
                    dataBytes
                } ?: throw IOException("تعذر قراءة الملف")
                val displayName = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                } ?: (uri.lastPathSegment ?: "document")
                result.success(mapOf(
                    "name" to displayName,
                    "mimeType" to (contentResolver.getType(uri) ?: "application/octet-stream"),
                    "bytesBase64" to Base64.encodeToString(bytes, Base64.NO_WRAP),
                ))
            } else {
                val content = contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }
                    ?: throw IOException("تعذر قراءة الملف")
                result.success(content)
            }
        } catch (error: Exception) {
            result.error("FILE_IO", error.message ?: "تعذر التعامل مع الملف", null)
        } finally {
            pendingContent = null
        }
    }
}
