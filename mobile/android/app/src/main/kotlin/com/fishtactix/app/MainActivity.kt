package com.fishtactix.app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.icu.util.TimeZone
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var fishingCapture: MethodChannel.Result? = null
    private var weatherPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MediaProcessorChannel(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.fishtactix.app/location")
            .setMethodCallHandler { call, result ->
                val coarse = Manifest.permission.ACCESS_COARSE_LOCATION
                if (call.method != "requestApproximate") {
                    result.notImplemented()
                } else if (checkSelfPermission(coarse) == PackageManager.PERMISSION_GRANTED) {
                    result.success("granted")
                } else if (weatherPermission != null) {
                    result.success("denied")
                } else {
                    weatherPermission = result
                    requestPermissions(arrayOf(coarse), WEATHER_LOCATION)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.fishtactix.app/fishing_camera")
            .setMethodCallHandler { call, result ->
                if (call.method != "capture") {
                    result.notImplemented()
                } else if (fishingCapture != null) {
                    result.error("capture_in_progress", null, null)
                } else {
                    fishingCapture = result
                    @Suppress("DEPRECATION")
                    startActivityForResult(Intent(this, FishingCameraActivity::class.java).apply {
                        putExtra("capture_label", call.argument<String>("capture_label"))
                        putExtra("height_label", call.argument<String>("height_label"))
                        call.argument<List<String>>("height_values")?.let {
                            putStringArrayListExtra("height_values", ArrayList(it))
                        }
                    }, FISHING_CAMERA)
                }
            }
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

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, results)
        if (requestCode != WEATHER_LOCATION) return
        val reply = weatherPermission
        weatherPermission = null
        reply?.success(when {
            results.firstOrNull() == PackageManager.PERMISSION_GRANTED -> "granted"
            results.isEmpty() || shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_COARSE_LOCATION) -> "denied"
            else -> "deniedForever"
        })
    }

    @Deprecated("Uses the Flutter activity request dispatcher")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != FISHING_CAMERA) return
        val reply = fishingCapture
        fishingCapture = null
        val path = data?.getStringExtra("path")
        if (reply == null) {
            path?.let { java.io.File(it).delete() }
            return
        }
        if (resultCode == Activity.RESULT_CANCELED) {
            reply.success(null)
        } else if (resultCode != Activity.RESULT_OK || path == null) {
            reply.error("capture_unavailable", null, null)
        } else {
            val pose = data.getBundleExtra("pose")?.let { bundle ->
                @Suppress("DEPRECATION")
                bundle.keySet().associateWith { bundle.get(it) }
            }
            reply.success(mapOf("path" to path, "pose" to pose))
        }
    }

    private companion object {
        const val FISHING_CAMERA = 4310
        const val WEATHER_LOCATION = 4311
    }
}
