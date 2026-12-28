package org.esr.sidekick

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.AlarmClock
import android.provider.CalendarContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.esr.sidekick/open")
            .setMethodCallHandler { call, result ->
                if (call.method == "version") {
                    result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                    return@setMethodCallHandler
                }
                val intent = when (call.method) {
                    "calendar" -> Intent(
                        Intent.ACTION_VIEW,
                        CalendarContract.CONTENT_URI.buildUpon()
                            .appendPath("time")
                            .appendPath(System.currentTimeMillis().toString())
                            .build()
                    )
                    "alarms" -> Intent(AlarmClock.ACTION_SHOW_ALARMS)
                    "imUp" -> Intent(
                        Intent.ACTION_VIEW,
                        Uri.parse("https://wa.me/?text=" + Uri.encode("I'm up"))
                    )
                    "update" -> Intent(
                        Intent.ACTION_VIEW,
                        Uri.parse("https://github.com/eldrgeek/soma-alarm/releases/latest/download/pulse.apk")
                    )
                    else -> null
                }
                if (intent == null) {
                    result.notImplemented()
                } else {
                    result.success(open(intent))
                }
            }
    }

    private fun open(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (e: ActivityNotFoundException) {
        false
    } catch (e: SecurityException) {
        false
    }
}
