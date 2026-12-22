// FACULTY EXPLANATION:
// "I use Android channels to connect Flutter with sign-in callbacks, the share sheet and
// the calendar."
package com.example.spendly

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent
import android.content.ActivityNotFoundException
import android.provider.CalendarContract
import android.os.Bundle
import io.flutter.plugin.common.EventChannel

// This Activity hosts the Flutter engine and handles Android-specific requests.
class MainActivity: FlutterActivity() {
    private var callbackSink: EventChannel.EventSink? = null
    private var pendingCode: String? = null

    // Consume VIEW data before Flutter or app_links can route or log the URI.
    // Check the incoming URI and forward only the authorization code, queuing it if
    // Flutter is still starting.
    private fun consumeCallback(intent: Intent) {
        val uri = intent.data ?: return
        intent.data = null
        if (intent.action != Intent.ACTION_VIEW || uri.scheme != "io.spendly.app" ||
            uri.encodedAuthority != "login-callback" || uri.encodedPath != "/") return
        val code = if (uri.fragment.isNullOrEmpty() && uri.queryParameterNames == setOf("code"))
            uri.getQueryParameters("code").singleOrNull().orEmpty() else ""
        val sink = callbackSink
        if (sink == null) pendingCode = code else sink.success(code)
    }

    // Handle a sign-in link that launches a new app instance.
    override fun onCreate(savedInstanceState: Bundle?) {
        consumeCallback(intent)
        super.onCreate(savedInstanceState)
    }

    // Handle a link delivered while the Activity is already running.
    override fun onNewIntent(intent: Intent) {
        consumeCallback(intent)
        super.onNewIntent(intent)
    }

    // Connect Dart listeners and method calls to Android events, sharing and calendar
    // actions.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "spendly/auth_callback")
            .setStreamHandler(object : EventChannel.StreamHandler {
                // Remember the Flutter listener and deliver any code received before it
                // connected.
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    callbackSink = events
                    pendingCode?.let { events.success(it) }
                    pendingCode = null
                }
                // Release the listener when Dart stops receiving callback events.
                override fun onCancel(arguments: Any?) { callbackSink = null }
            })
        // Handle file and text sharing requests sent through the reports channel.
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
        // Let Android display a calendar event for the selected recurring payment.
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
