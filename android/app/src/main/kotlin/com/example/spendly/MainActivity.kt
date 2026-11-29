package com.example.spendly

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent
import android.content.ActivityNotFoundException
import android.provider.CalendarContract

class MainActivity: FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spendly/reports")
            .setMethodCallHandler { call, result ->
                try {
                    val intent = Intent(Intent.ACTION_SEND)
                    when (call.method) {
                        "shareText" -> {
                            intent.type = "text/plain"
                            intent.putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                        }
                        "shareFile" -> {
                            val name = requireNotNull(call.argument<String>("name"))
                            require(name.matches(Regex("spendly-[a-zA-Z0-9-]+[.](pdf|csv)")))
                            val dir = java.io.File(cacheDir, "reports").apply { mkdirs() }
                            dir.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 86400000L }?.forEach { it.deleteRecursively() }
                            val request = java.io.File(dir, java.util.UUID.randomUUID().toString()).apply { mkdirs() }
                            val file = java.io.File(request, name)
                            file.writeBytes(requireNotNull(call.argument<ByteArray>("bytes")))
                            val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.reports", file)
                            intent.type = call.argument<String>("mime")
                            intent.putExtra(Intent.EXTRA_STREAM, uri)
                            intent.clipData = android.content.ClipData.newRawUri("Report", uri)
                            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        else -> { result.notImplemented(); return@setMethodCallHandler }
                    }
                    startActivity(Intent.createChooser(intent, "Share report"))
                    result.success(null)
                } catch (e: Exception) {
                    result.error("share_failed", "Could not share this report.", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spendly/calendar")
            .setMethodCallHandler { call, result ->
                if (call.method != "addEvent") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val begin = call.argument<Number>("begin")!!.toLong()
                val intent = Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI)
                    .putExtra(CalendarContract.Events.TITLE, call.argument<String>("title"))
                    .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, begin)
                    .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, begin + 15 * 60 * 1000L)
                try {
                    startActivity(intent)
                    result.success(null)
                } catch (e: ActivityNotFoundException) {
                    result.error("no_calendar", "No calendar app is available", null)
                }
            }
    }
}
