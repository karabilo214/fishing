package com.fishtactix.app

import android.icu.util.TimeZone
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MediaProcessorChannel(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.fishtactix.app/timezone")
            .setMethodCallHandler { call, result ->
                if (call.method != "ianaName") {
                    result.notImplemented()
                } else {
                    val system = booleanArrayOf(false)
                    val canonical = TimeZone.getCanonicalID(TimeZone.getDefault().id, system)
                    val named = if (system[0]) canonical else null
                    result.success(if (named == "Etc/UTC" || named == "Etc/GMT") "UTC" else named)
                }
            }
    }
}
